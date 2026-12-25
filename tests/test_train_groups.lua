-- The circulations a train is made of (CORE `TrainGroups.lua`): the part of its way each of them is in it on, their order from the locomotive,
-- and changing it where nothing depends on it.
local T = dofile("lua/core/tests/helper.lua")
local TrainGroups = require("lua.core.TrainGroups")
local Trainset = require("lua.core.Trainset")
local json = require("lua.core.json")

---Returns a timetable through the stations of the given names, stopping at each.
local function timetable(...)
	local stations = {}
	for i, name in ipairs({...}) do
		stations[i] = {name = name, travelTime = i > 1 and 5 or nil, stopTime = 5}
	end
	return {start = "10:00", category = "R", stations = stations}
end

---Returns a trainset of vehicles of the given names, with a driver in the ones starting with L.
local function trainset(...)
	local nodes = {}
	for i, name in ipairs({...}) do
		nodes[i] = string.format("node -1 0 %s dynamic a b c 0 %s %d 0 enddynamic", name, name:find("^L") and "headdriver" or "nobody", i < select("#", ...) and 3 or 0)
	end
	return "trainset x t 0 0 " .. table.concat(nodes, " ") .. " endtrainset"
end

---Returns a circulation of cars, or of a locomotive if its ID starts with L.
local function circulation(id, track, timetables, vehicles, own)
	return {id = id, part = id:find("^L") and "locomotive" or "cars", start = {track = track, trainset = own}, timetables = timetables, vehicles = vehicles}
end

---Returns the circulations of the train of the given timetable in their order, each with the stations it joins and leaves at.
local function show(data, number, map)
	local leader, groups = TrainGroups.find(data, number, map or {})
	local texts = {leader and leader.circulation.id or "-"}
	for i, group in ipairs(groups) do
		table.insert(texts, string.format("%s:%d-%d", group.circulation.id, group.from, group.to))
	end
	return table.concat(texts, " ")
end

T.test("the groups starting together stand as in their trainset, from the locomotive at either end, and leave where their next timetable starts", function()
	local data = {timetables = {R1 = timetable("A", "M", "B"), M1 = timetable("M", "C")}, circulations = {
		circulation("L", "T", {"R1"}, nil, trainset("L1", "x", "y", "z")), circulation("G1", "T", {"R1", "M1"}, {"Y", "Z"}), circulation("G2", "T", {"R1"}),
	}}
	assert(show(data, "R1") == "L G2:1-3 G1:1-2", show(data, "R1"))
	data.circulations[1].start.trainset = trainset("x", "y", "z", "L1")
	assert(show(data, "R1") == "L G1:1-2 G2:1-3", show(data, "R1"))
	assert(show(data, "M1") == "- G1:1-2", "no locomotive")
	assert(TrainGroups.getEnds(data, data.circulations[2], {}) == "A" and select(2, TrainGroups.getEnds(data, data.circulations[2], {})) == "C")
	-- A disabled one is not in the train.
	data.circulations[3].disabled = true
	assert(show(data, "R1") == "L G1:1-2")
end)

T.test("the groups coming together stand as in the train before, the other way round if the train goes back or has turned", function()
	local data = {timetables = {R1 = timetable("A", "M", "B"), R2 = timetable("B", "C")}, circulations = {
		circulation("L", "T", {"R1", "R2"}, nil, trainset("L1", "x", "y")), circulation("G1", "T", {"R1", "R2"}, {"y"}), circulation("G2", "T", {"R1", "R2"}, {"x"}),
	}}
	local reversals, back = {R1 = {}, R2 = {}}, false
	local map = {getReversals = function(number) return reversals[number] end, turnsBetween = function(previous, leave, number, join)
		assert(previous == "R1" and leave == 3 and number == "R2" and join == 1)
		return back
	end}
	assert(show(data, "R2", map) == "L G2:1-2 G1:1-2")
	back = true
	assert(show(data, "R2", map) == "L G1:1-2 G2:1-2")
	reversals.R1[2] = true
	assert(show(data, "R2", map) == "L G2:1-2 G1:1-2", "twice")
	-- Timetables following each other in a circle, as a file which is wrong may have them.
	data.circulations[2].timetables, data.circulations[3].timetables = {"R1", "R2", "R1"}, {"R2", "R1"}
	assert(show(data, "R2", map) and show(data, "R1", map))
end)

---Returns the data of a train R3 of the locomotive L, coming with the group G1 by R1, which the group G2 joins at the start, coming by R2.
local function joined()
	return {timetables = {R1 = timetable("A", "D"), R2 = timetable("B", "D"), R3 = timetable("D", "E", "F")}, circulations = {
		circulation("L", "T", {"R1", "R3"}, nil, trainset("L1", "x")), circulation("G1", "T", {"R1", "R3"}, {"x"}),
		circulation("L2", "U", {"R2"}, nil, trainset("L2", "y", "z")), circulation("G2", "U", {"R2", "R3"}, {"y"}), circulation("G3", "U", {"R2", "R3"}, {"z"}),
	}}
end

T.test("the groups going on together to their end change places as the timetable tells, the ones coming together staying so", function()
	local data = joined()
	assert(show(data, "R3") == "L G2:1-3 G3:1-3 G1:1-3", show(data, "R3"))
	local move = assert(TrainGroups.planMove(data, "R3", data.circulations[2], -1, {}))
	assert(table.concat(assert(move.order), ",") == "G1,G2,G3" and data.timetables.R3.groupOrder == nil, "nothing changed yet")
	TrainGroups.move(data, "R3", move)
	assert(show(data, "R3") == "L G1:1-3 G2:1-3 G3:1-3")
	-- And back, from the other side.
	move = assert(TrainGroups.planMove(data, "R3", data.circulations[2], 1, {}))
	assert(table.concat(assert(move.order), ",") == "G2,G3,G1")
	-- The two coming together, and no other group there.
	local none, reason = TrainGroups.planMove(data, "R3", data.circulations[4], 1, {})
	assert(not none and tostring(reason) == "the groups G2 and G3 come together with timetable R2, which their order follows from", tostring(reason))
	none, reason = TrainGroups.planMove(data, "R3", data.circulations[2], -1, {})
	assert(not none and reason == nil)
	-- A group which the order does not name: it is as if there was none.
	table.insert(data.circulations, circulation("G4", "V", {"R3"}))
	assert(show(data, "R3") == "L G4:1-3 G2:1-3 G3:1-3 G1:1-3", show(data, "R3"))
end)

T.test("the order stays where a group leaves the train before another one, now or later", function()
	local data = joined()
	data.timetables.E1, data.timetables.F1, data.timetables.F2 = timetable("E", "X"), timetable("F", "Y"), timetable("F", "Z")
	data.circulations[4].timetables, data.circulations[5].timetables = {"R2", "R3", "E1"}, {"R2", "R3", "E1"}
	-- Left at E: away from the locomotive.
	assert(show(data, "R3") == "L G1:1-3 G2:1-2 G3:1-2", show(data, "R3"))
	local none, reason = TrainGroups.planMove(data, "R3", data.circulations[2], 1, {})
	assert(not none and tostring(reason):find("^the groups G1 and G2 do not go together"), tostring(reason))
	data.timetables.R3.groupOrder = {"G2", "G3", "G1"}
	assert(show(data, "R3") == "L G1:1-3 G2:1-2 G3:1-2", "the order wanted does not count there")
	-- Both go on by F1, and only one of them after it.
	data.timetables.R3.groupOrder = nil
	for i, index in ipairs({1, 2, 4, 5}) do
		data.circulations[index].timetables[3] = "F1"
	end
	assert(TrainGroups.planMove(data, "R3", data.circulations[2], -1, {}))
	data.circulations[4].timetables[4] = "F2"
	assert(not TrainGroups.planMove(data, "R3", data.circulations[2], -1, {}))
end)

T.test("a locomotive coming alone takes first the group standing the farthest, and a group joining on the way after a turn comes to the right end", function()
	local data = {timetables = {R1 = timetable("A", "J", "K", "B")}, circulations = {
		circulation("L", "T", {"R1"}, nil, trainset("L1")), circulation("G1", "U", {"R1"}), circulation("G2", "V", {"R1"}), circulation("G3", "W", {"R1"}),
	}}
	assert(show(data, "R1") == "L G3:1-4 G2:1-4 G1:1-4", show(data, "R1"))
	for i, order in ipairs({{"G1", "G2", "G3"}, {"G2", "G3", "G1"}, {"G3", "G1", "G2"}, {"G2", "G1", "G3"}}) do
		data.timetables.R1.groupOrder = order
		assert(show(data, "R1") == string.format("L %s:1-4 %s:1-4 %s:1-4", unpack(order)), show(data, "R1"))
	end
	-- G3 joins at K, after the train has turned at J.
	local map = {getStationForTrack = function(track) return track == "W" and "K" or "A" end, getReversals = function() return {[2] = true} end}
	for i, order in ipairs({{"G1", "G2", "G3"}, {"G3", "G2", "G1"}}) do
		data.timetables.R1.groupOrder = order
		assert(show(data, "R1", map):gsub(":%d%-%d", "") == "L " .. table.concat(order, " "), show(data, "R1", map))
	end
	-- Between the two it cannot be put.
	data.timetables.R1.groupOrder = {"G1", "G2", "G3"}
	local none, reason = TrainGroups.planMove(data, "R1", data.circulations[4], -1, map)
	assert(not none and tostring(reason):find("cannot be joined in another order"), tostring(reason))
	assert(TrainGroups.getEnds(data, data.circulations[4], map) == "K", "it starts there")
	-- Starting together with the locomotive, in the middle of the way, e.g. where the scenery begins: from the first station.
	data.circulations[1].start.track = "W"
	assert(TrainGroups.getEnds(data, data.circulations[4], map) == "A" and show(data, "R1", map):find("G3:1-4", 1, true), show(data, "R1", map))
end)

T.test("the groups starting together change places in their trainset, if they stand next to each other", function()
	local data = {timetables = {R1 = timetable("A", "B")}, circulations = {
		circulation("L", "T", {"R1"}, nil, trainset("L1", "a", "b", "c", "d")), circulation("G1", "T", {"R1"}, {"a", "b"}), circulation("G2", "T", {"R1"}, {"c"}),
		circulation("G3", "T", {"R1"}),
	}}
	assert(show(data, "R1") == "L G1:1-2 G2:1-2 G3:1-2")
	local before = json.encode(data)
	local move = assert(TrainGroups.planMove(data, "R1", data.circulations[2], 1, {}))
	assert(json.encode(data) == before)
	TrainGroups.move(data, "R1", move)
	assert(table.concat(Trainset.getNames(data.circulations[1].start.trainset), ",") == "L1,c,a,b,d" and data.timetables.R1.groupOrder == nil)
	assert(show(data, "R1") == "L G2:1-2 G1:1-2 G3:1-2")
	-- In two pieces.
	data.circulations[2].vehicles = {"c", "b"}
	data.circulations[3].vehicles = {"a"}
	local none, reason = TrainGroups.planMove(data, "R1", data.circulations[2], 1, {})
	assert(not none and tostring(reason):find("do not stand next to each other"), tostring(reason))
end)

T.finish()
