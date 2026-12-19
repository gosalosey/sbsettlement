-- Settlement Builder settings. Restart sb_settlement after a change.
--
-- How it works for players:
--   * Use the "Settler's Building Plans" (general stores) to open the building book.
--   * Plant a Claim Flag: it claims the land around it. Only its owner and the
--     people they add can build, open doors and chests, mend and take down there.
--   * Walls, doors, roofs... snap to foundations and to each other.
--   * Hold Left ALT and look at a piece: storage, upgrade, mend, move, take down.
--   * Put wood, hard wood and rock in the flag's supplies: that pays the upkeep.
--     Without it the settlement slowly falls apart.

Config = {}

Config.PlansItem = 'settlement_plans'

Config.Claim = {
    piece = 'claimflag',
    radius = 40.0,          -- metres the flag claims
    minGap = 10.0,          -- flags never stand closer than this
    peaceMinutes = 60,      -- a new claim cannot be raided for this long (0 = no peace time)
    maxPerPlayer = 0,       -- 0 = as many as they like
    maxPieces = 1000,       -- pieces on one claim (keeps the server healthy)
}

-- Building with no claim flag: allowed for these kinds, gone after `hours`
-- (unless a flag planted later claims them).
Config.FreeBuild = { enabled = true, categories = { structure = true, door = true, defense = true, porch = true }, hours = 12 }

Config.Upkeep = {
    enabled = true,
    tickMinutes = 5,
    perPiecePerDay = { wood = 0.25, log = 0.25, stone = 0.25 },
    items = { wood = 'wood', log = 'hwood', stone = 'rock' },
    decayPerTick = 2,       -- health lost each tick by pieces whose material has run out
    supplySlots = 1000,
}

Config.Lockpick = { enabled = true, item = 'lockpick', tries = 3, cooldownMs = 5000 }

Config.Raid = {
    enabled = true,         -- false: no raiding for anyone
    -- Each claim's owner chooses in the ledger whether the settlement takes part in raiding.
    -- Out: nobody can harm it or pick its locks, and its people cannot raid others.
    choice = {
        startsIn = false,   -- what a claim is until its owner chooses
        stayInHours = 24,   -- once in, it stays in at least this long
        calmMinutes = 30,   -- and it cannot leave (nor the flag come down) this soon after an attack
    },
    -- dynamite is set on a piece (ALT menu), burns, then blows
    dynamite = { item = 'dynamite', fuseSeconds = 10, radius = 3.5, splash = 0.5, explosion = 25,
        damage = { wood = 350, log = 250, stone = 200 }, flagDamage = 250 },
    -- tools and fists on wooden pieces and flags; a settlement's own people do no damage
    melee = { enabled = true, cooldownMs = 850, damage = { wood = 5, log = 3 }, flagDamage = 10 },
    repairAmount = { wood = 250, log = 300, stone = 350 },
    repairCost = { wood = { wood = 3 }, log = { hwood = 2 }, stone = { rock = 2 } },
}

Config.Refund = 0.75        -- share of the cost you get back when taking a piece down
Config.UseDistance = 4.0    -- flags, chests, and other people's pieces
Config.BuildReach = 30.0    -- ALT menu on your own pieces: take down, move, mend, rebuild (roofs are hard to get to)
Config.DoorDistance = 2.5
Config.StreamRadius = 130.0 -- pieces are shown within this many metres

Config.Placement = { maxDistance = 15.0, snapDistance = 2.2, rotateStep = 45.0, heightStep = 0.05 }

-- Foundations and porches over low ground: matching skirts are hung under them until they reach it (by themselves, free).
-- distance: the ground is measured this close to the player; max: skirts under one piece (each is 2.16 m)
Config.Footing = { enabled = true, distance = 90.0, max = 12, models = { foundation = 'sbst_footing_plank', foundation_log = 'sbst_footing_log',
    foundation_stone = 'sbst_footing_stone', porch = 'sbst_footingporch', porchcorner = 'sbst_footingcorner', chimney = 'sbst_footingchimney' } }
--- Added by themselves where they belong: a beam between a wall and the wall above it when no floor lies between them,
--- and a hidden sheet inside every topmost roof or floor that keeps the rain out.
Config.Extras = { enabled = true, distance = 120.0, band = 'sbst_band_',
    rain = { roof = 'sbst_rainroof', roofpeak = 'sbst_rainroofpeak', roofhip = 'sbst_rainroofhip', roofcap = 'sbst_rainroofcap', barnroof = 'sbst_rainbarnroof', barnroofmid = 'sbst_rainbarnroofmid', barnroofup = 'sbst_rainbarnroofup', floor = 'sbst_rainfloor',
        porchroof = 'sbst_rainporch', porchroofcorner = 'sbst_rainporchcorner' } }
-- Steps and barn ramps over low ground carry on down with more of the same, until their foot is on the land.
-- run, drop: from one flight to the next; foot: the low end (y, z); gap: how high the last step may be; max: flights added
-- at most (land that falls away faster than that gets none); under: what fills the space below, from height `from`
local more = { run = 2.0, drop = 1.0, foot = { 1.0, 0.0 }, gap = .22, max = 10, under = 'sbst_footingsteps', from = 0.0 }
Config.Stretch = { steps = more, steps_log = more,
    steps_stone = { run = 2.0, drop = 1.0, foot = { 1.0, 0.0 }, gap = .22, max = 10, under = 'sbst_footingsteps_stone', from = 0.0 },
    barnramp = { run = 3.3, drop = 1.2, foot = { 1.8, -.2 }, gap = .1, max = 8, under = 'sbst_footinglegs', from = -.8 } }

-- No grass and bushes through the floors (trees and rocks stay).
-- pieces: radius of the cleared circle, metres; distance: cleared this close to the player; max: circles at once
Config.ClearPlants = { enabled = true, pieces = { foundation = 3.1, steps = 1.5, porch = 2.4, porchcorner = 1.6, barnramp = 2.2 }, distance = 80.0, max = 160 }

-- No settling here (towns and camps): x, y, radius
Config.NoBuild = {
    { name = 'Valentine', x = -280.0, y = 760.0, r = 240.0 }, { name = 'Rhodes', x = 1320.0, y = -1310.0, r = 200.0 },
    { name = 'Saint Denis', x = 2650.0, y = -1250.0, r = 480.0 }, { name = 'Strawberry', x = -1790.0, y = -400.0, r = 170.0 },
    { name = 'Blackwater', x = -810.0, y = -1290.0, r = 260.0 }, { name = 'Armadillo', x = -3680.0, y = -2610.0, r = 160.0 },
    { name = 'Tumbleweed', x = -5515.0, y = -2940.0, r = 160.0 }, { name = 'Van Horn', x = 2960.0, y = 530.0, r = 140.0 },
    { name = 'Annesburg', x = 2930.0, y = 1330.0, r = 180.0 }, { name = 'Emerald Ranch', x = 1420.0, y = 330.0, r = 130.0 },
    { name = 'Sisika', x = 3340.0, y = -650.0, r = 260.0 }, { name = 'Manzanita Post', x = -1955.0, y = -1610.0, r = 80.0 },
    { name = 'Wapiti', x = 460.0, y = 2230.0, r = 130.0 }, { name = 'Lagras', x = 2090.0, y = -590.0, r = 110.0 },
    { name = 'Butcher Creek', x = 2560.0, y = 800.0, r = 90.0 },
}

-- Furniture that can be used (G). Where people sit or lie, seen from the piece: x, y, z, heading. Models not listed: their middle.
-- The positions are those of kibook's redm-interactions.
local two = { { .5, 0, .5, 180 }, { -.5, 0, .5, 180 } }
Config.Use = {
    thirst = 250,           -- what a drink at the sink gives (1000 = not thirsty at all)
    drinkSeconds = 30,      -- time between two drinks
    spots = {
        p_bed20madex = { { .3, -.2, .5, 180 }, { -.3, -.2, .5, 180 } }, p_cs_bed20madex = { { .3, -.2, .5, 180 }, { -.3, -.2, .5, 180 } },
        p_bed12x = { { 0, -.3, .8, 180 } }, p_bed13x = { { 0, -.3, .8, 180 } }, p_bed22x = { { 0, -.3, .8, 180 } }, p_bedrollopen01x = { { 0, 0, 0, 180 } },
        p_bench03x = two, p_couch01x = two, p_couch02x = two, p_settee01x = two, p_settee04x = two,
        p_bath03x = { { -.5, 0, .65, 270 } }, p_piano02x = { { 0, -.7, .5, 0 } }, p_piano03x = { { 0, -.7, .5, 0 } },
    },
}

Config.Categories = {
    { key = 'flag', label = 'Claim' }, { key = 'travel', label = 'Travel' }, { key = 'structure', label = 'Building' }, { key = 'roof', label = 'Roofs' },
    { key = 'porch', label = 'Porches' }, { key = 'ranch', label = 'Ranch & Barn' },
    { key = 'door', label = 'Doors & Windows' }, { key = 'defense', label = 'Fences & Walls' },
    { key = 'stash', label = 'Storage' }, { key = 'bedroom', label = 'Bedroom' }, { key = 'living', label = 'Living Room' },
    { key = 'kitchen', label = 'Kitchen' }, { key = 'washroom', label = 'Washroom' }, { key = 'lights', label = 'Lighting' }, { key = 'walls', label = 'Wall Hangings' },
    { key = 'decor', label = 'Decor' },
}

---------------------------------------------------------------------------
-- Pieces. Each one listed in `tiers` can be upgraded: planks > logs > stone.
-- cost = item names and amounts. log / stone = what that upgrade costs.
---------------------------------------------------------------------------
Config.TierHealth = { plank = 500, log = 1000, stone = 2000 }
local tiers = {
    { 'foundation', 'Foundation', 'structure', { wood = 8, nails = 2 }, { hwood = 10 }, { rock = 12 } },
    { 'wall', 'Wall', 'structure', { wood = 6, nails = 2 }, { hwood = 8 }, { rock = 10 } },
    { 'doorway', 'Doorway', 'structure', { wood = 5, nails = 2 }, { hwood = 7 }, { rock = 8 } },
    { 'window', 'Window Wall', 'structure', { wood = 5, nails = 2 }, { hwood = 7 }, { rock = 8 } },
    { 'halfwall', 'Low Wall', 'structure', { wood = 3, nails = 1 }, { hwood = 4 }, { rock = 5 } },
    { 'shopwindow', 'Wide Window Wall', 'structure', { wood = 6, nails = 3 }, { hwood = 7 }, { rock = 8 } },
    { 'openframe', 'Open Frame (no wall)', 'structure', { wood = 4, nails = 2 }, { hwood = 5 }, { rock = 6 } },
    { 'barnframe', 'Barn Doorway', 'structure', { wood = 6, nails = 3, iron = 1 }, { hwood = 7 }, { rock = 8 } },
    { 'floor', 'Upper Floor', 'structure', { wood = 6, nails = 2 }, { hwood = 8 }, { rock = 8 } },
    { 'hatch', 'Ladder Hatch', 'structure', { wood = 8, nails = 2 }, { hwood = 8 }, { rock = 8 } },
    { 'loftstairs', 'Loft Stairs (floor with steep stairs along one side)', 'structure', { wood = 12, nails = 4 }, { hwood = 10 }, { rock = 10 } },
    { 'stairs', 'Staircase', 'structure', { wood = 14, nails = 4 }, { hwood = 10 }, { rock = 12 } },
    { 'stairsu', 'Landing Stairs (doubles back)', 'structure', { wood = 16, nails = 5 }, { hwood = 12 }, { rock = 14 } },
    { 'stairsub', 'Landing Stairs (doubles back)', 'structure', { wood = 16, nails = 5 }, { hwood = 12 }, { rock = 14 } },
    { 'stairsl', 'Corner Stairs (turns at a landing)', 'structure', { wood = 16, nails = 5 }, { hwood = 12 }, { rock = 14 } },
    { 'stairslb', 'Corner Stairs (turns at a landing)', 'structure', { wood = 16, nails = 5 }, { hwood = 12 }, { rock = 14 } },
    { 'steps', 'Porch Steps', 'structure', { wood = 4, nails = 1 }, { hwood = 5 }, { rock = 6 } },
    { 'roof', 'Roof Slope', 'roof', { wood = 8, nails = 3 }, { hwood = 8 }, { rock = 8 } },
    { 'roofpeak', 'Peaked Roof', 'roof', { wood = 8, nails = 3 }, { hwood = 8 }, { rock = 8 } },
    { 'roofhip', 'Corner Roof (two slopes meet)', 'roof', { wood = 8, nails = 3 }, { hwood = 8 }, { rock = 8 } },
    { 'roofcap', 'Pointed Roof (four sides)', 'roof', { wood = 8, nails = 3 }, { hwood = 8 }, { rock = 8 } },
    { 'gableriser', 'Gable Middle (goes under a peak)', 'roof', { wood = 5, nails = 2 }, { hwood = 6 }, { rock = 7 } },
    { 'gablewin', 'Gable Middle with Window', 'roof', { wood = 5, nails = 2 }, { hwood = 6 }, { rock = 7 } },
    { 'gableloft', 'Gable Middle with Hayloft Door', 'roof', { wood = 5, nails = 2 }, { hwood = 6 }, { rock = 7 } },
    { 'falsefront', 'False Front (storefront top)', 'roof', { wood = 8, nails = 3 }, { hwood = 8 }, { rock = 10 } },
    { 'gable', 'Gable (half, for roof slopes)', 'roof', { wood = 4, nails = 1 }, { hwood = 5 }, { rock = 6 } },
    { 'gableb', 'Gable (other half)', 'roof', { wood = 4, nails = 1 }, { hwood = 5 }, { rock = 6 } },
    { 'gablepeak', 'Gable (peaked roof)', 'roof', { wood = 4, nails = 1 }, { hwood = 5 }, { rock = 6 } },
    { 'barnroof', 'Barn Roof (steep, then flat to the top)', 'roof', { wood = 10, nails = 4 }, { hwood = 10 }, { rock = 10 } },
    { 'barngable', 'Barn Roof Gable (half)', 'roof', { wood = 5, nails = 2 }, { hwood = 6 }, { rock = 7 } },
    { 'barngableb', 'Barn Roof Gable (other half)', 'roof', { wood = 5, nails = 2 }, { hwood = 6 }, { rock = 7 } },
    { 'barnroofup', 'Barn Roof Upper Slope (wide barns: two meet in a peak)', 'roof', { wood = 8, nails = 3 }, { hwood = 8 }, { rock = 8 } },
    { 'barngableup', 'Barn Roof Upper Gable (half)', 'roof', { wood = 6, nails = 2 }, { hwood = 7 }, { rock = 8 } },
    { 'barngableupb', 'Barn Roof Upper Gable (other half)', 'roof', { wood = 6, nails = 2 }, { hwood = 7 }, { rock = 8 } },
    { 'barnroofmid', 'Barn Roof Middle (wide barns: between the two sides)', 'roof', { wood = 8, nails = 3 }, { hwood = 8 }, { rock = 8 } },
    { 'barngablemid', 'Barn Roof Gable Middle (wide barns)', 'roof', { wood = 7, nails = 2 }, { hwood = 8 }, { rock = 9 } },
}
Config.Pieces, Config.Upgrades = {}, {}
local P, U = Config.Pieces, Config.Upgrades
for i, t in ipairs(tiers) do
    local key, label, cat = t[1], t[2], t[3]
    P[key] = { label = label, model = 'sbst_' .. key .. '_plank', category = cat, cost = t[4], health = Config.TierHealth.plank, material = 'wood', order = i }
    P[key .. '_log'] = { label = 'Log ' .. label, model = 'sbst_' .. key .. '_log', category = cat, cost = t[5], health = Config.TierHealth.log, material = 'log', family = key, hidden = true }
    P[key .. '_stone'] = { label = 'Stone ' .. label, model = 'sbst_' .. key .. '_stone', category = cat, cost = t[6], health = Config.TierHealth.stone, material = 'stone', family = key, hidden = true }
    U[key], U[key .. '_log'] = { next = key .. '_log', cost = t[5] }, { next = key .. '_stone', cost = t[6] }
end
-- staircases with a landing come left- and right-handed: one entry in the book, Q swaps while placing
for _, s in ipairs({ 'stairsu', 'stairsl' }) do
    P[s].mirror, P[s .. 'b'].mirror, P[s .. 'b'].unlisted = s .. 'b', s, true
    for _, k in ipairs({ s, s .. 'b' }) do for _, t in ipairs({ '', '_log', '_stone' }) do P[k .. t].family = 'stairs' end end
end
for k, f in pairs({ shopwindow = 'wall', openframe = 'wall', gablewin = 'gableriser', gableloft = 'gableriser' }) do
    for _, t in ipairs({ '', '_log', '_stone' }) do P[k .. t].family = f end
end
P.hatch.ladder, P.hatch_log.ladder, P.hatch_stone.ladder = true, true, true
for _, t in ipairs({ '', '_log', '_stone' }) do P['loftstairs' .. t].family = 'hatch' end      -- snaps like a floor

P.claimflag = { label = 'Claim Flag', model = 'sbst_claimflag', category = 'flag', cost = { wood = 10, cloth = 1 }, health = 500, material = 'wood', order = 1 }
P.adminflag = { label = 'Admin Claim Flag (no upkeep)', model = 'sbst_claimflag', category = 'flag', cost = {}, health = 5000, material = 'wood', adminOnly = true, infinite = true, order = 2 }

-- doors: openAngle = swing, slide = metres sideways, reach = how far the key works from
P.door = { label = 'Plank Door', model = 'sbst_door_plank', category = 'door', cost = { wood = 6, nails = 2 }, health = 600, material = 'wood', openAngle = 100.0, order = 1 }
P.door_iron = { label = 'Iron-Bound Door', model = 'sbst_door_iron', category = 'door', cost = { iron = 6 }, health = 1500, material = 'stone', family = 'door', openAngle = 100.0, hidden = true }
U.door = { next = 'door_iron', cost = { iron = 6 } }
P.barndoor = { label = 'Sliding Barn Door', model = 'sbst_barndoor', category = 'door', cost = { wood = 12, nails = 4, iron = 1 }, health = 900, material = 'wood', slide = 3.45, reach = 4.0, order = 2 }
P.gatedoor = { label = 'Stockade Gate', model = 'sbst_gatedoor', category = 'door', cost = { hwood = 10, iron = 2 }, health = 2000, material = 'log', openAngle = 100.0, reach = 6.0, order = 3 }
P.sash = { label = 'Window Sash', model = 'sbst_sash', category = 'door', fixed = true, cost = { wood = 2, nails = 1 }, health = 200, material = 'wood', order = 4 }
P.bars = { label = 'Window Bars', model = 'sbst_bars', category = 'door', fixed = true, cost = { iron = 3 }, health = 1200, material = 'stone', order = 5 }

P.palisade = { label = 'Stockade Wall', model = 'sbst_palisade', category = 'defense', cost = { hwood = 8 }, health = 2000, material = 'log', order = 1 }
P.gateframe = { label = 'Stockade Gateway', model = 'sbst_gateframe', category = 'defense', cost = { hwood = 10 }, health = 3000, material = 'log', order = 2 }
P.railfence = { label = 'Rail Fence', model = 'sbst_railfence', category = 'defense', cost = { wood = 3 }, health = 250, material = 'wood', order = 3 }

-- storage and furnishings use the game's own props. altModels: tried in turn
-- when the game does not have `model`.
P.chest = { label = 'Small Trunk', model = 'p_trunk01x', altModels = { 'p_footlocker01x', 'p_chest02x' }, category = 'stash', cost = { wood = 6, nails = 2 }, health = 400, material = 'wood', slots = 200, order = 1 }
P.bigchest = { label = 'Steamer Trunk', model = 'p_steamer_trunk_001', altModels = { 'p_chest02x', 'p_trunk01x' }, category = 'stash', cost = { wood = 12, hwood = 4, iron = 2 }, health = 600, material = 'wood', slots = 600, order = 2 }
P.gunrack = { label = 'Gun Rack', model = 'p_gunrack01x', altModels = { 'p_footlocker01x', 'p_chest02x' }, category = 'stash', cost = { hwood = 6, iron = 2 }, health = 400, material = 'wood', slots = 60, weapons = true, order = 3 }

P.bedroll = { label = 'Bedroll', model = 'p_bedrollopen01x', category = 'bedroom', cost = { cloth = 2, fibers = 2 }, health = 150, material = 'wood', bed = { tickSeconds = 10, health = 4 }, use = 'bed', order = 99, unlisted = true }
P.table = { label = 'Table', model = 'p_table48x', category = 'kitchen', cost = { wood = 4, nails = 1 }, health = 200, material = 'wood', order = 4 }
P.bench = { label = 'Bench', model = 'p_bench03x', category = 'living', cost = { wood = 3, nails = 1 }, health = 200, material = 'wood', use = 'seat', order = 6 }
P.stove = { label = 'Stove', model = 'p_stove01x', category = 'kitchen', cost = { iron = 6 }, health = 400, material = 'wood', order = 1 }
P.lantern = { label = 'Lantern', model = 'p_lantern05x', category = 'lights', cost = { iron = 1 }, health = 100, material = 'wood', light = { up = 0.25, range = 9.0, power = 12.0, color = { 255, 178, 92 } }, order = 20 }
P.torch = { label = 'Torch', model = 'p_torch01x', category = 'lights', cost = { wood = 1, cloth = 1 }, health = 100, material = 'wood', light = { up = 1.0, range = 12.0, power = 16.0, color = { 255, 150, 70 } }, order = 23 }
P.barrel = { label = 'Barrel', model = 'p_barrel05b', category = 'kitchen', cost = { wood = 3 }, health = 150, material = 'wood', order = 7 }
P.crate = { label = 'Crate', model = 'p_crate03x', category = 'kitchen', cost = { wood = 3, nails = 1 }, health = 150, material = 'wood', order = 8 }
P.woodpile = { label = 'Woodpile', model = 'p_woodpile01x', category = 'ranch', cost = { wood = 5 }, health = 200, material = 'wood', order = 24 }
P.hitch = { label = 'Hitching Post', model = 'p_hitchingpost05x', category = 'ranch', cost = { wood = 4 }, health = 250, material = 'wood', order = 5 }

-- porches: a half-square deck along a foundation, corners to carry it round the house, roof and railings
P.porch = { label = 'Porch Floor', model = 'sbst_porch', category = 'porch', cost = { wood = 5, nails = 2 }, health = 500, material = 'wood', order = 1 }
P.porchcorner = { label = 'Porch Floor Corner', model = 'sbst_porchcorner', category = 'porch', cost = { wood = 3, nails = 1 }, health = 500, material = 'wood', order = 2 }
P.porchroof = { label = 'Porch Roof (lean-to)', model = 'sbst_porchroof', category = 'porch', cost = { wood = 7, nails = 3 }, health = 500, material = 'wood', order = 3 }
P.porchroofcorner = { label = 'Porch Roof Corner', model = 'sbst_porchroofcorner', category = 'porch', cost = { wood = 5, nails = 2 }, health = 500, material = 'wood', order = 4 }
P.porchrail = { label = 'Railing', model = 'sbst_porchrail', category = 'porch', cost = { wood = 3, nails = 1 }, health = 500, material = 'wood', order = 5 }
P.railgap = { label = 'Railing with Opening', model = 'sbst_railgap', category = 'porch', cost = { wood = 3, nails = 1 }, health = 500, material = 'wood', order = 6 }
P.railend = { label = 'Short Railing (porch ends)', model = 'sbst_railend', category = 'porch', cost = { wood = 2, nails = 1 }, health = 500, material = 'wood', order = 7 }
P.post = { label = 'Support Post', model = 'sbst_post', category = 'porch', cost = { wood = 2, nails = 1 }, health = 500, material = 'wood', order = 8 }
P.rocker = { label = 'Rocking Chair', model = 'p_chairrocking02x', altModels = { 'p_chairrocking03x', 'p_chairrocking04x' }, category = 'porch', cost = { wood = 4, nails = 1 }, health = 200, material = 'wood', use = 'seat', order = 9 }

-- ranch and barn
P.stall = { label = 'Horse Stall Side', model = 'sbst_stall', category = 'ranch', cost = { wood = 4, nails = 1 }, health = 500, material = 'wood', family = 'halfwall', order = 1 }
P.stallfront = { label = 'Horse Stall Front', model = 'sbst_stallfront', category = 'ranch', cost = { wood = 4, nails = 1 }, health = 500, material = 'wood', order = 2 }
P.halfdoor = { label = 'Half Door (stalls and railings)', model = 'sbst_halfdoor', category = 'ranch', cost = { wood = 3, nails = 2 }, health = 500, material = 'wood', openAngle = 100.0, order = 3 }
P.barnramp = { label = 'Barn Ramp', model = 'sbst_barnramp', category = 'ranch', cost = { wood = 8, nails = 3 }, health = 500, material = 'wood', order = 4 }
P.haybale = { label = 'Hay Bale', model = 'p_haybale01x', altModels = { 'p_haybale03x' }, category = 'ranch', cost = { fibers = 3 }, health = 200, material = 'wood', order = 10 }
P.haystack = { label = 'Stack of Hay Bales', model = 'p_haybalestack01x', altModels = { 'p_haybalestack02x' }, category = 'ranch', cost = { fibers = 10 }, health = 200, material = 'wood', order = 11 }
P.haypile = { label = 'Hay Pile', model = 'p_haypile01x', altModels = { 'p_haypile02x' }, category = 'ranch', cost = { fibers = 2 }, health = 200, material = 'wood', order = 12 }
P.watertrough = { label = 'Water Trough', model = 'p_watertrough01x', altModels = { 'p_watertrough02x' }, category = 'ranch', cost = { wood = 6, nails = 2 }, health = 200, material = 'wood', order = 13 }
P.feedtrough = { label = 'Feed Trough', model = 'p_feedtrough01x', altModels = { 'p_feedtroughsml01x' }, category = 'ranch', cost = { wood = 5, nails = 2 }, health = 200, material = 'wood', order = 14 }
P.saddle = { label = 'Saddle', model = 'p_horsesaddle01x', altModels = { 'p_cs_saddle01x' }, category = 'ranch', cost = { cloth = 2, iron = 1 }, health = 200, material = 'wood', order = 15 }
P.coop = { label = 'Chicken Coop', model = 'sbst_coop', category = 'ranch', cost = { wood = 10, nails = 4 }, health = 200, material = 'wood', order = 16 }
P.anvil = { label = 'Anvil', model = 'p_anvil01x', category = 'ranch', cost = { iron = 8 }, health = 200, material = 'wood', order = 17 }
P.sawhorse = { label = 'Sawhorse', model = 'p_sawhorse01x', altModels = { 'p_sawhorse02x' }, category = 'ranch', cost = { wood = 3, nails = 1 }, health = 200, material = 'wood', order = 18 }
P.wagonwheel = { label = 'Wagon Wheel', model = 'p_wagonwheel01', altModels = { 'p_cs_wagonwheel01x' }, category = 'ranch', cost = { wood = 3, iron = 1 }, health = 200, material = 'wood', order = 19 }
P.milkcan = { label = 'Milk Can', model = 'p_milkcan01x', altModels = { 'p_milkcan03x' }, category = 'ranch', cost = { iron = 1 }, health = 200, material = 'wood', order = 20 }
P.feedsacks = { label = 'Feed Bags', model = 'p_feedbags01x', altModels = { 'p_feedbag01x' }, category = 'ranch', cost = { cloth = 2 }, health = 200, material = 'wood', order = 21 }
P.scarecrow = { label = 'Scarecrow', model = 'p_scarecrow01x', altModels = { 'p_scarecrow03x' }, category = 'ranch', cost = { wood = 2, cloth = 2 }, health = 200, material = 'wood', order = 22 }
P.outhouse = { label = 'Outhouse', model = 'p_outhouse01x', altModels = { 'p_outhouse02x' }, category = 'ranch', cost = { wood = 15, nails = 5 }, health = 200, material = 'wood', order = 23 }

-- stone chimney: stands against the outside of a wall; stack middles to clear the roof, then the top
P.chimney = { label = 'Chimney (base)', model = 'sbst_chimney', category = 'structure', cost = { rock = 12 }, health = 1500, material = 'stone', order = 30 }
P.chimneymid = { label = 'Chimney (middle)', model = 'sbst_chimneymid', category = 'structure', cost = { rock = 10 }, health = 1500, material = 'stone', order = 31 }
P.chimneytop = { label = 'Chimney (top)', model = 'sbst_chimneytop', category = 'structure', cost = { rock = 8, iron = 1 }, health = 1500, material = 'stone', order = 32 }

-- fences and gates of a ranch
P.picket = { label = 'Picket Fence', model = 'sbst_picket', category = 'defense', cost = { wood = 4, nails = 2 }, health = 250, material = 'wood', order = 4 }
P.ranchentry = { label = 'Ranch Gateway', model = 'sbst_ranchentry', category = 'defense', cost = { wood = 8, nails = 2 }, health = 500, material = 'wood', order = 5 }
P.gateposts = { label = 'Gate Posts', model = 'sbst_gateposts', category = 'defense', cost = { wood = 3 }, health = 500, material = 'wood', order = 6 }
P.railgate = { label = 'Ranch Gate', model = 'sbst_railgate', category = 'defense', cost = { wood = 6, nails = 2 }, health = 500, material = 'wood', openAngle = 100.0, reach = 6.0, order = 7 }

-- more comforts for the house
P.bed = { label = 'Double Bed', model = 'p_bed20madex', altModels = { 'p_cs_bed20madex', 'p_bed03x' }, category = 'bedroom', cost = { wood = 8, cloth = 4, nails = 2 }, health = 200, material = 'wood', use = 'bed', bed = { tickSeconds = 10, health = 6 }, order = 1 }
P.armchair = { label = 'Armchair', model = 'p_armchair01x', altModels = { 'p_oldarmchair01x' }, category = 'living', cost = { wood = 4, cloth = 2 }, health = 200, material = 'wood', use = 'seat', order = 3 }
P.sofa = { label = 'Couch', model = 'p_couch01x', altModels = { 'p_couch02x' }, category = 'living', cost = { wood = 6, cloth = 4 }, health = 200, material = 'wood', use = 'seat', order = 1 }
P.chair = { label = 'Chair', model = 'p_chair02x', altModels = { 'p_chair04x' }, category = 'living', cost = { wood = 2, nails = 1 }, health = 200, material = 'wood', use = 'seat', order = 5 }
P.rug = { label = 'Rug (first pattern)', model = 'p_ambfloorrug01x', altModels = { 'p_ambfloorrug02x' }, category = 'living', cost = { cloth = 4 }, health = 200, material = 'wood', order = 8 }
P.bookcase = { label = 'Bookcase', model = 'p_bookcase01x', altModels = { 'p_bookcase03x' }, category = 'living', cost = { wood = 8, nails = 2 }, health = 200, material = 'wood', order = 12 }
P.dresser = { label = 'Dresser', model = 'p_dresser01x', altModels = { 'p_dresser03x' }, category = 'bedroom', cost = { wood = 8, nails = 2 }, health = 200, material = 'wood', order = 6 }
P.cupboard = { label = 'Cupboard', model = 'p_cupboard01x', altModels = { 'p_cupboard02x' }, category = 'kitchen', cost = { wood = 8, nails = 2 }, health = 200, material = 'wood', order = 5 }
P.nightstand = { label = 'Nightstand', model = 'p_nightstand03x', altModels = { 'p_nightstand04x' }, category = 'bedroom', cost = { wood = 4, nails = 1 }, health = 200, material = 'wood', order = 5 }
P.desk = { label = 'Desk', model = 'p_desk01x', altModels = { 'p_desk03x' }, category = 'living', cost = { wood = 6, nails = 2 }, health = 200, material = 'wood', order = 13 }
P.piano = { label = 'Piano', model = 'p_piano02x', altModels = { 'p_piano03x' }, category = 'living', cost = { hwood = 20, iron = 5 }, health = 200, material = 'wood', use = 'piano', order = 14 }
P.washtub = { label = 'Washtub', model = 'p_washtub01x', altModels = { 'p_washtub02x' }, category = 'washroom', cost = { iron = 3 }, health = 200, material = 'wood', use = 'wash', order = 4 }
P.butterchurn = { label = 'Butter Churn', model = 'p_butterchurn01x', altModels = { 'p_cs_churn01x' }, category = 'kitchen', cost = { wood = 3, iron = 1 }, health = 200, material = 'wood', order = 6 }
P.antlers = { label = 'Antlers', model = 'p_antlers01x', altModels = { 'p_antler01x' }, category = 'walls', cost = { wood = 1, nails = 1 }, health = 200, material = 'wood', hang = 'wall', order = 2 }

-- a home to live in: beds to sleep in, seats to sit on, sinks and a bath to wash in
P.bedsingle = { label = 'Single Bed', model = 'p_bed17x', altModels = { 'p_bed14x', 'p_bed21x' }, category = 'bedroom', cost = { wood = 6, cloth = 3, nails = 2 }, health = 200, material = 'wood', use = 'bed', bed = { tickSeconds = 10, health = 6 }, order = 2 }
P.bedfancy = { label = 'Fine Bed', model = 'p_bed12x', altModels = { 'p_bed13x', 'p_bed22x' }, category = 'bedroom', cost = { hwood = 8, cloth = 6, nails = 3 }, health = 200, material = 'wood', use = 'bed', bed = { tickSeconds = 10, health = 6 }, order = 3 }
P.cot = { label = 'Cot', model = 'p_cot01x', category = 'bedroom', cost = { wood = 3, cloth = 2 }, health = 200, material = 'wood', use = 'bed', bed = { tickSeconds = 10, health = 6 }, order = 4 }
P.vanity = { label = 'Vanity', model = 'p_vanity01x', altModels = { 'p_vanity02x' }, category = 'bedroom', cost = { wood = 8, nails = 2 }, health = 200, material = 'wood', order = 7 }
P.wardrobe = { label = 'Wardrobe', model = 'p_armoireregal01', category = 'stash', cost = { wood = 14, nails = 4 }, health = 200, material = 'wood', slots = 5000, order = 4 }
P.settee = { label = 'Settee', model = 'p_settee01x', altModels = { 'p_settee04x' }, category = 'living', cost = { wood = 6, cloth = 4 }, health = 200, material = 'wood', use = 'seat', order = 2 }
P.comfychair = { label = 'Comfortable Chair', model = 'p_chaircomfy01x', altModels = { 'p_chaircomfy03x' }, category = 'living', cost = { wood = 4, cloth = 2 }, health = 200, material = 'wood', use = 'seat', order = 4 }
P.stool = { label = 'Stool', model = 'p_stool01x', altModels = { 'p_stool02x' }, category = 'living', cost = { wood = 2, nails = 1 }, health = 200, material = 'wood', use = 'seat', order = 7 }
P.rug2 = { label = 'Rug (second pattern)', model = 'p_ambfloorrug03x', altModels = { 'p_ambfloorrug04x' }, category = 'living', cost = { cloth = 4 }, health = 200, material = 'wood', order = 9 }
P.rug3 = { label = 'Rug (third pattern)', model = 'p_ambfloorrug05x', altModels = { 'p_ambfloorrug06x' }, category = 'living', cost = { cloth = 4 }, health = 200, material = 'wood', order = 10 }
P.rug4 = { label = 'Rug (fourth pattern)', model = 'p_ambfloorrug07x', altModels = { 'p_ambfloorrug08x' }, category = 'living', cost = { cloth = 4 }, health = 200, material = 'wood', order = 11 }
P.phonograph = { label = 'Phonograph', model = 'p_phonograph01x', category = 'living', cost = { wood = 4, iron = 3 }, health = 200, material = 'wood', order = 15 }
P.sink = { label = 'Kitchen Sink', model = 'p_sink02x', altModels = { 'p_sink04x' }, category = 'kitchen', cost = { wood = 6, iron = 4 }, health = 200, material = 'wood', use = 'wash', order = 2 }
P.sink2 = { label = 'Kitchen Sink (another kind)', model = 'p_sink03x', altModels = { 'p_cs_sink03x' }, category = 'kitchen', cost = { wood = 6, iron = 4 }, health = 200, material = 'wood', use = 'wash', order = 3 }
P.washstand = { label = 'Washstand', model = 'sbst_washstand', category = 'washroom', cost = { wood = 5, iron = 2 }, health = 200, material = 'wood', use = 'wash', order = 1 }
P.bathtub = { label = 'Bathtub', model = 'p_bath03x', category = 'washroom', cost = { iron = 10, wood = 4 }, health = 200, material = 'wood', use = 'bath', water = 'sbst_bathwater', order = 2 }
P.waterpump = { label = 'Water Pump', model = 'p_waterpump01x', altModels = { 'p_wellpumpnbx01x' }, category = 'washroom', cost = { iron = 8 }, health = 200, material = 'wood', use = 'wash', order = 3 }
P.commode = { label = 'Commode', model = 'p_toiletchair01x', category = 'washroom', cost = { wood = 5, nails = 2 }, health = 200, material = 'wood', use = 'seat', order = 5 }
P.candle = { label = 'Candlestick', model = 'p_candlestick01x', altModels = { 'p_candlestick02x' }, category = 'lights', cost = { iron = 1, cloth = 1 }, health = 200, material = 'wood', light = { up = .35, range = 5.0, power = 7.0, color = { 255, 178, 92 } }, order = 21 }
P.lamp = { label = 'Table Lamp', model = 'p_lampcandle02x', altModels = { 'p_candlelamp01x' }, category = 'lights', cost = { iron = 2 }, health = 200, material = 'wood', light = { up = .4, range = 8.0, power = 11.0, color = { 255, 178, 92 } }, order = 22 }
P.mirror = { label = 'Mirror', model = 'sbst_mirror', category = 'walls', cost = { wood = 2, iron = 2 }, health = 200, material = 'wood', hang = 'wall', order = 20 }
P.picture = { label = 'Painting (large)', model = 'p_painting02x', altModels = { 'p_paintings01x' }, category = 'walls', cost = { wood = 2, cloth = 1 }, health = 200, material = 'wood', hang = 'wall', order = 10 }
P.clock = { label = 'Clock', model = 'p_clock06x', altModels = { 'p_clock09x' }, category = 'decor', cost = { wood = 3, iron = 2 }, health = 200, material = 'wood', order = 7 }
-- curtains: one entry in the book, the window looked at decides which of the three it is (Rules.windowOf)
P.curtain = { label = 'Curtains', model = 'sbst_curtain', category = 'walls', cost = { cloth = 3 }, health = 200, material = 'wood', order = 22 }
P.curtainwide = { label = 'Curtains', model = 'sbst_curtainwide', category = 'walls', cost = { cloth = 3 }, health = 200, material = 'wood', family = 'curtain', unlisted = true, order = 22 }
P.curtainattic = { label = 'Curtains', model = 'sbst_curtainattic', category = 'walls', cost = { cloth = 3 }, health = 200, material = 'wood', family = 'curtain', unlisted = true, order = 22 }

-- on the walls: hang = 'wall' lies flat against the wall looked at, 'ceiling' hangs from above
P.mountdeer = { label = 'Deer Mount', model = 'p_taxidermydeer01x', altModels = { 'p_taxideerset01x' }, category = 'walls', cost = { wood = 2, cloth = 1, nails = 1 }, health = 200, material = 'wood', hang = 'wall', order = 1 }
P.antlersmoose = { label = 'Mounted Moose Antlers', model = 's_mountedmooseantlers01x', altModels = { 'p_mooseantler01x' }, category = 'walls', cost = { wood = 2, nails = 1 }, health = 200, material = 'wood', hang = 'wall', order = 3 }
P.antlerselk = { label = 'Elk Antlers', model = 'p_elk_horn01x', altModels = { 'p_elk_horn02x' }, category = 'walls', cost = { wood = 2, nails = 1 }, health = 200, material = 'wood', hang = 'wall', order = 4 }
P.skulldeer = { label = 'Deer Skull', model = 'p_skulldeer01x', altModels = { 's_buckskull01x' }, category = 'walls', cost = { wood = 1, nails = 1 }, health = 200, material = 'wood', hang = 'wall', order = 5 }
P.skullcattle = { label = 'Cattle Skull', model = 'p_skullcattle02x', altModels = { 'p_skullcattle03x' }, category = 'walls', cost = { wood = 1, nails = 1 }, health = 200, material = 'wood', hang = 'wall', order = 6 }
P.skullram = { label = 'Ram Skull', model = 'p_skullram01x', altModels = { 'p_skullram02x' }, category = 'walls', cost = { wood = 1, nails = 1 }, health = 200, material = 'wood', hang = 'wall', order = 7 }
P.skullmoose = { label = 'Moose Skull', model = 'p_skullmoose01x', altModels = { 'p_skullelk01x' }, category = 'walls', cost = { wood = 1, nails = 1 }, health = 200, material = 'wood', hang = 'wall', order = 8 }
P.horseshoe = { label = 'Horseshoe', model = 'p_horseshoe01x', altModels = { 's_oldhorseshoe01x' }, category = 'walls', cost = { iron = 1 }, health = 200, material = 'wood', hang = 'wall', order = 9 }
P.frame1 = { label = 'Painting: Mountain Lake', model = 'sbst_frame1', category = 'walls', cost = { wood = 2, cloth = 1 }, health = 200, material = 'wood', hang = 'wall', order = 11 }
P.frame2 = { label = 'Painting: Riders', model = 'sbst_frame2', category = 'walls', cost = { wood = 2, cloth = 1 }, health = 200, material = 'wood', hang = 'wall', order = 12 }
P.frame3 = { label = 'Painting: Canyon Falls', model = 'sbst_frame3', category = 'walls', cost = { wood = 2, cloth = 1 }, health = 200, material = 'wood', hang = 'wall', order = 13 }
P.frame4 = { label = 'Painting: Bronc Rider', model = 'sbst_frame4', category = 'walls', cost = { wood = 2, cloth = 1 }, health = 200, material = 'wood', hang = 'wall', order = 14 }
P.frame5 = { label = 'Painting: Saloon Shootout', model = 'sbst_frame5', category = 'walls', cost = { wood = 2, cloth = 1 }, health = 200, material = 'wood', hang = 'wall', order = 15 }
P.frame6 = { label = 'Painting: Wild Turkeys', model = 'sbst_frame6', category = 'walls', cost = { wood = 2, cloth = 1 }, health = 200, material = 'wood', hang = 'wall', order = 16 }
P.wallmap = { label = 'Wall Map', model = 'sbst_wallmap', category = 'walls', cost = { cloth = 1, nails = 1 }, health = 200, material = 'wood', hang = 'wall', order = 17 }
P.plaque = { label = 'Wall Plaque', model = 'p_wallplaque01x', altModels = { 's_wallplaque02x' }, category = 'walls', cost = { wood = 2 }, health = 200, material = 'wood', hang = 'wall', order = 18 }
P.wreath = { label = 'Wreath', model = 'p_wreath01x', category = 'walls', cost = { fibers = 4 }, health = 200, material = 'wood', hang = 'wall', order = 19 }
P.wallclock = { label = 'Wall Clock', model = 'p_wallclocklrg01x', altModels = { 'p_regulatorclock02x' }, category = 'walls', cost = { wood = 3, iron = 2 }, health = 200, material = 'wood', hang = 'wall', order = 21 }
P.wallshelf = { label = 'Wall Shelf', model = 'p_shelfwall01x', altModels = { 'p_shelfwall02x' }, category = 'walls', cost = { wood = 3, nails = 1 }, health = 200, material = 'wood', hang = 'wall', stand = false, order = 23 }
P.coathooks = { label = 'Coat Hooks', model = 'p_clothinghook01x', altModels = { 'p_hookwall01x' }, category = 'walls', cost = { wood = 1, iron = 1 }, health = 200, material = 'wood', hang = 'wall', order = 24 }
P.walllamp = { label = 'Wall Lamp', model = 'p_lampwall01x', altModels = { 'p_lampwall02x' }, category = 'lights', cost = { iron = 2 }, health = 200, material = 'wood', hang = 'wall', light = { up = 0.0, range = 9.0, power = 13.0, color = { 255, 178, 92 } }, order = 1 }
P.walllamp2 = { label = 'Wall Lamp (second kind)', model = 'p_lampwall05x', altModels = { 'p_lampwall06x' }, category = 'lights', cost = { iron = 2 }, health = 200, material = 'wood', hang = 'wall', light = { up = 0.0, range = 9.0, power = 13.0, color = { 255, 178, 92 } }, order = 2 }
P.walllamp3 = { label = 'Wall Lamp (third kind)', model = 'p_lampwall09x', altModels = { 'p_lampwall10x' }, category = 'lights', cost = { iron = 2 }, health = 200, material = 'wood', hang = 'wall', light = { up = 0.0, range = 9.0, power = 13.0, color = { 255, 178, 92 } }, order = 3 }
P.oilwall = { label = 'Kerosene Wall Lamp', model = 'p_kerosenewalllamp01x', altModels = { 'p_lampwall03x' }, category = 'lights', cost = { iron = 2 }, health = 200, material = 'wood', hang = 'wall', light = { up = 0.0, range = 9.0, power = 13.0, color = { 255, 178, 92 } }, order = 4 }
P.sconce = { label = 'Wall Sconce', model = 'p_sconcelight01x', altModels = { 'p_dblsconcelight01x' }, category = 'lights', cost = { iron = 2 }, health = 200, material = 'wood', hang = 'wall', light = { up = 0.0, range = 9.0, power = 13.0, color = { 255, 178, 92 } }, order = 5 }
P.hanglamp = { label = 'Hanging Lamp', model = 'p_lamphanging02x', altModels = { 'p_lamphanging03x' }, category = 'lights', cost = { iron = 2 }, health = 200, material = 'wood', hang = 'ceiling', light = { up = 0.0, range = 11.0, power = 15.0, color = { 255, 178, 92 } }, order = 10 }
P.antlerlight = { label = 'Antler Chandelier', model = 'p_deerantchandelier01x', category = 'lights', cost = { wood = 4, iron = 2 }, health = 200, material = 'wood', hang = 'ceiling', light = { up = 0.0, range = 13.0, power = 18.0, color = { 255, 178, 92 } }, order = 11 }
P.chandelier = { label = 'Chandelier', model = 'p_chandelier01x', altModels = { 'p_chandelier07x' }, category = 'lights', cost = { iron = 6 }, health = 200, material = 'wood', hang = 'ceiling', light = { up = 0.0, range = 13.0, power = 18.0, color = { 255, 178, 92 } }, order = 12 }
P.hawk = { label = 'Stuffed Hawk', model = 'p_taxidermyhawk01x', altModels = { 'p_taxidermyhawk02x' }, category = 'decor', cost = { wood = 1, cloth = 1 }, health = 200, material = 'wood', order = 10 }
P.owl = { label = 'Stuffed Owl', model = 'p_taxidermyowl01x', category = 'decor', cost = { wood = 1, cloth = 1 }, health = 200, material = 'wood', order = 11 }
P.coyote = { label = 'Stuffed Coyote', model = 'p_taxidermycoyote01x', altModels = { 'p_taxidermycoyote02x' }, category = 'decor', cost = { wood = 2, cloth = 2 }, health = 200, material = 'wood', order = 12 }
P.bearrug = { label = 'Bearskin Rug', model = 'p_bearskin01x', category = 'living', cost = { cloth = 6 }, health = 200, material = 'wood', order = 11 }
P.coatrack = { label = 'Coat Rack', model = 'p_coatrack01x', altModels = { 'p_coatrack02x' }, category = 'decor', cost = { wood = 3 }, health = 200, material = 'wood', order = 13 }
for key, p in pairs(P) do p.key = key end

-- Travel post: one per claim, on claimed land. Once it stands, anyone allowed on the claim can type /gohome.
-- price = cash on top of the materials. Taking it down gives back materials only, never the cash.
P.travelpost = { label = 'Travel Post ($500 + materials, lets you /gohome)', model = 'p_roadsign06x', altModels = { 'p_sign01x', 'p_hitchingpost01x' }, category = 'travel',
    cost = { hwood = 25, rock = 25, iron = 10 }, price = 500, health = 1500, material = 'wood', travel = true, order = 1 }
Config.Travel = {
    gold = 1,           -- each /gohome costs 1 gold bar...
    cash = 150,         -- ...or $150 if you have no gold
    holdSeconds = 10,   -- stand still this long first (no escaping a fight)
    cooldown = 120,     -- seconds between trips
}

-- Ready-made livestock pens: placed in one go as rail fences with a gate in the middle of the front.
-- w, d: how many 4 m fences wide (an odd number, for the gate) and deep. The cost is that of its parts.
for i, k in ipairs({ { 'pen_small', 'Small Livestock Pen', 3, 2 }, { 'pen_medium', 'Medium Livestock Pen', 5, 3 }, { 'pen_big', 'Big Livestock Pen', 7, 5 } }) do
    local cost = {}
    local function part(key, n) for item, c in pairs(P[key].cost) do cost[item] = (cost[item] or 0) + c * n end end
    part('railfence', (k[3] + k[4]) * 2 - 1); part('gateposts', 1); part('railgate', 1)
    P[k[1]] = { key = k[1], label = ('%s (%d x %d m, with gate)'):format(k[2], k[3] * 4, k[4] * 4), model = 'sbst_railfence', picture = 'sbst_' .. k[1], category = 'ranch',
        cost = cost, health = 250, material = 'wood', pen = { w = k[3], d = k[4] }, order = i - 10 }
end
