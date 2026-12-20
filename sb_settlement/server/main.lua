-- Settlement Builder (server). Every rule is decided here; clients only show and ask.
local Core = exports.vorp_core:GetCore()
local Inv = exports.vorp_inventory

local claims, pieces = {}, {}   -- id -> data (see the loading part)
local carry = {}                -- claim id -> upkeep fractions
local mayUse                    -- may this character use a piece (below)
local adminBuild, busy, picking, meleeAt, lockAt, resting = {}, {}, {}, {}, {}, {}
local charges = {}              -- piece / flag key -> true while dynamite burns on it
local ready = false

local function warn(...) print('^3[sb_settlement]^7 ' .. string.format(...)) end
local function now() return GetGameTimer() end

---------------------------------------------------------------------------
-- players and items
---------------------------------------------------------------------------
local function charOf(src)
    local user = Core.getUser(src)
    return user and user.getUsedCharacter or nil
end
local function cidOf(src)
    local c = charOf(src)
    return c and tonumber(c.charIdentifier) or nil
end
local function nameOf(src)
    local c = charOf(src)
    return c and ((c.firstname or '?') .. ' ' .. (c.lastname or '')) or GetPlayerName(src)
end
local function sourceOf(cid)
    for _, s in ipairs(GetPlayers()) do
        s = tonumber(s)
        if cidOf(s) == cid then return s end
    end
end
local function tell(src, msg) if src then Core.NotifyRightTip(src, msg, 5000) end end
local function yes(v) return v == true or v == 1 end
local function isAdmin(src)
    if yes(IsPlayerAceAllowed(src, 'group.admin')) or yes(IsPlayerAceAllowed(src, 'command')) then return true end
    local user = Core.getUser(src)
    return user ~= nil and user.getGroup == 'admin'
end
local function posOf(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return nil end
    local c = GetEntityCoords(ped)
    return { x = c.x, y = c.y, z = c.z }
end

-- close to a spot / to a piece (measured to its box, so big pieces count from their edge)
local function near(src, c, reach) local p = posOf(src); return p ~= nil and Rules.dist(p, c) <= reach end
local function nearPiece(src, p, reach)
    local at, conf = posOf(src), Config.Pieces[p.piece]
    if not at then return false end
    local d = conf and Dims[conf.model]
    if not d then return Rules.dist(at, p.coords) <= reach + 1.5 end
    local l, s = Rules.toLocal(p.coords, p.heading, at), 0
    for i, ax in ipairs({ 'x', 'y', 'z' }) do
        local over = math.max(d.min[i] - l[ax], 0, l[ax] - d.max[i])
        s = s + over * over
    end
    return math.sqrt(s) <= reach + 1.0
end

-- one's own pieces can be worked on from further away
local function inReach(src, p) return nearPiece(src, p, (adminBuild[src] or mayUse(cidOf(src), p)) and Config.BuildReach or Config.UseDistance) end

local labels = {}
local function label(item)
    if not labels[item] then
        local ok, d = pcall(function() return Inv:getItemDB(item) end)
        labels[item] = ok and type(d) == 'table' and d.label or item
    end
    return labels[item]
end
local function countOf(src) return function(item) return tonumber(Inv:getItemCount(src, nil, item)) or 0 end end
local function missingText(src, cost)
    if adminBuild[src] then return nil end
    local miss = Rules.missing(cost, countOf(src))
    if #miss == 0 then return nil end
    local t = {}
    for _, m in ipairs(miss) do t[#t + 1] = ('%d %s (you have %d)'):format(m.need, label(m.item), m.have) end
    return 'You need ' .. table.concat(t, ', ') .. '.'
end
local function take(src, cost)
    local taken = {}
    for item, n in pairs(cost or {}) do
        if not Inv:subItem(src, item, n) then
            for i, m in pairs(taken) do Inv:addItem(src, i, m) end
            return false
        end
        taken[item] = n
    end
    return true
end
local function pay(src, cost) return adminBuild[src] or take(src, cost) end
local function canCarry(src, items)
    for item, n in pairs(items) do if not Inv:canCarryItem(src, item, n) then return false end end
    return true
end
local function give(src, items)
    if adminBuild[src] then return end
    for item, n in pairs(items or {}) do Inv:addItem(src, item, n) end
end

local function write(sql, args) MySQL.update(sql, args) end
local function list(t) local o = {}; for _, v in pairs(t) do o[#o + 1] = v end return o end

---------------------------------------------------------------------------
-- who may do what
---------------------------------------------------------------------------
local function hasAccess(cid, c) return cid ~= nil and c ~= nil and (c.owner == cid or c.auth[cid] ~= nil) end
local function claimAt(p) return Rules.covering(claims, p) end
function mayUse(cid, p)
    if not cid then return false end
    local c = claimAt(p.coords)
    if c then return hasAccess(cid, c) end
    return p.owner == cid
end
local function peaceLeft(c)
    if not c or Config.Claim.peaceMinutes <= 0 then return 0 end
    return math.max(0, c.created + Config.Claim.peaceMinutes * 60 - os.time())
end

-- raiding is each settlement's own choice
local lastIn = {}   -- character -> since when the claim they took down had been in raiding
local function raidsOn(c) return Config.Raid.enabled and (c == nil or c.raids == true) end
local function safe(c) return peaceLeft(c) > 0 or not raidsOn(c) end
local function underAttack(c) return c.hitAt ~= nil and os.time() - c.hitAt < Config.Raid.choice.calmMinutes * 60 end
local function peaceText(left) return ('A new claim: the law protects it for %d more minutes.'):format(math.ceil(left / 60)) end
-- may this character attack what stands on claim c? -> true / false, why not
local function mayRaid(cid, c)
    if not Config.Raid.enabled then return false, 'There is no raiding in this territory.' end
    if not raidsOn(c) then return false, 'This settlement takes no part in raiding.' end
    for _, o in pairs(claims) do
        if not o.raids and hasAccess(cid, o) then return false, 'Your own settlement takes no part in raiding, so you cannot raid others.' end
    end
    local left = peaceLeft(c)
    if left > 0 then return false, peaceText(left) end
    return true
end

---------------------------------------------------------------------------
-- what clients know
---------------------------------------------------------------------------
local function pub(p) return { id = p.id, piece = p.piece, coords = p.coords, heading = p.heading, open = p.open, health = p.health, max = p.max, owner = p.owner, pen = p.pen } end
local function pubClaim(c)
    return { id = c.id, piece = c.piece, coords = c.coords, heading = c.heading, radius = c.radius, health = c.health, max = c.max, raids = c.raids }
end
local function mineOf(cid)
    local t = {}
    for id, c in pairs(claims) do if hasAccess(cid, c) then t[#t + 1] = id end end
    return t
end
local function sendMine(src) local cid = cidOf(src); if cid then TriggerClientEvent('sb_settlement:mine', src, mineOf(cid), cid) end end
local function sendMineAll() for _, s in ipairs(GetPlayers()) do sendMine(tonumber(s)) end end
local function itemNames()
    local t = { [Config.Raid.dynamite.item] = label(Config.Raid.dynamite.item) }
    local function from(cost) for item in pairs(cost or {}) do t[item] = t[item] or label(item) end end
    for _, p in pairs(Config.Pieces) do from(p.cost) end
    for _, u in pairs(Config.Upgrades) do from(u.cost) end
    for _, c in pairs(Config.Raid.repairCost) do from(c) end
    return t
end
local function sync(src)
    local cl, pl, cid = {}, {}, cidOf(src)
    for _, c in pairs(claims) do cl[#cl + 1] = pubClaim(c) end
    for _, p in pairs(pieces) do pl[#pl + 1] = pub(p) end
    TriggerClientEvent('sb_settlement:sync', src, cl, pl, mineOf(cid), cid, itemNames())
end
local function all(event, ...) TriggerClientEvent('sb_settlement:' .. event, -1, ...) end

---------------------------------------------------------------------------
-- storage (VORP inventories; registered again whenever vorp_inventory forgot them)
---------------------------------------------------------------------------
local function chestId(id) return 'sb_settle_chest_' .. id end
local function supplyId(id) return 'sb_settle_supply_' .. id end
local function ensureInv(id, name, limit, weapons, only)
    if Inv:isCustomInventoryRegistered(id) then return end
    Inv:registerInventory({ id = id, name = name, limit = limit, acceptWeapons = weapons == true, shared = true,
        ignoreItemStackLimit = true, whitelistItems = only ~= nil, UsePermissions = false, UseBlackList = false, whitelistWeapons = false })
    for _, item in ipairs(only or {}) do Inv:setCustomInventoryItemLimit(id, item, limit) end
end
local function ensureChest(p)
    local conf = Config.Pieces[p.piece]
    ensureInv(chestId(p.id), conf.label, conf.slots or 100, conf.weapons)
    return chestId(p.id)
end
local function ensureSupply(c)
    local only = {}
    for _, item in pairs(Config.Upkeep.items) do only[#only + 1] = item end
    ensureInv(supplyId(c.id), 'Settlement Supplies', Config.Upkeep.supplySlots, false, only)
    return supplyId(c.id)
end
local function invEmpty(id)
    local items, weapons = Inv:getCustomInventoryItems(id), Inv:getCustomInventoryWeapons(id)
    return (not items or next(items) == nil) and (not weapons or next(weapons) == nil)
end
-- who has which of our inventories open (so nothing is taken out of one while it is on someone's screen)
local openBy = {}   -- player -> inventory id
local function invBusy(id) for _, v in pairs(openBy) do if v == id then return true end end return false end
local function openInv(src, id)
    if invBusy(id) then return tell(src, 'Someone else is looking through it.') end
    openBy[src] = id
    Inv:openInventory(src, id)
end

---------------------------------------------------------------------------
-- the building book and the claim screen
---------------------------------------------------------------------------
local function openBook(src)
    if not ready or not cidOf(src) then return end
    local have, names, count = {}, itemNames(), countOf(src)
    for item in pairs(names) do have[item] = count(item) end
    TriggerClientEvent('sb_settlement:book', src, { have = have, names = names, admin = isAdmin(src), free = adminBuild[src] == true })
end

local function countPieces(id)
    local t, total, damaged = { wood = 0, log = 0, stone = 0 }, 0, 0
    for _, p in pairs(pieces) do
        if p.claim == id then
            total = total + 1
            if t[p.material] then t[p.material] = t[p.material] + 1 end
            if p.health < p.max then damaged = damaged + 1 end
        end
    end
    return t, total, damaged
end

local function sendClaim(src, c, message)
    local cid, inv = cidOf(src), ensureSupply(c)
    local counts, total, damaged = countPieces(c.id)
    local upkeep = {}
    for _, m in ipairs({ 'wood', 'log', 'stone' }) do
        local item = Config.Upkeep.items[m]
        local daily, have = counts[m] * (Config.Upkeep.perPiecePerDay[m] or 0), Inv:getCustomInventoryItemCount(inv, item) or 0
        upkeep[#upkeep + 1] = { material = m, item = label(item), pieces = counts[m], daily = daily, have = have, hours = Rules.hoursLeft(have, daily) }
    end
    local people, around = {}, {}
    for id, name in pairs(c.auth) do people[#people + 1] = { id = id, name = name } end
    table.sort(people, function(a, b) return a.name < b.name end)
    if c.owner == cid then
        for _, s in ipairs(GetPlayers()) do
            s = tonumber(s)
            local ocid = cidOf(s)
            if s ~= src and ocid and not hasAccess(ocid, c) and near(s, c.coords, 25.0) then around[#around + 1] = { id = s, name = nameOf(s) } end
        end
    end
    TriggerClientEvent('sb_settlement:claim', src, { id = c.id, owner = c.owner == cid, health = c.health, max = c.max, radius = c.radius, infinite = c.infinite,
        people = people, around = around, upkeep = upkeep, upkeepOn = Config.Upkeep.enabled, total = total, limit = Config.Claim.maxPieces,
        damaged = damaged, peace = c.raids and math.ceil(peaceLeft(c) / 60) or 0, message = message, raiding = Config.Raid.enabled, raids = c.raids, me = cid,
        stayIn = Config.Raid.choice.stayInHours, lockedFor = c.raids and math.max(0, math.ceil((c.raidsAt + Config.Raid.choice.stayInHours * 3600 - os.time()) / 60)) or 0 })
end

---------------------------------------------------------------------------
-- placing, moving, taking down
---------------------------------------------------------------------------
-- -> true, claim or nil / false, why not
local function mayBuildAt(src, cid, conf, at)
    local town = Rules.inTown(Config.NoBuild, at)
    if town and not adminBuild[src] then return false, 'You cannot settle this close to ' .. town .. '.' end
    local c = claimAt(at)
    if c then
        if not hasAccess(cid, c) and not adminBuild[src] then return false, 'This land is claimed by someone else.' end
        return true, c
    end
    if Config.FreeBuild.enabled and Config.FreeBuild.categories[conf.category == 'roof' and 'structure' or conf.category] then return true end
    return false, 'Plant a Claim Flag first: that can only be built on your own land.'
end

local function placeFlag(src, cid, key, conf, at, h)
    local town = Rules.inTown(Config.NoBuild, at)
    if town and not adminBuild[src] then return tell(src, 'You cannot settle this close to ' .. town .. '.') end
    local own = 0
    for _, c in pairs(claims) do
        if c.owner == cid then own = own + 1 end
        if Rules.dist(at, c.coords) < Config.Claim.minGap then return tell(src, 'Too close to another claim flag.') end
    end
    if Config.Claim.maxPerPlayer > 0 and own >= Config.Claim.maxPerPlayer then return tell(src, 'You hold as many claims as one settler may.') end
    local over = claimAt(at)
    if over and not hasAccess(cid, over) then return tell(src, 'This land is claimed by someone else.') end
    local why = missingText(src, conf.cost)
    if why then return tell(src, why) end
    if not pay(src, conf.cost) then return tell(src, 'You do not have the materials.') end
    local t = os.time()
    local ok, id = pcall(MySQL.insert.await, 'INSERT INTO sb_settlement_claims (owner, piece, x, y, z, heading, health, created) VALUES (?,?,?,?,?,?,?,?)',
        { cid, key, at.x, at.y, at.z, h, conf.health, t })
    if not ok or not id then give(src, conf.cost); warn('claim not saved: %s', tostring(id)); return tell(src, 'That could not be saved. Try again.') end
    local c = { id = id, owner = cid, piece = key, coords = at, heading = h, radius = Config.Claim.radius, health = conf.health, max = conf.health,
        auth = {}, created = t, infinite = conf.infinite == true, raids = Config.Raid.choice.startsIn, raidsAt = 0 }
    -- giving up a claim and staking a new one does not get anyone out of raiding early
    if lastIn[cid] and t - lastIn[cid] < Config.Raid.choice.stayInHours * 3600 then
        c.raids, c.raidsAt = true, lastIn[cid]
        write('UPDATE sb_settlement_claims SET raids = 1, raids_at = ? WHERE id = ?', { c.raidsAt, id })
    end
    claims[id] = c
    for _, p in pairs(pieces) do                                 -- what stands here without a claim joins this one
        if not p.claim and Rules.dist(p.coords, at) <= c.radius then
            p.claim = id
            write('UPDATE sb_settlement_pieces SET claim_id = ? WHERE id = ?', { id, p.id })
        end
    end
    all('claimAdded', pubClaim(c)); sendMineAll()
    tell(src, ('Claim staked: the land %d metres around is yours.%s'):format(math.floor(c.radius), not Config.Raid.enabled and ''
        or not c.raids and ' Nobody can raid it, unless you choose to take part in raiding: see the ledger at the flag.'
        or Config.Claim.peaceMinutes > 0 and (' Nobody can raid it for %d minutes.'):format(Config.Claim.peaceMinutes) or ''))
end

local function place(src, key, x, y, z, h)
    local conf, cid = Config.Pieces[key], cidOf(src)
    if not conf or conf.hidden or not cid then return end
    if conf.adminOnly and not isAdmin(src) then return end
    local at = { x = x, y = y, z = z }
    h = h % 360.0
    if not near(src, at, Config.Placement.maxDistance + 4.0) then return tell(src, 'Too far away to build there.') end
    if conf.category == 'flag' then return placeFlag(src, cid, key, conf, at, h) end
    local ok, claim = mayBuildAt(src, cid, conf, at)
    if not ok then return tell(src, claim) end
    if claim then
        local _, total = countPieces(claim.id)
        if total >= Config.Claim.maxPieces then return tell(src, ('This claim is full: %d pieces.'):format(Config.Claim.maxPieces)) end
    end
    for _, p in pairs(pieces) do
        if Rules.clash(Config.Pieces, key, at, h, p) then return tell(src, 'Something like that already stands there.') end
    end
    local cash = (conf.price and not adminBuild[src]) and conf.price or 0
    if conf.travel then
        if not claim then return tell(src, 'A travel post has to stand on your claim.') end
        for _, q in pairs(pieces) do
            if q.claim == claim.id and Config.Pieces[q.piece] and Config.Pieces[q.piece].travel then return tell(src, 'This claim already has a travel post.') end
        end
    end
    local ch = charOf(src)
    if cash > 0 and (not ch or (tonumber(ch.money) or 0) < cash) then return tell(src, ('That costs $%d on top of the materials.'):format(cash)) end
    local why = missingText(src, conf.cost)
    if why then return tell(src, why) end
    if not pay(src, conf.cost) then return tell(src, 'You do not have the materials.') end
    if cash > 0 then
        if (tonumber(ch.money) or 0) < cash then give(src, conf.cost) return tell(src, ('That costs $%d on top of the materials.'):format(cash)) end
        ch.removeCurrency(0, cash)
    end
    local t, claimId = os.time(), claim and claim.id or nil
    local saved, id = pcall(MySQL.insert.await, 'INSERT INTO sb_settlement_pieces (claim_id, owner, piece, x, y, z, heading, health, created) VALUES (NULLIF(?, 0),?,?,?,?,?,?,?,?)',
        { claimId or 0, cid, key, x, y, z, h, conf.health, t })
    if not saved or not id then give(src, conf.cost); if cash > 0 then ch.addCurrency(0, cash) end; warn('piece not saved: %s', tostring(id)); return tell(src, 'That could not be saved. Try again.') end
    local p = { id = id, claim = claimId, owner = cid, piece = key, coords = at, heading = h, open = false,
        health = conf.health, max = conf.health, material = conf.material, created = t }
    pieces[id] = p
    all('added', pub(p))
    if not claim then tell(src, ('%s built on open land: it lasts %d hours unless you claim the land.'):format(conf.label, Config.FreeBuild.hours)) end
end

---------------------------------------------------------------------------
-- /gohome: back to the travel post of a claim you belong to, for a gold bar or some cash
---------------------------------------------------------------------------
local homeAt, homeBusy = {}, {}
local function homePost(cid)                             -- your own post first, else one on a claim you may use
    local best
    for _, p in pairs(pieces) do
        local conf = Config.Pieces[p.piece]
        if conf and conf.travel and p.claim and claims[p.claim] and mayUse(cid, p) then
            if claims[p.claim].owner == cid then return p end
            best = best or p
        end
    end
    return best
end
RegisterCommand('gohome', function(src)
    if src <= 0 then return end
    if not ready then return tell(src, 'Settlements are still loading. Try again in a moment.') end
    if homeBusy[src] then return tell(src, 'You are already on your way home. Hold still.') end
    local cid, T = cidOf(src), Config.Travel
    if not cid then return end
    local post = homePost(cid)
    if not post then return tell(src, 'You have no travel post. Build one on your claim (Travel in the building book).') end
    local wait = (homeAt[src] or 0) + T.cooldown - os.time()
    if wait > 0 then return tell(src, ('You can travel again in %d seconds.'):format(wait)) end
    local ch = charOf(src)
    if not ch or ((tonumber(ch.gold) or 0) < T.gold and (tonumber(ch.money) or 0) < T.cash) then
        return tell(src, ('Travelling home costs %d gold or $%d.'):format(T.gold, T.cash))
    end
    local from = posOf(src)
    if not from then return tell(src, 'Could not find you. Try again.') end
    print(('[sb_settlement] /gohome by %s: post %s'):format(src, post.id))
    homeBusy[src] = true
    TriggerClientEvent('sb_settlement:homeWait', src, T.holdSeconds)
    tell(src, ('Hold still for %d seconds...'):format(T.holdSeconds))
    SetTimeout(T.holdSeconds * 1000, function()
        homeBusy[src] = nil
        local at = posOf(src)
        if not at or Rules.dist(at, from) > 1.5 then
            TriggerClientEvent('sb_settlement:homeWait', src, 0)
            return tell(src, 'You moved. Trip home called off, nothing paid.')
        end
        if pieces[post.id] ~= post then return tell(src, 'Your travel post is gone.') end
        local c = charOf(src)
        if not c then return end
        local paid
        if (tonumber(c.gold) or 0) >= T.gold then c.removeCurrency(1, T.gold) paid = ('%d gold'):format(T.gold)
        elseif (tonumber(c.money) or 0) >= T.cash then c.removeCurrency(0, T.cash) paid = ('$%d'):format(T.cash)
        else return tell(src, ('Travelling home costs %d gold or $%d.'):format(T.gold, T.cash)) end
        homeAt[src] = os.time()
        print(('[sb_settlement] /gohome by %s done, paid %s'):format(src, paid))
        local r = math.rad(post.heading)
        TriggerClientEvent('sb_settlement:homeGo', src, post.coords.x - math.sin(r) * 1.5, post.coords.y + math.cos(r) * 1.5, post.coords.z, post.heading + 180.0)
        tell(src, 'Home again. That cost ' .. paid .. '.')
    end)
end, false)
AddEventHandler('playerDropped', function() homeBusy[source], homeAt[source] = nil, nil end)

local function remove(src, id)
    local p, cid = pieces[id], cidOf(src)
    if not p or not inReach(src, p) then return end
    if not mayUse(cid, p) and not adminBuild[src] then return tell(src, 'That is not yours to take down.') end
    local conf = Config.Pieces[p.piece]
    local chest = conf.category == 'stash' and ensureChest(p) or nil
    if chest and (invBusy(chest) or not invEmpty(chest)) then return tell(src, 'Empty it first.') end
    local back = Rules.refund(conf.cost, Config.Refund)
    if not adminBuild[src] and not canCarry(src, back) then return tell(src, 'You cannot carry the materials you would get back.') end
    if pieces[id] ~= p then return end
    pieces[id] = nil
    if chest then Inv:deleteCustomInventory(chest) end
    write('DELETE FROM sb_settlement_pieces WHERE id = ?', { id })
    all('removed', id)
    give(src, back)
end

-- ready-made pens: many pieces at once. pens[id] = the fenced-in ground (export PenAt, for livestock scripts)
local pens = {}
local function dropPen(id) pens[id] = nil; write('DELETE FROM sb_settlement_pens WHERE id = ?', { id }) end
local function placePen(src, key, x, y, z, h, heights)
    local conf, cid = Config.Pieces[key], cidOf(src)
    if not conf or not conf.pen or not cid or type(heights) ~= 'table' then return end
    local at = { x = x, y = y, z = z }
    h = h % 360.0
    if not near(src, at, Config.Placement.maxDistance + 4.0) then return tell(src, 'Too far away to build there.') end
    local parts, claim, adds = Rules.penParts(conf.pen, at, h), nil, {}
    for i, q in ipairs(parts) do
        local hz = heights[q.on or i]
        if type(hz) ~= 'number' or hz ~= hz or math.abs(hz - z) > 8.0 then return tell(src, 'The land is too uneven here for a pen.') end
        q.coords = { x = q.x, y = q.y, z = hz + 0.0 }
        local ok, c = mayBuildAt(src, cid, Config.Pieces[q.piece], q.coords)
        if not ok then return tell(src, c) end
        -- claims next to each other may share a pen: each fence belongs to the claim it stands on
        if i == 1 then claim = c elseif (claim == nil) ~= (c == nil) then return tell(src, 'Part of the pen sticks out past your claimed land. Move it further in, or turn it.') end
        q.claim = c and c.id or nil
        if c then adds[c.id] = (adds[c.id] or 0) + 1 end
        for _, p in pairs(pieces) do
            if Rules.clash(Config.Pieces, q.piece, q.coords, q.heading, p) then return tell(src, 'A fence already stands where part of the pen would go.') end
        end
    end
    for id, more in pairs(adds) do
        local _, total = countPieces(id)
        if total + more > Config.Claim.maxPieces then return tell(src, ('That is too much for this claim: %d pieces at most.'):format(Config.Claim.maxPieces)) end
    end
    local why = missingText(src, conf.cost)
    if why then return tell(src, why) end
    if not pay(src, conf.cost) then return tell(src, 'You do not have the materials.') end
    local t, made = os.time(), {}
    local saved, pen = pcall(MySQL.insert.await, 'INSERT INTO sb_settlement_pens (kind, x, y, z, heading) VALUES (?,?,?,?,?)', { key, x, y, z, h })
    if saved and pen then
        for _, q in ipairs(parts) do
            local c, id = Config.Pieces[q.piece], nil
            saved, id = pcall(MySQL.insert.await, 'INSERT INTO sb_settlement_pieces (claim_id, owner, piece, x, y, z, heading, health, created, pen) VALUES (NULLIF(?, 0),?,?,?,?,?,?,?,?,?)',
                { q.claim or 0, cid, q.piece, q.coords.x, q.coords.y, q.coords.z, q.heading, c.health, t, pen })
            if not saved or not id then saved = false; break end
            made[#made + 1] = { id = id, claim = q.claim, owner = cid, piece = q.piece, coords = q.coords, heading = q.heading, open = false,
                health = c.health, max = c.health, material = c.material, created = t, pen = pen }
        end
    end
    if not saved or not pen then
        for _, p in ipairs(made) do write('DELETE FROM sb_settlement_pieces WHERE id = ?', { p.id }) end
        if saved == false and type(pen) == 'number' then dropPen(pen) end
        if not adminBuild[src] then give(src, conf.cost) end
        warn('pen not saved')
        return tell(src, 'That could not be saved. Try again.')
    end
    pens[pen] = { id = pen, kind = key, x = x, y = y, z = z, h = h, w = conf.pen.w * 2.0, d = conf.pen.d * 4.0, parts = #parts }
    for _, p in ipairs(made) do pieces[p.id] = p; all('added', pub(p)) end
    tell(src, claim and 'Pen built.'
        or ('Pen built on open land: it lasts %d hours unless you claim the land.'):format(Config.FreeBuild.hours))
end
local function removePen(src, id)
    local p, cid = pieces[id], cidOf(src)
    if not p or not p.pen or not inReach(src, p) then return end
    local parts, cost = {}, {}
    for _, q in pairs(pieces) do
        if q.pen == p.pen then
            if not mayUse(cid, q) and not adminBuild[src] then return tell(src, 'That is not yours to take down.') end
            parts[#parts + 1] = q
            for item, n in pairs(Config.Pieces[q.piece].cost or {}) do cost[item] = (cost[item] or 0) + n end
        end
    end
    local back = Rules.refund(cost, Config.Refund)
    if not adminBuild[src] and not canCarry(src, back) then return tell(src, 'You cannot carry the materials you would get back.') end
    for _, q in ipairs(parts) do
        pieces[q.id] = nil
        write('DELETE FROM sb_settlement_pieces WHERE id = ?', { q.id })
        all('removed', q.id)
    end
    dropPen(p.pen)
    give(src, back)
    tell(src, 'The pen is down.')
end

local function movePiece(src, id, x, y, z, h)
    local p, cid = pieces[id], cidOf(src)
    if not p then return end
    local at, conf, reach = { x = x, y = y, z = z }, Config.Pieces[p.piece], Config.Placement.maxDistance + 4.0
    if not near(src, p.coords, Config.BuildReach + 12.0) or not near(src, at, reach) then return tell(src, 'Too far away.') end
    if not mayUse(cid, p) and not adminBuild[src] then return tell(src, 'That is not yours to move.') end
    local ok, c = mayBuildAt(src, cid, conf, at)
    if not ok then return tell(src, c) end
    for oid, o in pairs(pieces) do
        if oid ~= id and Rules.clash(Config.Pieces, p.piece, at, h, o) then return tell(src, 'Something like that already stands there.') end
    end
    if p.claim and not c then p.created = os.time() end          -- moved onto open land: its hours start now
    p.coords, p.heading, p.open, p.claim, p.pen = at, h % 360.0, false, c and c.id or nil, nil
    write('UPDATE sb_settlement_pieces SET x = ?, y = ?, z = ?, heading = ?, is_open = 0, claim_id = NULLIF(?, 0), created = ?, pen = NULL WHERE id = ?',
        { x, y, z, p.heading, p.claim or 0, p.created, id })
    all('changed', pub(p))
end

local function moveFlag(src, id, x, y, z, h)
    local c = claims[id]
    if not c then return end
    local at, reach = { x = x, y = y, z = z }, Config.Placement.maxDistance + 4.0
    if c.owner ~= cidOf(src) then return tell(src, 'Only the owner can move the flag.') end
    if not near(src, c.coords, reach + 8.0) or not near(src, at, reach) then return tell(src, 'Too far away.') end
    local town = Rules.inTown(Config.NoBuild, at)
    if town and not adminBuild[src] then return tell(src, 'You cannot settle this close to ' .. town .. '.') end
    for oid, o in pairs(claims) do
        if oid ~= id then
            local d = Rules.dist(at, o.coords)
            if d < Config.Claim.minGap then return tell(src, 'Too close to another claim flag.') end
            if d <= o.radius and not hasAccess(c.owner, o) then return tell(src, 'This land is claimed by someone else.') end
        end
    end
    for _, p in pairs(pieces) do
        if p.claim == id and Rules.dist(p.coords, at) > c.radius then return tell(src, 'Part of your settlement would fall outside the claim.') end
    end
    c.coords, c.heading = at, h % 360.0
    write('UPDATE sb_settlement_claims SET x = ?, y = ?, z = ?, heading = ? WHERE id = ?', { x, y, z, c.heading, id })
    all('claimAdded', pubClaim(c)); sendMineAll()
end

-- the land is open again: what stands on it lasts FreeBuild.hours more
local function dropClaim(c)
    claims[c.id], carry[c.id] = nil, nil
    local t = os.time()
    for _, p in pairs(pieces) do if p.claim == c.id then p.claim, p.created = nil, t end end
    write('UPDATE sb_settlement_pieces SET claim_id = NULL, created = ? WHERE claim_id = ?', { t, c.id })
    write('DELETE FROM sb_settlement_access WHERE claim_id = ?', { c.id })
    write('DELETE FROM sb_settlement_claims WHERE id = ?', { c.id })
    all('claimRemoved', c.id); sendMineAll()
end

local function removeFlag(src, id)
    local c = claims[id]
    if not c or not near(src, c.coords, Config.UseDistance + 1.5) then return end
    if c.owner ~= cidOf(src) and not adminBuild[src] then return tell(src, 'Only the owner can take the flag down.') end
    if c.raids and underAttack(c) and not adminBuild[src] then return tell(src, 'Not while the settlement is under attack.') end
    local inv = ensureSupply(c)
    if invBusy(inv) or not invEmpty(inv) then return tell(src, 'Take the supplies out first.') end
    if claims[id] ~= c then return end
    Inv:deleteCustomInventory(inv)
    if c.raids then lastIn[c.owner] = c.raidsAt end
    dropClaim(c)
    give(src, Rules.refund(Config.Pieces[c.piece].cost, Config.Refund))
    tell(src, ('The land is free again. What you built stands %d more hours unless the land is claimed.'):format(Config.FreeBuild.hours))
end

---------------------------------------------------------------------------
-- doors, chests, people
---------------------------------------------------------------------------
local function setDoor(p, open)
    p.open = open
    write('UPDATE sb_settlement_pieces SET is_open = ? WHERE id = ?', { open and 1 or 0, p.id })
    all('door', p.id, open)
end
local function isDoor(p) local c = Config.Pieces[p.piece]; return c.openAngle ~= nil or c.slide ~= nil end
local function isChest(p) return Config.Pieces[p.piece].category == 'stash' end

local function door(src, id)
    local p = pieces[id]
    if not p or not isDoor(p) or not nearPiece(src, p, (Config.Pieces[p.piece].reach or Config.DoorDistance) + 2.0) then return end
    if not mayUse(cidOf(src), p) and not adminBuild[src] then return tell(src, 'It is locked.') end
    setDoor(p, not p.open)
end

local function openChest(src, id, forced)
    local p = pieces[id]
    if not p or not isChest(p) or not nearPiece(src, p, Config.UseDistance) then return end
    -- a broken chest can be emptied by anyone
    if (p.health > 0 or not raidsOn(claimAt(p.coords))) and not forced and not mayUse(cidOf(src), p) and not adminBuild[src] then return tell(src, 'It is locked.') end
    openInv(src, ensureChest(p))
end

local function flagOf(src, id)
    local c = claims[id]
    if not c or not near(src, c.coords, Config.UseDistance + 1.5) then return nil end
    if not hasAccess(cidOf(src), c) and not adminBuild[src] then tell(src, 'This claim belongs to someone else.'); return nil end
    return c
end

local function addPerson(src, id, target)
    local c = flagOf(src, id)
    if not c then return end
    if c.owner ~= cidOf(src) then return sendClaim(src, c, 'Only the owner decides who may live here.') end
    local tcid = cidOf(target)
    if not tcid or not near(target, c.coords, 30.0) then return sendClaim(src, c, 'They must stand near the flag.') end
    if hasAccess(tcid, c) then return sendClaim(src, c, 'They already belong here.') end
    local name = nameOf(target)
    c.auth[tcid] = name
    write('INSERT INTO sb_settlement_access (claim_id, char_id, name) VALUES (?,?,?)', { id, tcid, name })
    tell(target, 'You now belong to the settlement of ' .. nameOf(src) .. ': you can build there and open its doors.'); sendMine(target)
    sendClaim(src, c, name .. ' now belongs to the settlement.')
end
local function dropPerson(src, id, cid)
    local c = flagOf(src, id)
    if not c or not c.auth[cid] then return end
    if c.owner ~= cidOf(src) and cid ~= cidOf(src) then return sendClaim(src, c, 'Only the owner decides who may live here.') end
    local name = c.auth[cid]
    c.auth[cid] = nil
    write('DELETE FROM sb_settlement_access WHERE claim_id = ? AND char_id = ?', { id, cid })
    local s = sourceOf(cid)
    if s then tell(s, 'You no longer belong to a settlement.'); sendMine(s) end
    if hasAccess(cidOf(src), c) then sendClaim(src, c, name .. ' no longer belongs here.') end
end

-- the owner takes the settlement into raiding, or out of it
local function setRaids(src, id, join)
    local c, R = flagOf(src, id), Config.Raid.choice
    if not c or not Config.Raid.enabled then return end
    if c.owner ~= cidOf(src) then return sendClaim(src, c, 'Only the owner decides about raiding.') end
    if c.raids == join then return sendClaim(src, c) end
    local t = os.time()
    if not join then
        local left = c.raidsAt + R.stayInHours * 3600 - t
        if left > 0 then return sendClaim(src, c, ('You can leave raiding in %d hour(s).'):format(math.ceil(left / 3600))) end
        if underAttack(c) then return sendClaim(src, c, 'Not while the settlement is under attack.') end
    end
    c.raids, c.raidsAt = join, t
    write('UPDATE sb_settlement_claims SET raids = ?, raids_at = ? WHERE id = ?', { join and 1 or 0, t, id })
    all('claimRaids', id, join)
    for cid in pairs(c.auth) do
        local s = sourceOf(cid)
        if s then tell(s, join and 'Your settlement now takes part in raiding.' or 'Your settlement no longer takes part in raiding.') end
    end
    sendClaim(src, c, join and 'The settlement now takes part in raiding.' or 'The settlement is out of raiding. Nobody can harm it.')
end

---------------------------------------------------------------------------
-- harm, mending, upgrades
---------------------------------------------------------------------------
local warnedAt = {}
local function alarm(c, what, force)
    if not c or (not force and warnedAt[c.id] and now() - warnedAt[c.id] < 180000) then return end
    warnedAt[c.id] = now()
    local s = sourceOf(c.owner)
    if s then Core.NotifyRightTip(s, what, 8000)
    else write('INSERT INTO sb_settlement_notices (char_id, message, created) VALUES (?,?,?)', { c.owner, what, os.time() }) end
end

local function harm(id, amount)
    local p = pieces[id]
    if not p then return end
    p.health = math.max(0, p.health - math.floor(amount))
    -- chests are never destroyed with what is in them: at 0 they are broken open
    if p.health <= 0 and not isChest(p) then
        pieces[id] = nil
        write('DELETE FROM sb_settlement_pieces WHERE id = ?', { id })
        all('removed', id)
    else
        write('UPDATE sb_settlement_pieces SET health = ? WHERE id = ?', { p.health, id })
        all('health', id, p.health)
    end
end
local function harmFlag(c, amount)
    c.health = math.max(0, c.health - math.floor(amount))
    if c.health <= 0 then
        alarm(c, 'Your claim flag was destroyed! The land is free for anyone.', true)
        Inv:deleteCustomInventory(ensureSupply(c))
        dropClaim(c)
    else
        alarm(c, 'Your claim flag is under attack!')
        write('UPDATE sb_settlement_claims SET health = ? WHERE id = ?', { c.health, c.id })
        all('claimHealth', c.id, c.health)
    end
end

local toldAt = {}
local function melee(src, id, isFlag)
    local M, t = Config.Raid.melee, now()
    if not (Config.Raid.enabled and M.enabled) or (meleeAt[src] and t - meleeAt[src] < M.cooldownMs) then return end
    meleeAt[src] = t
    local cid = cidOf(src)
    if not cid then return end
    local function allowed(c)
        local ok, why = mayRaid(cid, c)
        if not ok and (not toldAt[src] or t - toldAt[src] > 15000) then toldAt[src] = t; tell(src, why) end
        if ok and c then c.hitAt = os.time() end
        return ok
    end
    if isFlag then
        local c = claims[id]
        if c and not hasAccess(cid, c) and near(src, c.coords, 3.0) and allowed(c) then harmFlag(c, M.flagDamage) end
        return
    end
    local p = pieces[id]
    local dmg = p and M.damage[p.material]
    if not dmg or not nearPiece(src, p, 1.5) or mayUse(cid, p) then return end
    local c = claimAt(p.coords)
    if not allowed(c) then return end
    alarm(c, 'Someone is breaking into your settlement!')
    harm(id, dmg)
end

-- Dynamite is taken from the player and burns; the server works out the harm itself.
local function dynamite(src, id, isFlag)
    local D, key, target = Config.Raid.dynamite, (isFlag and 'f' or 'p') .. id, isFlag and claims[id] or (not isFlag and pieces[id]) or nil
    if not Config.Raid.enabled or not cidOf(src) or not target or charges[key] then return end
    if isFlag then if not near(src, target.coords, Config.UseDistance + 1.0) then return end
    elseif not nearPiece(src, target, Config.UseDistance) then return end
    local claim = isFlag and target or claimAt(target.coords)
    local may, why = mayRaid(cidOf(src), claim)
    if not may then return tell(src, why) end
    if countOf(src)(D.item) < 1 then return tell(src, 'You need ' .. label(D.item) .. '.') end
    if not take(src, { [D.item] = 1 }) then return end
    local at = posOf(src)
    charges[key] = true
    if claim then claim.hitAt = os.time() end
    all('fuse', at, D.fuseSeconds)
    tell(src, 'The fuse is lit. Run!')
    alarm(claim, 'Dynamite at your settlement!', true)
    SetTimeout(D.fuseSeconds * 1000, function()
        charges[key] = nil
        local shooter, best = nil, 250.0                        -- one player near it makes the blast, the game shows it to everyone
        for _, s in ipairs(GetPlayers()) do
            local p = posOf(tonumber(s))
            local d = p and Rules.dist(p, at)
            if d and d < best then shooter, best = tonumber(s), d end
        end
        if shooter then TriggerClientEvent('sb_settlement:blast', shooter, at) end
        for _, p in ipairs(list(pieces)) do
            local direct = not isFlag and p.id == id
            if (direct or Rules.dist(p.coords, at) <= D.radius) and not safe(claimAt(p.coords)) then
                harm(p.id, (D.damage[p.material] or 0) * (direct and 1 or D.splash))
            end
        end
        for _, c in ipairs(list(claims)) do
            local direct = isFlag and c.id == id
            if (direct or Rules.dist(c.coords, at) <= D.radius) and not safe(c) then harmFlag(c, D.flagDamage * (direct and 1 or D.splash)) end
        end
    end)
end

local function mend(p)
    p.health = math.min(p.max, p.health + (Config.Raid.repairAmount[p.material] or 100))
    write('UPDATE sb_settlement_pieces SET health = ? WHERE id = ?', { p.health, p.id })
    all('health', p.id, p.health)
end
local function repair(src, id)
    local p = pieces[id]
    if not p or not inReach(src, p) then return end
    if not mayUse(cidOf(src), p) then return tell(src, 'That is not yours to mend.') end
    if p.health >= p.max then return tell(src, 'It is sound.') end
    local cost = Config.Raid.repairCost[p.material]
    local why = missingText(src, cost)
    if why then return tell(src, why) end
    if not pay(src, cost) then return end
    mend(p)
    tell(src, ('Mended (%d / %d).'):format(p.health, p.max))
end
local function repairAll(src, id)
    local c = flagOf(src, id)
    if not c then return end
    local todo, cost = {}, {}
    local function owe(m) for item, n in pairs(Config.Raid.repairCost[m] or {}) do cost[item] = (cost[item] or 0) + n end end
    for _, p in pairs(pieces) do if p.claim == id and p.health < p.max then todo[#todo + 1] = p; owe(p.material) end end
    local flag = c.health < c.max
    if flag then owe('wood') end
    if #todo == 0 and not flag then return sendClaim(src, c, 'Nothing needs mending.') end
    local why = missingText(src, cost)
    if why then return sendClaim(src, c, 'To mend everything: ' .. why) end
    if not pay(src, cost) then return end
    for _, p in ipairs(todo) do if pieces[p.id] == p then mend(p) end end
    if flag then
        c.health = math.min(c.max, c.health + Config.Raid.repairAmount.wood)
        write('UPDATE sb_settlement_claims SET health = ? WHERE id = ?', { c.health, id })
        all('claimHealth', id, c.health)
    end
    sendClaim(src, c, ('Mended %d piece(s).'):format(#todo + (flag and 1 or 0)))
end

local function upgrade(src, id)
    local p = pieces[id]
    local u = p and Config.Upgrades[p.piece]
    if not u or not inReach(src, p) then return end
    if not mayUse(cidOf(src), p) and not adminBuild[src] then return tell(src, 'That is not yours to rebuild.') end
    local why = missingText(src, u.cost)
    if why then return tell(src, why) end
    if not pay(src, u.cost) then return end
    local conf = Config.Pieces[u.next]
    p.piece, p.health, p.max, p.material = u.next, conf.health, conf.health, conf.material
    write('UPDATE sb_settlement_pieces SET piece = ?, health = ? WHERE id = ?', { p.piece, p.health, id })
    all('changed', pub(p))
    tell(src, 'Rebuilt as: ' .. conf.label .. '.')
end

---------------------------------------------------------------------------
-- lockpicking (the server's lockpick game runs on the client)
---------------------------------------------------------------------------
local function pickStart(src, id)
    local L, p = Config.Lockpick, pieces[id]
    if not L.enabled or not p or not (isDoor(p) or isChest(p)) or not nearPiece(src, p, Config.UseDistance) then return end
    local key, claim = src .. ':' .. id, claimAt(p.coords)
    local may, why = mayRaid(cidOf(src), claim)
    if not may then return tell(src, why) end
    if claim then claim.hitAt = os.time() end
    if lockAt[key] and now() - lockAt[key] < L.cooldownMs then return tell(src, 'Steady your hands a moment.') end
    if countOf(src)(L.item) < 1 then return tell(src, 'You need a ' .. label(L.item) .. '.') end
    picking[src] = { id = id, at = now() }
    TriggerClientEvent('sb_settlement:lockpick', src, L.tries)
end
local function pickDone(src, won)
    local k = picking[src]
    picking[src] = nil
    local p = k and pieces[k.id]
    if not p or not nearPiece(src, p, Config.UseDistance + 1.0) then return end
    lockAt[src .. ':' .. k.id] = now()
    local may, why = mayRaid(cidOf(src), claimAt(p.coords))
    if not may then return tell(src, why) end
    if won and now() - k.at < 1000 then won = false end          -- nobody is that quick
    if not won then take(src, { [Config.Lockpick.item] = 1 }); return tell(src, 'The lockpick snaps.') end
    alarm(claimAt(p.coords), 'A lock was picked at your settlement!', true)
    if isDoor(p) then setDoor(p, not p.open) else openChest(src, p.id, true) end
end

---------------------------------------------------------------------------
-- beds, seats, the bath, the piano (one person to a spot); sinks
---------------------------------------------------------------------------
local PLACES = { bed = true, seat = true, bath = true, piano = true }
local function rest(src, id, spot)
    if not spot then resting[src] = nil; return end
    local p = pieces[id]
    local conf = p and Config.Pieces[p.piece]
    if not conf or not PLACES[conf.use] or spot < 1 or spot > 4 or not nearPiece(src, p, 3.0) then return end
    if conf.use == 'bed' and not mayUse(cidOf(src), p) then return tell(src, 'That is not your bed.') end
    for s, r in pairs(resting) do if s ~= src and r.id == id and r.spot == spot then return tell(src, 'Someone is there already.') end end
    resting[src] = { id = id, spot = spot, next = conf.bed and now() + conf.bed.tickSeconds * 1000 }
    TriggerClientEvent('sb_settlement:rest', src, id, spot)
end
CreateThread(function()
    while true do
        Wait(1000)
        for src, r in pairs(resting) do
            local p = pieces[r.id]
            local conf = p and Config.Pieces[p.piece]
            if not conf or not near(src, p.coords, 4.0) then resting[src] = nil
            elseif conf.bed and r.next and now() >= r.next then r.next = now() + conf.bed.tickSeconds * 1000; TriggerClientEvent('sb_settlement:heal', src, conf.bed.health) end
        end
    end
end)
local drankAt = {}
local function wash(src, id)
    local p = pieces[id]
    if not p or Config.Pieces[p.piece].use ~= 'wash' or resting[src] or not nearPiece(src, p, 2.5) then return end
    TriggerClientEvent('sb_settlement:wash', src, id)
    if not drankAt[src] or now() - drankAt[src] >= Config.Use.drinkSeconds * 1000 then
        drankAt[src] = now()
        TriggerClientEvent('vorpmetabolism:changeValue', src, 'Thirst', Config.Use.thirst)
    end
end

---------------------------------------------------------------------------
-- upkeep, and pieces on open land
---------------------------------------------------------------------------
local function upkeepTick()
    local U = Config.Upkeep
    for _, c in ipairs(list(claims)) do
        if not c.infinite and claims[c.id] then
            local inv = ensureSupply(c)
            local owed, left = Rules.upkeep((countPieces(c.id)), U.perPiecePerDay, U.tickMinutes / 1440, carry[c.id])
            if invBusy(inv) then                                 -- someone is looking through the supplies: pay next time
                for m, n in pairs(owed) do left[m] = left[m] + n end
                owed = {}
            end
            carry[c.id] = left
            for m, n in pairs(owed) do
                if n > 0 then
                    local item = U.items[m]
                    local paid = math.min(n, Inv:getCustomInventoryItemCount(inv, item) or 0)
                    if paid > 0 then Inv:removeItemFromCustomInventory(inv, item, paid) end
                    if paid < n then
                        for _, p in ipairs(list(pieces)) do if p.claim == c.id and p.material == m then harm(p.id, U.decayPerTick) end end
                    end
                end
            end
        end
    end
end
local function expire()
    local hours, t = Config.FreeBuild.hours, os.time()
    if hours <= 0 then return end
    for _, p in ipairs(list(pieces)) do
        if not p.claim and not isChest(p) and t - p.created > hours * 3600 then
            pieces[p.id] = nil
            write('DELETE FROM sb_settlement_pieces WHERE id = ?', { p.id })
            all('removed', p.id)
        end
    end
end
CreateThread(function()
    local n = 0
    while true do
        Wait(60000)
        n = n + 1
        if ready then
            local ok, err = pcall(expire)
            if not ok then warn('expire: %s', tostring(err)) end
            if Config.Upkeep.enabled and n % Config.Upkeep.tickMinutes == 0 then
                ok, err = pcall(upkeepTick)
                if not ok then warn('upkeep: %s', tostring(err)) end
            end
        end
    end
end)

---------------------------------------------------------------------------
-- loading
---------------------------------------------------------------------------
local TABLES = {
    [[CREATE TABLE IF NOT EXISTS sb_settlement_claims (id INT AUTO_INCREMENT PRIMARY KEY, owner INT NOT NULL, piece VARCHAR(40) NOT NULL,
        x DOUBLE NOT NULL, y DOUBLE NOT NULL, z DOUBLE NOT NULL, heading DOUBLE NOT NULL, health INT NOT NULL, created BIGINT NOT NULL)]],
    [[CREATE TABLE IF NOT EXISTS sb_settlement_access (claim_id INT NOT NULL, char_id INT NOT NULL, name VARCHAR(100) NOT NULL, PRIMARY KEY (claim_id, char_id))]],
    [[CREATE TABLE IF NOT EXISTS sb_settlement_pieces (id INT AUTO_INCREMENT PRIMARY KEY, claim_id INT NULL, owner INT NOT NULL, piece VARCHAR(40) NOT NULL,
        x DOUBLE NOT NULL, y DOUBLE NOT NULL, z DOUBLE NOT NULL, heading DOUBLE NOT NULL, is_open TINYINT NOT NULL DEFAULT 0, health INT NOT NULL,
        created BIGINT NOT NULL, KEY claim_id (claim_id))]],
    [[CREATE TABLE IF NOT EXISTS sb_settlement_pens (id INT AUTO_INCREMENT PRIMARY KEY, kind VARCHAR(40) NOT NULL,
        x DOUBLE NOT NULL, y DOUBLE NOT NULL, z DOUBLE NOT NULL, heading DOUBLE NOT NULL)]],
    [[CREATE TABLE IF NOT EXISTS sb_settlement_notices (id INT AUTO_INCREMENT PRIMARY KEY, char_id INT NOT NULL, message VARCHAR(255) NOT NULL,
        created BIGINT NOT NULL, KEY char_id (char_id))]],
}
local function spot(r) return { x = r.x + 0.0, y = r.y + 0.0, z = r.z + 0.0 } end
CreateThread(function()
    for _, sql in ipairs(TABLES) do MySQL.query.await(sql) end
    -- raids: NULL until the owner chooses (then Config.Raid.choice.startsIn counts)
    MySQL.query.await('ALTER TABLE sb_settlement_claims ADD COLUMN IF NOT EXISTS raids TINYINT NULL, ADD COLUMN IF NOT EXISTS raids_at BIGINT NOT NULL DEFAULT 0')
    MySQL.query.await('ALTER TABLE sb_settlement_pieces ADD COLUMN IF NOT EXISTS pen INT NULL')
    local skipped, nc, np = 0, 0, 0
    for _, r in ipairs(MySQL.query.await('SELECT * FROM sb_settlement_claims') or {}) do
        local conf = Config.Pieces[r.piece] or Config.Pieces[Config.Claim.piece]
        claims[r.id] = { id = r.id, owner = r.owner, piece = r.piece, coords = spot(r), heading = r.heading + 0.0, radius = Config.Claim.radius,
            health = math.min(r.health, conf.health), max = conf.health, auth = {}, created = tonumber(r.created) or 0, infinite = conf.infinite == true,
            raids = r.raids == nil and Config.Raid.choice.startsIn or yes(r.raids), raidsAt = tonumber(r.raids_at) or 0 }
        nc = nc + 1
    end
    for _, r in ipairs(MySQL.query.await('SELECT * FROM sb_settlement_access') or {}) do
        if claims[r.claim_id] then claims[r.claim_id].auth[r.char_id] = r.name end
    end
    for _, r in ipairs(MySQL.query.await('SELECT * FROM sb_settlement_pieces') or {}) do
        local conf = Config.Pieces[r.piece]
        if conf then
            pieces[r.id] = { id = r.id, claim = r.claim_id, owner = r.owner, piece = r.piece, coords = spot(r), heading = r.heading + 0.0,
                open = r.is_open == 1 or r.is_open == true, health = math.min(r.health, conf.health), max = conf.health, material = conf.material,
                created = tonumber(r.created) or 0, pen = r.pen }
            np = np + 1
        else skipped = skipped + 1 end
    end
    local standing = {}
    for _, p in pairs(pieces) do if p.pen then standing[p.pen] = true end end
    for _, r in ipairs(MySQL.query.await('SELECT * FROM sb_settlement_pens') or {}) do
        local pen = Config.Pieces[r.kind] and Config.Pieces[r.kind].pen
        if not standing[r.id] then dropPen(r.id)
        elseif pen then
            pens[r.id] = { id = r.id, kind = r.kind, x = r.x + 0.0, y = r.y + 0.0, z = r.z + 0.0, h = r.heading + 0.0, w = pen.w * 2.0, d = pen.d * 4.0, parts = (pen.w + pen.d) * 2 + 1 }
        end
    end
    if skipped > 0 then warn('%d stored pieces are not in config.lua any more and were left out', skipped) end
    for _, item in ipairs({ Config.PlansItem, Config.Lockpick.item, Config.Raid.dynamite.item }) do
        if not Inv:getItemDB(item) then warn('item "%s" is not in the items table', item) end
    end
    Inv:registerUsableItem(Config.PlansItem, function(data)
        Inv:closeInventory(data.source)
        openBook(data.source)
    end)
    ready = true
    print(('[sb_settlement] %d claims and %d pieces loaded'):format(nc, np))
    for _, s in ipairs(GetPlayers()) do if cidOf(tonumber(s)) then sync(tonumber(s)) end end
end)

---------------------------------------------------------------------------
-- requests from clients
---------------------------------------------------------------------------
local buckets = {}
local function on(name, burst, perSecond, fn)
    RegisterNetEvent('sb_settlement:' .. name, function(...)
        local src = source
        if not ready then return end
        local b = buckets[src]
        if not b then b = {}; buckets[src] = b end
        local e, t = b[name], now()
        if not e then e = { n = burst, t = t }; b[name] = e end
        e.n = math.min(burst, e.n + (t - e.t) / 1000 * perSecond); e.t = t
        if e.n < 1 then return end
        e.n = e.n - 1
        fn(src, ...)
    end)
end
-- one request of a player at a time for anything that takes or gives items
local function locked(fn)
    return function(src, ...)
        if busy[src] then return end
        busy[src] = true
        local ok, err = pcall(fn, src, ...)
        busy[src] = nil
        if not ok then warn('request failed: %s', tostring(err)) end
    end
end
local function int(v) v = tonumber(v); return v and v == math.floor(v) and v > 0 and v < 2 ^ 31 and math.floor(v) or nil end
local function num(v) return type(v) == 'number' and v == v and math.abs(v) < 20000 and v + 0.0 or nil end
local function withId(fn) return function(src, id, ...) id = int(id); if id then fn(src, id, ...) end end end
local function withSpot(fn)
    return function(src, key, x, y, z, h)
        x, y, z, h = num(x), num(y), num(z), num(h)
        if x and y and z and h then fn(src, key, x, y, z, h) end
    end
end

on('hello', 2, 0.1, function(src) if cidOf(src) then sync(src) end end)
-- the book again while building: needs the plans in the satchel, like using them
on('openBook', 3, 1, function(src)
    if adminBuild[src] or (cidOf(src) and countOf(src)(Config.PlansItem) > 0) then openBook(src) end
end)
on('place', 5, 2, locked(withSpot(function(src, key, ...) if type(key) == 'string' and not (Config.Pieces[key] and Config.Pieces[key].pen) then place(src, key, ...) end end)))
on('placePen', 2, 0.5, locked(function(src, key, x, y, z, h, heights)
    x, y, z, h = num(x), num(y), num(z), num(h)
    if type(key) == 'string' and x and y and z and h then placePen(src, key, x, y, z, h, heights) end
end))
on('removePen', 2, 0.5, locked(withId(removePen)))
on('move', 4, 1, locked(withSpot(withId(movePiece))))
on('moveFlag', 4, 1, locked(withSpot(withId(moveFlag))))
on('remove', 5, 2, locked(withId(remove)))
on('removeFlag', 2, 1, locked(withId(removeFlag)))
on('upgrade', 5, 2, locked(withId(upgrade)))
on('repair', 5, 2, locked(withId(repair)))
on('repairAll', 2, 0.5, locked(withId(repairAll)))
on('dynamite', 2, 0.5, locked(withId(function(src, id, flag) dynamite(src, id, flag == true) end)))
on('pick', 2, 0.5, locked(withId(pickStart)))
on('picked', 2, 0.5, locked(function(src, won) pickDone(src, won == true) end))
on('door', 4, 2, withId(door))
on('chest', 3, 1, withId(function(src, id) openChest(src, id) end))
on('supplies', 3, 1, withId(function(src, id) local c = flagOf(src, id); if c then openInv(src, ensureSupply(c)) end end))
on('flag', 3, 1, withId(function(src, id) local c = flagOf(src, id); if c then sendClaim(src, c) end end))
on('addPerson', 3, 1, withId(function(src, id, t) t = int(t); if t and GetPlayerName(t) then addPerson(src, id, t) end end))
on('dropPerson', 3, 1, withId(function(src, id, cid) cid = int(cid); if cid then dropPerson(src, id, cid) end end))
on('raids', 3, 0.5, locked(withId(function(src, id, join) setRaids(src, id, join == true) end)))
on('melee', 4, 2, withId(function(src, id, flag) melee(src, id, flag == true) end))
on('rest', 3, 1, withId(function(src, id, spot) rest(src, id, spot and int(spot)) end))
on('wash', 3, .5, withId(wash))

AddEventHandler('vorp:SelectedCharacter', function(src)
    src = tonumber(src)
    if not src then return end
    -- where they left off, read now: the game drops them there before any house has been drawn
    local char = charOf(src)
    local okc, spot = pcall(function() return type(char.coords) == 'string' and json.decode(char.coords) or char.coords end)
    if okc and type(spot) == 'table' and tonumber(spot.x) and tonumber(spot.y) and tonumber(spot.z) then
        TriggerClientEvent('sb_settlement:wake', src, { x = spot.x + 0.0, y = spot.y + 0.0, z = spot.z + 0.0 })
    end
    SetTimeout(4000, function()
        local cid = ready and GetPlayerName(src) and cidOf(src)
        if not cid then return end
        sync(src)
        local rows = MySQL.query.await('SELECT id, message FROM sb_settlement_notices WHERE char_id = ? ORDER BY id LIMIT 8', { cid })
        if rows and #rows > 0 then
            write('DELETE FROM sb_settlement_notices WHERE char_id = ?', { cid })
            for _, r in ipairs(rows) do tell(src, 'While you were away: ' .. r.message); Wait(5500) end
        end
    end)
end)
AddEventHandler('playerDropped', function()
    local src = source
    for _, t in ipairs({ adminBuild, busy, picking, meleeAt, toldAt, resting, drankAt, buckets, openBy }) do t[src] = nil end
end)

---------------------------------------------------------------------------
-- admin commands
---------------------------------------------------------------------------
RegisterCommand('adminsettle', function(src)
    if src == 0 or not ready then return end
    if not isAdmin(src) then return tell(src, 'Admins only.') end
    adminBuild[src] = not adminBuild[src] or nil
    tell(src, adminBuild[src] and 'Admin building ON: free, anywhere. /adminsettle turns it off again.' or 'Admin building OFF.')
    if adminBuild[src] then openBook(src) end
end, false)

local wipe = {}
RegisterCommand('wipesettlement', function(src, args)
    if src == 0 or not ready then return end
    if not isAdmin(src) then return tell(src, 'Admins only.') end
    if args[1] == 'confirm' then
        local w, n, m = wipe[src], 0, 0
        wipe[src] = nil
        if not w or now() - w.t > 30000 then return tell(src, 'Type /wipesettlement [metres] first.') end
        for _, p in ipairs(list(pieces)) do
            if Rules.dist(p.coords, w.at) <= w.r then
                if isChest(p) then Inv:deleteCustomInventory(ensureChest(p)) end
                pieces[p.id] = nil
                write('DELETE FROM sb_settlement_pieces WHERE id = ?', { p.id })
                all('removed', p.id)
                n = n + 1
            end
        end
        for _, c in ipairs(list(claims)) do
            if Rules.dist(c.coords, w.at) <= w.r then Inv:deleteCustomInventory(ensureSupply(c)); dropClaim(c); m = m + 1 end
        end
        print(('[sb_settlement] %s wiped %d pieces and %d claims'):format(GetPlayerName(src), n, m))
        return tell(src, ('Wiped %d pieces and %d claims.'):format(n, m))
    end
    local r, at, n, m = math.floor(math.max(1, math.min(500, tonumber(args[1]) or 30))), posOf(src), 0, 0
    if not at then return end
    for _, p in pairs(pieces) do if Rules.dist(p.coords, at) <= r then n = n + 1 end end
    for _, c in pairs(claims) do if Rules.dist(c.coords, at) <= r then m = m + 1 end end
    wipe[src] = { r = r, at = at, t = now() }
    tell(src, ('%d pieces and %d claims within %d m, chests too. /wipesettlement confirm deletes them for good.'):format(n, m, r))
end, false)

-- /packbase: takes down the one settlement you stand in, flag and all, to build it again elsewhere.
-- The full cost comes back to its own people. Nothing happens while a chest still holds something.
local packing = {}
RegisterCommand('packbase', function(src, args)
    if src == 0 or not ready then return end
    if not isAdmin(src) then return tell(src, 'Admins only.') end
    local function say(msg) Core.NotifyRightTip(src, msg, 12000) end
    local asked = packing[src]
    packing[src] = nil
    local at, cid = posOf(src), cidOf(src)
    local c = at and claimAt(at)
    if not c or not cid then return say('Stand on the land of the base you want to take down.') end
    local mine, full, parts, back = hasAccess(cid, c), 0, {}, {}
    local function count(key) for item, n in pairs(Config.Pieces[key].cost or {}) do back[item] = (back[item] or 0) + n end end
    count(c.piece)
    for _, p in pairs(pieces) do
        if p.claim == c.id then
            parts[#parts + 1] = p
            count(p.piece)
            if isChest(p) then local inv = ensureChest(p); if invBusy(inv) or not invEmpty(inv) then full = full + 1 end end
        end
    end
    if full > 0 then return say(('%d chest(s) here still hold something or are open. Empty them first.'):format(full)) end
    local supplies = ensureSupply(c)
    if invBusy(supplies) or not invEmpty(supplies) then return say('Take the supplies out of the claim flag first.') end
    local paid = mine and not adminBuild[src]
    if paid and not canCarry(src, back) then return say('You cannot carry all the materials you would get back.') end
    if args[1] ~= 'confirm' or not asked or asked.id ~= c.id or now() - asked.t > 60000 then
        packing[src] = { id = c.id, t = now() }
        return say(('%s: %d pieces and the flag. %s Type /packbase confirm within a minute to take it all down.'):format(mine and 'Your base' or "SOMEONE ELSE'S base", #parts,
            paid and 'You get all the materials back.' or mine and 'Admin building is on, so you get no materials back.' or 'You get no materials.'))
    end
    if claims[c.id] ~= c then return end
    for _, p in ipairs(parts) do
        if pieces[p.id] == p then
            pieces[p.id] = nil
            if isChest(p) then Inv:deleteCustomInventory(chestId(p.id)) end
            all('removed', p.id)
        end
    end
    write('DELETE FROM sb_settlement_pieces WHERE claim_id = ?', { c.id })
    Inv:deleteCustomInventory(supplies)
    if c.raids then lastIn[c.owner] = c.raidsAt end
    dropClaim(c)
    if paid then give(src, back) end
    print(('[sb_settlement] %s packed up claim %d (owner %d): %d pieces'):format(GetPlayerName(src), c.id, c.owner, #parts))
    say(('The base is down: %d pieces and the flag.%s'):format(#parts, paid and ' The materials are in your bag.' or ''))
end, false)

-- the event VORP's own inventory screen sends when a chest is closed
RegisterNetEvent('vorp_inventory:Server:CloseCustomInventory', function() openBy[source] = nil end)

--- ClaimAt(coords) -> { id, owner } or nil, for other scripts
exports('ClaimAt', function(c) local k = claimAt(c); return k and { id = k.id, owner = k.owner } or nil end)

---------------------------------------------------------------------------
-- for other resources: may this player work at this spot / which piece of a kind is near them
---------------------------------------------------------------------------
exports('ClaimAccess', function(src, at)                 -- -> claim id if the spot is on a claim this player may use
    local cid = cidOf(src)
    if not cid or type(at) ~= 'table' and type(at) ~= 'vector3' then return nil end
    local c = claimAt({ x = at.x, y = at.y, z = at.z })
    if c and hasAccess(cid, c) then return c.id end
    return nil
end)
exports('PieceNear', function(src, key, reach)           -- -> piece id, owner of the nearest such piece the player may use
    local cid, at = cidOf(src), posOf(src)
    if not cid or not at then return nil end
    local best, bestD
    for _, p in pairs(pieces) do
        if p.piece == key then
            local d = Rules.dist(at, p.coords)
            if d <= (reach or 3.0) and (not bestD or d < bestD) and mayUse(cid, p) then best, bestD = p, d end
        end
    end
    if best then return best.id, best.owner end
    return nil
end)

-- the pen around a spot -> { id, x, y, z, h, w = half its width, d = its depth } (x, y, z: its gate), while most of its fence stands
local fenced, countedAt = {}, -10000
exports('PenAt', function(c)
    if not ready or not c or not next(pens) then return nil end
    if now() - countedAt > 3000 then
        fenced, countedAt = {}, now()
        for _, p in pairs(pieces) do if p.pen then fenced[p.pen] = (fenced[p.pen] or 0) + 1 end end
    end
    for id, p in pairs(pens) do
        if (fenced[id] or 0) > p.parts / 2 and Rules.inPen(p, c) then return { id = id, x = p.x, y = p.y, z = p.z, h = p.h, w = p.w, d = p.d } end
    end
    return nil
end)
