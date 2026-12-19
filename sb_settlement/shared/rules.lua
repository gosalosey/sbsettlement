-- Settlement Builder: pure rules (no game calls; tested by tools/settlement_props/test_rules.lua).
-- Points are plain tables { x, y, z }.
Rules = {}
local rad, cos, sin, sqrt, abs, floor = math.rad, math.cos, math.sin, math.sqrt, math.abs, math.floor

function Rules.dist(a, b) return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end
local dist = Rules.dist
local function flat(a, b) return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
Rules.flat = flat

--- A point of a piece's own space in the world.
function Rules.toWorld(c, h, x, y, z)
    local r = rad(h); local a, b = cos(r), sin(r)
    return { x = c.x + x * a - y * b, y = c.y + x * b + y * a, z = c.z + z }
end
--- A world point in a piece's own space.
function Rules.toLocal(c, h, p)
    local r = rad(h); local a, b = cos(r), sin(r); local dx, dy = p.x - c.x, p.y - c.y
    return { x = dx * a + dy * b, y = -dx * b + dy * a, z = p.z - c.z }
end

function Rules.family(pieces, key) local p = pieces[key]; return p and (p.family or key) or key end

local function set(...) local t = {}; for _, k in ipairs({ ... }) do t[k] = true end return t end
local WALL = set('wall', 'doorway', 'window', 'halfwall', 'barnframe', 'porchrail', 'railgap', 'stallfront')
local DECK = set('floor', 'hatch')
local COVER = set('floor', 'hatch', 'roof', 'roofpeak', 'roofhip', 'roofcap', 'barnroof', 'barnroofmid', 'barnroofup')   -- lies over a whole square
local GABLE = set('gable', 'gableb', 'gablepeak', 'gableriser', 'falsefront', 'barngable', 'barngableb', 'barngablemid', 'barngableup', 'barngableupb')
local FENCE = set('palisade', 'gateframe', 'railfence', 'picket', 'ranchentry', 'gateposts')
local RAIL = set('railfence', 'picket', 'ranchentry', 'gateposts')      -- ranch fences go together, stockades apart
local STEPS = set('steps', 'barnramp')
local PORCH = set('porch', 'porchcorner')
local CHIMNEY = set('chimney', 'chimneymid', 'chimneytop')
local LOOSE = set('porchroof', 'porchroofcorner', 'chimney', 'chimneymid', 'chimneytop', 'post')   -- aimed at from any height
local HALF = { foundation = { 2, 2 }, porch = { 2, 1 }, porchcorner = { 1, 1 } }                    -- half sizes of what stands on the ground
Rules.WALL, Rules.DECK, Rules.COVER, Rules.FENCE, Rules.GABLE = WALL, DECK, COVER, FENCE, GABLE
local EXACT = { door = set('doorway'), gatedoor = set('gateframe'), barndoor = set('barnframe'), sash = set('window'), bars = set('window'), halfdoor = set('stallfront', 'railgap'), railgate = set('ranchentry', 'gateposts') }
Rules.EXACT = EXACT
local WALL_H = 3.0
local RISE = 2.0                                         -- a roof slope and a gable middle climb this much
local LAP = 0.05                                         -- a roof further up lies on the one below
Rules.SLOPED = set('roof', 'roofhip')                    -- can be carried on further up (Q)
Rules.TURNS = set('roof', 'roofpeak', 'roofhip', 'barnroof', 'barnroofmid', 'barnroofup', 'stairs', 'floor', 'hatch')   -- R turns these a quarter at their spot

-- curtains: which ones belong to which window, the middle of that window, how far from the middle of the wall they hang
local CURTAIN = { window = 'curtain', shopwindow = 'curtainwide', gablewin = 'curtainattic' }
local MIDDLE = { curtain = 1.6, curtainwide = 1.5, curtainattic = .95 }
local IN, OUT = .168, .183                               -- clear of the thickest frame (log walls), room side and outside
function Rules.windowOf(piece) return CURTAIN[(piece:gsub('_log$', ''):gsub('_stone$', ''))] end
--- The window meant with curtains in hand: the one closest to the line of sight, on the side `me` stands on.
--- One looks through a window, so what is looked at says nothing.
function Rules.atWindow(list, from, dir, me)
    local best, bd
    for _, s in ipairs(list) do
        if Rules.toLocal(s.coords, s.heading, me).y < 0 then
            local dx, dy, dz = s.coords.x - from.x, s.coords.y - from.y, s.coords.z + MIDDLE[s.key] - from.z
            local t = dx * dir.x + dy * dir.y + dz * dir.z
            local off = sqrt(math.max(0, dx * dx + dy * dy + dz * dz - t * t))
            local d = off + .1 * t
            if t > 0 and off < 1.6 and (not bd or d < bd) then best, bd = s, d end
        end
    end
    return best
end

--- Spots where a piece of `key` fits: list of { coords, heading, prio }.
--- pieces: Config.Pieces, dims: model -> { min = {x,y,z}, max = {...} }, placed: list of { id, piece, coords, heading }
--- opts: { skip = id being moved, turn = degrees added (R), flip = bool (door hung on the other side),
---         up = bool (slopes further up, above the slope below them),
---         reach = how far spots may be from `near` (5), only = curtains: this kind only (being moved),
---         low = bool (roofs and gables on a floor's boards instead of on the walls), near = only pieces around here }
function Rules.candidates(key, pieces, dims, placed, opts)
    opts = opts or {}
    local fam = Rules.family(pieces, key)
    local me = dims[pieces[key].model]
    if not me then return {} end
    local out, turn = {}, opts.turn or 0.0
    local function add(c, h, prio) out[#out + 1] = { coords = c, heading = h % 360.0, prio = prio } end
    local near = opts.near
    opts.whole = placed
    if near then                                             -- big settlements: only what stands around the spot matters
        local all = placed
        placed = {}
        for _, a in pairs(all) do if flat(a.coords, near) < 14.0 then placed[#placed + 1] = a end end
    end
    -- the square above the top of a slope: free, and no storey standing there?
    local function open(at)
        for _, b in pairs(placed) do
            if b.id ~= opts.skip and flat(b.coords, at) < .3 then
                local g, dz = Rules.family(pieces, b.piece), b.coords.z - (at.z - RISE)
                if COVER[g] and dz > -.4 and dz < (DECK[g] and 3.0 or 1.0) then return false end
            end
        end
        return true
    end
    -- Does the roof carry on above this slope? -> the spot further up, height of the walls / nil.
    -- It does while more of the house lies ahead than behind: 4 squares deep = 2 slopes a side, 5 = 2 and a peak between.
    local whole = opts.whole
    local function climbs(c, h, f)
        local m = 0                                          -- slopes of the same roof below this one
        while m < 12 do
            local q, hit = Rules.toWorld(c, h, f == 'roofhip' and -4.0 * (m + 1) or 0, -4.0 * (m + 1), -(RISE + LAP) * (m + 1)), false
            for _, b in pairs(whole) do if b.piece and Rules.family(pieces, b.piece) == f and dist(b.coords, q) < .3 then hit = true; break end end
            if not hit then break end
            m = m + 1
        end
        local base = c.z - m * (RISE + LAP)
        local function house(x, y)
            local q = Rules.toWorld(c, h, x, y, 0)
            for _, b in pairs(whole) do
                local g = Rules.family(pieces, b.piece)
                if (g == 'foundation' or DECK[g] or g == 'stairs') and flat(b.coords, q) < .3 and abs(b.coords.z + dims[pieces[b.piece].model].max[3] + WALL_H - base) < .3 then return true end
            end
        end
        local function ahead(dx, dy)
            local sx, sy = f == 'roofhip' and 4.0 or 0, 4.0   -- the square the next slope covers
            if not house(sx, sy) then return 0 end
            local n = 0
            while n < 12 and house(sx + dx * 4.0 * (n + 1), sy + dy * 4.0 * (n + 1)) do n = n + 1 end
            return n
        end
        local on = ahead(0, 1)
        if f == 'roof' and on == m + 1 then                  -- the middle row: a peak closes it, not a slope
            local q = Rules.toWorld(c, h, 0, 4.0, 0)
            return nil, base, q
        end
        if on <= m + 1 or (f == 'roofhip' and ahead(1, 0) <= m + 1) then return nil end
        return Rules.toWorld(c, h, f == 'roofhip' and 4.0 or 0, 4.0, RISE + LAP), base
    end
    local covered = {}                                       -- squares whose slope belongs further up, not on the walls
    -- a wall standing on the high edge of a side roof (the raised middle of a barn)?
    local function raised(at)
        for _, b in pairs(placed) do
            local g = Rules.family(pieces, b.piece)
            if (g == 'roof' or g == 'barnroof') and flat(b.coords, at) < 3.0 then
                local l = Rules.toLocal(b.coords, b.heading, at)
                if abs(l.x) < .3 and abs(l.y - 2.1) < .3 and abs(l.z - (dims[pieces[b.piece].model].max[3] - .12)) < .3 then return true end
            end
        end
    end
    -- a wall under this one (an upper storey)?
    local function upper(at)
        for _, b in pairs(placed) do
            if WALL[Rules.family(pieces, b.piece)] and dist(b.coords, { x = at.x, y = at.y, z = at.z - WALL_H - .2 }) < .3 then return true end
        end
    end
    -- a wall standing on this one (the next storey)?
    local function walled(at)
        for _, b in pairs(placed) do
            if WALL[Rules.family(pieces, b.piece)] and dist(b.coords, { x = at.x, y = at.y, z = at.z + WALL_H + .2 }) < .3 then return true end
        end
    end
    for _, a in pairs(placed) do
        local d = a.id ~= opts.skip and (not near or flat(a.coords, near) < 9.0) and pieces[a.piece] and dims[pieces[a.piece].model]
        if d then
            local af, c, h, top = Rules.family(pieces, a.piece), a.coords, a.heading, d.max[3]
            local W = Rules.toWorld
            local square = af == 'foundation' or DECK[af]
            -- the four sides of a square, `out` metres from its middle; the piece's +y points outward
            local function sides(o, z, prio, keep)
                for _, s in ipairs({ { 0, o, 0 }, { o, 0, 270 }, { 0, -o, 180 }, { -o, 0, 90 } }) do add(W(c, h, s[1], s[2], z), h + (keep and 0 or s[3]), prio) end
            end
            local tall = WALL[af] and abs(d.max[3] - WALL_H) < .01
            if fam == 'curtain' then
                local k = Rules.windowOf(a.piece)
                if k and (not opts.only or opts.only == k) then
                    add(W(c, h, 0, -IN, 0), h, 1); out[#out].key = k
                    add(W(c, h, 0, OUT, 0), h + 180.0, 1); out[#out].key = k
                end
            elseif (fam == 'porchrail' or fam == 'railgap') and af == 'porch' then
                add(W(c, h, 0, 1.0 - me.max[2], top), h, 1)
            elseif fam == 'railend' then
                if af == 'porch' then for _, s in ipairs({ -1, 1 }) do add(W(c, h, s * (2.0 - me.max[2]), 0, top), h - s * 90.0, 1) end
                elseif af == 'porchcorner' then add(W(c, h, 0, 1.0 - me.max[2], top), h, 1); add(W(c, h, 1.0 - me.max[2], 0, top), h - 90.0, 1) end
            elseif fam == 'porch' then
                if af == 'foundation' then sides(3.0, 0, 1)
                elseif af == 'porch' then add(W(c, h, 4.0, 0, 0), h, 2); add(W(c, h, -4.0, 0, 0), h, 2) end
            elseif fam == 'porchcorner' then
                if af == 'porch' then add(W(c, h, 3.0, 0, 0), h, 1); add(W(c, h, -3.0, 0, 0), h + 90.0, 1) end
            elseif fam == 'porchroof' then
                if tall and not upper(c) then add(W(c, h, 0, 0, 0), h, 1)
                elseif af == 'porchroof' then add(W(c, h, 4.0, 0, 0), h, 2); add(W(c, h, -4.0, 0, 0), h, 2) end
            elseif fam == 'porchroofcorner' then
                if af == 'porchroof' then add(W(c, h, 2.0, .1, 0), h, 1); add(W(c, h, -2.0, .1, 0), h + 90.0, 1) end
            elseif fam == 'post' then
                if square or PORCH[af] then
                    for _, sx in ipairs({ -1, 1 }) do for _, sy in ipairs({ -1, 1 }) do add(W(c, h, sx * (d.max[1] - .1), sy * (d.max[2] - .1), top), h, 1) end end
                end
            elseif fam == 'chimney' then
                if tall and not upper(c) then add(W(c, h, 0, 0, 0), h, 1) end
            elseif CHIMNEY[fam] then
                if af == 'chimney' or af == 'chimneymid' then add(W(c, h, 0, 0, 3.2), h, 1) end
            elseif WALL[fam] then
                -- on the edge, outer face flush with it: corners close by themselves
                if square or af == 'stairs' then sides(d.max[2] - me.max[2], top, 1)
                elseif WALL[af] and abs(d.max[3] - WALL_H) < .01 then add(W(c, h, 0, 0, WALL_H + .2), h, 3)
                elseif af == 'roof' or af == 'barnroof' then add(W(c, h, 0, 2.0 + me.max[2], top - .12), h + 180.0, 1) end   -- raised middle: on the high edge of a side roof
            elseif fam == 'foundation' then
                if af == 'foundation' then sides(d.max[2] * 2, 0, 1, true) end
            elseif COVER[fam] then
                -- a loft floor level with the high edge of a side roof, over the square beside it
                if DECK[fam] and (af == 'roof' or af == 'barnroof') and not opts.up and turn == 0 then add(W(c, h, 0, 4.0, top - .12 - me.max[3]), h, 1) end
                -- a roof on raised walls (standing on the high edge of side roofs), over the square inside them
                if (fam == 'roof' or fam == 'roofpeak') and WALL[af] and abs(d.max[3] - WALL_H) < .01 and not opts.up and raised(c) then
                    add(W(c, h, 0, -(2.0 - d.max[2]), WALL_H), h + 180.0 + turn, 1)
                end
                -- on top of a slope: peaks and points by themselves, slopes when asked (Q)
                local tops = (fam == 'roofpeak' or fam == 'roofcap') and not opts.low or (Rules.SLOPED[fam] and opts.up)
                if tops and ((af == 'roof' and fam ~= 'roofhip') or (af == 'roofhip' and fam ~= 'roof')) then
                    local s = W(c, h, af == 'roofhip' and 4.0 or 0, 4.0, RISE + LAP)
                    if open(s) then add(s, h + (Rules.SLOPED[fam] and 0 or turn), 0) end
                end
                if Rules.SLOPED[fam] and af == fam and not opts.up and not opts.low and turn == 0 then
                    local s, base, middle = climbs(c, h, fam)
                    if middle then covered[#covered + 1] = middle; covered[#covered + 1] = { x = middle.x, y = middle.y, z = base } end
                    if s then covered[#covered + 1] = { x = s.x, y = s.y, z = base }; if open(s) then add(s, h, 0.9) end end
                end
                if fam == 'barnroofup' then                                                             -- on top of a barn roof side, climbing on
                    if af == 'barnroof' then local s = W(c, h, 0, 4.0, dims[pieces[a.piece].model].max[3] - .12); if open(s) then add(s, h, 1) end end
                    if af == fam then add(W(c, h, 4.0, 0, 0), h, 2); add(W(c, h, -4.0, 0, 0), h, 2); add(W(c, h, 0, 4.0, 0), h + 180.0, 2) end
                elseif fam == 'barnroofmid' then                                                            -- on top of barn roof sides, beside their ridge
                    if af == 'barnroof' then local s = W(c, h, 0, 4.0, dims[pieces[a.piece].model].max[3] - .12); if open(s) then add(s, h, 1) end end
                    if af == fam then add(W(c, h, 4.0, 0, 0), h, 2); add(W(c, h, -4.0, 0, 0), h, 2) end
                elseif opts.up then                                                                     -- only further up
                elseif DECK[af] and opts.low and not DECK[fam] then add(W(c, h, 0, 0, top), h + turn, 1)      -- a roof right on the boards
                elseif (af == 'foundation' or DECK[af]) and not (opts.low and not DECK[fam]) then add(W(c, h, 0, 0, top + WALL_H), h + turn, 1) end
                -- over a stairwell: the storey above the one the stairs lead to
                if af == 'stairs' and not opts.up then add(W(c, h, 0, 0, top + WALL_H), h + turn, 1) end
                if DECK[fam] and DECK[af] then sides(4.0, 0, 2, true) end
                if (fam == 'roof' or fam == 'roofpeak' or fam == 'barnroof') and af == fam then
                    add(W(c, h, 4.0, 0, 0), h, 2); add(W(c, h, -4.0, 0, 0), h, 2)
                    if (fam == 'roof' or fam == 'barnroof') and not opts.up then add(W(c, h, 0, 4.0, 0), h + 180.0, 2) end    -- the other side of the ridge
                end
            elseif fam == 'stairs' then
                if square then add(W(c, h, 0, 0, top), h + turn, 1) end
            elseif STEPS[fam] then
                local z = top - me.max[3]
                if af == 'foundation' then sides(d.max[2] - me.min[2], z, 1)
                elseif PORCH[af] then
                    add(W(c, h, 0, 1.0 - me.min[2], z), h, 1); add(W(c, h, d.max[1] - me.min[2], 0, z), h - 90.0, 1)
                    if af == 'porch' then add(W(c, h, -d.max[1] + me.min[2], 0, z), h + 90.0, 1) end
                end
            elseif GABLE[fam] then
                if opts.low then if DECK[af] then sides(d.max[2] - me.max[2], top, 1) end
                elseif af == 'gableriser' then add(W(c, h, 0, 0, RISE), h, 1)
                elseif WALL[af] and abs(d.max[3] - WALL_H) < .01 and not walled(c) then add(W(c, h, 0, 0, WALL_H), h, 1) end
            elseif EXACT[fam] then
                if EXACT[fam][af] then
                    local mid = (me.min[1] + me.max[1]) / 2
                    if opts.flip and (pieces[key].openAngle) then add(W(c, h, mid, 0, 0), h + 180.0, 1)
                    else add(W(c, h, -mid, 0, 0), h, 1) end
                end
            elseif FENCE[fam] then
                if RAIL[fam] == RAIL[af] and FENCE[af] then
                    for _, s in ipairs({ -1, 1 }) do
                        add(W(c, h, s * 4.0, 0, 0), h, 1)
                        local e = W(c, h, s * 2.0, 0, 0)                   -- corners: a quarter turn at the end
                        for _, q in ipairs({ 90, -90 }) do add(W(e, h + q, 2.0, 0, 0), h + q, 1) end
                    end
                end
            end
        end
    end
    -- leave out spots that are taken
    local free, wide = {}, (PORCH[fam] or STEPS[fam] or fam == 'foundation') and 3.0 or .3
    for _, s in ipairs(out) do
        local taken = near ~= nil and flat(s.coords, near) > (opts.reach or 5.0)     -- out of reach anyway
        for _, q in ipairs(covered) do if dist(q, s.coords) < .3 then taken = true end end
        if not taken then
        for _, a in pairs(placed) do
            if a.id ~= opts.skip and abs(a.coords.x - s.coords.x) < wide and abs(a.coords.y - s.coords.y) < wide and Rules.clash(pieces, key, s.coords, s.heading, a) then taken = true; break end
        end
        end
        if not taken then free[#free + 1] = s end
    end
    return free
end

--- Which half gable fits under the slope beside this spot: 'gable', 'gableb' or nil (no slope there).
function Rules.gableHand(pieces, at, heading, placed)
    local mid, r = Rules.toWorld(at, heading, 0, -1.9, 0), rad(heading)
    for _, a in pairs(placed) do
        local f = Rules.family(pieces, a.piece)
        if (f == 'roof' or f == 'barnroof' or f == 'barnroofup') and flat(a.coords, mid) < .3 and abs(a.coords.z - at.z - (f == 'barnroofup' and 3.2 or 0)) < .3 then
            local q = rad(a.heading); local d = -sin(q) * cos(r) + cos(q) * sin(r)      -- does it climb to the gable's right?
            local p, s = f == 'roof' and '' or 'barn', f == 'barnroofup' and 'up' or ''
            if d > .7 then return p .. 'gable' .. s elseif d < -.7 then return p .. 'gable' .. s .. 'b' end
        end
    end
end

--- Would `key` at `at` stand in the same place as the placed piece `a`?
function Rules.clash(pieces, key, at, heading, a)
    local f, g = Rules.family(pieces, key), Rules.family(pieces, a.piece)
    -- porches: nothing else on the ground may reach into them, nor they into a foundation
    if (PORCH[f] and (HALF[g] or STEPS[g])) or (PORCH[g] and (HALF[f] or STEPS[f])) then
        if abs(at.z - a.coords.z) < 1.0 then
            local function inside(box, c, h, p)
                if not box then return false end
                local l = Rules.toLocal(c, h, p)
                return abs(l.x) < box[1] - .1 and abs(l.y) < box[2] - .1
            end
            return inside(HALF[f], at, heading, a.coords) or inside(HALF[g], a.coords, a.heading, at)
        end
        return false
    end
    if COVER[f] and g == 'stairs' then                                     -- the stairwell must stay open
        return dist(at, { x = a.coords.x, y = a.coords.y, z = a.coords.z + WALL_H }) < .3
    end
    if f == 'stairs' and COVER[g] then
        return dist(a.coords, { x = at.x, y = at.y, z = at.z + WALL_H }) < .3
    end
    if dist(at, a.coords) >= .3 then return false end
    if COVER[f] and COVER[g] and DECK[f] ~= DECK[g] then return dist(at, a.coords) < .15 end   -- a roof may lie on floor boards
    if f == g then return true end
    return (WALL[f] and WALL[g]) or (COVER[f] and COVER[g]) or (GABLE[f] and GABLE[g]) or (FENCE[f] and FENCE[g]) or (CHIMNEY[f] and CHIMNEY[g]) or (STEPS[f] and STEPS[g]) or false
end

--- A thing hung on a wall: flat against it, its front (-y) into the room. d: its box, at: the point looked at,
--- n: the wall's normal (level), turn: degrees added -> coords, heading
function Rules.onWall(d, at, n, turn)
    local l = sqrt(n.x ^ 2 + n.y ^ 2); local nx, ny = n.x / l, n.y / l
    local h = (math.deg(math.atan(nx, -ny)) + (turn or 0)) % 360.0
    local r = rad(h)
    local out = abs((nx * cos(r) + ny * sin(r)) * (d.max[1] - d.min[1]) / 2) + abs((-nx * sin(r) + ny * cos(r)) * (d.max[2] - d.min[2]) / 2) + .005
    local mid = Rules.toWorld({ x = 0, y = 0, z = 0 }, h, (d.min[1] + d.max[1]) / 2, (d.min[2] + d.max[2]) / 2, (d.min[3] + d.max[3]) / 2)
    return { x = at.x + nx * out - mid.x, y = at.y + ny * out - mid.y, z = at.z - mid.z }, h
end
--- How far the boards one sees stand out from the solid side of a wall piece (less than 0: they lie deeper).
--- n: the side looked at (pointing away from the wall).
function Rules.skin(pieces, a, n)
    local f, m = a and Rules.family(pieces, a.piece), a and pieces[a.piece] and pieces[a.piece].model
    if not m or not (WALL[f] or GABLE[f]) then return 0 end
    if m:find('_log$') then return .025 elseif m:find('_stone$') then return -.003 end
    return Rules.toLocal({ x = 0, y = 0, z = 0 }, a.heading, { x = n.x, y = n.y, z = 0 }).y > 0 and .014 or -.013
end
--- A flat thing that lies on its back (a map, a horseshoe) stood up: its top faces the room (-y).
function Rules.standing(d) return { min = { d.min[1], -d.max[3], d.min[2] }, max = { d.max[1], -d.min[3], d.max[2] } } end
function Rules.liesFlat(d) return d.max[3] - d.min[3] < .3 * math.min(d.max[1] - d.min[1], d.max[2] - d.min[2]) end
--- What is added to the pieces by itself: id -> { model, z offset }.
--- A beam in the gap under an upper wall without a floor, a rain sheet in what has nothing above it.
function Rules.extras(E, pieces, dims, placed)
    local grid, out = {}, {}
    local function cell(x, y) return floor(x) * 100003 + floor(y) end
    for _, a in pairs(placed) do
        local f = Rules.family(pieces, a.piece)
        if WALL[f] or COVER[f] or f == 'stairs' then local k = cell(a.coords.x, a.coords.y); grid[k] = grid[k] or {}; table.insert(grid[k], a) end
    end
    local function any(c, test)                              -- of the pieces whose middle is straight above or below c
        for dx = -1, 1 do for dy = -1, 1 do for _, a in ipairs(grid[cell(c.x + dx, c.y + dy)] or {}) do
            if flat(a.coords, c) < .3 and test(a, Rules.family(pieces, a.piece), a.coords.z - c.z) then return true end
        end end end
        return false
    end
    for _, a in pairs(placed) do
        local f, c = Rules.family(pieces, a.piece), a.coords
        if E.rain[f] then
            if not COVER[f] or not any(c, function(b, g, dz) return COVER[g] and dz > .5 end) then out[a.id] = { E.rain[f], 0 } end
        elseif WALL[f] and any(c, function(b, g, dz) local d = dims[pieces[b.piece].model]; return WALL[g] and d and abs(d.max[3] - WALL_H) < .01 and abs(dz + WALL_H + .2) < .1 end) then
            local inside = Rules.toWorld(c, a.heading, 0, -1.9, 0)
            if not any(inside, function(b, g, dz) return (DECK[g] and abs(dz + .2) < .1) or (g == 'stairs' and abs(dz + WALL_H + .2) < .1) end) then
                out[a.id] = { E.band .. (pieces[a.piece].model:match('_(log)$') or pieces[a.piece].model:match('_(stone)$') or 'plank'), -.2 }
            end
        end
    end
    return out
end
--- A thing hung from a ceiling at `at`.
function Rules.onCeiling(d, at, h)
    local mid = Rules.toWorld({ x = 0, y = 0, z = 0 }, h, (d.min[1] + d.max[1]) / 2, (d.min[2] + d.max[2]) / 2, d.max[3])
    return { x = at.x - mid.x, y = at.y - mid.y, z = at.z - mid.z }
end

--- The spot to use when the player looks at `target`.
--- look: { from, dir } (camera) helps to pick roofs and floors, which are above what you look at.
function Rules.pick(key, pieces, list, target, reach)
    local cover = COVER[Rules.family(pieces, key)]
    local best, bd, bp
    for _, s in ipairs(list) do
        local d = cover and (flat(target, s.coords) + .1 * abs(target.z - s.coords.z)) or dist(target, s.coords)
        if WALL[Rules.family(pieces, key)] then d = math.min(d, flat(target, s.coords) + .35 * math.max(0, abs(target.z - s.coords.z - 1.0) - 1.0)) end
        if GABLE[Rules.family(pieces, key)] or LOOSE[Rules.family(pieces, key)] or EXACT[Rules.family(pieces, key)] then d = flat(target, s.coords) + .3 * abs(target.z - s.coords.z) * .5 end
        if d <= (cover and 2.6 or reach) and (not bp or s.prio < bp or (s.prio == bp and d < bd)) then best, bd, bp = s, d, s.prio end
    end
    return best
end

--- The floor someone at `p` (the middle of the body) belongs on: its height, or nil when there is none.
--- me: where the body is now; it must be over or under the same floor.
function Rules.floorAt(pieces, dims, placed, p, me)
    local best
    for _, a in pairs(placed) do
        local f = Rules.family(pieces, a.piece)
        if f == 'foundation' or DECK[f] or PORCH[f] then
            local d = dims[pieces[a.piece].model]
            local function over(q)
                local l = Rules.toLocal(a.coords, a.heading, q)
                return l.x >= d.min[1] and l.x <= d.max[1] and l.y >= d.min[2] and l.y <= d.max[2]
            end
            local top = a.coords.z + d.max[3]
            if top <= p.z + .3 and top > p.z - 1.8 and (not best or top > best) and over(p) and over(me) then best = top end
        end
    end
    return best
end

--- Points round the edge of a piece's box, at most a metre apart, where the ground under it is measured.
function Rules.edgePoints(d, c, h)
    local out, x0, x1, y0, y1 = {}, d.min[1] + .05, d.max[1] - .05, d.min[2] + .05, d.max[2] - .05
    local nx, ny = math.max(1, math.ceil(x1 - x0)), math.max(1, math.ceil(y1 - y0))
    for i = 0, nx do for _, y in ipairs({ y0, y1 }) do out[#out + 1] = Rules.toWorld(c, h, x0 + (x1 - x0) * i / nx, y, 0) end end
    for i = 1, ny - 1 do for _, x in ipairs({ x0, x1 }) do out[#out + 1] = Rules.toWorld(c, h, x, y0 + (y1 - y0) * i / ny, 0) end end
    return out
end
--- How many more flights steps need until the foot of the last one is on the land.
--- ground(k): height of the land at the foot of flight k (0 = the steps themselves), nil = not loaded -> nil
function Rules.flights(S, z, ground)
    for k = 0, S.max do
        local g = ground(k)
        if not g then return nil end
        if g >= z + S.foot[2] - k * S.drop - S.gap then return k end
    end
    return 0                                                 -- a cliff: no stairway into nothing
end
--- How many skirts of height `tall` hang under a piece whose bottom is at `bottom` to reach 15 cm into the lowest ground.
function Rules.skirts(bottom, lowest, tall, max)
    if not lowest or lowest > bottom - .02 then return 0 end
    return math.min(max, math.ceil((bottom - lowest + .15) / tall))
end

--- Where a ray first meets a piece's box: distance or nil (nil too when it starts inside).
function Rules.rayBox(from, dir, c, h, d)
    local o = Rules.toLocal(c, h, from); local e = Rules.toLocal({ x = 0, y = 0, z = 0 }, h, dir)
    local t0, t1 = 0.0, 1e9
    for i, ax in ipairs({ 'x', 'y', 'z' }) do
        local lo, hi = d.min[i], d.max[i]
        if abs(e[ax]) < 1e-6 then if o[ax] < lo or o[ax] > hi then return nil end
        else
            local a, b = (lo - o[ax]) / e[ax], (hi - o[ax]) / e[ax]
            if a > b then a, b = b, a end
            if a > t0 then t0 = a end
            if b < t1 then t1 = b end
            if t0 > t1 then return nil end
        end
    end
    return t0 > 0 and t0 or nil
end

--- The nearest claim whose land covers p.
function Rules.covering(claims, p)
    local best, bd
    for _, c in pairs(claims) do
        local d = dist(p, c.coords)
        if d <= c.radius and (not bd or d < bd) then best, bd = c, d end
    end
    return best
end

function Rules.missing(cost, countOf)
    local names, out = {}, {}
    for item in pairs(cost or {}) do names[#names + 1] = item end
    table.sort(names)
    for _, item in ipairs(names) do
        local have = countOf(item) or 0
        if have < cost[item] then out[#out + 1] = { item = item, need = cost[item], have = have } end
    end
    return out
end

function Rules.refund(cost, share)
    local out = {}
    for item, n in pairs(cost or {}) do local r = floor(n * share); if r > 0 then out[item] = r end end
    return out
end

--- Upkeep owed this tick; fractions carry over. -> owed, carry
function Rules.upkeep(counts, perDay, fraction, carry)
    local owed, left = {}, {}
    for m, n in pairs(counts) do
        local v = (carry and carry[m] or 0) + n * (perDay[m] or 0) * fraction
        owed[m] = floor(v + 1e-9); left[m] = math.max(0, v - owed[m])
    end
    return owed, left
end

function Rules.hoursLeft(have, daily) if daily <= 0 then return nil end return have / daily * 24 end

function Rules.inTown(list, p)
    for _, z in ipairs(list) do if flat(p, z) <= z.r then return z.name end end
end

--- The parts of a ready-made pen. at: the middle of its gate, +y (h) runs into the pen. -> { piece, x, y, heading } each;
--- the gate itself is last and stands as high as part `on`.
function Rules.penParts(pen, at, h)
    local out, w, d = {}, pen.w, pen.d
    local function add(piece, x, y, turn) local p = Rules.toWorld({ x = at.x, y = at.y, z = 0 }, h, x, y, 0); out[#out + 1] = { piece = piece, x = p.x, y = p.y, heading = (h + turn) % 360.0 }; return #out end
    local gate
    for i = 0, w - 1 do
        local x = (i - (w - 1) / 2) * 4.0
        local n = add(x == 0 and 'gateposts' or 'railfence', x, 0, 0.0)
        if x == 0 then gate = n end
        add('railfence', x, d * 4.0, 0.0)
    end
    for j = 0, d - 1 do for _, s in ipairs({ -1, 1 }) do add('railfence', s * w * 2.0, 2.0 + j * 4.0, 90.0) end end
    out[add('railgate', 1.58, 0, 180.0)].on = gate              -- hung the other way round: it opens outwards
    return out
end
--- Is a spot inside a pen { x, y, z, h, w = half its width, d = its depth }?
function Rules.inPen(p, c)
    local l = Rules.toLocal(p, p.h, c)
    return abs(l.x) < p.w and l.y > 0 and l.y < p.d and abs(l.z) < 9.0
end
