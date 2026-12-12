-- The ways of the trains through the map in CORE (`MapPathfinder`, `TrainWays`), found as the client finds them: with `ObjectsBase`,
-- which knows nothing of the trains, nor of the blockades, and the indexes of the schematics.
local T = dofile("lua/core/tests/helper.lua")
local TileGrid = require("lua.core.TileGrid")
local SchematicIndex = require("lua.core.SchematicIndex")
local MapIndex = require("lua.core.MapIndex")
local ObjectsBase = require("lua.core.ObjectsBase")
local TrainWays = require("lua.core.TrainWays")

---@type table<string, Schematic>
local schematics = {}

---Sets the objects the shared code reaches through `_Obj` to the given ones. They are taken as the `Objects` of a side,
---which `_Obj` is on each side, so that the type of that global stays the same.
---@param objects ObjectsBase
local function setObjects(objects)
	_Obj = objects --[[@as Objects]]
end
local Side = TileGrid:derive("Side")
function Side:findSchematic(shortcut) return schematics[shortcut] end
function Side:getExitTile(exitID) return self.index and self.index:getExit(exitID) end

---Returns a schematic of one row of tiles: an exit to the west, the given tiles, and an exit to the east.
---@param shortcut string The shortcut.
---@param west table The western exit.
---@param middle table[] The tiles between.
---@param east table The eastern exit.
---@return Schematic
local function row(shortcut, west, middle, east)
	local tiles = {["1,1"] = west}
	for i, tile in ipairs(middle) do
		tiles[(i + 1) .. ",1"] = tile
	end
	tiles[(#middle + 2) .. ",1"] = east
	-- A grid of this side, which is a schematic as the shared code takes it.
	local grid = Side(shortcut) --[[@as Schematic]]
	grid:deserialize({name = shortcut, w = #middle + 2, h = 1, tiles = tiles})
	schematics[shortcut] = grid
	return grid
end

---Builds the map: the station A, the line AB and the station B with its entrance semaphore, in a row, the line without the overhead line if `unelectrified`, and indexes it.
---@param unelectrified boolean?
---@return Schematic, Schematic, Schematic
local function map(unelectrified)
	schematics = {}
	local a = row("A", {id = "track-", trackID = "A0"}, {{id = "track-", trackID = "A1", stationName = "A", stationTrack = "1"}},
		{id = "arrow3", trackID = "A2", warpID = "E", warp = "AB", warpTargetID = "W"})
	local ab = row("AB", {id = "arrow7", trackID = "L1", warpID = "W", warp = "A", warpTargetID = "E", electrified = not unelectrified},
		{{id = "track-", trackID = "L1", electrified = not unelectrified}}, {id = "arrow3", trackID = "L1", warpID = "E", warp = "B", warpTargetID = "W", electrified = not unelectrified})
	-- The entrance semaphore S_B, from which the route to the track 1 of the station B is set.
	local b = row("B", {id = "arrow7", trackID = "B0", warpID = "W", warp = "AB", warpTargetID = "E"}, {
		{id = "semaphore3", trackID = "B0", semaphoreID = "S_B", semaphoreAllowTrain = true},
		{id = "track-", trackID = "B1", stationName = "B", stationTrack = "1", trainTarget = true},
	}, {id = "track-", trackID = "B2"})
	for i, grid in ipairs({a, ab, b}) do
		grid.index = SchematicIndex(grid)
		grid.index:generateIndex()
	end
	_MapIndex = MapIndex()
	_MapIndex:generate({a, ab, b})
	return a, ab, b
end

---A timetable from A to B.
local timetable = {
	id = "R1", currentStation = 1, stations = {{name = "A"}, {name = "B", track = "1"}},
	hasStations = function() return true end,
	getFinalStationName = function() return "B" end,
	getMaxSpeed = function() return 100 end,
	isRegional = function() return false end,
	isFinished = function() return false end,
} --[[@as Timetable]]

T.test("the way of a train is found through the schematics as a whole, without knowing where the train is", function()
	setObjects(ObjectsBase())
	local a, ab, b = map()
	local path, tile, preferred = TrainWays.getMapPath(timetable, a, nil)
	assert(path and #path == 3, "A, AB and B")
	assert(path[1].schematic == a and path[1].exitOut == "E" and path[2].schematic == ab and path[2].exitIn == "W" and path[2].exitOut == "E")
	assert(path[3].schematic == b and path[3].exitIn == "W")
	assert(tile and tile == preferred and tile.trackID == "B1", "to the track of the final station")
	assert(#TrainWays.getPositions(timetable) == 0, "the train is nowhere to be found")
	assert(TrainWays.getNodeLength(path[2]) ~= nil)
end)

T.test("the way of an electric train does not lead over a line without the overhead line", function()
	local objects = ObjectsBase()
	setObjects(objects)
	local a = map(true)
	assert(TrainWays.getMapPath(timetable, a, nil) ~= nil, "a train which is not known to be electric")
	---@diagnostic disable-next-line: duplicate-set-field
	function objects:isTrainElectric() return true end
	assert(TrainWays.getMapPath(timetable, a, nil) == nil, "an electric train")
end)

T.finish()
