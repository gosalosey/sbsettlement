# Settlement Builder for VORP (RedM)

Let your players claim a piece of land and build on it, piece by piece: cabins, two-storey houses, farmhouses with porches, big barns, fenced pens, and the furniture to go inside.

![A barn built by a player, in the game](docs/barn_ingame.jpg)
*In the game: a barn a player built from these pieces.*

## What players get

- **A building book with 164 pieces**, sorted into tabs. See [every piece with its picture and cost](docs/PIECES.md).
- **Pieces that snap together.** Walls snap to foundations, roofs to walls, doors into doorways.
- **Their own land.** A claim flag claims 40 metres around it. The owner chooses who else may build there and use the doors and storage.
- **Three building materials.** Planks can be rebuilt as logs, then stone.
- **Homes that can be used.** Doors and gates open, wardrobes and trunks store items, beds, chairs and baths work.
- **Barns and ranches.** Barn roofs, sliding barn doors, horse stalls, lofts, and ready-made livestock pens in three sizes with a working gate.
- **Travel home.** A travel post on your claim lets you type `/gohome`, for a price.
- **Raiding, only for those who want it.** It is off for every settlement until its owner joins in.

Everything is saved in the database and comes back after a restart.

### The building book

![The Building tab of the book](docs/book_structure.jpg)
![The Ranch and Barn tab of the book](docs/book_ranch.jpg)

### What can be built

These are previews of the models, not screenshots from the game.

| | |
|---|---|
| ![Farmhouse](docs/farmhouse.jpg) Farmhouse with a wraparound porch and chimney | ![Stable](docs/stable.jpg) Open-sided stable |
| ![Two storeys](docs/two_storey.jpg) Two-storey house with a stockade | ![Cabins](docs/cabins.jpg) Cabins in planks, logs and stone |
| ![Inside](docs/inside.jpg) Inside, with stairs | ![Ranch](docs/ranch.jpg) Ranch with a gateway and fences |
| ![Pen](docs/pen.jpg) Ready-made livestock pen | ![Roofs](docs/roofs.jpg) Roof shapes and shop fronts |

## How players use it

1. Use **Settler's Building Plans** from the satchel to open the book.
2. Place a **Claim Flag** (first tab) away from towns.
3. Pick a piece, look where it should go and press **E**. The keys are shown at the bottom of the screen.
4. Hold **Left ALT** and look at a piece to open, rebuild, mend, move or take it down.
5. Put soft wood, hard wood and rock in the flag's supplies. That is the upkeep; without it the buildings slowly fall apart.

| Key while building | Does |
|---|---|
| E | Build |
| Mouse wheel / R | Turn |
| Shift + wheel | Height |
| Arrow keys | Slide |
| Tab | Snapping on or off |
| G | Back to the book |
| Backspace | Done |

Some pieces also use Q, for example to switch sides. Without a claim, players can still build walls, fences and the like, but those disappear after 12 hours.

## Install

You need `vorp_core`, `vorp_inventory` and `oxmysql`.

1. Download this repository (**Code > Download ZIP**) and copy the folders `sb_settlement` and `sb_settlement_props` into your `resources` folder. Keep the folder names.
2. Run `install/items.sql` on your VORP database. Items you already have are not changed. If one of them is missing a label or use you want, edit it yourself.
3. Copy `install/settlement_plans.png` to `vorp_inventory/html/img/items/`.
4. Add these lines to `server.cfg`, **after** the VORP resources:
   ```
   ensure sb_settlement_props
   ensure sb_settlement
   ```
5. Restart the whole server. The building models do not load properly from a resource restart alone.
6. Sell `settlement_plans` in one of your shops, and make sure players can get soft wood (`wood`), hard wood (`hwood`), `nails`, `rock`, `iron` and `cloth`.

The database tables are made by themselves on the first start.

**Optional:**
- `vorp_metabolism`: drinking at a sink lowers thirst.
- A `lockpick` resource with the export `startLockpick(tries)`: needed to pick locks when raiding. Without it, picking always fails.

## Admin commands

For anyone with the `group.admin` ace, or the VORP group `admin`.

| Command | Does |
|---|---|
| `/adminsettle` | Build for free, anywhere. Type it again to turn it off |
| `/packbase` | Takes down the whole settlement you stand in. Chests must be empty. Asks you to confirm |
| `/wipesettlement [metres]` | Deletes everything around you **for good, chests and their contents too**. Asks you to confirm |

## Settings

Everything is in `sb_settlement/config.lua`, with a note beside each setting:

- `Config.Claim`: size of a claim, claims per player, pieces per claim (1000)
- `Config.Upkeep`: how much upkeep costs, or turn it off with `enabled = false`
- `Config.Raid`: raiding rules, or turn raiding off for everyone with `enabled = false`
- `Config.NoBuild`: towns where nobody can build
- `Config.Travel`: what `/gohome` costs
- `Config.Pieces`: the cost, health and storage size of every piece

## For other scripts

```lua
exports.sb_settlement:ClaimAt(coords)              -- { id, owner } or nil
exports.sb_settlement:ClaimAccess(source, coords)  -- claim id, if this player may use the land there
exports.sb_settlement:PieceNear(source, key, reach) -- id, owner of the nearest such piece the player may use
exports.sb_settlement:PenAt(coords)                -- the ready-made pen around a spot, or nil
```

## Good to know

- It was made on and for one VORP server. Try it on a test server first.
- The livestock pens and the rain fix (rain stops for a player standing under a roof) are new and have had little testing in the game.
- The pens are fences. Animals are not included; a livestock script can use `PenAt`.
- The menus are in English only.

## License

Free to download and use on your own server. You may change the settings in `config.lua`. Please do not change the rest, re-upload it or sell it; share the link to this page instead. The full terms are in [LICENSE](LICENSE).

## Credits

- Building models: made for this script. Wood, stone and metal textures are based on photos from [ambientCG](https://ambientcg.com) (CC0).
- Paintings and map: public domain, from Wikimedia Commons. Albert Bierstadt, Frederic Remington, Thomas Moran, Charles M. Russell, John James Audubon, Union Atlas Co.
- Seat and bed positions: from [redm-interactions](https://github.com/kibook/redm-interactions) by kibook.
- Furniture without its own picture uses props that are already in the game.
