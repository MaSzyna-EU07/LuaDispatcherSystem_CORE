# What is this

This is the code shared by the two parts of the Lua Dispatcher System for MaSzyna:

- the server (`LuaDispatcherSystem_Server`), which runs inside the simulator,
- the client (`LuaDispatcherSystem_Client`), the LOVE2D editor and previewer.

Both repositories include this one as a git submodule at `lua/core`. Change the shared code here, not in a copy.

# What is inside

| File | Contents |
| --- | --- |
| `class.lua` | Class implementation |
| `json.lua` | JSON encoder and decoder (keys are written in alphabetical order) |
| `utf8.lua` | The `utf8` library for LuaJIT, which the simulator embeds |
| `utils.lua` | General helpers; the part that lists files or reads the keyboard needs LOVE2D |
| `Time.lua`, `Utils/TimeUtils.lua` | Time of day |
| `Utils/DirUtils.lua` | The eight directions on a schematic |
| `Tile.lua`, `TileDatabase.lua` | A schematic tile and the tile catalogue |
| `Registry.lua` | A collection of the objects of one kind, keyed by their IDs, which `Objects` of each side keeps for each kind |
| `ObjectsBase.lua` | The tracks, switches, semaphores and blockades the shared code reaches through `_Obj`: `Objects` of each side derives from it |
| `TileGrid.lua` | The grid of tiles a schematic is made of, and the paths on it, found by its index: `Schematic` derives from it |
| `SchematicIndex.lua` | What is drawn on one schematic: its tracks, switches, semaphores, exits, stations and blockades, and the ways between its exits |
| `TrainWays.lua` | The ways of the trains through the map, through the stations of their timetables: where each train goes, and how far it has to go to a schematic |
| `MapIndex.lua` | What the indexes of all schematics tell together: the schematic of each station, the station of each track, the tracks which meet, the ends of the scenery, the stations and the halts on each schematic, and the stops which may come after each one |
| `Pathfinder/` | Route search on a schematic and the itineraries it produces, and the search of the ways of the trains through the schematics as a whole (`MapPathfinder.lua`) |
| `Trainset.lua` | A trainset as the scenery and the starter write it: its text read and written again, and its vehicles moved, turned, removed, copied and coupled |
| `VehicleCatalog.lua` | What the simulator knows about the vehicles, read from the definitions in its folder: their lengths, masses, speeds, loads, couplings, textures and pictures, and the part of a track a trainset stands on |
| `TrainGroups.lua` | The circulations a train is made of: the locomotive and the groups of cars, on which part of its way each is in it, their order, and changing it |
| `Heap.lua` | A binary heap (priority queue), used by the pathfinder |
| `Protocol.lua` | The protocols between the server and the client: the binary log file (header, version, opcodes, the parameters of each message, the encoding of the values) and the tokens of the text commands |
| `Testing/` | The test cases and their summary (`Test.lua`), and the runner of the test files of a repository and of CORE (`Runner.lua`) |
| `tests/` | The tests of the shared code, which both repositories run with their own (`luajit tests/run.lua`) |

# How to use it

Clone the server or the client together with its submodule:

```
git clone --recurse-submodules <repository>
```

In an existing clone:

```
git submodule update --init
```

The modules are loaded as `lua.core.<module>`, for example `require("lua.core.class")` or
`require("lua.core.Pathfinder.Pathfinder")`. The folder has to be at `lua/core`, counted from the directory Lua is started in,
because the files load each other by that path.

# What the host has to provide

The shared code loads its own modules, e.g. `utils.lua`, `Utils/TimeUtils.lua` and `Utils/DirUtils.lua`. The server and the client may keep
them as globals for their own code (`_Utils`, `_Time`, `_Dir`). Each of them defines these before the shared code runs:

- `_Log` with `write(text, severity, weight)`, e.g. `Utils/LogUtils.lua`, which writes to the log of the simulator through `_API` on the server,
  and only the errors to the console on the client.
- `_TileDB`, a `TileDatabase`.
- `_Obj`, an object derived from `ObjectsBase`: the tracks, switches, semaphores and blockades.
- On the client, `_Com` with `sendCommand(text)`, for the commands a tile sends.
- The object that owns the tiles (`Schematic`) derives from `TileGrid` and provides `findSchematic(shortcut)` and `getExitTile(exitID)`.

Some parts work on the server only, as they need what only the server has:

- `Itinerary:getProblems()`, `Itinerary:canBeDispatched()` and `Itinerary:dispatch()` use `_MapIndex` and `_ResolveSemaphore`.
  The server's `Objects` tells the train on a track (`ObjectsBase:getTrackTrain()`), so that the problems name it, and the closed
  line tracks (`ObjectsBase:isLineClosedFor()`).
- `ObjectsBase:getTrainHead()`, `ObjectsBase:getTrainTrackIDs()`, `ObjectsBase:isTrainElectric()` and `ObjectsBase:isLineClosedFor()` tell
  what only the server knows about the trains and the lines; on the client they tell nothing, so the ways of the trains (`TrainWays`,
  `MapPathfinder`) are found there as for a train which is nowhere to be found, is not electric and may go onto any line.
- `MapIndex:generateBlockadeEntries()` and `MapIndex:getBlockadeEntry()` need the blockades the server makes, and `MapIndex:hasSimCircuit()`,
  `MapIndex:findTracksWithoutSimCircuit()` and the length of a track from the simulator (`MapIndex:getTrackLength()`) need `_API`.
  The devices drawn on a schematic are registered by the server's `Objects` once the schematic has been indexed.

Some parts work on the client only, as they need what only the client has:

- `Tile:send*()` send the commands of the player through `_Com`. `Tile.size`, `Tile.offset` and `Tile:isDimmedBySwitch()` are for drawing.
- `utils.getDirListing()`, `utils.isShiftPressed()` and `utils.isCtrlPressed()` need LOVE2D.

## Credits
This repository contains code from external sources:
- Class implementation from https://github.com/bncastle/love2d-tutorial/blob/Episode4/class.lua (MIT license)
- JSON decoder/encoder implementation from https://github.com/rxi/json.lua (MIT license)
- UTF-8 library from https://github.com/meepen/Lua-5.1-UTF-8 (CC0-1.0 license)
