-- Settlement Builder (client): shows what is built, the placing, doors, the ALT menu.
-- Nothing is decided here: every request is checked by the server.
local Core = exports.vorp_core:GetCore()

-- RedM control hashes
local K = {
    E = 0xCEFD9220, G = 0x760A9C6F, R = 0xE30CD707, Q = 0xDE794E3E, TAB = 0xB238FE0B, SHIFT = 0x8FFC75D6, CTRL = 0xDB096B85, ALT = 0x8AAA0AD4,
    UP = 0x6319DB71, DOWN = 0x05CA7C52, LEFT = 0xA65EBAB4, RIGHT = 0xDEB34313, BACK = 0x156F7119, ENTER = 0xC7B5340A,
    WHEEL_UP = 0xCC1075A7, WHEEL_DOWN = 0xFD0F0C2C, WHEEL_UP2 = 0xF78D7337, WHEEL_DOWN2 = 0xD0842EDF,
    ATTACK = 0x07CE1E61, AIM = 0xF84FA74F, MELEE = 0xB2F377E8, ATTACK2 = 0x0283C582,
    W = 0x8FD015D8, S = 0xD27782E3, A = 0x7065027D, D = 0xB4E465B4, JUMP = 0xD9D0E1C0,
}

local pieces, claims, mine, names = {}, {}, {}, {}
local myCid
local objects = {}            -- 'p12' / 'f3' -> entity
local idOf = {}               -- entity -> 'p12'
local spawning = {}
local blips = {}
local synced, placing, uiOpen, restingOn, climbing = false, false, false, nil, false
local moving                  -- 'p12' / 'f3' being moved: hidden and not snapped to

local function tip(t) Core.NotifyRightTip(t, 5000) end
local function v3(c) return vector3(c.x, c.y, c.z) end
local function conf(p) return Config.Pieces[p.piece] end
local HANDS = { gable = 'gableb', gableb = 'gable', barngable = 'barngableb', barngableb = 'barngable', barngableup = 'barngableupb', barngableupb = 'barngableup' }   -- half gables: Q swaps the hand

local function covering(c) return Rules.covering(claims, c) end
local function mayUse(p)
    local c = covering(p.coords)
    if c then return mine[c.id] == true end
    return p.owner == myCid
end

---------------------------------------------------------------------------
-- models
---------------------------------------------------------------------------
local missing = {}
-- the first of a piece's models this game has
local function modelOf(c)
    if c.found then return c.found end
    for _, m in ipairs({ c.model, table.unpack(c.altModels or {}) }) do
        local h = joaat(m)
        if IsModelValid(h) and IsModelInCdimage(h) then c.found = h; c.foundName = m; return h end
    end
    if not missing[c.model] then missing[c.model] = true; print('[sb_settlement] the game has no model ' .. c.model) end
end
local function load(c)
    local h = modelOf(c)
    if not h then return nil end
    RequestModel(h, false)
    local t = GetGameTimer() + 8000
    while not HasModelLoaded(h) do
        if GetGameTimer() > t then return nil end
        Wait(10)
    end
    return h
end
local function dimsOf(c)
    if Dims[c.model] then return Dims[c.model] end
    if not c.dims then
        local h = modelOf(c)
        if not h then return nil end
        local a, b = GetModelDimensions(h)
        if #(b - a) < .05 then return nil end
        c.dims = { min = { a.x, a.y, a.z }, max = { b.x, b.y, b.z } }
        if c.hang == 'wall' and c.stand ~= false and Rules.liesFlat(c.dims) then c.stand, c.dims = true, Rules.standing(c.dims) end
    end
    return c.dims
end
-- turn an object of piece c; things made to lie flat are stood up against the wall
local function face(o, c, h)
    if c.hang == 'wall' then dimsOf(c) end
    if c.stand then SetEntityRotation(o, 90.0, 0.0, h, 2, true) else SetEntityHeading(o, h) end
end
-- The game's sizes leave some air behind a prop: feel where its back really is. Once for each kind, on the preview.
local function feelBack(o, c)
    local d = c.hang == 'wall' and not Dims[c.model] and not c.felt and dimsOf(c)
    if not d then return end
    c.felt = true
    local at, back = GetEntityCoords(o), nil
    face(o, c, 0.0)
    SetEntityCollision(o, true, true)
    Wait(60)
    for i = 1, 7 do for j = 1, 7 do
        local x, z = at.x + d.min[1] + (d.max[1] - d.min[1]) * (i - .5) / 7, at.z + d.min[3] + (d.max[3] - d.min[3]) * (j - .5) / 7
        local _, hit, p, _, e = GetShapeTestResult(StartExpensiveSynchronousShapeTestLosProbe(x, at.y + d.max[2] + .2, z, x, at.y + d.min[2], z, 16, PlayerPedId(), 7))
        if (hit == 1 or hit == true) and e == o and (not back or p.y - at.y > back) then back = p.y - at.y end
    end end
    SetEntityCollision(o, false, false)
    -- nothing solid to feel, or only a part of it: keep the game's size / go no deeper than 12 cm or half the thing
    if back and back < d.max[2] then c.back = math.max(back, d.max[2] - .12, (d.min[2] + d.max[2]) / 2) end
end

---------------------------------------------------------------------------
-- showing pieces near the player
---------------------------------------------------------------------------
local function pose(p)
    local c, at, h = conf(p), p.coords, p.heading
    if p.open and c.slide then
        -- a twin door right beside this one: slide away from it, so a pair opens like double doors
        local side = 1
        for _, q in pairs(pieces) do
            if q ~= p and q.piece == p.piece and q.coords then
                local l = Rules.toLocal(at, h, q.coords)
                if math.abs(l.x) < c.slide + 1.0 and math.abs(l.y) < 1.0 and math.abs(l.z) < 1.0 and math.abs(l.x) > .5 then
                    side = l.x > 0 and -1 or 1
                    break
                end
            end
        end
        at = Rules.toWorld(at, h, c.slide * side, 0, 0)
    elseif p.open and c.openAngle then h = (h + c.openAngle) % 360.0 end
    return at, h
end
local feet = {}                        -- 'p12' -> the skirts under it { entity, ... }
local extra = {}                       -- 'p12' -> { model, entity }: the beam or rain sheet that goes with it
local function dropExtra(key)
    local e = extra[key]
    extra[key] = nil
    if e then idOf[e[2]] = nil; if DoesEntityExist(e[2]) then DeleteObject(e[2]) end end
end
local function dropFeet(key)
    dropExtra(key)
    for _, o in ipairs(feet[key] or {}) do idOf[o] = nil; if DoesEntityExist(o) then DeleteObject(o) end end
    feet[key] = nil
end
local waters = {}              -- 'p12' -> the water inside a bathtub
local function dropWater(key)
    local w = waters[key]
    waters[key] = nil
    if w and DoesEntityExist(w) then DeleteObject(w) end
end
local function addWater(key, o, c)                   -- the tub's water: same place and turn as the tub, nothing to bump into
    local h = joaat(c.water)
    if not IsModelValid(h) then return end
    RequestModel(h)
    local till = GetGameTimer() + 3000
    while not HasModelLoaded(h) do if GetGameTimer() > till then return end Wait(10) end
    if objects[key] ~= o or waters[key] then return end
    local at, r = GetEntityCoords(o), GetEntityRotation(o, 2)
    local w = CreateObjectNoOffset(h, at.x, at.y, at.z, false, false, false, false)
    if not w or w == 0 then return end
    SetEntityRotation(w, r.x, r.y, r.z, 2, false)
    SetEntityCollision(w, false, false)
    FreezeEntityPosition(w, true)
    SetEntityLodDist(w, 150)
    SetModelAsNoLongerNeeded(h)
    waters[key] = w
end
local function despawn(key)
    dropWater(key)
    dropFeet(key)
    local o = objects[key]
    objects[key] = nil
    if o then idOf[o] = nil; if DoesEntityExist(o) then DeleteObject(o) end end
end
local function dataOf(key) local id = tonumber(key:sub(2)); if key:sub(1, 1) == 'p' then return pieces[id] end return claims[id] end
local function spawn(key)
    if objects[key] or spawning[key] then return end
    local p = dataOf(key)
    if not p or not conf(p) then return end
    spawning[key] = true
    local h = load(conf(p))
    p = dataOf(key)                                              -- it may be gone or changed after the wait
    spawning[key] = nil
    if not h or not p or objects[key] then return end
    h = modelOf(conf(p))
    if not HasModelLoaded(h) then return end
    local at, head = pose(p)
    local o = CreateObjectNoOffset(h, at.x, at.y, at.z, false, false, false, false)
    if not o or o == 0 then return end
    face(o, conf(p), head)
    FreezeEntityPosition(o, true)
    SetEntityInvincible(o, true)
    SetEntityLodDist(o, 250)
    SetModelAsNoLongerNeeded(h)
    objects[key], idOf[o] = o, key
    if moving == key then SetEntityVisible(o, false); SetEntityCollision(o, false, false)
    elseif conf(p).water then CreateThread(function() addWater(key, o, conf(p)) end) end
end
local function respawn(key) despawn(key); CreateThread(function() spawn(key) end) end

CreateThread(function()
    while true do
        if synced then
            local me, r = GetEntityCoords(PlayerPedId()), Config.StreamRadius
            local function scan(list, prefix)
                local todo = {}
                for id, p in pairs(list) do
                    local key, d = prefix .. id, #(me - v3(p.coords))
                    if d <= r then if not objects[key] then todo[#todo + 1] = { key, d } end
                    elseif d > r + 20.0 and objects[key] then despawn(key) end
                end
                table.sort(todo, function(a, b) return a[2] < b[2] end)
                for i, t in ipairs(todo) do spawn(t[1]); if i % 15 == 0 then Wait(0) end end
            end
            scan(claims, 'f'); scan(pieces, 'p')
        end
        Wait(1500)
    end
end)

---------------------------------------------------------------------------
-- skirts under foundations and porches that stand over low ground
---------------------------------------------------------------------------
-- the height of the land itself (no objects) under a point, looking down from `up` above it
local function land(x, y, z, up)
    local h = StartExpensiveSynchronousShapeTestLosProbe(x, y, z + up, x, y, z - 35.0, 1, 0, 7)
    local _, hit, at = GetShapeTestResult(h)
    return (hit == 1 or hit == true) and at.z or nil
end
-- the same, but a hill higher than the start counts as ground right there; nil = the land is not loaded
local function groundAt(q, up)
    return land(q.x, q.y, q.z, up) or (land(q.x, q.y, q.z, 40.0) and q.z + up) or nil
end
local function lowest(d, at, h, up)
    local low
    for _, q in ipairs(Rules.edgePoints(d, at, h)) do
        local z = groundAt(q, up)
        if not z then return nil end
        if not low or z < low then low = z end
    end
    return low
end
-- everything to hang under a piece: list of { model, x, y, z }, or nil while the land is not loaded
local function planFeet(p)
    local F, S, at, h, out = Config.Footing, Config.Stretch[p.piece], p.coords, p.heading, {}
    local d = Dims[conf(p).model]
    local function hang(model, c, box, up)                         -- skirts from c down to the land
        local size = Dims[model]
        local low = lowest(box, c, h, up)
        if not low then return false end
        local tall = size.max[3] - size.min[3]
        for k = 1, Rules.skirts(c.z, low, tall, F.max) do out[#out + 1] = { model, c.x, c.y, c.z - (k - 1) * tall } end
        return true
    end
    if F.models[p.piece] then
        return hang(F.models[p.piece], { x = at.x, y = at.y, z = at.z + d.min[3] }, d, math.min(d.max[3], .5) - d.min[3] - .1) and out or nil
    end
    local n = Rules.flights(S, at.z, function(k)
        local best                                                 -- the highest land across the foot
        for _, x in ipairs({ d.min[1] + .1, 0.0, d.max[1] - .1 }) do
            local z = groundAt(Rules.toWorld(at, h, x, S.foot[1] + k * S.run + .1, S.foot[2] - k * S.drop), .9)
            if not z then return nil end
            if not best or z > best then best = z end
        end
        return best
    end)
    if not n then return nil end
    for k = 0, n do
        local c = Rules.toWorld(at, h, 0, k * S.run, -k * S.drop)
        if k > 0 then out[#out + 1] = { conf(p).model, c.x, c.y, c.z } end
        if not hang(S.under, { x = c.x, y = c.y, z = c.z + S.from }, Dims[S.under], .9) then return nil end
    end
    return out
end
CreateThread(function()
    local F, plans = Config.Footing, {}                           -- piece id -> { piece, x, y, z, h, list }
    while F.enabled do
        Wait(700)
        if synced then
            local me, todo = GetEntityCoords(PlayerPedId()), {}
            for key in pairs(objects) do
                local p = key:sub(1, 1) == 'p' and pieces[tonumber(key:sub(2))]
                local far = p and (F.models[p.piece] or Config.Stretch[p.piece]) and not feet[key] and moving ~= key and #(me - v3(p.coords))
                if far and far < F.distance then todo[#todo + 1] = { key, far, p } end
            end
            table.sort(todo, function(a, b) return a[2] < b[2] end)
            for i, t in ipairs(todo) do
                local key, p = t[1], t[3]
                local at, g = p.coords, plans[p.id]
                if not g or g.piece ~= p.piece or g.x ~= at.x or g.y ~= at.y or g.z ~= at.z or g.h ~= p.heading then
                    local l = planFeet(p)
                    g = l and { piece = p.piece, x = at.x, y = at.y, z = at.z, h = p.heading, list = l } or nil
                    plans[p.id] = g
                end
                if g then
                    local models, good = {}, true
                    for _, q in ipairs(g.list) do
                        if not models[q[1]] then models[q[1]] = load({ model = q[1] }); good = good and models[q[1]] ~= nil end
                    end
                    -- it may be gone, moved or rebuilt after the wait
                    if good and pieces[p.id] == p and objects[key] and not feet[key] and moving ~= key then
                        feet[key] = {}
                        for _, q in ipairs(g.list) do
                            local o = CreateObjectNoOffset(models[q[1]], q[2], q[3], q[4], false, false, false, false)
                            if o and o ~= 0 then
                                SetEntityHeading(o, p.heading); FreezeEntityPosition(o, true); SetEntityInvincible(o, true); SetEntityLodDist(o, 250)
                                feet[key][#feet[key] + 1] = o; idOf[o] = key
                            end
                        end
                    end
                    for _, h in pairs(models) do SetModelAsNoLongerNeeded(h) end
                end
                if i % 4 == 0 then Wait(0) end
            end
            for id in pairs(plans) do if not pieces[id] then plans[id] = nil end end
        end
    end
end)

---------------------------------------------------------------------------
-- grass, weeds and bushes under the buildings (static vegetation modifiers)
---------------------------------------------------------------------------
local cleared = {}                     -- piece id -> { handle, x, y, z }
local PLANTS = 1 + 2 + 4 + 8 + 16 + 32 + 256   -- debris, grass, bush, weed, flower, sapling, long grass; not trees (64) and rocks (128)
local function unclear(id)
    local c = cleared[id]
    cleared[id] = nil
    if c then Citizen.InvokeNative(0x9CF1836C03FB67A2, Citizen.PointerValueIntInitialized(c.handle), 0) end      -- REMOVE_VEG_MODIFIER_SPHERE
end
CreateThread(function()
    local V = Config.ClearPlants
    while V.enabled do
        Wait(1000)
        if synced then
            local me, near, keep = GetEntityCoords(PlayerPedId()), {}, {}
            for id, p in pairs(pieces) do
                local r = V.pieces[Rules.family(Config.Pieces, p.piece)]
                local d = r and #(me - v3(p.coords))
                if d and d <= V.distance + (cleared[id] and 10.0 or 0.0) then near[#near + 1] = { id, d, r, p.coords } end
            end
            table.sort(near, function(a, b) return a[2] < b[2] end)
            for i = 1, math.min(#near, V.max) do keep[near[i][1]] = near[i] end
            for id, c in pairs(cleared) do
                local k = keep[id]
                if not k or k[4].x ~= c.x or k[4].y ~= c.y or k[4].z ~= c.z then unclear(id) end
            end
            for id, k in pairs(keep) do
                if not cleared[id] then
                    local at = k[4]
                    local h = Citizen.InvokeNative(0xFA50F79257745E74, at.x + 0.0, at.y + 0.0, at.z + 0.0, k[3] + 0.0, 1, PLANTS, 0, Citizen.ResultAsInteger())   -- ADD_VEG_MODIFIER_SPHERE, 1 = cull
                    if h and h ~= 0 then cleared[id] = { handle = h, x = at.x, y = at.y, z = at.z } end
                end
            end
        end
    end
end)

---------------------------------------------------------------------------
-- news from the server
---------------------------------------------------------------------------
local function setMine(ids, cid)
    mine, myCid = {}, cid
    for _, b in pairs(blips) do RemoveBlip(b) end
    blips = {}
    for _, id in ipairs(ids or {}) do
        mine[id] = true
        local c = claims[id]
        if c then
            local b = Citizen.InvokeNative(0x554D9D53F696D002, 1664425300, c.coords.x, c.coords.y, c.coords.z)   -- BlipAddForCoords
            SetBlipSprite(b, joaat('blip_mp_base'), true)
            SetBlipScale(b, 0.2)
            Citizen.InvokeNative(0x9CB1A1623062F402, b, 'My Settlement')                                         -- _SET_BLIP_NAME
            blips[#blips + 1] = b
        end
    end
end
local function has(p) return p and Config.Pieces[p.piece] ~= nil end

RegisterNetEvent('sb_settlement:sync', function(cl, pl, ids, cid, itemNames)
    for key in pairs(objects) do despawn(key) end
    for key in pairs(waters) do dropWater(key) end
    pieces, claims, names = {}, {}, itemNames or {}
    for _, c in ipairs(cl) do if has(c) then claims[c.id] = c end end
    for _, p in ipairs(pl) do if has(p) then pieces[p.id] = p end end
    setMine(ids, cid)
    synced = true
end)
RegisterNetEvent('sb_settlement:mine', setMine)

-- Logging in inside a house: the player lands before its floor is there and drops under it.
-- Once the pieces around stand, lift them back onto the floor they left from.
RegisterNetEvent('sb_settlement:wake', function(spot)
    -- Hold them in the air where they logged out (frozen, unhurt) until the pieces around have been drawn,
    -- then set them on the floor. Nothing built near: let go as soon as the pieces are known.
    CreateThread(function()
        local till, held = GetGameTimer() + 30000, false
        local function hold(ped)
            held = true
            FreezeEntityPosition(ped, true); SetEntityInvincible(ped, true)
            local me = GetEntityCoords(ped)
            if Rules.flat(me, spot) < 5.0 and me.z < spot.z - .3 then SetEntityCoordsNoOffset(ped, spot.x, spot.y, spot.z, false, false, false) end
        end
        local function release(ped, top)
            if top then
                local me = GetEntityCoords(ped)
                if me.z - 1.0 < top - .15 or me.z - 1.0 > top + .6 then SetEntityCoordsNoOffset(ped, spot.x, spot.y, top + 1.05, false, false, false) end
            end
            if held then Wait(300); FreezeEntityPosition(ped, false); SetEntityInvincible(ped, false) end
        end
        while GetGameTimer() < till do
            local ped = PlayerPedId()
            local me = GetEntityCoords(ped)
            if Rules.flat(me, spot) > 30.0 and synced then return release(ped) end      -- they went somewhere else (respawn)
            if not synced then hold(ped)
            else
                local near, all = false, true
                for id, p in pairs(pieces) do
                    if Rules.dist(p.coords, spot) < 12.0 then
                        near = true
                        local o = objects['p' .. id]
                        if not o or not DoesEntityExist(o) then all = false; break end
                    end
                end
                if not near then return release(ped) end
                if not all then hold(ped)
                else
                    Wait(500)                                          -- a moment for the collision of what was just drawn
                    return release(ped, Rules.floorAt(Config.Pieces, Dims, pieces, spot, me))
                end
            end
            Wait(100)
        end
        release(PlayerPedId())
    end)
end)
RegisterNetEvent('sb_settlement:added', function(p) if synced and has(p) then pieces[p.id] = p; spawn('p' .. p.id) end end)
RegisterNetEvent('sb_settlement:changed', function(p) if synced and has(p) then pieces[p.id] = p; respawn('p' .. p.id) end end)
RegisterNetEvent('sb_settlement:removed', function(id) pieces[id] = nil; despawn('p' .. id) end)
RegisterNetEvent('sb_settlement:health', function(id, h) if pieces[id] then pieces[id].health = h end end)
RegisterNetEvent('sb_settlement:claimAdded', function(c) if synced and has(c) then claims[c.id] = c; respawn('f' .. c.id) end end)
RegisterNetEvent('sb_settlement:claimRemoved', function(id) claims[id] = nil; despawn('f' .. id) end)
RegisterNetEvent('sb_settlement:claimRaids', function(id, on) if claims[id] then claims[id].raids = on end end)
RegisterNetEvent('sb_settlement:claimHealth', function(id, h) if claims[id] then claims[id].health = h end end)

RegisterNetEvent('sb_settlement:door', function(id, open)
    local p = pieces[id]
    if not p then return end
    local a0, h0 = pose(p)
    p.open = open
    local a1, h1 = pose(p)
    CreateThread(function()
        local key = 'p' .. id
        local o = objects[key]
        if not o or not DoesEntityExist(o) then return end
        SetEntityCollision(o, false, false)                       -- doors pass through people instead of shoving them
        local steps, turn = conf(p).slide and 45 or 28, ((h1 - h0 + 540.0) % 360.0) - 180.0
        for i = 1, steps do
            if p.open ~= open or objects[key] ~= o or not DoesEntityExist(o) then return end
            local k = i / steps
            k = k * k * (3 - 2 * k)
            SetEntityCoordsNoOffset(o, a0.x + (a1.x - a0.x) * k, a0.y + (a1.y - a0.y) * k, a1.z, false, false, false)
            SetEntityHeading(o, (h0 + turn * k) % 360.0)
            Wait(16)
        end
        -- solid again once the player stands clear of it
        local d, till = dimsOf(conf(p)), GetGameTimer() + 10000
        while d and GetGameTimer() < till do
            local l = Rules.toLocal(a1, h1, GetEntityCoords(PlayerPedId()))
            if l.x < d.min[1] - .4 or l.x > d.max[1] + .4 or l.y < d.min[2] - .45 or l.y > d.max[2] + .45 then break end
            Wait(150)
        end
        if objects[key] == o and p.open == open and DoesEntityExist(o) then SetEntityCollision(o, true, true) end
    end)
end)

CreateThread(function()                                            -- beams between walls, rain sheets in roofs
    local E = Config.Extras
    while E.enabled do
        Wait(1200)
        if synced then
            local list, me = {}, GetEntityCoords(PlayerPedId())
            for key in pairs(objects) do
                local p = key:sub(1, 1) == 'p' and key ~= moving and pieces[tonumber(key:sub(2))]
                if p then list[#list + 1] = p end
            end
            local want, made = Rules.extras(E, Config.Pieces, Dims, list), 0
            for key, e in pairs(extra) do
                local w = want[tonumber(key:sub(2))]
                if not w or w[1] ~= e[1] then dropExtra(key) end
            end
            for id, w in pairs(want) do
                local key, p = 'p' .. id, pieces[id]
                if not extra[key] and p and #(me - v3(p.coords)) < E.distance then
                    local h = load({ model = w[1] })
                    if h and pieces[id] == p and objects[key] and moving ~= key and not extra[key] then   -- it may be gone after the wait
                        local o = CreateObjectNoOffset(h, p.coords.x, p.coords.y, p.coords.z + w[2], false, false, false, false)
                        if o and o ~= 0 then
                            SetEntityHeading(o, p.heading); FreezeEntityPosition(o, true); SetEntityInvincible(o, true); SetEntityLodDist(o, 250)
                            extra[key], idOf[o] = { w[1], o }, key
                        end
                        made = made + 1
                        if made % 10 == 0 then Wait(0) end
                    end
                    if h then SetModelAsNoLongerNeeded(h) end
                end
            end
        end
    end
end)

CreateThread(function()                                            -- after a restart of this script, or a slow character load
    while not synced do
        Wait(6000)
        if not synced then TriggerServerEvent('sb_settlement:hello') end
    end
end)

---------------------------------------------------------------------------
-- screens
---------------------------------------------------------------------------
local function ui(msg) SendNUIMessage(msg) end
local function show(msg) uiOpen = true; SetNuiFocus(true, true); ui(msg) end
local function closeUi() if uiOpen then uiOpen = false; SetNuiFocus(false, false) end ui({ action = 'close' }) end

local function costList(cost, have)
    local t = {}
    for item, n in pairs(cost or {}) do t[#t + 1] = { item = item, label = names[item] or item, n = n, have = have and have[item] or nil } end
    table.sort(t, function(a, b) return a.label < b.label end)
    return t
end

RegisterNetEvent('sb_settlement:book', function(d)
    if placing then return end
    for k, v in pairs(d.names) do names[k] = v end
    local cats = {}
    for _, c in ipairs(Config.Categories) do
        local l = {}
        for key, p in pairs(Config.Pieces) do
            if p.category == c.key and not p.hidden and not p.unlisted and (not p.adminOnly or d.admin) then
                l[#l + 1] = { key = key, label = p.label, order = p.order or 99, health = p.health, cost = costList(p.cost, d.have),
                    picture = p.picture or p.model:find('^sbst_') and p.model or nil }
            end
        end
        table.sort(l, function(a, b) return a.order < b.order end)
        cats[#cats + 1] = { key = c.key, label = c.label, pieces = l }
    end
    show({ action = 'book', categories = cats, free = d.free })
end)
RegisterNetEvent('sb_settlement:claim', function(d) d.action = 'claim'; show(d) end)

---------------------------------------------------------------------------
-- placing
---------------------------------------------------------------------------
local function camera()
    local c, r = GetGameplayCamCoord(), GetGameplayCamRot(2)
    local z, x = math.rad(r.z), math.rad(r.x)
    return c, vector3(-math.sin(z) * math.cos(x), math.cos(z) * math.cos(x), math.sin(x)), r.z
end
local function ray(from, dir, len, ignore)
    local to = from + dir * len
    local h = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 1 + 16, ignore, 7)
    local _, hit, at, normal, entity = GetShapeTestResult(h)
    if hit == 1 or hit == true then return at, entity, normal end
    return nil
end
local function down(k) return IsDisabledControlPressed(0, k) or IsControlPressed(0, k) end
local function tapped(k) return IsDisabledControlJustPressed(0, k) or IsControlJustPressed(0, k) end
local BLOCK = { K.E, K.R, K.Q, K.TAB, K.CTRL, K.UP, K.DOWN, K.LEFT, K.RIGHT, K.BACK, K.ENTER, K.WHEEL_UP, K.WHEEL_DOWN, K.WHEEL_UP2, K.WHEEL_DOWN2, K.ATTACK, K.AIM, K.MELEE, K.ATTACK2, K.G }

local function hideReal(key, hide)
    if key and hide then dropFeet(key) end                        -- they are hung again where it ends up
    local o = key and objects[key]
    if o and DoesEntityExist(o) then SetEntityVisible(o, not hide); SetEntityCollision(o, not hide, not hide) end
    local w = key and waters[key]
    if w and DoesEntityExist(w) then SetEntityVisible(w, not hide) end
end

-- a ready-made pen: all its fences are shown at once, each on the ground where it would stand
local function startPen(key)
    local c = Config.Pieces[key]
    if placing then return end
    placing = true
    CreateThread(function()
        local ped, P = PlayerPedId(), Config.Placement
        local ghosts, good = {}, true
        for i, q in ipairs(Rules.penParts(c.pen, { x = 0, y = 0 }, 0.0)) do
            local h = load(Config.Pieces[q.piece])
            if not h then good = false; break end
            local at = GetEntityCoords(ped)
            local o = CreateObjectNoOffset(h, at.x, at.y, at.z - 20.0, false, false, false, false)
            SetEntityAlpha(o, 165, false); SetEntityCollision(o, false, false); FreezeEntityPosition(o, true)
            ghosts[i] = o
        end
        local heading, lastHint, done, reopen, nextLook = GetEntityHeading(ped), nil, not good, false, 0
        if not good then tip('The fences cannot be shown: is sb_settlement_props running?') end
        local at, heights, note = nil, {}, nil
        while not done do
            Wait(0)
            for _, k in ipairs(BLOCK) do DisableControlAction(0, k, true) end
            local from, dir = camera()
            local target = ray(from, dir, P.maxDistance + 4.0, ped) or (from + dir * P.maxDistance)
            local wheel = ((tapped(K.WHEEL_UP) or tapped(K.WHEEL_UP2)) and 1 or 0) - ((tapped(K.WHEEL_DOWN) or tapped(K.WHEEL_DOWN2)) and 1 or 0)
            if wheel ~= 0 then heading = (heading + wheel * 15.0) % 360.0 end
            if tapped(K.R) then heading = (heading + 90.0) % 360.0 end
            if down(K.LEFT) then heading = (heading + 30.0 * GetFrameTime()) % 360.0 end
            if down(K.RIGHT) then heading = (heading - 30.0 * GetFrameTime()) % 360.0 end
            local t = GetGameTimer()
            if t > nextLook then                                   -- the land under every fence: a few times a second is enough
                nextLook = t + 120
                local z = land(target.x, target.y, target.z, 3.0) or target.z
                at, heights, note = vector3(target.x, target.y, z), {}, nil
                local parts = Rules.penParts(c.pen, at, heading)
                local here = covering(at)
                for i, q in ipairs(parts) do
                    if q.on then heights[i] = heights[q.on]
                    else
                        local sum, n = 0.0, 0
                        for _, e in ipairs({ -1.9, 0.0, 1.9 }) do
                            local w = Rules.toWorld({ x = q.x, y = q.y, z = z }, q.heading, e, 0, 0)
                            local g = land(w.x, w.y, z, 9.0)
                            if g then sum, n = sum + g, n + 1 end
                        end
                        heights[i] = n > 0 and sum / n or z
                    end
                    local spot = vector3(q.x, q.y, heights[i])
                    local l = covering(spot)
                    local town = Rules.inTown(Config.NoBuild, spot)
                    if town then note = 'Too close to ' .. town
                    elseif l and not mine[l.id] then note = 'Claimed by someone else'
                    elseif (l == nil) ~= (here == nil) then note = note or 'Part of it sticks out past your claimed land'
                    elseif math.abs(heights[i] - z) > 7.0 then note = note or 'The land is too uneven here' end
                    SetEntityCoordsNoOffset(ghosts[i], q.x, q.y, heights[i], false, false, false)
                    SetEntityHeading(ghosts[i], q.heading)
                end
                if not note and not here then note = 'Open land: no claim here' end
            end
            local hint = key .. (note or '')
            if hint ~= lastHint then
                lastHint = hint
                ui({ action = 'hint', label = c.label, snapped = false, snap = false, note = note, moving = false, turn = 'Quarter turn', pen = true })
            end
            if at and (tapped(K.E) or tapped(K.ENTER) or tapped(K.ATTACK)) then
                TriggerServerEvent('sb_settlement:placePen', key, at.x, at.y, at.z, heading, heights)
                done = true
            elseif tapped(K.G) then done, reopen = true, true
            elseif tapped(K.BACK) or tapped(K.AIM) or IsEntityDead(ped) or uiOpen then done = true end
        end
        for _, o in pairs(ghosts) do if DoesEntityExist(o) then DeleteObject(o) end end
        ui({ action = 'hint' })
        Wait(200)
        placing = false
        if reopen then TriggerServerEvent('sb_settlement:openBook') end
    end)
end

local function startPlacing(key, moveKey)
    local c = Config.Pieces[key]
    if placing or not c then return end
    if c.pen then return startPen(key) end
    placing = true
    CreateThread(function()
        local ped, P = PlayerPedId(), Config.Placement
        local ghost, ghostKey
        local function setGhost(k)
            local h = load(Config.Pieces[k])
            if not h then return false end
            if ghost and DoesEntityExist(ghost) then DeleteObject(ghost) end
            local at = GetEntityCoords(ped)
            ghost = CreateObjectNoOffset(h, at.x, at.y, at.z - 20.0, false, false, false, false)
            SetEntityAlpha(ghost, 165, false)
            SetEntityCollision(ghost, false, false)
            FreezeEntityPosition(ghost, true)
            SetModelAsNoLongerNeeded(h)
            feelBack(ghost, Config.Pieces[k])
            ghostKey = k
            return true
        end
        if not setGhost(key) then
            placing = false
            return tip('That piece cannot be shown: is sb_settlement_props running?')
        end
        moving = moveKey
        hideReal(moveKey, true)
        local mdl = {}                                             -- sizes of the pieces, for the snapping
        for _, p in pairs(Config.Pieces) do mdl[p.model] = Dims[p.model] end
        local fam, snap = Rules.family(Config.Pieces, key), true
        local heading, lift, nudge = (GetEntityHeading(ped) + (Rules.WALL[fam] and 180.0 or 0.0)) % 360.0, 0.0, vector3(0.0, 0.0, 0.0)
        local opts = { turn = 0.0, flip = false, low = false, skip = moveKey and moveKey:sub(1, 1) == 'p' and tonumber(moveKey:sub(2)) or nil }
        local spots, nextLook, lastSpot, lastHint = {}, 0, nil, nil
        local hangTurn = 0.0                                       -- how far a hung thing is turned from facing the room
        local canSnap = mdl[c.model] ~= nil and c.category ~= 'flag'
        local turns, flips = Rules.TURNS[fam], c.openAngle ~= nil or HANDS[fam] ~= nil
        local lows = Rules.GABLE[fam] or (Rules.COVER[fam] and not Rules.DECK[fam])
        local at, done, reopen = GetEntityCoords(ped), false, false
        while not done do
            Wait(0)
            for _, k in ipairs(BLOCK) do DisableControlAction(0, k, true) end
            local from, dir, camZ = camera()
            local hitAt, hitOn, normal = ray(from, dir, P.maxDistance + 4.0, ped)
            local target, before = hitAt or (from + dir * P.maxDistance), heading
            local shift, ctrl, dt = down(K.SHIFT), down(K.CTRL), GetFrameTime()
            local wheel = ((tapped(K.WHEEL_UP) or tapped(K.WHEEL_UP2)) and 1 or 0) - ((tapped(K.WHEEL_DOWN) or tapped(K.WHEEL_DOWN2)) and 1 or 0)
            local again = false
            if tapped(K.TAB) then snap = not snap; lastSpot = nil end
            if tapped(K.R) then
                again, lastSpot = true, nil
                if HANDS[key] and not moveKey then
                    key = HANDS[key]
                    c = Config.Pieces[key]; setGhost(key)
                elseif flips then opts.flip = not opts.flip
                elseif turns then opts.turn = (opts.turn + 90.0) % 360.0; if not snap then heading = (heading + 90.0) % 360.0 end
                else heading = (heading + 90.0) % 360.0 end
            end
            if c.mirror and not moveKey and tapped(K.Q) then key = c.mirror; c = Config.Pieces[key]; setGhost(key); again, lastSpot = true, nil end
            if lows and tapped(K.Q) then
                -- walls > floor boards > (slopes only) further up the roof > walls
                if opts.up then opts.up = false
                elseif opts.low then opts.low, opts.up = false, Rules.SLOPED[fam] == true
                else opts.low = true end
                again, lastSpot = true, nil end
            if wheel ~= 0 then
                if shift then lift = lift + wheel * P.heightStep else heading = (heading + wheel * P.rotateStep) % 360.0 end
            end
            local slow = ctrl and .1 or 1.0
            if shift then
                if down(K.LEFT) then heading = (heading + 30.0 * dt * slow) % 360.0 end
                if down(K.RIGHT) then heading = (heading - 30.0 * dt * slow) % 360.0 end
                if down(K.UP) then lift = lift + .6 * dt * slow end
                if down(K.DOWN) then lift = lift - .6 * dt * slow end
            else
                local r = math.rad(camZ)
                local fwd, right = vector3(-math.sin(r), math.cos(r), 0.0), vector3(math.cos(r), math.sin(r), 0.0)
                local step = 1.2 * dt * slow
                if down(K.UP) then nudge = nudge + fwd * step end
                if down(K.DOWN) then nudge = nudge - fwd * step end
                if down(K.RIGHT) then nudge = nudge + right * step end
                if down(K.LEFT) then nudge = nudge - right * step end
            end
            local t = GetGameTimer()
            if canSnap and snap and (again or t > nextLook) then
                nextLook = t + 300
                opts.near = { x = target.x, y = target.y, z = target.z }
                if fam == 'curtain' then                             -- one looks through windows: those around the player count
                    local me = GetEntityCoords(ped)
                    opts.near, opts.reach, opts.only = { x = me.x, y = me.y, z = me.z }, 8.5, moveKey and key or nil
                end
                spots = Rules.candidates(key, Config.Pieces, mdl, pieces, opts)
            end
            local best = canSnap and snap and (fam == 'curtain' and Rules.atWindow(spots, from, dir, GetEntityCoords(ped)) or fam ~= 'curtain' and Rules.pick(key, Config.Pieces, spots, target, P.snapDistance)) or nil
            if best and best.key and best.key ~= key and not moveKey then key = best.key; c = Config.Pieces[key]; setGhost(key) end
            if best then
                local name = ('%.1f %.1f %.1f'):format(best.coords.x, best.coords.y, best.coords.z)
                if name ~= lastSpot then
                    lastSpot, heading, lift, nudge = name, best.heading, 0.0, vector3(0.0, 0.0, 0.0)
                    if HANDS[key] and not moveKey and not again then   -- the half that fits the slope
                        local hand = Rules.gableHand(Config.Pieces, best.coords, best.heading, pieces)
                        if hand and hand ~= key then key = hand; c = Config.Pieces[key]; setGhost(key) end
                    end
                    if Rules.FENCE[fam] then                        -- fences follow the ground
                        local ok, gz = GetGroundZFor_3dCoord(best.coords.x, best.coords.y, best.coords.z + 2.0, false)
                        if ok and math.abs(gz - best.coords.z) < 1.5 then lift = gz - best.coords.z end
                    end
                end
                at = vector3(best.coords.x + nudge.x, best.coords.y + nudge.y, best.coords.z + lift)
            else
                if lastSpot then nudge, lift = vector3(0.0, 0.0, 0.0), 0.0 end
                lastSpot = nil
                local spot, d = target, c.hang and snap and hitAt and normal and dimsOf(c)
                if d then                                           -- pictures, mounts, lamps: flat against the wall, or from the ceiling
                    hangTurn = (hangTurn + heading - before) % 360.0
                    if c.hang == 'wall' and math.abs(normal.z) < .5 then
                        local on = hitOn and idOf[hitOn]
                        local l, s = math.sqrt(normal.x ^ 2 + normal.y ^ 2), on and on:sub(1, 1) == 'p' and Rules.skin(Config.Pieces, dataOf(on), normal) or 0
                        if c.back and hangTurn == 0 then d = { min = d.min, max = { d.max[1], c.back, d.max[3] } } end
                        spot, heading = Rules.onWall(d, { x = target.x + normal.x / l * s, y = target.y + normal.y / l * s, z = target.z }, normal, hangTurn); best = spot
                    elseif c.hang == 'ceiling' and normal.z < -.5 then spot, heading = Rules.onCeiling(d, target, hangTurn), hangTurn; best = spot end
                end
                at = vector3(spot.x + nudge.x, spot.y + nudge.y, spot.z + lift)
            end
            SetEntityCoordsNoOffset(ghost, at.x, at.y, at.z, false, false, false)
            face(ghost, c, heading)

            -- what the strip at the bottom says (sent only when it changes)
            local land = covering(at)
            local note = c.category ~= 'flag' and (land and not mine[land.id] and 'Claimed by someone else' or not land and 'Open land: no claim here') or nil
            local town = Rules.inTown(Config.NoBuild, at)
            if town then note = 'Too close to ' .. town
            elseif fam == 'curtain' and snap and not best and not note then note = 'Look at a window'
            elseif c.hang and snap and not best and not note then note = c.hang == 'wall' and 'Look at a wall' or 'Look up at a ceiling' end
            local hint = table.concat({ key, tostring(best ~= nil), tostring(snap), note or '', tostring(opts.low), tostring(opts.up) }, '|')
            if hint ~= lastHint then
                lastHint = hint
                ui({ action = 'hint', label = c.label, snapped = best ~= nil, snap = snap, note = note, moving = moveKey ~= nil,
                    turn = flips and 'Other side' or 'Quarter turn', low = lows and ((opts.up or (opts.low and not Rules.SLOPED[fam])) and 'Set on the walls' or opts.low and 'Set further up the roof' or 'Set on the floor boards') or c.mirror and not moveKey and 'Turn the other way' or nil })
            end

            if tapped(K.E) or tapped(K.ENTER) or tapped(K.ATTACK) then
                if moveKey then
                    local id = tonumber(moveKey:sub(2))
                    TriggerServerEvent(moveKey:sub(1, 1) == 'f' and 'sb_settlement:moveFlag' or 'sb_settlement:move', id, at.x, at.y, at.z, heading)
                    done = true
                else
                    TriggerServerEvent('sb_settlement:place', key, at.x, at.y, at.z, heading)
                    done = c.category == 'flag'                      -- other pieces: keep building until Backspace
                    nextLook = t + 150
                end
            elseif tapped(K.G) and not moveKey then
                done, reopen = true, true
            elseif tapped(K.BACK) or tapped(K.AIM) or IsEntityDead(ped) or uiOpen then
                done = true
            end
        end
        if ghost and DoesEntityExist(ghost) then DeleteObject(ghost) end
        hideReal(moveKey, false)
        moving = nil
        ui({ action = 'hint' })
        Wait(200)
        placing = false
        if reopen then TriggerServerEvent('sb_settlement:openBook') end
    end)
end

---------------------------------------------------------------------------
-- the ALT menu: what the player looks at
---------------------------------------------------------------------------
local function lookedAt()
    local from, dir = camera()
    local me = GetEntityCoords(PlayerPedId())
    local back = #(from - me)
    -- your own pieces from afar, anything else from close by
    local function reachOf(key) return back + (key:sub(1, 1) == 'p' and mayUse(dataOf(key)) and Config.BuildReach or Config.UseDistance) end
    local hit, entity = ray(from, dir, back + Config.BuildReach, PlayerPedId())
    local key = hit and entity and idOf[entity]
    if key and dataOf(key) and #(hit - from) <= reachOf(key) then return key end
    -- by size, for pieces the probe passes through
    local best, bd
    for key in pairs(objects) do
        local p = dataOf(key)
        local d = p and #(me - v3(p.coords)) < Config.BuildReach + 5.0 and dimsOf(conf(p))
        if d then
            local at, h = pose(p)
            local t = Rules.rayBox(from, dir, at, h, d)
            if t and t <= reachOf(key) and (not bd or t < bd) then best, bd = key, t end
        end
    end
    return best
end

local function pieceMenu(key)
    local p = dataOf(key)
    if not p then return end
    local flag, c, o = key:sub(1, 1) == 'f', conf(p), {}
    local own
    if flag then own = mine[p.id] == true else own = mayUse(p) end
    local function add(act, label, cost, danger) o[#o + 1] = { act = act, label = label, cost = cost and costList(cost), danger = danger } end
    if flag then
        if own then add('flag', 'Settlement ledger'); add('supplies', 'Open the supplies'); add('moveFlag', 'Move the flag'); add('removeFlag', 'Take the flag down', nil, true) end
    else
        if c.category == 'stash' and #(GetEntityCoords(PlayerPedId()) - v3(p.coords)) < Config.UseDistance + 1.5 then add('chest', 'Open') end
        if own then
            local u = Config.Upgrades[p.piece]
            if u then add('upgrade', 'Rebuild as ' .. Config.Pieces[u.next].label, u.cost) end
            if p.health < p.max then add('repair', 'Mend', Config.Raid.repairCost[c.material]) end
            add('move', 'Move'); add('remove', 'Take down', nil, true)
            if p.pen then add('removePen', 'Take down the whole pen', nil, true) end
        end
    end
    local land = flag and p or covering(v3(p.coords))
    local raid = Config.Raid.enabled and (not land or land.raids == true)
    if not own and raid then
        if not flag and Config.Lockpick.enabled and (c.openAngle or c.slide or c.category == 'stash') then add('pick', 'Pick the lock') end
        add('dynamite', 'Set dynamite', { [Config.Raid.dynamite.item] = 1 }, true)
    end
    show({ action = 'piece', note = not own and Config.Raid.enabled and not raid and 'This settlement takes no part in raiding.' or nil, key = key, label = c.label, health = p.health, max = p.max, own = own, options = o })
end

RegisterNUICallback('close', function(_, cb) cb('ok'); closeUi() end)
RegisterNUICallback('build', function(d, cb) cb('ok'); closeUi(); startPlacing(d.key) end)
RegisterNUICallback('act', function(d, cb)
    cb('ok')
    if d.act == 'person' then return TriggerServerEvent('sb_settlement:addPerson', d.id, d.who) end
    if d.act == 'drop' then return TriggerServerEvent('sb_settlement:dropPerson', d.id, d.who) end
    if d.act == 'raidsIn' or d.act == 'raidsOut' then return TriggerServerEvent('sb_settlement:raids', d.id, d.act == 'raidsIn') end
    if d.act == 'repairAll' then return TriggerServerEvent('sb_settlement:repairAll', d.id) end
    closeUi()
    local key = d.key or ('f' .. tostring(d.id))
    local p = dataOf(key)
    if not p then return end
    if d.act == 'move' or d.act == 'moveFlag' then Wait(100); return startPlacing(p.piece, key) end
    if d.act == 'dynamite' then return TriggerServerEvent('sb_settlement:dynamite', p.id, key:sub(1, 1) == 'f') end
    TriggerServerEvent('sb_settlement:' .. d.act, p.id)
end)

---------------------------------------------------------------------------
-- prompts: doors, chests, the flag, beds, ladders
---------------------------------------------------------------------------
local group = GetRandomIntInRange(0, 0xffffff)
local prompt = UiPromptRegisterBegin()
UiPromptSetControlAction(prompt, K.G)
UiPromptSetText(prompt, VarString(10, 'LITERAL_STRING', 'Open'))
UiPromptSetEnabled(prompt, true)
UiPromptSetVisible(prompt, true)
UiPromptSetStandardMode(prompt, true)
UiPromptSetGroup(prompt, group, 0)
UiPromptRegisterEnd(prompt)
local promptText
local function ask(title, text)
    if promptText ~= text then promptText = text; UiPromptSetText(prompt, VarString(10, 'LITERAL_STRING', text)) end
    UiPromptSetActiveGroupThisFrame(group, VarString(10, 'LITERAL_STRING', title), 0, 0, 0, 0)
    return UiPromptHasStandardModeCompleted(prompt, 0)
end

local LADDER = { hole = { 1.3, -1.3, .2 }, top = { 1.3, -.3, .2 }, foot = { 1.3, -1.15, -3.0 } }
local function climb(to, heading)
    climbing = true
    CreateThread(function()
        local ped = PlayerPedId()
        DoScreenFadeOut(300)
        while not IsScreenFadedOut() do Wait(0) end
        SetEntityCoordsNoOffset(ped, to.x, to.y, to.z + 1.0, false, false, false)
        SetEntityHeading(ped, heading % 360.0)
        Wait(300)
        DoScreenFadeIn(300)
        climbing = false
    end)
end

-- where people sit or lie on a piece
local function spotsOf(c) return Config.Use.spots[c.foundName or c.model] or { { 0, 0, .5, 180 } } end

-- the nearest thing to use: { title, text, run }
local function findUse()
    local ped = PlayerPedId()
    local me = GetEntityCoords(ped)
    local mounted = IsPedOnMount(ped) or IsPedInAnyVehicle(ped, false)
    local best, bd
    local function offer(d, reach, title, text, run) if d <= reach and (not bd or d < bd) then best, bd = { title = title, text = text, run = run }, d end end
    for id, p in pairs(pieces) do
        local far = #(me - v3(p.coords))
        if far < 9.0 then
            local c = conf(p)
            if (c.openAngle or c.slide) and (not mounted or c.reach) then
                local d = Dims[c.model]
                local mid = Rules.toWorld(p.coords, p.heading, (d.min[1] + d.max[1]) / 2, 0, 1.0)
                offer(#(me - v3(mid)), c.reach or Config.DoorDistance, c.label, p.open and 'Close' or 'Open', function() TriggerServerEvent('sb_settlement:door', id) end)
            elseif c.category == 'stash' and not mounted then
                offer(far, 2.2, c.label, 'Open', function() TriggerServerEvent('sb_settlement:chest', id) end)
            elseif c.use and not mounted then
                local text = ({ bed = 'Lie down', seat = 'Sit down', bath = 'Take a bath', piano = 'Play', wash = 'Wash up and drink' })[c.use]
                local function from(at) return #(me - vector3(at.x, at.y, p.coords.z + 1.0)) end
                if c.use == 'wash' then offer(from(p.coords), 1.7, c.label, text, function() TriggerServerEvent('sb_settlement:wash', id) end)
                else
                    local spots = spotsOf(c)
                    for i, s in ipairs(spots) do                    -- the spot nearest to where you stand
                        offer(from(Rules.toWorld(p.coords, p.heading, s[1], s[2], 0)), 1.7, c.label, text, function() TriggerServerEvent('sb_settlement:rest', id, i) end)
                    end
                end
            end
            if c.ladder and not mounted then
                local foot, hole = Rules.toWorld(p.coords, p.heading, table.unpack(LADDER.foot)), Rules.toWorld(p.coords, p.heading, table.unpack(LADDER.hole))
                if math.abs(me.z - 1.0 - foot.z) < 1.2 then
                    offer(Rules.flat(me, foot), 1.1, 'Ladder', 'Climb up', function() climb(Rules.toWorld(p.coords, p.heading, table.unpack(LADDER.top)), p.heading) end)
                elseif math.abs(me.z - 1.0 - hole.z) < 1.2 then
                    offer(Rules.flat(me, hole), 1.3, 'Ladder', 'Climb down', function() climb(foot, p.heading + 180.0) end)
                end
            end
        end
    end
    for id, c in pairs(claims) do
        if mine[id] and not mounted then offer(#(me - v3(c.coords)), 2.2, 'Claim Flag', 'Settlement ledger', function() TriggerServerEvent('sb_settlement:flag', id) end) end
    end
    return best
end

CreateThread(function()
    local use, look, nextFind, nextLook = nil, nil, 0, 0
    while true do
        local sleep = 400
        if synced and not placing and not uiOpen and not climbing and not restingOn and (next(pieces) or next(claims)) then
            local t, ped = GetGameTimer(), PlayerPedId()
            if not IsEntityDead(ped) then
                if t > nextFind then nextFind = t + 250; use = findUse() end
                local here = use ~= nil
                if not here then
                    local me = GetEntityCoords(ped)
                    for key in pairs(objects) do local p = dataOf(key); if p and #(me - v3(p.coords)) < (key:sub(1, 1) == 'p' and Config.BuildReach or 9.0) then here = true; break end end
                end
                if here then
                    sleep = 0
                    if IsControlPressed(0, K.ALT) then
                        if t > nextLook then nextLook = t + 120; look = lookedAt() end
                        local p = look and dataOf(look)
                        if p and ask(('%s   %d / %d'):format(conf(p).label, p.health, p.max), 'Options') then look = nil; pieceMenu(p == claims[p.id] and 'f' .. p.id or 'p' .. p.id) end
                    elseif use then
                        look = nil
                        if ask(use.title, use.text) then use.run(); use = nil; nextFind = t + 500 end
                    end
                end
            end
        end
        Wait(sleep)
    end
end)

---------------------------------------------------------------------------
-- lights of lanterns and torches (dusk to dawn)
---------------------------------------------------------------------------
CreateThread(function()
    local lit, nextLook = {}, 0
    while true do
        local t = GetGameTimer()
        if t > nextLook then
            nextLook, lit = t + 1000, {}
            local hour = GetClockHours()
            if hour >= 18 or hour < 7 then
                local me = GetEntityCoords(PlayerPedId())
                for _, p in pairs(pieces) do
                    local l = conf(p).light
                    if l and #(me - v3(p.coords)) < 70.0 then
                        local at, d = p.coords, conf(p).hang and dimsOf(conf(p))
                        if d then                                   -- hung lamps: the light in front of the wall, or just under the lamp
                            local wall = conf(p).hang == 'wall'
                            at = Rules.toWorld(at, p.heading, (d.min[1] + d.max[1]) / 2, wall and d.min[2] - .25 or (d.min[2] + d.max[2]) / 2, wall and (d.min[3] + d.max[3]) / 2 or d.min[3] - .1)
                        end
                        lit[#lit + 1] = { at, l }
                    end
                end
            end
        end
        for _, l in ipairs(lit) do
            local c, k = l[1], l[2]
            DrawLightWithRange(c.x, c.y, c.z + k.up, k.color[1], k.color[2], k.color[3], k.range, k.power)
        end
        Wait(#lit > 0 and 0 or 500)
    end
end)

---------------------------------------------------------------------------
-- raids
---------------------------------------------------------------------------
local UNARMED = joaat('WEAPON_UNARMED')
CreateThread(function()
    while true do
        Wait(0)
        if not synced or not Config.Raid.enabled or not Config.Raid.melee.enabled or not (next(pieces) or next(claims)) then Wait(1500)
        elseif not placing and not uiOpen and (IsControlJustPressed(0, K.ATTACK) or IsControlJustPressed(0, K.MELEE)) then
            local ped = PlayerPedId()
            local _, weapon = GetCurrentPedWeapon(ped, true, 0, true)
            if weapon == UNARMED or IsWeaponMeleeWeapon(weapon) then
                local me, hit = GetEntityCoords(ped), false
                for id, c in pairs(claims) do
                    if not mine[id] and #(me - v3(c.coords)) <= 2.2 then TriggerServerEvent('sb_settlement:melee', id, true); hit = true; break end
                end
                if not hit then
                    local f = GetEntityForwardVector(ped)
                    local dir = { x = f.x, y = f.y, z = 0.0 }
                    local best, bd
                    for id, p in pairs(pieces) do
                        local c = conf(p)
                        local d = Config.Raid.melee.damage[c.material] and #(me - v3(p.coords)) < 6.0 and dimsOf(c)
                        if d then
                            local at, h = pose(p)
                            local dist = Rules.rayBox(me, dir, at, h, d)
                            if dist and dist < 1.6 and (not bd or dist < bd) then best, bd = id, dist end
                        end
                    end
                    if best and not mayUse(pieces[best]) then TriggerServerEvent('sb_settlement:melee', best, false) end
                end
            end
        end
    end
end)

RegisterNetEvent('sb_settlement:lockpick', function(tries)
    local ok, won = pcall(function() return exports.lockpick:startLockpick(tries) end)
    TriggerServerEvent('sb_settlement:picked', ok and won == true)
end)

RegisterNetEvent('sb_settlement:fuse', function(at, seconds)
    if #(GetEntityCoords(PlayerPedId()) - v3(at)) > 120.0 then return end
    CreateThread(function()
        local till = GetGameTimer() + seconds * 1000
        while GetGameTimer() < till do                              -- the burning fuse flickers faster and faster
            local left = (till - GetGameTimer()) / 1000
            local k = .5 + .5 * math.sin(GetGameTimer() / (30 + left * 12))
            DrawLightWithRange(at.x, at.y, at.z - .5, 255, 150, 50, 3.5, 10.0 + 25.0 * k)
            Wait(0)
        end
    end)
end)
RegisterNetEvent('sb_settlement:blast', function(at)
    AddExplosion(at.x, at.y, at.z - .5, Config.Raid.dynamite.explosion, 1.0, true, false, 1.0)
end)

---------------------------------------------------------------------------
-- beds, seats, the bath, the piano, sinks
---------------------------------------------------------------------------
local function washOff(ped) ClearPedEnvDirt(ped); ClearPedDamageDecalByZone(ped, 10, 'ALL'); ClearPedBloodDamage(ped) end
local function play(ped, dict, name)
    if not DoesAnimDictExist(dict) then return false end
    RequestAnimDict(dict)
    local till = GetGameTimer() + 4000
    while not HasAnimDictLoaded(dict) do if GetGameTimer() > till then return false end Wait(10) end
    TaskPlayAnim(ped, dict, name, 2.0, 2.0, -1, 1, 1.0, false, false, false, '', false)
    RemoveAnimDict(dict)
    return true
end
local function moved() return IsControlPressed(0, K.W) or IsControlPressed(0, K.S) or IsControlPressed(0, K.A) or IsControlPressed(0, K.D) or IsControlJustPressed(0, K.JUMP) end

-- the bath: undress, scrub head, arms and legs with Arthur's hotel-bath moves, come out clean
local BATH = 'mini_games@bathing@regular@arthur'
local bathing = false
local SCRUB = {                                          -- { into, loop, seconds, out }
    { 'enter_scrub_head', 'head_scrub_slow_loop', 4, 'head_scrub_exit' },
    { 'enter_scrub_left_arm', 'left_arm_scrub_medium', 4, 'left_arm_finish' },
    { 'enter_scrub_right_arm', 'right_arm_scrub_medium', 4, 'right_arm_finish' },
    { 'enter_scrub_left_leg', 'left_leg_scrub_medium', 4, 'left_leg_finish' },
    { 'enter_scrub_right_leg', 'right_leg_scrub_medium', 4, 'right_leg_finish' },
}
local function clip(ped, name, loop)                     -- -> how long it runs (ms), or nil if the game lacks it
    if not DoesAnimDictExist(BATH) then return end
    RequestAnimDict(BATH)
    local till = GetGameTimer() + 4000
    while not HasAnimDictLoaded(BATH) do if GetGameTimer() > till then return end Wait(10) end
    TaskPlayAnim(ped, BATH, name, 2.0, 2.0, -1, loop and 1 or 2, 0.0, false, false, false, '', false)
    local d = GetAnimDuration(BATH, name)
    return (type(d) == 'number' and d > 0) and math.floor(d * 1000) or 1500
end
local function scrubbedClean(ped)
    ClearPedEnvDirt(ped)
    ClearPedDamageDecalByZone(ped, 10, 'ALL')
    ClearPedBloodDamage(ped)
    Citizen.InvokeNative(0xE3144B932DFDFF65, ped, 0.0, -1, true, true)        -- _SET_PED_DIRT_CLEANED
end
-- steam over the tub and soap foam where you scrub: the hotel bath's own effects (bathing.c)
local function Yes(v) return v == true or v == 1 end
local FX_ASSETS = { 'scr_mg_bathing', 'scr_bathing', 'mg_bathing' }
local fxAsset, fxOn = nil, {}
local FOAM = {                                           -- per scrub step: { effect, bone id, scale }
    { { 'scr_mg_bathing_foam_head', 21030, .4 }, { 'scr_mg_bathing_foam_torso', 14412, .4 } },
    { { 'scr_mg_bathing_foam_forearm', 53675, .5 }, { 'scr_mg_bathing_foam_upperarm', 37873, .6 } },
    { { 'scr_mg_bathing_foam_upperarm', 46065, .6 }, { 'scr_mg_bathing_foam_forearm', 54187, .5 } },
    { { 'scr_mg_bathing_foam_upperarm', 6884, 1.5 } },
    { { 'scr_mg_bathing_foam_upperarm', 65478, 1.5 } },
}
local function loadFx()
    if fxAsset then return fxAsset end
    for _, a in ipairs(FX_ASSETS) do
        RequestNamedPtfxAsset(joaat(a))
        local till = GetGameTimer() + 1500
        while not Yes(HasNamedPtfxAssetLoaded(joaat(a))) and GetGameTimer() < till do Wait(20) end
        if Yes(HasNamedPtfxAssetLoaded(joaat(a))) then fxAsset = a break end
    end
    print('[sb_settlement] bath effects pack: ' .. tostring(fxAsset))
    return fxAsset
end
local function steam(at)
    if not loadFx() then return end
    UseParticleFxAsset(fxAsset)
    local h = StartParticleFxLoopedAtCoord('scr_mg_bathing_tub_steam', at.x, at.y, at.z, 90.0, 0.0, 0.0, 1.0, false, false, false, false)
    if h and h ~= 0 then fxOn[#fxOn + 1] = h end
end
local function foam(ped, step)
    if not fxAsset or not FOAM[step] then return end
    for _, f in ipairs(FOAM[step]) do
        UseParticleFxAsset(fxAsset)
        local h = StartParticleFxLoopedOnPedBone(f[1], ped, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, f[2], f[3], false, false, false)
        if h and h ~= 0 then fxOn[#fxOn + 1] = h end
    end
end
local function fxOff()
    for _, h in ipairs(fxOn) do StopParticleFxLooped(h, false) RemoveParticleFx(h, false) end
    fxOn = {}
end

local function bathSteps(ped, id)                         -- runs while you sit in the tub; returns when you get out
    local step, phase, till, cleanAt = 1, 'idle', GetGameTimer() + 3000, nil
    local tub = objects['p' .. id]
    if tub and DoesEntityExist(tub) then
        local a, b = GetModelDimensions(GetEntityModel(tub))
        print(('[sb_settlement] bath tub dims min %.3f %.3f %.3f max %.3f %.3f %.3f'):format(a.x, a.y, a.z, b.x, b.y, b.z))
        local c = GetEntityCoords(tub)
        steam(vector3(c.x, c.y, c.z + .4))
    end
    clip(ped, 'base', true)
    while restingOn == id and pieces[id] and not IsEntityDead(ped) and not moved() do
        local t = GetGameTimer()
        if t >= till then
            local s = SCRUB[step]
            if phase == 'idle' then
                if s then phase, till = 'into', t + (clip(ped, s[1], false) or 1500) - 150
                else phase, till = 'rest', t + 6000 clip(ped, 'bathing_idle_0' .. math.random(1, 3), true) end
            elseif phase == 'into' then phase, till = 'loop', t + s[3] * 1000 clip(ped, s[2], true) foam(ped, step)
            elseif phase == 'loop' then phase, till = 'out', t + (clip(ped, s[4], false) or 1500) - 150
            elseif phase == 'out' then
                step = step + 1
                if step > #SCRUB then cleanAt = cleanAt or t end
                phase, till = 'idle', t + 1500
                clip(ped, 'base', true)
            elseif phase == 'rest' then step, phase, till = 1, 'idle', t + 1000 clip(ped, 'base', true) end
        end
        if cleanAt then
            scrubbedClean(ped)
            cleanAt = nil
            tip('You are scrubbed clean. Move to get out, or keep soaking.')
        end
        Wait(0)
    end
    fxOff()
end

local stoodAt
local function getUp(ped)
    ClearPedTasksImmediately(ped)
    FreezeEntityPosition(ped, false)
    if stoodAt and not IsEntityDead(ped) then SetEntityCoordsNoOffset(ped, stoodAt.x, stoodAt.y, stoodAt.z, false, false, false) end
    stoodAt, restingOn = nil, nil
end
RegisterNetEvent('sb_settlement:rest', function(id, spot)
    local p = pieces[id]
    local c = p and conf(p)
    local s = c and spotsOf(c)[spot]
    if not s or restingOn then return TriggerServerEvent('sb_settlement:rest', id, false) end
    local ped = PlayerPedId()
    local at, h = Rules.toWorld(p.coords, p.heading, s[1], s[2], s[3]), (p.heading + s[4]) % 360.0
    stoodAt, restingOn = GetEntityCoords(ped), id
    CreateThread(function()
        ClearPedTasksImmediately(ped)
        FreezeEntityPosition(ped, true)
        if c.use == 'bath' then
            DoScreenFadeOut(500)
            Wait(550)
            ExecuteCommand('undress')                         -- vorp_character: down to the underclothes
            bathing = true
            SetEntityCoordsNoOffset(ped, at.x, at.y, at.z, false, false, false)
            SetEntityHeading(ped, h)
            clip(ped, 'base', true)
            Wait(300)
            DoScreenFadeIn(500)
        else
            local scenario = c.use == 'seat' and 'PROP_HUMAN_SEAT_CHAIR' or c.use == 'piano' and (IsPedMale(ped) and 'PROP_HUMAN_PIANO' or 'PROP_HUMAN_ABIGAIL_PIANO') or 'PROP_HUMAN_SLEEP_BED_PILLOW'
            TaskStartScenarioAtPosition(ped, joaat(scenario), at.x, at.y, at.z, h, -1, false, true)
        end
        tip(c.use == 'bed' and 'Resting: you slowly heal. Move to get up.' or c.use == 'bath' and 'Taking a bath: give it a scrub. Move to get out.' or 'Move to get up.')
        Wait(1500)
        if c.use == 'bath' then bathSteps(ped, id)
        else
            while restingOn == id and pieces[id] and not IsEntityDead(ped) and not moved() do Wait(0) end
        end
        if bathing then
            DoScreenFadeOut(500)
            Wait(550)
            getUp(ped)
            ExecuteCommand('dress')
            bathing = false
            SetPedWetnessHeight(ped, 1.2)                     -- still damp
            Wait(300)
            DoScreenFadeIn(500)
        else getUp(ped) end
        TriggerServerEvent('sb_settlement:rest', id, false)
    end)
end)
local washing = false
RegisterNetEvent('sb_settlement:wash', function(id)
    local p, o = pieces[id], objects['p' .. id]
    if washing or restingOn or not p or not o then return end
    washing = true
    CreateThread(function()
        local ped = PlayerPedId()
        TaskTurnPedToFaceEntity(ped, o, 900, 0.0, 0.0, 0.0)
        Wait(900)
        play(ped, IsPedMale(ped) and 'amb_misc@world_human_wash_face_bucket@table@male_a@idle_a' or 'amb_misc@world_human_wash_face_bucket@table@female_a@idle_a', 'idle_a')
        local till = GetGameTimer() + 5000
        while GetGameTimer() < till and not moved() and not IsEntityDead(ped) do Wait(0) end
        ClearPedTasks(ped)
        if GetGameTimer() >= till then washOff(ped) end
        washing = false
    end)
end)
RegisterNetEvent('sb_settlement:heal', function(n)
    if not restingOn then return end
    local ped = PlayerPedId()
    local core = Citizen.InvokeNative(0x36731AC041289BB1, ped, 0, Citizen.ResultAsInteger())                     -- _GET_ATTRIBUTE_CORE_VALUE (0 = health)
    if type(core) == 'number' then Citizen.InvokeNative(0xC6258F41D86676E0, ped, 0, math.min(100, core + n)) end   -- _SET_ATTRIBUTE_CORE_VALUE
    SetEntityHealth(ped, math.min(GetEntityMaxHealth(ped, false), GetEntityHealth(ped) + n), 0)
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for key in pairs(objects) do despawn(key) end
    for id in pairs(cleared) do unclear(id) end
    for _, b in pairs(blips) do RemoveBlip(b) end
    UiPromptDelete(prompt)
    SetNuiFocus(false, false)
    if restingOn then getUp(PlayerPedId()) end
    if bathing then ExecuteCommand('dress') DoScreenFadeIn(0) end
end)

-- /gohome: the hold-still countdown and the trip itself (the server decides and charges)
local homeTill = 0
RegisterNetEvent('sb_settlement:homeWait', function(secs) homeTill = secs > 0 and GetGameTimer() + secs * 1000 or 0 end)
CreateThread(function()
    while true do
        if homeTill > GetGameTimer() then
            local left = math.ceil((homeTill - GetGameTimer()) / 1000)
            TriggerEvent('vorp:TipBottom', ('Travelling home in %d... hold still'):format(left), 900)
            Wait(1000)
        else Wait(500) end
    end
end)
RegisterNetEvent('sb_settlement:homeGo', function(x, y, z, h)
    homeTill = 0
    local me = PlayerPedId()
    DoScreenFadeOut(800)
    Wait(900)
    if IsPedOnMount(me) or IsPedInAnyVehicle(me, false) then ClearPedTasksImmediately(me) end
    RequestCollisionAtCoord(x, y, z)
    SetEntityCoords(me, x, y, z + 1.0, false, false, false, false)
    SetEntityHeading(me, h)
    local till = GetGameTimer() + 5000
    while not HasCollisionLoadedAroundEntity(me) and GetGameTimer() < till do Wait(50) end
    local ok, gz = GetGroundZFor_3dCoord(x, y, z + 2.0, false)
    if (ok == true or ok == 1) and math.abs(gz - z) < 4.0 then SetEntityCoords(me, x, y, gz, false, false, false, false) end
    Wait(300)
    DoScreenFadeIn(800)
end)
TriggerEvent('chat:addSuggestion', '/gohome', 'Travel to your settlement travel post (1 gold or $150)')

-- sinking through floors: if the feet end up inside a foundation or porch deck, lift the player back on top
CreateThread(function()
    local SOLID = { foundation = true, porch = true, porchcorner = true }
    while true do
        Wait(400)
        local ped = PlayerPedId()
        if not IsPedInAnyVehicle(ped, false) and not IsEntityAttached(ped) then
            local me = GetEntityCoords(ped); local feet = me.z - 1.0
            for key, o in pairs(objects) do
                local p = key:sub(1, 1) == 'p' and pieces[tonumber(key:sub(2))]
                if p and p.coords and SOLID[Rules.family(Config.Pieces, p.piece)] and math.abs(p.coords.x - me.x) < 4 and math.abs(p.coords.y - me.y) < 4 then
                    local d = dimsOf(conf(p))
                    local l = d and Rules.toLocal(p.coords, p.heading, me)
                    if l and l.x > d.min[1] + .15 and l.x < d.max[1] - .15 and l.y > d.min[2] + .15 and l.y < d.max[2] - .15 then
                        local top = p.coords.z + d.max[3]
                        if feet < top - .25 and feet > top - 2.0 then
                            SetEntityCoordsNoOffset(ped, me.x, me.y, top + 1.05, false, false, false)
                            break
                        end
                    end
                end
            end
        end
    end
end)

-- No rain under a roof: the game only knows its own buildings, so rain falls through what players build.
-- While you stand under a roof or upper floor here, the rain is turned off for you (only you), and back on outside.
CreateThread(function()
    local OVER = { porchroof = true, porchroofcorner = true }
    local dry = false
    while true do
        Wait(300)
        local me = GetEntityCoords(PlayerPedId())
        local covered = false
        for _, p in pairs(pieces) do
            if p.coords and math.abs(p.coords.x - me.x) < 6 and math.abs(p.coords.y - me.y) < 6 then
                local f = Rules.family(Config.Pieces, p.piece)
                if Rules.COVER[f] or OVER[f] then
                    local d = dimsOf(conf(p))
                    if d and p.coords.z + d.min[3] > me.z + .4 and p.coords.z + d.min[3] < me.z + 14.0 then
                        local l = Rules.toLocal(p.coords, p.heading, me)
                        if l.x > d.min[1] - .3 and l.x < d.max[1] + .3 and l.y > d.min[2] - .3 and l.y < d.max[2] + .3 then covered = true break end
                    end
                end
            end
        end
        if covered then SetRain(0.0); dry = true
        elseif dry then SetRain(-1.0); dry = false end
    end
end)
