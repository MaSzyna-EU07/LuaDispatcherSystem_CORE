-- The file of the timetables and circulations of a project (CORE `TimetableFile.lua`): the starts, the times of a timetable and of a circulation,
-- what is wrong with the file without the map, and the text written, which the server and the client share.
local T = dofile("lua/core/tests/helper.lua")
local TimetableFile = require("lua.core.TimetableFile")
local Time = require("lua.core.Time")
local json = require("lua.core.json")

---Returns a timetable from `from` to `to`, starting at the given time, taking 20 minutes with a stop of 2 minutes between.
local function timetable(from, to, start)
	return {start = start, category = "ROJ", line = "S2", stations = {
		{name = from, track = "1", travelTime = 0, km = 0},
		{name = "Mid", travelTime = 9, stopTime = 2, km = 5},
		{name = to, track = "2", travelTime = 9, km = 10},
	}}
end

---Returns the texts of the given problems in English, one in a line.
local function texts(problems)
	local lines = {}
	for i, problem in ipairs(problems) do
		lines[i] = tostring(problem)
	end
	return table.concat(lines, "\n")
end

T.test("a start is read with its days, and a timetable gives its duration and the times at its stations", function()
	local time, days = TimetableFile.parseStart("06:10+1")
	assert(time and time:getInt() == 6 * 3600 + 600 and days == 1)
	time, days = TimetableFile.parseStart("9:40")
	assert(time and time:getInt() == 9 * 3600 + 2400 and days == nil)
	assert(not TimetableFile.parseStart("9.40") and not TimetableFile.parseStart(940) and not TimetableFile.parseStart("x"))
	assert(TimetableFile.formatStart("9:40") == "09:40" and TimetableFile.formatStart("6:10+1") == "06:10+1" and TimetableFile.formatStart("10:30:15") == "10:30:15")
	assert(TimetableFile.formatStart("x") == "x" and TimetableFile.formatStart(nil) == "")
	local data = timetable("A", "B", "10:00")
	assert(TimetableFile.getDuration(data) == 20 * 60)
	local times = TimetableFile.getStationTimes(data, assert(TimetableFile.parseStart("10:00")))
	assert(times[1].arrival:str() == "10:00" and times[1].departure:str() == "10:00")
	assert(times[2].arrival:str() == "10:09" and times[2].departure:str() == "10:11")
	assert(times[3].arrival:str() == "10:20" and times[3].departure == nil)
end)

T.test("a start time is placed on the day closest to now", function()
	local Time = require("lua.core.Time")
	local day = 24 * 3600
	local f = TimetableFile.getStartTimeForDay
	assert(f(Time.hm(10, 30), nil) == Time.hm(10, 30), "no current time")
	assert(f(Time.hm(10, 30), Time.dhms(0, 10, 0, 0)):getInt() == Time.hm(10, 30):getInt(), "same day")
	assert(f(Time.hm(0, 40), Time.dhms(1, 0, 10, 0)):getInt() == day + Time.hm(0, 40):getInt(), "after midnight, starting soon")
	assert(f(Time.hm(23, 50), Time.dhms(1, 0, 10, 0)):getInt() == Time.hm(23, 50):getInt(), "after midnight, started yesterday")
	assert(f(Time.hm(0, 20), Time.dhms(0, 23, 50, 0)):getInt() == day + Time.hm(0, 20):getInt(), "before midnight, starting after it")
end)

T.test("the timetables of a circulation start on the first day they can after the arrival before them, or on the day given", function()
	local timetables = {R1 = timetable("A", "B", "22:00"), R2 = timetable("B", "A", "05:00"), R3 = timetable("A", "B", "06:00+2")}
	local times = assert(TimetableFile.findTimes(timetables, {"R1", "R2", "R3"}, nil))
	local day = 24 * 3600
	assert(times[1].start:getInt() == 22 * 3600 and times[1].arrival:getInt() == 22 * 3600 + 1200)
	assert(times[2].start:getInt() == day + 5 * 3600, "the next morning")
	assert(times[3].start:getInt() == 2 * day + 6 * 3600, "on the day given")
	assert(TimetableFile.findTimes(timetables, {"R1", "X"}, nil) == nil)
end)

T.test("the file is checked without the map: the timetables, the circulations and their starts, also against the stations of the project", function()
	local data = {version = 1, timetables = {
		R1 = timetable("A", "B", "10:00"),
		R2 = timetable("B", "A", "10:25"),
		R3 = timetable("C", "A", "12:00"),
		R4 = {start = "x", stations = {{name = "A", km = "5"}}},
	}, circulations = {
		{id = "C1", start = {track = "T1"}, timetables = {"R1", "R2"}},
		{id = "C1", start = {sceneryEnd = "E W"}, timetables = {"R2", "R3", "R9"}},
		{id = "C3", start = {trainset = "bad"}, timetables = {}},
	}}
	local all = texts(TimetableFile.check(data))
	assert(not all:find("layover"), "a short layover is no problem, e.g. of a metro")
	-- A timetable starting before the one before it arrives, with its day given.
	-- R1 arrives at 10:20.
	local early = {timetables = {R1 = timetable("A", "B", "10:00"), R2 = timetable("B", "A", "10:10+0")}, circulations = {{id = "C", start = {track = "T"}, timetables = {"R1", "R2"}}}}
	assert(texts(TimetableFile.check(early)) == "Circulation C: timetable R2 starts before R1 arrives", texts(TimetableFile.check(early)))
	early.timetables.R2.start = "10:23+0"
	assert(texts(TimetableFile.check(early)) == "", "3 minutes after it: " .. texts(TimetableFile.check(early)))
	early.timetables.R2.start = "10:10"
	assert(texts(TimetableFile.check(early)) == "", "without the day: the next day, after it")
	for i, text in ipairs({
		"Timetable R4 has no valid start", "Timetable R4 has fewer than two stations", "the kilometer at station A is not a number",
		"its ID is used twice", "timetable R2 is in circulation C1 too",
		"timetable R9 is not in the file", "timetable R3 starts at C, not at A, where R2 ends", "Circulation C3: its trainset must start with `trainset`",
		"Circulation C3: it has no start", "Circulation C3: it has no timetables", "Circulation C1: its start through an end of the scenery needs a trainset",
	}) do
		assert(all:find(text, 1, true), "missing: " .. text .. "\n" .. all)
	end
	local stations = {A = {["1"] = true}, B = {["1"] = true}, Mid = {}}
	all = texts(TimetableFile.check({timetables = {R1 = timetable("A", "B", "10:00")}, circulations = {}}, {stations = stations}))
	assert(all == "Timetable R1: station B has no track 2", all)
	all = texts(TimetableFile.check({timetables = {R1 = timetable("A", "Z", "10:00")}, circulations = {}}, {stations = stations}))
	assert(all == "Timetable R1: there is no station Z in the project", all)
	local checked = {}
	TimetableFile.check({timetables = {R1 = timetable("A", "B", "10:00")}, circulations = {{id = "C", start = {track = "T"}, timetables = {"R1"}}}}, {
		checkTimetable = function(number) table.insert(checked, number) end,
		checkStart = function(start) table.insert(checked, start.track) end,
	})
	assert(table.concat(checked, ",") == "R1,T")
end)

T.test("a station of the map passed between two stops is told, and the stations beyond the scenery, not on the map, never are", function()
	-- On the map: A, B and C, in this order; X and Y are beyond the ends of the scenery.
	local order = {A = 1, B = 2, C = 3}
	local mapIndex = {findMissingStation = function(_, from, to)
		if not (order[from] and order[to]) then
			return nil
		end
		return math.abs(order[from] - order[to]) == 2 and "B" or nil
	end}
	local data = {start = "10:00", stations = {{name = "X"}, {name = "A"}, {name = "C"}, {name = "Y"}}}
	local problems = TimetableFile.findMissingStations("R1", data, mapIndex)
	assert(#problems == 1 and tostring(problems[1]):find("between A and C the train passes the station B", 1, true), texts(problems))
	data.stations = {{name = "X"}, {name = "A"}, {name = "B"}, {name = "C"}, {name = "Y"}}
	assert(#TimetableFile.findMissingStations("R1", data, mapIndex) == 0)
	-- The check of the file tells it with the index of the map.
	local file = {version = 1, timetables = {R1 = {start = "10:00", stations = {{name = "X"}, {name = "A"}, {name = "C"}}}}}
	assert(texts(TimetableFile.check(file, {mapIndex = mapIndex})):find("station B", 1, true))
	assert(#TimetableFile.check(file) == 0, "not without the map")
end)

T.test("a trainset is described by the number of its vehicles and the one with the driver, or the first one", function()
	local ep = "trainset rozklad t1 -0.1 -0.1 node -1 0 b10_1 dynamic pkp\\14xa b10_1 141a 0 passenger 115 0 enddynamic node -1 0 EP07-1036 dynamic pkp\\ep07 4E 4E-EP 0 reardriver 0 0 enddynamic endtrainset"
	local description = TimetableFile.describeTrainset(ep)
	assert(description and description:render("pl") == "2 poj., EP07-1036" and tostring(description) == "2 veh., EP07-1036", tostring(description))
	assert(tostring(TimetableFile.describeTrainset("trainset none t 0 0 node -1 0 SM42-550 dynamic pkp\\sm42 6D 6DA2 0 nobody 3 0 enddynamic endtrainset")) == "1 veh., SM42-550")
	assert(TimetableFile.describeTrainset("trainset x endtrainset") == nil and TimetableFile.describeTrainset(nil) == nil)
end)

T.test("the file written is the data in a fixed order, and reads back the same", function()
	local data = {version = 1, timetables = {R2 = timetable("B", "A", "10:25"), R1 = timetable("A", "B", "10:00")},
		circulations = {{timetables = {"R1", "R2"}, start = {trainset = "trainset x endtrainset", track = "T1"}, id = "C1"}}, trainsets = {"trainset y endtrainset"}}
	local text = TimetableFile.encode(data)
	assert(text == TimetableFile.encode(json.decode(text)), "the same each time")
	assert(text:find('"R1"', 1, true) < text:find('"R2"', 1, true), "the timetables by their numbers")
	assert(text:find('"start": "10:00",\n\t\t\t"category"', 1, true), "the start first: " .. text)
	assert(text:find('{\n\t\t\t"id": "C1",\n\t\t\t"start": {\n\t\t\t\t"track": "T1"', 1, true), "the ID and the start first: " .. text)
	assert(text:find('"name": "A",\n\t\t\t\t\t"track": "1"', 1, true), "the name of a station first: " .. text)
	local back = json.decode(text)
	assert(back.timetables.R1.stations[2].stopTime == 2 and back.circulations[1].timetables[2] == "R2" and back.trainsets[1] == "trainset y endtrainset")
	assert(not TimetableFile.encode({timetables = {}, circulations = {}}):find("trainsets"), "no trainsets without them")
end)

T.test("the number of a return is the other one of its pair, and the way back has the stations the other way, with the tracks of its ends", function()
	assert(TimetableFile.getReturnNumber("ROJ11899") == "ROJ10898" and TimetableFile.getReturnNumber("MPE1213") == "MPE2112")
	assert(TimetableFile.getReturnNumber("R12") == "R13" and TimetableFile.getReturnNumber("X") == nil and TimetableFile.getReturnNumber("R1", "R9") == "R9")
	local data = {category = "ROJ", stations = {
		{name = "A", track = "1", travelTime = 0, km = 0, speed = 80},
		{name = "M", travelTime = 9, stopTime = 2, km = 5},
		{name = "B", track = "2", travelTime = 7, km = 10},
	}}
	local back = TimetableFile.mirror(data, "R1", "4")
	assert(back.stations[1].name == "B" and back.stations[1].track == "4" and back.stations[3].name == "A" and back.stations[3].track == "1")
	assert(back.stations[2].travelTime == 7 and back.stations[2].stopTime == 2 and back.stations[3].travelTime == 9 and back.category == "ROJ")
	assert(TimetableFile.readReturn({["return"] = {turnaround = 15, number = "R5"}}) == 15 and select(2, TimetableFile.readReturn({["return"] = {number = "R5"}})) == "R5")
end)

T.test("a block of commands gives the timetables, each in a circulation with the trainset given right before it, and the other trainsets", function()
	local commands = TimetableFile.readCommands(table.concat({
		"# the session",
		"trainset none t 0 0",
		"node -1 0 SM42 dynamic a b c 0 headdriver 3 0 enddynamic",
		"endtrainset",
		"bc Rem_1",
		"trainset r t 0 0 node -1 0 EN57 dynamic a b c 0 headdriver 0 0 enddynamic endtrainset",
		'ttd Rem_4 R1 10:00 {"stations": [{"name": "A"}, {"name": "B", "travelTime": 5}]}',
	}, "\n"))
	assert(#commands == 4 and commands[1]:find("^st trainset none") and commands[1]:find("endtrainset$"), tostring(commands[1]))
	local data = TimetableFile.fromCommands(commands)
	assert(data.timetables.R1.start == "10:00" and data.circulations[1].id == "R1" and data.circulations[1].start.track == "Rem_4")
	assert(data.circulations[1].start.trainset:find("EN57") and #data.trainsets == 1 and data.trainsets[1]:find("SM42"))
end)

T.test("a disabled circulation is not checked, and is written with its ID", function()
	local data = {timetables = {R1 = timetable("A", "B", "10:00")}, circulations = {
		{id = "C1", disabled = true, start = {}, timetables = {"R1", "X"}},
		{id = "C2", start = {track = "T1"}, timetables = {"R1"}},
	}}
	assert(texts(TimetableFile.check(data)) == "", texts(TimetableFile.check(data)))
	assert(TimetableFile.isDisabled(data.circulations[1]) and not TimetableFile.isDisabled(data.circulations[2]))
	local enabled = TimetableFile.getEnabledCirculations(data)
	assert(#enabled == 1 and enabled[1].id == "C2")
	data.circulations[1].disabled = nil
	assert(texts(TimetableFile.check(data)) ~= "", "checked once enabled")
	data.circulations[1].disabled = true
	local text = TimetableFile.encode(data)
	assert(text:find('"id": "C1",\n\t\t\t"disabled": true,\n\t\t\t"start"', 1, true), text)
end)

T.test("the shunting programs are checked: the ID, the locomotive, the home track and the tasks, and on the map their tracks", function()
	local function program(tasks, fields)
		local data = {id = "P1", locomotive = "SM42-550", home = "H", tasks = tasks}
		for key, value in pairs(fields or {}) do
			data[key] = value
		end
		return data
	end
	local good = {start = "09:45", from = "A", to = "B", cars = "t"}
	assert(texts(TimetableFile.check({shunting = {program({good})}})) == "", "a good program")
	local problems = texts(TimetableFile.check({shunting = {
		program({good}, {locomotive = ""}),
		program({}, {id = "P2", home = 5}),
		program({{start = "9.45", from = "A", to = "B", cars = "x"}, {start = "10:00", from = "A"}, {start = "10:00", from = "H", to = "B"}}, {id = "P3"}),
	}}))
	local expected = table.concat({
		"Shunting program P1: no name of the locomotive in the scenery given",
		"Shunting program P2: no home track of the locomotive given",
		"Shunting program P2: no tasks",
		"Shunting program P3: task 1: bad start time",
		"Shunting program P3: task 1: the kind of the cars must be `t` (freight) or `o` (passenger)",
		"Shunting program P3: task 2: no track of the cars or target track given",
		"Shunting program P3: task 3: the track of the locomotive, the track of the cars and the target track must differ",
	}, "\n")
	assert(problems == expected, problems)
	assert(texts(TimetableFile.check({shunting = {program({good}), program({good})}})) == "Shunting program P1: another program has the same ID")
	-- On the map: B has no shunting target, C is on another schematic.
	local schematics = {H = "S1", A = "S1", C = "S2"}
	local options = {getShuntingSchematic = function(trackID) return schematics[trackID] end}
	problems = texts(TimetableFile.check({shunting = {program({good, {start = "10:00", from = "A", to = "C"}})}}, options))
	assert(problems == "Shunting program P1: task 1: track B has no shunting target\nShunting program P1: task 2: tracks H, A, C have no shunting targets on one schematic", problems)
end)

T.test("a task of a shunting program may take a number of the cars and say whether they are coupled on the target track", function()
	local function check(task)
		task.start, task.from, task.to = "09:00", "A", "B"
		return texts(TimetableFile.check({shunting = {{id = "P1", locomotive = "L", home = "H", tasks = {task}}}}))
	end
	assert(check({count = 3, couple = false}) == "")
	assert(check({count = 0}) == "Shunting program P1: task 1: the number of the cars must be an integer greater than 0")
	assert(check({count = 1.5}) ~= "" and check({count = "3"}) ~= "")
	assert(check({couple = "no"}) == "Shunting program P1: task 1: the coupling must be `true` or `false`")
	local text = TimetableFile.encode({shunting = {{id = "P1", tasks = {{couple = false, count = 2, to = "B", from = "A", start = "09:00"}}}}})
	assert(text:find('"to": "B",\n\t\t\t\t\t"count": 2,\n\t\t\t\t\t"couple": false\n', 1, true), text)
end)

T.test("a task of a shunting program tied to a train is checked: the train stopping at the station, and the track of the train left out", function()
	-- R1 from A through Mid (a stop) to B, R2 back.
	local timetables = {R1 = timetable("A", "B", "10:00"), R2 = timetable("B", "A", "11:00")}
	local stations = {H = "Mid", X = "Mid", Y = "Mid"}
	local options = {getStationForTrack = function(trackID) return stations[trackID] end}
	local function check(task)
		local data = {timetables = timetables, shunting = {{id = "P1", locomotive = "L", home = "H", tasks = {task}}}}
		return texts(TimetableFile.check(data, options))
	end
	assert(check({train = "R1", at = "arrival", minutes = 10, to = "X", trainLocomotive = "leaves"}) == "")
	assert(check({train = "R1", at = "departure", minutes = 20, from = "X"}) == "")
	local function only(task, english)
		local text = check(task)
		assert(text == "Shunting program P1: task 1: " .. english, text)
	end
	only({train = "R9", at = "arrival", to = "X"}, "there is no timetable R9")
	only({train = "R1", at = "arrival", from = "Y", to = "X"}, "the track of the train is taken from the train, and is not given")
	only({train = "R1", at = "departure", from = "X", trainLocomotive = "stays"}, "the locomotive of the train may only stay or leave, and only after its arrival")
	only({train = "R1", at = "later", to = "X"}, "a train needs its arrival or its departure")
	only({train = "R1", at = "arrival", to = "X", minutes = -1}, "the minutes must be a number not less than 0")
	only({train = "R1", at = "arrival", to = "X", start = "10:00"}, "both a start time and a train are given")
	only({train = "R1", at = "arrival"}, "no track of the cars or target track given")
	-- The home track at the first station of R1, which it does not arrive at, but leaves.
	stations.H = "A"
	only({train = "R1", at = "arrival", to = "X"}, "train R1 does not stop at station A")
	assert(check({train = "R1", at = "departure", from = "X"}) == "")
	assert(TimetableFile.findTrainStop(timetables.R1, "Mid", "arrival") == 2 and TimetableFile.findTrainStop(timetables.R1, "B", "departure") == nil)
	-- A home track of no station, e.g. a siding: the station of the tracks of the tasks.
	stations.H = nil
	assert(check({train = "R1", at = "arrival", to = "X"}) == "")
	stations.X = nil
	local text = check({train = "R1", at = "arrival", to = "X"})
	assert(text == "Shunting program P1: neither the home track nor the tracks of the tasks belong to a station, so where the trains of the tasks stop is not known", text)
end)

T.test("a task tied to a train has no time, and the next tasks follow the last one with a time", function()
	local Time = require("lua.core.Time")
	local times = assert(TimetableFile.findShuntingTimes({{train = "R1"}, {start = "10:00"}, {train = "R2"}, {start = "09:00"}}, Time.hm(8, 0)))
	assert(times[1] == false and times[3] == false)
	assert(times[2]:getInt() == Time.hm(10, 0):getInt() and times[4]:getInt() == Time.dhms(1, 9, 0, 0):getInt(), tostring(times[4]))
end)

T.test("the tasks of a shunting program start at the earliest on their times, each on the first day it can at or after the one before it", function()
	local Time = require("lua.core.Time")
	local times = assert(TimetableFile.findShuntingTimes({{start = "23:30"}, {start = "00:15"}, {start = "08:00+1"}, {start = "07:00"}}, Time.dhms(0, 23, 0, 0)))
	assert(times[1]:getInt() == Time.dhms(0, 23, 30, 0):getInt(), tostring(times[1]))
	assert(times[2]:getInt() == Time.dhms(1, 0, 15, 0):getInt(), "the next day: " .. tostring(times[2]))
	assert(times[3]:getInt() == Time.dhms(1, 8, 0, 0):getInt(), "the day given: " .. tostring(times[3]))
	assert(times[4]:getInt() == Time.dhms(2, 7, 0, 0):getInt(), "after the one before it: " .. tostring(times[4]))
	-- A session starting later: the first task is on the day nearest to it, so late.
	times = assert(TimetableFile.findShuntingTimes({{start = "09:45"}}, Time.dhms(0, 10, 30, 0)))
	assert(times[1]:getInt() == Time.dhms(0, 9, 45, 0):getInt())
	assert(TimetableFile.findShuntingTimes({{start = "x"}}, nil) == nil)
end)

T.test("the shunting programs are written with their keys and their tasks in a fixed order", function()
	local data = {version = 1, timetables = {}, circulations = {}, shunting = {{tasks = {{to = "B", cars = "o", from = "A", start = "09:45"}}, home = "H", locomotive = "SM42-550", id = "P1"}}}
	local text = TimetableFile.encode(data)
	assert(text == TimetableFile.encode(json.decode(text)), "the same each time")
	assert(text:find('{\n\t\t\t"id": "P1",\n\t\t\t"locomotive": "SM42-550",\n\t\t\t"home": "H",\n\t\t\t"tasks": [', 1, true), text)
	assert(text:find('{\n\t\t\t\t\t"start": "09:45",\n\t\t\t\t\t"from": "A",\n\t\t\t\t\t"to": "B",\n\t\t\t\t\t"cars": "o"\n', 1, true), text)
	assert(not TimetableFile.encode({timetables = {}, circulations = {}}):find("shunting"), "no shunting without programs")
end)

T.test("the JSON of a shunting program has its keys in a fixed order, so that a program is compared by it", function()
	local a = {id = "P1", locomotive = "SM42", home = "H", tasks = {{start = "09:00", from = "A", to = "B", count = 2}}}
	local b = {tasks = {{count = 2, to = "B", from = "A", start = "09:00"}}, home = "H", locomotive = "SM42", id = "P1"}
	local json = TimetableFile.encodeShuntingProgram(a)
	assert(json == TimetableFile.encodeShuntingProgram(b) and json:find('"id".*"locomotive".*"home".*"tasks".*"start".*"from".*"to".*"count"'), json)
	b.tasks[1].to = "C"
	assert(TimetableFile.encodeShuntingProgram(b) ~= json)
end)

T.test("a task of a shunting program takes as many cars as fit, and may take them in pieces", function()
	local function problems(task)
		local list = {}
		TimetableFile.checkShunting({{id = "P", locomotive = "L", home = "H", tasks = {task}}}, nil, list)
		return list
	end
	assert(#problems({start = "09:00", from = "A", to = "B", count = "fill", pieces = true}) == 0)
	assert(#problems({start = "09:00", from = "A", to = "B", count = "all"}) == 1)
	assert(#problems({start = "09:00", from = "A", to = "B", pieces = "yes"}) == 1)
	local json = TimetableFile.encodeShuntingProgram({id = "P", tasks = {{pieces = true, couple = false, count = "fill", start = "09:00"}}})
	assert(json:find('"count": "fill".*"couple": false.*"pieces": true'), json)
end)

T.test("the shunting of a train with its own locomotive at a station is a list of actions dropping or picking up cars, at a stop before the last station", function()
	local function problemOf(shunting, index, stopTime)
		local data = timetable("A", "B", "10:00")
		data.stations[index or 2].shunting = shunting
		if stopTime == false then
			data.stations[2].stopTime = nil
		end
		local problems = TimetableFile.checkTimetable("R1", data)
		return problems[1] and problems[1]:toText("en") or nil
	end
	assert(problemOf({{drop = 2, to = "Rem_It10"}, {drop = 1, to = "Rem_It12", couple = true}, {pickup = "Rem_It14"}, {pickup = "Rem_It14", count = 3}}) == nil)
	assert(problemOf({{drop = 2, to = "Rem_It10"}}, 1) == nil, "at the first station, where it starts")
	assert(problemOf({}) == nil, "no actions")
	assert(problemOf("o2 Rem_It10"):find("list of actions", 1, true))
	assert(problemOf({{drop = 2, to = "Rem_It10"}}, 3):find("ends its run", 1, true))
	assert(problemOf({{drop = 2, to = "Rem_It10"}}, 2, false):find("does not stop", 1, true))
	assert(problemOf({{drop = 2}}):find("action 1: an action has either", 1, true))
	assert(problemOf({{pickup = "Rem_It14"}, {drop = 0, to = "Rem_It10"}}):find("action 2: the number of the cars", 1, true))
	assert(problemOf({{pickup = "Rem_It14", count = 1.5}}):find("whole number", 1, true))
	assert(problemOf({{drop = 1, to = "Rem_It10", couple = "yes"}}):find("`couple`", 1, true))
	assert(problemOf({{pickup = "Rem_It14", to = "Rem_It10"}}):find("an action has either", 1, true))
	-- Leaving the last cars, or all of them, on the track of the train.
	assert(problemOf({{leave = 2}, {leave = true}}) == nil)
	assert(problemOf({{leave = 0}}):find("`leave` must be", 1, true))
	assert(problemOf({{leave = false}}):find("`leave` must be", 1, true))
	assert(problemOf({{leave = 2, to = "Rem_It10"}}):find("an action has either", 1, true))
	-- With the map, the tracks have to be shunting targets.
	local data = {version = 1, timetables = {R1 = timetable("A", "B", "10:00")}, circulations = {}}
	data.timetables.R1.stations[2].shunting = {{drop = 1, to = "Rem_It10"}, {pickup = "Nowhere"}}
	local problems = TimetableFile.check(data, {getShuntingSchematic = function(trackID) return trackID == "Rem_It10" and {} or nil end})
	assert(#problems == 1 and problems[1]:toText("en"):find("action 2", 1, true) and problems[1]:toText("en"):find("Nowhere", 1, true), problems[1] and problems[1]:toText("en"))
end)

T.test("the actions of the shunting of a station are written with their keys in a fixed order", function()
	local data = {version = 1, timetables = {R1 = timetable("A", "B", "10:00")}, circulations = {}}
	data.timetables.R1.stations[2].shunting = {{couple = true, to = "Rem_It10", drop = 2}, {count = 1, pickup = "Rem_It14"}, {leave = true}}
	local text = TimetableFile.encode(data)
	assert(text:find('"leave": true', 1, true), text)
	local drop, to, couple = text:find('"drop"', 1, true), text:find('"to"', 1, true), text:find('"couple"', 1, true)
	local pickup, count = text:find('"pickup"', 1, true), text:find('"count"', 1, true)
	assert(drop < to and to < couple and couple < pickup and pickup < count, text)
	assert(text:find('"stopTime": 2,\n\t*"shunting"'), "after the other keys of the station: " .. text)
	assert(json.decode(text).timetables.R1.stations[2].shunting[1].drop == 2)
end)

T.test("the stations of the map a timetable misses are added, with the travel time and the kilometer split by the distances", function()
	-- On the map: A, B, C and D, in this order, with B 1 and C 3 tiles after the station before it, and D 1 tile after C.
	local order, distance = {A = 1, B = 2, C = 3, D = 4}, {B = 1, C = 3, D = 1}
	local names = {"A", "B", "C", "D"}
	local mapIndex = {
		findMissingStation = function(_, from, to)
			return order[from] and order[to] and order[to] - order[from] > 1 and names[order[from] + 1] or nil
		end,
		getNextStops = function(_, from)
			local stops, total = {}, 0
			for i = order[from] + 1, #names do
				total = total + distance[names[i]]
				table.insert(stops, {name = names[i], distance = total})
			end
			return stops
		end,
	}
	local data = {start = "10:00", stations = {{name = "X"}, {name = "A", km = 0}, {name = "D", travelTime = 10, km = 10, speed = 80, stopTime = 1}, {name = "Y", travelTime = 5}}}
	local added = TimetableFile.addMissingStations(data, mapIndex)
	assert(table.concat(added, ",") == "B,C", table.concat(added, ","))
	local list = {}
	for i, station in ipairs(data.stations) do
		list[i] = string.format("%s %s %s %s %s", station.name, tostring(station.travelTime), tostring(station.km), tostring(station.speed), tostring(station.stopTime))
	end
	-- A to D: 10 minutes over 5 tiles, B after 1 (2 minutes), C after 3 more (6 minutes of the 8 left), D after 1.
	assert(table.concat(list, "|") == "X nil nil nil nil|A nil 0 nil nil|B 2 2 80 nil|C 6 8 80 nil|D 2 10 80 1|Y 5 nil nil nil", table.concat(list, "|"))
	assert(#TimetableFile.addMissingStations(data, mapIndex) == 0, "none left")
end)

T.test("the first station has no travel time, and the first and the final ones have no stopping time: the train departs at the start", function()
	assert(not TimetableFile.isStationFieldUsed("travelTime", 1, 3) and TimetableFile.isStationFieldUsed("travelTime", 2, 3))
	assert(not TimetableFile.isStationFieldUsed("stopTime", 1, 3) and TimetableFile.isStationFieldUsed("stopTime", 2, 3))
	assert(not TimetableFile.isStationFieldUsed("stopTime", 3, 3) and TimetableFile.isStationFieldUsed("track", 1, 3))
	local Time = require("lua.core.Time")
	local data = {stations = {{name = "A", travelTime = 3, stopTime = 2}, {name = "B", travelTime = 5, stopTime = 1}, {name = "C", travelTime = 4, stopTime = 9}}}
	local times = TimetableFile.getStationTimes(data, Time.hm(10, 0))
	assert(times[1].arrival == Time.hm(10, 0) and times[1].departure == Time.hm(10, 0))
	assert(times[2].arrival == Time.hm(10, 5) and times[2].departure == Time.hm(10, 6))
	assert(times[3].arrival == Time.hm(10, 10) and times[3].departure == nil)
	assert(TimetableFile.getDuration(data) == 10 * 60, "the same as the times")
end)

T.test("only a circulation of a locomotive and ones of cars, each of a group, may share a timetable", function()
	local whole, loco, cars, otherLoco = {id = "W", timetables = {"R1"}}, {id = "L", part = "locomotive", timetables = {"R1"}},
		{id = "C", part = "cars", timetables = {"R1"}}, {id = "L2", part = "locomotive", timetables = {}}
	local otherCars = {id = "C2", part = "cars", timetables = {}}
	assert(TimetableFile.canShare(loco, cars) and not TimetableFile.canShare(loco, otherLoco) and not TimetableFile.canShare(whole, cars))
	assert(TimetableFile.canShare(cars, otherCars), "two groups of cars")
	assert(TimetableFile.findSharingConflict({loco, cars}, cars, "R1") == nil)
	assert(TimetableFile.findSharingConflict({loco, cars}, otherCars, "R1") == nil)
	assert(TimetableFile.findSharingConflict({loco, cars}, otherLoco, "R1") == loco)
	assert(TimetableFile.findSharingConflict({whole, cars}, cars, "R1") == whole)
end)

---Returns a trainset of vehicles of the given names, with a driver in the first one.
local function namedTrainset(...)
	local nodes = {}
	for i, name in ipairs({...}) do
		nodes[i] = "node -1 0 " .. name .. " dynamic pkp\\ep07 ep07 ep07 0 " .. (i == 1 and "headdriver" or "nobody") .. " 3 0 enddynamic"
	end
	return "trainset x t1 0 0 " .. table.concat(nodes, " ") .. " endtrainset"
end

T.test("the groups of cars going on with the locomotive and the ones left behind are told, and a split needs their vehicles and one next timetable", function()
	local a, b, c = {id = "A"}, {id = "B"}, {id = "C"}
	local going, staying, stayingNext, mixed = TimetableFile.splitGroups("R2", {{circulation = a, next = "R2"}, {circulation = b, next = "R3"}, {circulation = c, next = "R3"}})
	assert(#going == 1 and going[1] == a and #staying == 2 and stayingNext == "R3" and not mixed)
	going, staying, stayingNext, mixed = TimetableFile.splitGroups("R2", {{circulation = a, next = "R2"}, {circulation = b, next = "R3"}, {circulation = c}})
	assert(#going == 1 and #staying == 2 and mixed, "one to R3, one to none")
	going, staying = TimetableFile.splitGroups(nil, {{circulation = a}, {circulation = b}})
	assert(#going == 2 and #staying == 0, "all end with the locomotive")
	going, staying, stayingNext, mixed = TimetableFile.splitGroups(nil, {{circulation = a}, {circulation = b, next = "R3"}})
	assert(#going == 1 and going[1] == a and staying[1] == b and stayingNext == "R3" and not mixed, "A ends with the locomotive, B goes on")
	-- The vehicles of a group: its own, or of its trainset.
	assert(table.concat(TimetableFile.getGroupVehicles({vehicles = {"B10-1", "B10-2"}}), ",") == "B10-1,B10-2")
	assert(table.concat(TimetableFile.getGroupVehicles({start = {trainset = namedTrainset("B10-3")}}), ",") == "B10-3")
	assert(#TimetableFile.getGroupVehicles({start = {track = "T"}}) == 0)
	-- R1 A → B: the locomotive and the group G1 go on to R2, G2 waits for R3; G3 goes to R4: mixed. G1 has no vehicles named.
	local data = {timetables = {R1 = timetable("A", "B", "10:00"), R2 = timetable("B", "C", "11:00"), R3 = timetable("B", "D", "12:00"), R4 = timetable("B", "E", "12:00")},
		circulations = {
			{id = "L", part = "locomotive", start = {track = "T", trainset = namedTrainset("EP07-1", "B10-1", "B10-2", "B10-3")}, timetables = {"R1", "R2"}},
			{id = "G1", part = "cars", start = {track = "T"}, timetables = {"R1", "R2"}},
			{id = "G2", part = "cars", start = {track = "T"}, vehicles = {"B10-2", "B10-9"}, timetables = {"R1", "R3"}},
			{id = "G3", part = "cars", start = {track = "T"}, vehicles = {"B10-3"}, timetables = {"R1", "R4"}},
			{id = "L2", part = "locomotive", start = {track = "U"}, timetables = {"R3"}},
			{id = "L3", part = "locomotive", start = {track = "U"}, timetables = {"R4"}},
			{id = "W", vehicles = {"x"}, start = {track = "T"}, timetables = {"R9"}},
		}}
	data.timetables.R9 = timetable("A", "B", "13:00")
	local problems = texts(TimetableFile.check(data))
	assert(problems:find("Circulation G2: vehicle B10-9 is not in the trainset it starts with", 1, true), problems)
	assert(problems:find("Circulation G2: after timetable R1 the groups left by the locomotive go on to different timetables (R3, R4), but can wait for one only", 1, true), problems)
	assert(problems:find("Circulation G1: after timetable R1 its group stays with the locomotive while others are left, but its vehicles are not known", 1, true), problems)
	assert(problems:find("Circulation W: `vehicles` must be a list", 1, true), problems)
	assert(not problems:find("twice", 1, true) and not problems:find("joins", 1, true), problems)
	-- Two trainsets of circulations starting together.
	data.circulations[2].start.trainset = namedTrainset("B10-7")
	problems = texts(TimetableFile.check(data))
	assert(problems:find("Circulation G1: its trainset and the one of circulation L, starting together with it, cannot both be given", 1, true), problems)
	-- Groups coming from other trains: taken at the first station, as the locomotive brings the others, also from two.
	data.circulations[4].timetables = {"R9", "R1", "R4"}
	data.timetables.R8 = timetable("A", "B", "08:00")
	data.circulations[3].timetables = {"R8", "R1", "R3"}
	problems = texts(TimetableFile.check(data))
	assert(not problems:find("different trains", 1, true) and not problems:find("does not work yet", 1, true), problems)
end)

T.test("a group of cars joins a train on its way where its previous timetable ends, or at the first station, taken from another track", function()
	-- G1 comes with the locomotive in R1 from A; G2 ends P1 at Mid, and joins R1 there; G3 ends P2 at A, and joins R1 there.
	local r1 = timetable("A", "B", "10:00")
	local p1, p2 = timetable("C", "Mid", "09:00"), timetable("C", "A", "09:00")
	p1.stations[3].track = "5"
	assert(TimetableFile.findJoinStation(p1, r1) == 2)
	assert(TimetableFile.findJoinStation(p2, r1) == nil, "at the first station: not on the way")
	assert(TimetableFile.findJoinStation(timetable("C", "B", "09:00"), r1) == nil, "at the end: no")
	-- The time: R1 departs from Mid at 10:11, after P1 has arrived at 09:18.
	local times = assert(TimetableFile.findTimes({P1 = p1, R1 = r1}, {"P1", "R1"}, nil))
	assert(times[2].start:str() == "10:00" and times[2].joinAt:str() == "10:11", times[2].start:str())
	-- R1 at 08:00 reaches Mid before P1 arrives there: on the next day.
	local early = timetable("A", "B", "08:00")
	times = assert(TimetableFile.findTimes({P1 = p1, R1 = early}, {"P1", "R1"}, nil))
	assert(times[2].start:getInt() == Time.hm(8, 0):getInt() + Time.DAY, times[2].start:str())
	local data = {timetables = {R1 = r1, P1 = p1, P2 = p2},
		circulations = {
			{id = "L", part = "locomotive", start = {track = "T"}, timetables = {"R1"}},
			{id = "G1", part = "cars", start = {track = "T"}, timetables = {"R1"}},
			{id = "G2", part = "cars", start = {track = "U"}, timetables = {"P1", "R1"}},
			{id = "G3", part = "cars", start = {track = "V"}, timetables = {"P2", "R1"}},
			{id = "LP", part = "locomotive", start = {track = "U"}, timetables = {"P1"}},
			{id = "LQ", part = "locomotive", start = {track = "V"}, timetables = {"P2"}},
		}}
	assert(texts(TimetableFile.check(data)) == "", texts(TimetableFile.check(data)))
	local list = {}
	for i = 2, 4 do
		local circulation = data.circulations[i]
		list[i - 1] = {circulation = circulation, previous = circulation.timetables[#circulation.timetables - 1],
			origin = TimetableFile.getOrigin(circulation, #circulation.timetables)}
	end
	local _, atEnd, joins = TimetableFile.findSplits(data.timetables, "R1", nil, list)
	assert(#joins == 1 and joins[1].index == 2 and joins[1].groups[1].id == "G2" and #atEnd.going == 3)
	local atStart, first = TimetableFile.findStartJoins(data.timetables, "R1", "start T", list)
	assert(#atStart == 1 and atStart[1].circulation.id == "G3" and first == nil)
	-- The locomotive comes alone: to G1, and then G3 joins (G2 joins on the way); both end with R1, in the order of the file.
	atStart, first = TimetableFile.findStartJoins(data.timetables, "R1", "start W", list)
	assert(#atStart == 1 and atStart[1].circulation.id == "G3" and first == "start T", "the locomotive comes alone: " .. tostring(first))
	-- Taken from the track of the train itself, and where it does not stop.
	p1.stations[3].track = "1"
	r1.stations[2].track = "1"
	p2.stations[3].track = "1"
	local problems = texts(TimetableFile.check(data))
	assert(problems:find("Circulation G2: the group waits for timetable R1 at Mid on track 1, where the train itself stands", 1, true), problems)
	assert(problems:find("Circulation G3: the group waits for timetable R1 at A on track 1, where the train itself stands", 1, true), problems)
	-- The train comes to another track there: it backs to the group on the track it starts from.
	local function joined(track)
		local own, other = timetable("Z", "A", "08:00"), timetable("Y", "A", "08:10")
		local start = timetable("A", "B", "10:00")
		own.stations[#own.stations].track, other.stations[#other.stations].track, start.stations[1].track = track, "4", "4"
		return texts(TimetableFile.check({timetables = {P = own, Q = other, R = start}, circulations = {
			{id = "L", part = "locomotive", start = {track = "T"}, timetables = {"P", "R"}}, {id = "C", part = "cars", start = {track = "T"}, timetables = {"P", "R"}},
			{id = "L2", part = "locomotive", start = {track = "U"}, timetables = {"Q"}}, {id = "G", part = "cars", start = {track = "U"}, timetables = {"Q", "R"}}}}))
	end
	assert(joined("12") == "", joined("12"))
	assert(joined("4"):find("Circulation G: the group waits for timetable R at A on track 4, where the train itself stands", 1, true), joined("4"))
	assert(joined(nil):find("where the train itself stands", 1, true), "not known")
	-- A stopping time of zero is no stop either.
	for _, stopTime in ipairs({false, 0}) do
		---@diagnostic disable-next-line: assign-type-mismatch
		r1.stations[2].stopTime = stopTime or nil
		problems = texts(TimetableFile.check(data))
		assert(problems:find("Circulation G2: the group joins timetable R1 at Mid, where P1 ends, but the train does not stop there", 1, true), problems)
	end
	-- A group starting on a track at Mid, e.g. put there by a shunting program, joins R1 there, with the map known.
	r1.stations[2].stopTime = 2
	assert(TimetableFile.findJoinStation(nil, r1, "Mid") == 2 and TimetableFile.findJoinStation(nil, r1, "A") == nil)
	data.circulations[3] = {id = "G2", part = "cars", start = {track = "M5"}, timetables = {"R1"}}
	p2.stations[3].track = "4"
	local function stationOf(trackID) return trackID == "M5" and "Mid" or nil end
	assert(texts(TimetableFile.check(data, {getStationForTrack = stationOf})) == "", texts(TimetableFile.check(data, {getStationForTrack = stationOf})))
	-- Without the map, it is taken at the start, as G3 is.
	assert(texts(TimetableFile.check(data)) == "", texts(TimetableFile.check(data)))
	-- Starting there together with the locomotive, in its train: not a join.
	local locomotive = {circulation = {start = {track = "M5"}}, index = 1}
	assert(TimetableFile.getGroupStartStation(data.circulations[3], 1, locomotive, stationOf) == nil)
	assert(TimetableFile.getGroupStartStation(data.circulations[3], 1, data.circulations[1] and {circulation = data.circulations[1], index = 1}, stationOf) == "Mid")
end)

T.test("the groups of cars are taken in the order they leave the train: the ones leaving first are taken first, to be at its end", function()
	-- R1 A → Mid → B. From "x": a group going on with the locomotive to R2; from "y": one left at Mid for M1; from "z" and "w": ones ending with R1.
	local r1 = timetable("A", "B", "10:00")
	local timetables = {R1 = r1, R2 = timetable("B", "C", "11:00"), M1 = timetable("Mid", "C", "10:30")}
	local groups = {{origin = "x", next = "R2"}, {origin = "z"}, {origin = "y", next = "M1"}, {origin = "w"}, {origin = "x"}}
	assert(table.concat(TimetableFile.orderOrigins(timetables, "R1", "R2", groups), ",") == "y,x,z,w", "x leaves as early as its group ending with R1, and comes first of those in the list")
	groups[5] = nil
	assert(table.concat(TimetableFile.orderOrigins(timetables, "R1", "R2", groups), ",") == "y,z,w,x")
	assert(table.concat(TimetableFile.orderOrigins(timetables, "R1", nil, groups), ",") == "y,x,z,w", "without the next timetable of the locomotive, x is left at the end, and the others stay with it")
end)

T.test("a group joining a train is put at the end it can be left from: the rear one if it leaves before the others, unless the train turns", function()
	-- R1: A, J, K, M, B. The groups join at J, and may be left at K (for K1) or at M (for M1), or go on with the locomotive to R2.
	local names = {"A", "J", "K", "M", "B"}
	local r1 = {start = "10:00", category = "R", stations = {}}
	for i, name in ipairs(names) do
		r1.stations[i] = {name = name, travelTime = i > 1 and 5 or nil, stopTime = 5}
	end
	local timetables = {R1 = r1, R2 = timetable("B", "C", "11:30"), K1 = timetable("K", "C", "11:00"), M1 = timetable("M", "C", "11:00"),
		P = timetable("X", "J", "09:00"), Q = timetable("Y", "J", "09:00")}
	local turns = {}
	---@param joining table<string, string|false> The next timetables of the groups joining at J, by the timetables they come by.
	---@param own (string|false)[] The next timetables of the groups in the train already.
	local function order(joining, own)
		local groups, list = {}, {}
		for i, next in ipairs(own) do
			table.insert(groups, {next = next or nil, previous = "O", origin = "own"})
		end
		for i, previous in ipairs({"P", "Q"}) do
			if joining[previous] ~= nil then
				local group = {next = joining[previous] or nil, previous = previous, origin = previous}
				table.insert(groups, group)
				table.insert(list, group)
			end
		end
		local origins, places = TimetableFile.orderJoins(timetables, "R1", 2, "R2", groups, list, function(i) return turns[i] == true end)
		local texts = {}
		for i, origin in ipairs(origins) do
			texts[i] = origin .. ":" .. tostring(places[origin])
		end
		return table.concat(texts, " ")
	end
	assert(order({P = "K1"}, {"R2"}) == "P:rear", "left at K, the train's own cars go on")
	assert(order({P = "M1"}, {"K1"}) == "P:front", "the own ones are left first")
	assert(order({P = false}, {"R2"}) == "P:rear", "left at the end, where the others go on with the locomotive")
	assert(order({P = "R2"}, {false}) == "P:front")
	assert(order({P = "K1"}, {"K1"}) == "P:nil" and order({P = "K1"}, {}) == "P:nil", "all together, or a locomotive without cars: anywhere")
	assert(order({P = "M1"}, {"K1", "R2"}) == "P:front", "it should be between them: the group left first decides")
	-- Two groups: the rear ones first, the one leaving first the farthest at the end.
	assert(order({P = "K1", Q = "M1"}, {"R2"}) == "Q:rear P:rear", order({P = "K1", Q = "M1"}, {"R2"}))
	assert(order({P = "R2", Q = "K1"}, {"M1"}) == "Q:rear P:front", order({P = "R2", Q = "K1"}, {"M1"}))
	assert(order({P = "R2", Q = "M1"}, {"K1"}) == "Q:front P:front", order({P = "R2", Q = "M1"}, {"K1"}))
	assert(order({P = "R2", Q = "M1"}, {}) == "Q:nil P:nil", "a locomotive without cars takes them as they leave: " .. order({P = "R2", Q = "M1"}, {}))
	-- The train changes its direction at K: a group left at K is not affected, one left at M is left from the end which is the front one at J.
	turns = {[3] = true}
	assert(order({P = "K1"}, {"R2"}) == "P:rear")
	assert(order({P = "M1"}, {"R2"}) == "P:front" and order({P = "R2"}, {"M1"}) == "P:rear")
	assert(order({P = "R2", Q = "M1"}, {}) == "P:nil Q:nil", "the one left at M next to the locomotive now: " .. order({P = "R2", Q = "M1"}, {}))
	-- And back at M: left at the end from the rear one again.
	turns = {[3] = true, [4] = true}
	assert(order({P = false}, {"R2"}) == "P:rear" and order({P = "M1"}, {"R2"}) == "P:front")
end)

T.test("a group of cars without any car of the trainset it starts with is told, but not one whose cars are given nowhere", function()
	local function cars(id, vehicles)
		return {id = id, part = "cars", start = {track = "T"}, vehicles = vehicles, timetables = {"R1"}}
	end
	---Returns the IDs of the groups found empty among the given ones, starting with a locomotive L and the cars A and B.
	local function empty(...)
		local data = {circulations = {{id = "L", part = "locomotive", start = {track = "T", trainset = namedTrainset("L", "A", "B")}, timetables = {"R1"}}, ...}}
		local ids = {}
		for i, circulation in ipairs(TimetableFile.findEmptyGroups(data)) do
			ids[i] = circulation.id
		end
		return table.concat(ids, ",")
	end
	assert(empty(cars("G1")) == "" and empty(cars("G1", {"a"}), cars("G2")) == "", "the rest of the cars")
	assert(empty(cars("G1", {"a", "B"}), cars("G2")) == "G2", "none left")
	assert(empty(cars("G1", {"A", "B"}), cars("G2", {"X"}), cars("G3", {"L"})) == "G2,G3", "not there, and the locomotive")
	assert(empty(cars("G1"), cars("G2")) == "G1,G2", "nobody knows whose the cars are")
	-- Not together with the trainset, or disabled.
	local other, disabled = cars("G2"), cars("G3")
	other.start.track, disabled.disabled = "U", true
	assert(empty(cars("G1", {"A", "B"}), other, disabled) == "")
	-- The trainset given by a group of cars.
	local giver = cars("G1", {"L", "A"})
	giver.start.trainset = "trainset x t1 0 0 node -1 0 A dynamic a b c 0 nobody 0 0 enddynamic endtrainset"
	assert(#TimetableFile.findEmptyGroups({circulations = {giver, cars("G2")}}) == 1 and #TimetableFile.findEmptyGroups({circulations = {giver}}) == 0)
	-- A whole train has no groups, and a trainset which cannot be read is told elsewhere.
	giver.part, giver.start.trainset = nil, giver.start.trainset
	assert(#TimetableFile.findEmptyGroups({circulations = {giver, cars("G2")}}) == 0)
	local problems = texts(TimetableFile.check({timetables = {R1 = timetable("A", "B", "10:00")}, circulations = {
		{id = "L", part = "locomotive", start = {track = "T", trainset = namedTrainset("L", "A")}, timetables = {"R1"}}, cars("G1", {"A"}), cars("G2")}}))
	assert(problems == "Circulation G2: the group has no cars in the trainset it starts with", problems)
end)

T.test("the groups starting with a locomotive must stand so that the ones left are away from it", function()
	local timetables = {R1 = timetable("A", "B", "10:00"), M1 = timetable("Mid", "C", "10:30"), R2 = timetable("B", "D", "12:00")}
	local function check(turns, ...)
		local groups = {}
		for i, next in ipairs({...}) do
			groups[i] = {id = "G" .. i, timetables = {"R1", next or nil}}
		end
		local problems = TimetableFile.checkGroupOrder({timetables = timetables}, {timetables = {"R1", "R2"}}, groups, function(i) return turns[i] == true end)
		return #problems > 0 and tostring(problems[1]) or nil
	end
	assert(check({}, "R2", "M1") == nil and check({}, "R2", false) == nil and check({}, "M1", "M1") == nil)
	local problem = assert(check({}, "M1", "R2"))
	assert(problem:find("group G1 is left at Mid of timetable R1, and G2 is not", 1, true), problem)
	assert(assert(check({}, false, "R2")):find("left at B"))
	-- Changing the direction at the station itself does not matter for the group left there, but it does for the ones left later.
	assert(check({[2] = true}, "R2", "M1") == nil and check({[2] = true}, false, "R2") == nil and check({[2] = true}, "R2", false) ~= nil)
end)

T.test("a group of cars is left on the way of its train where its next timetable starts, and the train goes on with the other groups", function()
	local r1, m1 = timetable("A", "B", "10:00"), timetable("Mid", "C", "10:30")
	assert(TimetableFile.findLeaveStation(r1, m1) == 2, "at Mid, which gives no track")
	assert(TimetableFile.findLeaveStation(r1, timetable("B", "C", "11:00")) == nil, "at the end: not on the way")
	assert(TimetableFile.findLeaveStation(r1, timetable("A", "C", "11:00")) == nil, "at the first station")
	r1.stations[2].track = "3"
	assert(TimetableFile.findLeaveStation(r1, m1) == nil, "from another track")
	r1.stations[2].track = nil
	-- Its time: the arrival at Mid, and the departure from there.
	local times = assert(TimetableFile.findTimes({R1 = r1, M1 = m1}, {"R1", "M1"}, nil))
	assert(times[1].arrival:str() == "10:09" and times[1].departure:str() == "10:11", times[1].arrival:str())
	-- The locomotive and G1 go on to R2; G2 is left at Mid for M1, G3 for M2, and G4 for M1 too.
	local data = {timetables = {R1 = r1, R2 = timetable("B", "C", "11:00"), M1 = m1, M2 = timetable("Mid", "E", "10:40")},
		circulations = {
			{id = "L", part = "locomotive", start = {track = "T", trainset = namedTrainset("EP07-1", "B10-1", "B10-2")}, timetables = {"R1", "R2"}},
			{id = "G1", part = "cars", start = {track = "T"}, timetables = {"R1", "R2"}},
			{id = "G2", part = "cars", start = {track = "T"}, vehicles = {"B10-2"}, timetables = {"R1", "M1"}},
			{id = "L2", part = "locomotive", start = {track = "U"}, timetables = {"M1"}},
		}}
	local groups = {}
	for i = 2, 3 do
		groups[i - 1] = {circulation = data.circulations[i], next = data.circulations[i].timetables[2]}
	end
	local splits, atEnd = TimetableFile.findSplits(data.timetables, "R1", "R2", groups)
	assert(#splits == 1 and splits[1].index == 2 and splits[1].going[1].id == "G1" and splits[1].staying[1].id == "G2" and splits[1].stayingNext == "M1")
	assert(#atEnd.going == 1 and #atEnd.staying == 0, "only G1 at the end")
	local problems = texts(TimetableFile.check(data))
	assert(problems:find("Circulation G1: at Mid of timetable R1 its group goes on in the train while others are left there, but its vehicles are not known", 1, true), problems)
	assert(not problems:find("starts at", 1, true), problems)
	data.circulations[2].vehicles = {"B10-1"}
	assert(texts(TimetableFile.check(data)) == "", texts(TimetableFile.check(data)))
	-- Left there for different timetables.
	table.insert(data.circulations, {id = "G3", part = "cars", start = {track = "T"}, vehicles = {"B10-1"}, timetables = {"R1", "M2"}})
	table.insert(data.circulations, {id = "L3", part = "locomotive", start = {track = "U"}, timetables = {"M2"}})
	problems = texts(TimetableFile.check(data))
	assert(problems:find("Circulation G2: at Mid of timetable R1 the groups left there go on to different timetables (M1, M2), but can wait for one only", 1, true), problems)
	data.circulations[5], data.circulations[6] = nil, nil
	-- Not where the train stops, and not for a locomotive.
	for _, stopTime in ipairs({false, 0}) do
		---@diagnostic disable-next-line: assign-type-mismatch
		r1.stations[2].stopTime = stopTime or nil
		problems = texts(TimetableFile.check(data))
		assert(problems:find("Circulation G2: the group is left at Mid of timetable R1, where M1 starts, but the train does not stop there", 1, true), problems)
	end
	r1.stations[2].stopTime = 2
	data.circulations[4].timetables = {"R1", "M1"}
	data.circulations[4].start.track = "T"
	problems = texts(TimetableFile.check(data))
	assert(problems:find("Circulation L2: timetable M1 starts at Mid, not at B, where R1 ends", 1, true), problems)
end)

T.test("a trainset of no circulation put in the same place as another one is told", function()
	local function place(track, offset) return string.format("trainset x %s %s 0 node -1 0 %s%s dynamic a b c 0 nobody 0 0 enddynamic endtrainset", track, offset, track, offset) end
	local data = {circulations = {
		{id = "C1", start = {track = "T", trainset = place("sim1", "20")}, timetables = {}},
		{id = "C2", disabled = true, start = {track = "T", trainset = place("sim2", "20")}, timetables = {}},
		{id = "C3", start = {sceneryEnd = "E", trainset = place("sim3", "20")}, timetables = {}},
	}, trainsets = {place("SIM1", "20.0"), place("sim1", "50"), place("sim2", "20"), place("sim3", "20"), place("sim1", "50"), "trainset broken"}}
	local problems = {}
	TimetableFile.checkTrainsetPlaces(data, problems)
	assert(#problems == 2 and problems[1].values.index == 1 and problems[2].values.index == 5, #problems)
	local text = require("lua.core.Message").toText(problems[1], "pl")
	assert(text == "Skład nr 1 z listy: jego tor i odległość są już podane w składzie obiegu C1, zmień jedno z nich", text)
end)

T.test("a vehicle name given twice in the trainsets is told, as the simulator would not put the trainset on the tracks", function()
	local function trainset(...)
		local nodes = {}
		for i, name in ipairs({...}) do
			nodes[i] = "node -1 0 " .. name .. " dynamic pkp\\ep07 ep07 ep07 0 headdriver 3 0 enddynamic"
		end
		return "trainset x t1 0 0 " .. table.concat(nodes, " ") .. " endtrainset"
	end
	assert(table.concat(TimetableFile.getTrainsetVehicles(trainset("EP07-1", "B10-1")), ",") == "EP07-1,B10-1")
	local data = {timetables = {}, circulations = {
		{id = "C1", start = {track = "T", trainset = trainset("EP07-1", "B10-1", "b10-1")}, timetables = {}},
		{id = "C2", start = {track = "T", trainset = trainset("EP07-1")}, timetables = {}},
		{id = "C3", disabled = true, start = {track = "T", trainset = trainset("EP07-1")}, timetables = {}},
	}, trainsets = {trainset("SM42-1", "B10-1")}}
	local problems = {}
	TimetableFile.checkTrainsetVehicles(data, problems)
	assert(texts(problems) == "Circulation C1: the name of vehicle b10-1 is given again (in the same trainset): the simulator does not put such a trainset on the tracks\n"
		.. "Circulation C2: the name of vehicle EP07-1 is given again (in the trainset of circulation C1): the simulator does not put such a trainset on the tracks\n"
		.. "Trainset 1 of the list: the name of vehicle B10-1 is given again (in the trainset of circulation C1): the simulator does not put such a trainset on the tracks", texts(problems))
end)

T.finish()
