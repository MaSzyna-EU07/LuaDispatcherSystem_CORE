-- The way of a train through the map leads through the stations of its timetable on the map (`TrainWays.getWaypoints()`,
-- `MapPathfinder:setWaypoints()`), changing its direction at them where it has to, on a map of fake schematics.
local T = dofile("lua/core/tests/helper.lua")
local SchematicIndex = require("lua.core.SchematicIndex")
local Tile = require("lua.core.Tile")
local Time = require("lua.core.Time")
local Timetable = require("lua.core.Timetable")
local TrainWays = require("lua.core.TrainWays")

_Obj = {isTrainElectric = function() return nil end} --[[@as Objects]]

---@type table<string, Schematic>
local schematics = {}
---@type table<string, Schematic>
local stationSchematics = {}

_MapIndex = {
	getSchematicForStation = function(_, name) return stationSchematics[name] end,
	getBlockadeEntry = function() return nil end,
	getSceneryEnd = function() return nil end,
} --[[@as MapIndex]]

---Makes a fake schematic: its exits, the pairs of exits a train can go between directly (both ways), and its station, if any,
---with one track, which a train can get onto from each exit, and get from it to each exit.
---@param shortcut string The shortcut, also the name of its station if `station` is set.
---@param exits string[] The exit IDs.
---@param through string[][] The pairs of exits with a direct way between them.
---@param station boolean? Whether it has a station of the same name, where routes are set.
---@return Schematic
local function schematic(shortcut, exits, through, station)
	local grid = {shortcut = shortcut}
	local exitTiles = {}
	for i, id in ipairs(exits) do
		exitTiles[id] = setmetatable({warpID = id, trackID = shortcut .. "_" .. id, warpSuburban = false}, {__index = Tile})
	end
	local direct = {}
	for i, pair in ipairs(through) do
		direct[pair[1] .. ">" .. pair[2]], direct[pair[2] .. ">" .. pair[1]] = true, true
	end
	local stations = {}
	if station then
		stations[shortcut] = {tracks = {["1"] = {trackID = shortcut .. "1", stationName = shortcut, stationTrack = "1"}}, platforms = {}}
		stationSchematics[shortcut] = grid
	end
	grid.index = setmetatable({
		hasControllableSemaphores = station == true,
		stations = stations,
		getExits = function() return exitTiles end,
		getExit = function(_, id) return exitTiles[id] end,
		assertGetRoutingInfo = function(_, a, b) return {traversable = direct[a .. ">" .. b] == true, speeds = {}} end,
		getRoutingInfo = function(_, a, b) return {traversable = direct[a .. ">" .. b] == true, speeds = {}, semaphores = 1, km = 1.3} end,
	}, {__index = SchematicIndex})
	grid.index:indexStationTracks()
	grid.doesPathExist = function() return true end
	schematics[shortcut] = grid
	return grid --[[@as Schematic]]
end

---Links the given exit of one schematic with the given exit of another one.
local function link(from, exitFrom, to, exitTo)
	local a, b = schematics[from].index:getExit(exitFrom), schematics[to].index:getExit(exitTo)
	a.schematic, b.schematic = schematics[from], schematics[to]
	a.getWarpDestination = function() return b end
	b.getWarpDestination = function() return a end
end

---Builds the map: the station A with a line L1 straight to the station C, and a line LB to the station B, with a line LC from B to C.
---B has the exits W and E with a direct way between them, or, if `sideBySide`, the exits W and W2 on the same side, without one,
---as two lines running alongside each other from the same direction. An isolated station X is not linked to anything.
---@param sideBySide boolean?
local function map(sideBySide)
	schematics, stationSchematics = {}, {}
	schematic("A", {"E1", "E2"}, {}, true)
	schematic("C", {"W1", "W2"}, {}, true)
	schematic("B", {"W", sideBySide and "W2" or "E"}, sideBySide and {} or {{"W", "E"}}, true)
	schematic("X", {"W"}, {}, true)
	for i, line in ipairs({"L1", "LB", "LC"}) do
		schematic(line, {"W", "E"}, {{"W", "E"}})
	end
	link("A", "E1", "L1", "W")
	link("L1", "E", "C", "W1")
	link("A", "E2", "LB", "W")
	link("LB", "E", "B", "W")
	link("LC", "W", "B", sideBySide and "W2" or "E")
	link("LC", "E", "C", "W2")
end

---Returns a timetable of the train R1 through the given stations: each one is `name` for a station the train stops at, or `name!` for one
---it goes through without stopping.
---@param ... string
---@return Timetable
local function timetable(...)
	local t = Timetable("R1")
	t:setHeader("R", nil, nil)
	for i, name in ipairs({...}) do
		local passing = name:sub(-1) == "!"
		local arrival = i > 1 and not passing and Time.hm(10, i) or nil
		local departure = i < select("#", ...) and Time.hm(10, i + (passing and 0 or 1)) or nil
		t:setStop(i, {name = passing and name:sub(1, -2) or name, arrival = arrival, departure = departure})
	end
	return t
end

---Returns the shortcuts of the schematics of the given path, with `<` after the ones the train changes its direction on, and `?` after the ones
---whose exit does not lead to the next node: each node but the last one must be left through the exit the next one is entered from.
---@param path MapPath?
---@return string
local function route(path)
	local list = {}
	if path then
		for i, node in ipairs(path) do
			local nextNode = path and path[i + 1]
			local exitTile = node.exitOut and node.schematic.index:getExit(node.exitOut)
			local destination = exitTile and exitTile:getWarpDestination()
			local broken = nextNode and not (destination and destination.schematic == nextNode.schematic and destination.warpID == nextNode.exitIn)
			table.insert(list, node.schematic.shortcut .. (node.reverses and "<" or "") .. (broken and "?" or ""))
		end
	end
	return table.concat(list, " ")
end

T.test("the way leads through the stations of the timetable, also round when a faster way passes them by", function()
	map()
	local path = TrainWays.getMapPath(timetable("A", "C"), schematics.A, nil)
	assert(route(path) == "A L1 C", route(path))
	local skipped
	path, _, _, skipped = TrainWays.getMapPath(timetable("A", "B", "C"), schematics.A, nil)
	assert(route(path) == "A LB B LC C" and #skipped == 0, route(path))
	assert(path and path[3].waypoint and path[3].waypoint.names[1] == "B" and path[3].waypoint.stops)
end)

T.test("the train changes its direction at a station of its timetable to go back the way it has come", function()
	map()
	local path = TrainWays.getMapPath(timetable("A", "B", "A"), schematics.A, nil)
	assert(route(path) == "A LB B< LB A", route(path))
	assert(path and path[3].exitIn == "W" and path[3].exitOut == "W")
	assert(TrainWays.getNodeLength(path[3]) == nil, "the length of a way back is not known")
	-- Also where it does not stop, as it cannot go on otherwise.
	path = TrainWays.getMapPath(timetable("A", "B!", "A"), schematics.A, nil)
	assert(route(path) == "A LB B< LB A", route(path))
	assert(path and path[3].waypoint and not path[3].waypoint.stops)
end)

T.test("the train changes its direction to leave onto a line running alongside the one it has come by", function()
	map(true)
	local path = TrainWays.getMapPath(timetable("A", "B", "C"), schematics.A, nil)
	assert(route(path) == "A LB B< LC C", route(path))
	assert(path and path[3].exitIn == "W" and path[3].exitOut == "W2")
end)

T.test("a track of the final station which can be reached only by another way does not make the way leave out a station", function()
	map()
	-- The track of A cannot be reached from the line LB.
	schematics.A.doesPathExist = function(_, tiles) return not (tiles[1].warpID == "E2" and tiles[2].stationName) end
	local path, reached, _, skipped = TrainWays.getMapPath(timetable("A", "B", "A"), schematics.A, nil)
	assert(route(path) == "A LB B< LB A" and #skipped == 0, route(path))
	assert(not reached, "the way leads only to the schematic of A")
end)

T.test("a station the way cannot lead through is left out", function()
	map()
	local path, _, _, skipped = TrainWays.getMapPath(timetable("A", "X", "B", "C"), schematics.A, nil)
	assert(route(path) == "A LB B LC C", route(path))
	assert(#skipped == 1 and skipped[1].names[1] == "X")
end)

T.test("the station the train has arrived at or starts at is no waypoint, as it is never ahead of the train", function()
	map()
	-- The train has come from A to B, and the departure from A has not been confirmed yet.
	local t = timetable("A", "B", "A")
	local path, _, _, skipped = TrainWays.getMapPath(t, schematics.B, "W")
	assert(route(path) == "B< LB A" and #skipped == 0, route(path))
	t:setCurrentStation(2)
	path, _, _, skipped = TrainWays.getMapPath(t, schematics.B, "W")
	assert(route(path) == "B< LB A" and #skipped == 0, route(path))
	t:setStopProgress(2, Time.hm(10, 2))
	assert(#TrainWays.getWaypoints(t) == 0, "the train has arrived at B")
end)

T.test("a station passed without being marked is left out, and the way goes on from where the train is", function()
	map()
	-- The train has gone through B without stopping, without entering a track of B, and comes to C from the line LC.
	local t = timetable("A", "B!", "C")
	t:setCurrentStation(2)
	local path, _, _, skipped = TrainWays.getMapPath(t, schematics.LC, "W")
	assert(route(path) == "LC C" and #skipped == 1 and skipped[1].names[1] == "B", route(path))
end)

T.test("a train planned far ahead, through the schematics it goes through before it gets there, does not leave out their stations", function()
	map()
	-- The train stands at A, its routes set on through LB, B and LC: C plans it from its exit W2, with B behind that exit.
	local t = timetable("A", "B", "C")
	local path, _, _, skipped = TrainWays.getMapPath(t, schematics.C, "W2")
	assert(route(path) == "C" and #skipped == 1 and skipped[1].names[1] == "B", route(path))
	local getTrainHead = _Obj.getTrainHead
	local tile = {schematic = schematics.A}
	_Obj.getTrainHead = function() return {track = "A1", tile = tile, dir = 3} end
	schematics.A.index.countSemaphoresToExit = function() return 1, "E2" end
	schematics.A.index.getExitSectionLength = function() return 1.3 end
	local before = assert(TrainWays.getSchematicsBefore(t, schematics.C, "W2"))
	local names = {}
	for schematic, _ in pairs(before) do
		table.insert(names, schematic.shortcut)
	end
	table.sort(names)
	assert(table.concat(names, " ") == "A B LB LC", table.concat(names, " "))
	assert(TrainWays.getSchematicsBefore(t, schematics.C, "W1") == nil, "not through the other exit")
	path, _, _, skipped = TrainWays.getMapPath(t, schematics.C, "W2", nil, nil, before)
	_Obj.getTrainHead = getTrainHead
	assert(route(path) == "C" and #skipped == 0, route(path))
end)

T.test("the way past an exit does not lead through the stations of the schematic of that exit, nor leave them out", function()
	map()
	-- The train goes through B without stopping, its passing not marked yet: the way past the exit E of B goes on to C.
	local t = timetable("A", "B!", "C")
	t:setCurrentStation(2)
	local path, _, _, skipped = TrainWays.getMapPathPast(t, assert(schematics.B.index:getExit("E")))
	assert(route(path) == "LC C" and #skipped == 0, route(path))
	-- Not past A, with B ahead.
	t = timetable("A", "B", "C")
	path, _, _, skipped = TrainWays.getMapPathPast(t, assert(schematics.A.index:getExit("E2")))
	assert(route(path) == "LB B LC C" and #skipped == 0, route(path))
end)

T.test("a train ends on its schematic only once it has no stations to go through elsewhere", function()
	map()
	local t = timetable("A", "B", "A")
	assert(not TrainWays.endsOn(t, schematics.A), "it has to go to B and back first")
	t:setCurrentStation(3)
	assert(TrainWays.endsOn(t, schematics.A))
	local path = TrainWays.getMapPath(t, schematics.A, nil)
	assert(route(path) == "A" and path and not path[1].exitOut, "a way of its schematic only")
end)

T.test("the stations on the map in a row on the same schematic are one waypoint, and the final one is none", function()
	map()
	local t = timetable("A", "Q", "B", "B", "C")
	local waypoints = TrainWays.getWaypoints(t)
	assert(#waypoints == 1 and waypoints[1].schematic == schematics.B and #waypoints[1].names == 2, "both stops at B, without A, where the train starts")
	t:setCurrentStation(4)
	t:setStopProgress(4, Time.hm(10, 4))
	assert(#TrainWays.getWaypoints(t) == 0, "from the current station on, without it once the train has arrived there")
end)

T.test("the stations the way leads back from, where the train stops, are the ones it changes its direction at", function()
	map()
	local stops = TrainWays.getReversalStops(timetable("A", "B", "A"))
	assert(stops[2] and not stops[1] and not stops[3], "B")
	assert(next(TrainWays.getReversalStops(timetable("A", "B!", "A"))) == nil, "not where it does not stop")
	assert(next(TrainWays.getReversalStops(timetable("A", "B", "C"))) == nil, "not where it goes straight on")
	map(true)
	stops = TrainWays.getReversalStops(timetable("A", "B", "C"))
	assert(stops[2], "onto the line alongside")
	-- The train enters the map at B from beyond the scenery: its way starts at B.
	assert(next(TrainWays.getReversalStops(timetable("Q", "B", "C"))) == nil, "not at the station the way starts at")
end)

T.finish()
