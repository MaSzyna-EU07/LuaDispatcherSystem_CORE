-- Map Index: finding the schematic and the station of a track, which can be on more than one schematic.
local T = dofile("lua/core/tests/helper.lua")
local MapIndex = require("lua.core.MapIndex")

-- The tracks `D1` and `ItA` are where the station Kotuń meets the line to Siedlce: they are on both schematics,
-- but `D1` belongs to the station, and `ItA` has a shunting target, only on the line schematic, which comes second in the list.
local schematics = {
	Kot = {index = {
		stations = {["Kotuń"] = {tiles = {}, hasStationTrack = true}}, boundaries = {}, exits = {}, exitsToEntranceSemaphores = {W = "Kot_A"},
		tracks = {Kot_It1 = {stationID = "Kotuń", shuntTarget = {}, tiles = {}}, D1 = {tiles = {}}, ItA = {tiles = {}}},
		switches = {Kot_1ab = {trackID = "D1"}, Kot_1cd = {trackID = "D1"}, Kot_2 = {}},
	}},
	["Kot-Sdl"] = {index = {
		stations = {}, boundaries = {}, exits = {}, exitsToEntranceSemaphores = {},
		tracks = {D1 = {stationID = "Kotuń", tiles = {}}, ItA = {shuntTarget = {}, tiles = {}}, line = {tiles = {}}},
		switches = {Kot_1ab = {trackID = "D1"}, Kot_2 = {trackID = "line"}, Sdl_3 = {trackID = "line"}},
	}},
}
local list = {"Kot", "Kot-Sdl"}
---Returns the schematics of `list`, in its order.
---@return Schematic[]
local function inOrder()
	local result = {}
	for i, id in ipairs(list) do
		result[i] = assert(schematics[id])
	end
	return result
end
local index = MapIndex()
index:generate(inOrder())

T.test("an entrance semaphore of any schematic is known by its ID", function()
	assert(index:isEntranceSemaphore("Kot_A"))
	assert(not index:isEntranceSemaphore("Kot_B"), "not an entrance semaphore")
end)

T.test("the shunting schematic of a track is the one where it has a shunting target", function()
	assert(index:getShuntingSchematicForTrack("Kot_It1") == schematics.Kot)
	assert(index:getShuntingSchematicForTrack("ItA") == schematics["Kot-Sdl"], "the track has a shunting target only on the second schematic")
	assert(index:getShuntingSchematicForTrack("D1") == nil)
	assert(index:getShuntingSchematicForTrack("nowhere") == nil)
end)

T.test("the station of a track is found on any schematic it is on", function()
	assert(index:getStationForTrack("Kot_It1") == "Kotuń")
	assert(index:getStationForTrack("D1") == "Kotuń", "the track belongs to the station only on the second schematic")
	assert(index:getStationForTrack("line") == nil)
	assert(index:getStationForTrack("nowhere") == nil)
end)

T.test("the track of a switch is the one on the first schematic it is drawn on, or none", function()
	assert(index:getSwitchTrack("Kot_1ab") == "D1" and index:getSwitchTrack("Kot_1cd") == "D1", "both switches of a double switch")
	assert(index:getSwitchTrack("Sdl_3") == "line")
	assert(index:getSwitchTrack("Kot_2") == nil, "drawn without a track on the first schematic")
	assert(index:getSwitchTrack("nowhere") == nil)
end)

T.test("the schematic of a station", function()
	assert(index:getSchematicForStation("Kotuń") == schematics.Kot)
	assert(index:getSchematicForStation("Siedlce") == nil)
end)

T.test("the index is not recalculated until it is generated again, and then nothing old is left", function()
	-- The station Kotuń is moved to the line schematic, e.g. after a reload.
	schematics.Kot.index.stations = {}
	schematics.Kot.index.tracks = {}
	schematics["Kot-Sdl"].index.stations = {["Kotuń"] = {tiles = {}, hasStationTrack = true}}
	assert(index:getSchematicForStation("Kotuń") == schematics.Kot and index:getStationForTrack("Kot_It1") == "Kotuń")
	index:generate(inOrder())
	assert(index:getSchematicForStation("Kotuń") == schematics["Kot-Sdl"] and index:getStationForTrack("Kot_It1") == nil)
	-- A schematic which has not been indexed yet is skipped.
	list = {"Kot", "New"}
	schematics.New = {}
	index:generate(inOrder())
	assert(index:getSchematicForStation("Kotuń") == nil and index:getStationForTrack("D1") == nil)
end)

T.test("a name with a track of a station is a station, the others are halts, and the only station of a schematic takes it", function()
	---Returns a schematic whose index has the given names, the ones given `true` with a track of a station.
	---@param names table<string, boolean>
	---@return Schematic
	local function schematicWith(names)
		local stations = {}
		for name, hasStationTrack in pairs(names) do
			stations[name] = {tracks = {}, platforms = {}, tiles = {}, hasStationTrack = hasStationTrack}
		end
		return {index = {stations = stations, tracks = {}, boundaries = {}, exits = {}, exitsToEntranceSemaphores = {}}} --[[@as Schematic]]
	end
	local map = MapIndex()
	local halt, two, withHalt = schematicWith({Mienia = false}), schematicWith({X = true, Y = true}), schematicWith({X = false, P = false})
	map:generate({halt, two, withHalt})
	assert(map:getStopKind("Mienia") == "halt" and map:getStopKind("X") == "station" and map:getStopKind("P") == "halt" and map:getStopKind("Q") == nil)
	assert(map.schematicStations[halt] == nil, "a halt takes no schematic")
	assert(map.schematicStations[two] == nil, "two stations on one schematic: neither takes it")
	assert(map.schematicStations[withHalt] == "X", "a station with no track of it there, but a station on another schematic, with a halt")
end)

T.test("the tracks of a station are given in the order of their numbers, with their platforms, and the ones of all the stations by their names", function()
	local SchematicIndex = require("lua.core.SchematicIndex")
	local a1, a2, b1 = {trackID = "a1"}, {trackID = "a2"}, {trackID = "b1"}
	local index = setmetatable({stations = {
		B = {tracks = {["1"] = b1}, platforms = {}},
		A = {tracks = {["2"] = a2, ["1"] = a1}, platforms = {["2"] = "II"}},
	}}, {__index = SchematicIndex})
	index:indexStationTracks()
	local tracks = index:getStationTracks("A")
	assert(#tracks == 2 and tracks[1].tile == a1 and tracks[1].number == "1" and tracks[1].platform == nil)
	assert(tracks[2].tile == a2 and tracks[2].platform == "II" and tracks[2].station == "A")
	tracks = index:getStationTracks()
	assert(#tracks == 3 and tracks[1].tile == a1 and tracks[3].tile == b1 and tracks[3].station == "B")
	assert(index:getStationTracks() == tracks, "the list made while indexing")
	assert(#index:getStationTracks("C") == 0, "no such station")
	assert(index:getStationTile("A", "2") == a2 and index:getStationTile("A", "3") == nil and index:getStationTile("A") == nil)
	assert(index:getStationTile("C", "1") == nil)
end)

T.finish()
