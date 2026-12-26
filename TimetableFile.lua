local Time = require("lua.core.Time")
local TimeUtils = require("lua.core.Utils.TimeUtils")
local json = require("lua.core.json")
local Message = require("lua.core.Message")
local Utils = require("lua.core.utils")
local Trainset = require("lua.core.Trainset")

---The file of the timetables and the circulations of the trains of a project, e.g. `lk2dev_timetables.json` next to `lk2dev.json`, as the server
---and the client read, check and write it, so that the client shows what the server does (see `Circulations` of the server):
---`{"version": 1, "timetables": {<number>: <timetable>}, "circulations": [<circulation>], "trainsets": [<trainset>]}`.
---A timetable is the data of the command `ttd`, with its start: `"09:40"`, or `"06:10+1"` for the given number of days after the first timetable
---of its circulation. Without the days, a timetable starts on the first day it can after the arrival of the timetable before it.
---A circulation: `{"id": "EN57-1", "start": {"track": ...} or {"sceneryEnd": "<schematic> <exit>"}, with "trainset" maybe, "timetables": [<number>, ...]}`,
---and optionally `"parking"`: from how many minutes of a layover its train is parked (see `TimetableFile.PARKING_DEFAULT`), 0 for never,
---and `"carrier"`: the carrier of its train, e.g. "KM", whose parking tracks it may use besides the ones of nobody. A circulation with
---`"disabled": true` stays in the file, but is as if it was not there: it is not checked, its train is not put on the tracks and gets no timetables
---(see `TimetableFile.isDisabled()`).
---A circulation may be of a part of the trains only (`"part"`, see `TimetableFile.PARTS`): of a locomotive (`"locomotive"`) or of a group of cars
---(`"cars"`), as the real circulations of the locomotives and of the cars are. A train is then made of the locomotive and the cars whose
---circulations have its timetable, and where the next timetables of the two differ, the locomotive is changed (see `LocoChange` of the server):
---it leaves the cars, which wait for the locomotive of their next timetable; with a long layover, or with no next timetable, it takes them
---to a parking track first (see `TimetableFile.CARS_PARKING_MIN`). A timetable may be in one circulation of the whole train, or in one
---of a locomotive and in any of cars, each of one group of cars; a timetable of the cars needs a locomotive, while one of a locomotive alone is
---the run of the locomotive without cars. A circulation of a part starts on a track. A circulation of a locomotive and the ones of cars starting
---on the same track with the same timetable start together, coupled, as one trainset, which only one of them may give
---(see `TimetableFile.findStartPartners()`); a group of cars of such a trainset names its vehicles then (`"vehicles": [<name>, ...]`).
---Where some groups go on with the locomotive and the others to another timetable, or to none, the train is split (see `TimetableFile.findSplits()`):
---the groups going on must stand next to the locomotive, which uncouples the others, and those all go on to the same timetable, waiting for its
---locomotive. A locomotive with no next timetable keeps the groups with none in the same way, and is parked with them. A group may also be left on the way, at a station where the train stops: the one where its next timetable starts, on the same track
---(see `TimetableFile.findLeaveStation()`). The groups of a timetable may come from several trains or starts, and join its train at its first
---station or on its way (see `TimetableFile.findGroupJoin()`), each at the end of the train it can be left from (see `TimetableFile.orderJoins()`).
---They wait on another track than the train; on the one its timetable starts from, if it has come to another one: the whole train backs to them.
---Where the order of the groups in the train does not follow from that, as they go on together to their end, a timetable may give it: `"groupOrder"`,
---the IDs of the circulations of all its groups, from the locomotive, as the train leaves its first station (see `TrainGroups`).
---The file may also have `"shunting"`: the shunting programs, each of one shunting locomotive found by its vehicle name in the scenery (the case
---of its letters does not matter, as the simulator gives it in lower case), which stands on its home track and goes back there after each task: `{"id": "Rem-SM42", "locomotive": "SM42-550", "home": "Rem_It16",
---"tasks": [{"start": "09:45", "from": "Rem_It12", "to": "Rem_It102", "cars": "t"}, ...]}`. The tasks are done one after another, from the first
---one, each taking the cars from a track to another (see `ShuntingTask` and `ShuntingProgram` of the server); the start of a task, given as
---the start of a timetable, is the earliest one, and `"cars"` is `"t"` for freight cars (the default) or `"o"` for passenger ones. A task may take
---only `"count"` cars, the ones nearest to the locomotive coming to them, or `"fill"` for as many as fit on the target track, and `"couple": false`
---leaves the cars brought next to the ones standing on the target track without coupling them (they are coupled by default). `"pieces": true`
---lets the cars be taken in several pieces, when they do not fit on a head track with the locomotive, but the target track can only be reached
---through one (see `ShuntingTask` of the server). A task may be tied to a train instead of a start: `{"train": "TME1",
---"at": "arrival", "minutes": 10, "to": ..., "trainLocomotive": "stays"}` takes the cars from the track of the train, the given minutes after it
---has stopped at the station, and `{"train": "TMS1", "at": "departure", "minutes": 20, "from": ...}` brings the cars to its track and couples them
---to it, from the given minutes before its planned departure, the train waiting for it (see `TimetableFile.isTrainTask()`). Several tasks after
---the arrival of one train take its cars one after another, also the ones left on its track after its locomotive has gone.
local TimetableFile = {}

---The fields of a station of a timetable which are numbers, in the order they are written.
TimetableFile.NUMBER_FIELDS = {"km", "speed", "tracks", "travelTime", "stopTime"}

---@alias TimetableTimes {start: Time, arrival: Time, departure: Time?, joinAt: Time?}[]

---From how many minutes of a layover the train of a circulation is parked, if the circulation does not say (see `Parking` of the server).
TimetableFile.PARKING_DEFAULT = 30
---From how many minutes of a layover the cars left by their locomotive (see `TimetableFile.PARTS`) are parked at the earliest, even if their
---circulation gives fewer: the moves there take a while, and the next locomotive comes for them up to 55 minutes before their departure
---(see `LocoChange` of the server).
TimetableFile.CARS_PARKING_MIN = 60

---The kinds of the cars of a task of a shunting program: freight (`"t"`) or passenger (`"o"`), with whether they are passenger cars.
TimetableFile.SHUNTING_CARS = {t = false, o = true}
---The number of the cars of a task of a shunting program which takes as many of them as fit on the target track (`"count"`).
TimetableFile.SHUNTING_FILL = "fill"

---What the locomotive of the train of a task after its arrival does: stays on the track of the train, the shunting locomotive taking all
---the vehicles but it (`"stays"`, the default), or leaves the track, the task waiting until only the cars stand there (`"leaves"`).
TimetableFile.SHUNTING_TRAIN_LOCOMOTIVE = {stays = true, leaves = true}

---The parts of the trains a circulation may be of (`"part"`), see `TimetableFile`: a locomotive or a group of cars. A circulation without one
---is of the whole train.
TimetableFile.PARTS = {locomotive = true, cars = true}

---Returns the part of the trains the given circulation is of (see `TimetableFile.PARTS`), or `nil` for the whole train, also for an unknown part,
---which `TimetableFile.check()` tells.
---@param circulation table The circulation.
---@return "locomotive"|"cars"|nil
function TimetableFile.getPart(circulation)
	local part = type(circulation) == "table" and circulation.part or nil
	if part == "locomotive" or part == "cars" then
		return part
	end
	return nil
end

---Returns whether the given circulation is disabled: it stays in the file, but is as if it was not there.
---@param circulation table The circulation.
---@return boolean
function TimetableFile.isDisabled(circulation)
	return type(circulation) == "table" and circulation.disabled == true
end

---Returns the circulations of the given data of the file which are not disabled (see `TimetableFile.isDisabled()`), in their order.
---@param data table The data of the file.
---@return table[]
function TimetableFile.getEnabledCirculations(data)
	local circulations = {}
	for i, circulation in ipairs(Utils.asTable(data.circulations)) do
		if not TimetableFile.isDisabled(circulation) then
			table.insert(circulations, circulation)
		end
	end
	return circulations
end

---Reads the start of a timetable: the time of day, and the number of days after the first timetable of its circulation, if given.
---Returns `nil` if it is not valid.
---@param text any The start, e.g. `"09:40"` or `"06:10+1"`.
---@return Time?, integer?
function TimetableFile.parseStart(text)
	if type(text) ~= "string" then
		return nil
	end
	local time, days = text:match("^(%d%d?:%d%d[:%.%d]*)%+?(%d*)$")
	if not time then
		return nil
	end
	local success, result = pcall(TimeUtils.timeToObj, time)
	if not success then
		return nil
	end
	return result, days ~= "" and tonumber(days) or nil
end

---Returns a short description of the given trainset (`trainset ... endtrainset`): the number of its vehicles, and the name of the one
---with the driver, or of the first one, e.g. `"10 poj., EP07-1036'23"` in Polish, or `nil` if it has no vehicles.
---@param trainset string? The trainset.
---@return Message?
function TimetableFile.describeTrainset(trainset)
	local vehicles = Utils.asTable(Trainset.parse(trainset)).vehicles
	if not vehicles or #vehicles == 0 then
		return nil
	end
	local shown = vehicles[1]
	for i, vehicle in ipairs(vehicles) do
		if Trainset.DRIVERS[vehicle.driver] then
			shown = vehicle
			break
		end
	end
	return Message("trainset.description", {count = #vehicles, vehicle = shown.name})
end

---Returns the names of the vehicles of the group of cars of the given circulation of cars: the ones it names (`"vehicles"`), or else the ones
---of the trainset of its start, in their order. Returns an empty list if they are not known.
---@param circulation table The circulation.
---@return string[]
function TimetableFile.getGroupVehicles(circulation)
	if type(circulation.vehicles) == "table" then
		local names = {}
		for i, name in ipairs(circulation.vehicles) do
			if type(name) == "string" then
				table.insert(names, name)
			end
		end
		return names
	end
	return TimetableFile.getTrainsetVehicles(Utils.asTable(circulation.start).trainset)
end

---Returns the station of the given timetable where a group of cars leaves its train to go on to the given next timetable: one between the first
---and the final one, where the next timetable starts, with the same track if both give one. Returns `nil` if there is none: the group stays
---in the train to its final station.
---@param data table? The data of the timetable.
---@param nextData table? The data of the next timetable of the group.
---@return integer?
function TimetableFile.findLeaveStation(data, nextData)
	local stations = data and Utils.asTable(data.stations) or {}
	local first = nextData and Utils.asTable(nextData.stations)[1]
	if type(first) ~= "table" or first.name == nil then
		return nil
	end
	for i = 2, #stations - 1 do
		local station = Utils.asTable(stations[i])
		if station.name == first.name and (station.track == nil or first.track == nil or tostring(station.track) == tostring(first.track)) then
			return i
		end
	end
	return nil
end

---Returns the station of the given timetable where a group of cars joins its train, coming from the given previous timetable of the group,
---or, with none, starting at the given station, e.g. on a track the cars are put on by a shunting program: one between the first
---and the final one, named as the final station of the previous timetable, or as the given one, where the group waits. Returns `nil`
---if there is none, or the timetable starts there: the group is in the train from its first station then.
---@param previousData table? The data of the previous timetable of the group.
---@param data table? The data of the timetable.
---@param startStation string? The station the group starts at, if it has no previous timetable.
---@return integer?
function TimetableFile.findJoinStation(previousData, data, startStation)
	local name = startStation
	if previousData then
		local previous = Utils.asTable(previousData.stations)
		local last = previous[#previous]
		name = type(last) == "table" and last.name or nil
	end
	local stations = data and Utils.asTable(data.stations) or {}
	if name == nil or Utils.asTable(stations[1]).name == name then
		return nil
	end
	for i = 2, #stations - 1 do
		if Utils.asTable(stations[i]).name == name then
			return i
		end
	end
	return nil
end

---Returns the station of the track the given group of cars starts on, with its timetable of the given place, at which it may join the train
---of that timetable on the way (see `TimetableFile.findGroupJoin()`): only for its first timetable, and not if it starts there together with
---the locomotive of that timetable, on the same track, in its train already.
---@param circulation table The circulation of the group.
---@param index integer The place of the timetable in it.
---@param locomotive {circulation: table, index: integer}? The circulation of the locomotive of the timetable, and its place there.
---@param getStationForTrack (fun(trackID: string): string?)? Returns the station of a track, if the map is known.
---@return string?
function TimetableFile.getGroupStartStation(circulation, index, locomotive, getStationForTrack)
	local track = Utils.asTable(circulation.start).track
	if index ~= 1 or not track or not getStationForTrack then
		return nil
	end
	if locomotive and locomotive.index == 1 and Utils.asTable(locomotive.circulation.start).track == track then
		return nil
	end
	return getStationForTrack(track)
end

---Returns the station of the given timetable where the given group of cars joins its train on the way, see `TimetableFile.findJoinStation()`:
---after its previous timetable, or else from the station it starts at (`startStation`), or `nil` if it does not.
---@param timetables table<string, table> The data of the timetables, by their numbers.
---@param number string The number of the timetable.
---@param group {previous: string?, startStation: string?} The group.
---@return integer?
function TimetableFile.findGroupJoin(timetables, number, group)
	if group.previous then
		return TimetableFile.findJoinStation(timetables[group.previous], timetables[number])
	end
	return TimetableFile.findJoinStation(nil, timetables[number], group.startStation)
end

---Returns where the given circulation comes from to its timetable of the given place: the timetable before it, or its start, as a text
---which is the same for circulations coming from the same train or start.
---@param circulation table The circulation.
---@param index integer The place of the timetable in it.
---@return string
function TimetableFile.getOrigin(circulation, index)
	local timetables = Utils.asTable(circulation.timetables)
	if index > 1 then
		return TimetableFile.getTimetableOrigin(tostring(timetables[index - 1]))
	end
	return "start " .. tostring(Utils.asTable(circulation.start).track)
end

---Returns where the groups of cars left by the train of the given timetable come from to their next timetable, see `TimetableFile.getOrigin()`.
---@param number string The number of the timetable.
---@return string
function TimetableFile.getTimetableOrigin(number)
	return "timetable " .. number
end

---Returns when the given group of cars leaves the train of the given timetable, so that the groups can be compared: the index of the station
---on its way where it is left (see `TimetableFile.findLeaveStation()`), or the number of the stations if it is left at the end, or one more
---if it stays with the locomotive (see `TimetableFile.splitGroups()`).
---@param timetables table<string, table> The data of the timetables, by their numbers.
---@param number string The number of the timetable.
---@param locoNext string? The next timetable of the locomotive, if it has one.
---@param group {next: string?} The group, with its next timetable, if it has one.
---@return integer
local function getLeavingRank(timetables, number, locoNext, group)
	local station = group.next and TimetableFile.findLeaveStation(timetables[number], timetables[group.next]) or nil
	local count = #Utils.asTable(Utils.asTable(timetables[number]).stations)
	return station or (group.next == locoNext and count + 1 or count)
end

---Returns where the given groups of cars of the train of the given timetable come from (see `TimetableFile.getOrigin()`), each once, in their order,
---and when the groups from each of these places leave the train: as early as the first of them (see `getLeavingRank()`).
---@param timetables table<string, table> The data of the timetables, by their numbers.
---@param number string The number of the timetable.
---@param locoNext string? The next timetable of the locomotive, if it has one.
---@param groups {next: string?, origin: string}[] The groups, each with its next timetable, if it has one, and where it comes from.
---@return string[], table<string, integer>
local function getOrigins(timetables, number, locoNext, groups)
	local origins, ranks = {}, {}
	for i, group in ipairs(groups) do
		local rank = getLeavingRank(timetables, number, locoNext, group)
		if not ranks[group.origin] then
			table.insert(origins, group.origin)
		end
		ranks[group.origin] = math.min(ranks[group.origin] or rank, rank)
	end
	return origins, ranks
end

---Returns the places of the groups from each place the given groups of cars come from in the order the given timetable wants (`"groupOrder"`,
---see `TimetableFile`): the first and the last one, from the locomotive. Returns an empty table if it gives none, or leaves out any of the groups.
---@param timetable table? The data of the timetable.
---@param groups {circulation: table?, origin: string}[] The groups.
---@return table<string, {first: integer, last: integer}>
local function getWantedPlaces(timetable, groups)
	local positions, places = {}, {}
	for i, id in ipairs(Utils.asTable(Utils.asTable(timetable).groupOrder)) do
		positions[tostring(id)] = i
	end
	for i, group in ipairs(groups) do
		local position = group.circulation and positions[tostring(group.circulation.id)]
		if not position then
			return {}
		end
		local place = places[group.origin] or {first = position, last = position}
		place.first, place.last = math.min(place.first, position), math.max(place.last, position)
		places[group.origin] = place
	end
	return places
end

---Sorts the given places the groups of cars come from by the given function, which tells for two of them whether the first one goes first,
---or `nil` if it does not matter: they stay in their order then.
---@param origins string[] The places, see `TimetableFile.getOrigin()`.
---@param goesFirst fun(a: string, b: string): boolean? The function.
---@return string[]
local function sortOrigins(origins, goesFirst)
	local positions = {}
	for i, origin in ipairs(origins) do
		positions[origin] = i
	end
	table.sort(origins, function(a, b)
		local first = goesFirst(a, b)
		if first == nil then
			return positions[a] < positions[b]
		end
		return first
	end)
	return origins
end

---Returns where the given groups of cars of the train of the given timetable come from (see `TimetableFile.getOrigin()`), each once, in the order
---they leave the train: on its way (see `TimetableFile.findLeaveStation()`), then at its end, and then the ones going on with the locomotive.
---The groups from one place leave as early as the first of them; with the same, the ones the timetable wants the farthest from the locomotive
---first (`"groupOrder"`), as the next ones are put between, or else in the order of the given groups.
---@param timetables table<string, table> The data of the timetables, by their numbers.
---@param number string The number of the timetable.
---@param locoNext string? The next timetable of the locomotive, if it has one.
---@param groups {circulation: table, next: string?, origin: string}[] The groups, each with its next timetable, if it has one, and where it comes from.
---@return string[]
function TimetableFile.orderOrigins(timetables, number, locoNext, groups)
	local origins, ranks = getOrigins(timetables, number, locoNext, groups)
	local wanted = getWantedPlaces(timetables[number], groups)
	return sortOrigins(origins, function(a, b)
		if ranks[a] ~= ranks[b] then
			return ranks[a] < ranks[b]
		elseif wanted[a] and wanted[b] then
			return wanted[a].first > wanted[b].first
		end
	end)
end

---Returns whether the groups of cars leaving the train of a timetable at the given place (see `getLeavingRank()`) are left from its end which is
---the rear one at the given station: each direction change between the two has the locomotive run around the train, to its other end.
---@param index integer The index of the station.
---@param rank integer When the groups leave the train.
---@param count integer The number of the stations of the timetable.
---@param turnsAt fun(index: integer): boolean Returns whether the train changes its direction at the station of the given index.
---@return boolean
local function leavesFromRear(index, rank, count, turnsAt)
	local rear = true
	for i = index + 1, math.min(rank, count) - 1 do
		if turnsAt(i) then
			rear = not rear
		end
	end
	return rear
end

---Returns what is wrong with the order of the given groups of cars, which start coupled to the locomotive of the given circulation, on their first
---timetable: a group left on the way or at the end which stands between the locomotive and one going on then, as only the cars away from
---the locomotive can be left (see `TimetableFile.findSplits()`). The locomotive is taken to lead the train from its start.
---@param data table The data of the file.
---@param locomotive table The circulation of the locomotive.
---@param groups table[] The circulations of the groups, in their order from the locomotive.
---@param turnsAt fun(index: integer): boolean Returns whether the train changes its direction at the station of the given index of the timetable.
---@return Message[]
function TimetableFile.checkGroupOrder(data, locomotive, groups, turnsAt)
	local timetables = Utils.asTable(data.timetables)
	local numbers = Utils.asTable(locomotive.timetables)
	local number, locoNext = numbers[1], numbers[2]
	local stations = Utils.asTable(Utils.asTable(timetables[number]).stations)
	local problems, told = {}, {}
	if #stations == 0 then
		return problems
	end
	local ranks = {}
	for i, circulation in ipairs(groups) do
		ranks[i] = getLeavingRank(timetables, number, locoNext, {next = Utils.asTable(circulation.timetables)[2]})
	end
	for i = 1, #groups do
		for j = i + 1, #groups do
			local first = math.min(ranks[i], ranks[j])
			local left, going = groups[i], groups[j]
			if ranks[j] < ranks[i] then
				left, going = going, left
			end
			if ranks[i] ~= ranks[j] and not told[left] and (left == groups[i]) == leavesFromRear(1, first, #stations, turnsAt) then
				told[left] = true
				local station = tostring(Utils.asTable(stations[math.min(first, #stations)]).name)
				table.insert(problems, Message("trainset.groupOrder", {group = tostring(left.id), other = tostring(going.id), train = tostring(number), station = station}))
			end
		end
	end
	return problems
end

---The end of the train a group of cars is put at when it joins it, by the way the train leaves that station: `"front"`, next to the locomotive,
---or `"rear"`.
---@alias TimetableJoinPlace "front"|"rear"

---Returns where the groups of cars joining the train of the given timetable at the given station come from (see `TimetableFile.getOrigin()`), each once,
---in the order they are taken, and at which end of the train the ones from each of these places are put, if it matters.
---
---A group can be left only from the end of the train away from its locomotive (see `TimetableFile.splitGroups()`): a group leaving the train
---earlier than one in it already is put at that end, and one leaving later at the other one. That is the rear end, unless the train changes
---its direction an odd number of times before it leaves the group: its locomotive is run around it then, so the front end is away from it.
---If a group would have to be put between the others, the one leaving the train first counts. It does not matter for the groups leaving all
---together, or joining a locomotive without cars: they are put as the timetable wants them (`"groupOrder"`), if it can be done.
---The groups put at the rear are taken first, so that the locomotive comes back to the front with the other ones, and at each end the group
---which has to stand the farthest from the middle of the train is taken last.
---@param timetables table<string, table> The data of the timetables, by their numbers.
---@param number string The number of the timetable.
---@param index integer The index of the station.
---@param locoNext string? The next timetable of the locomotive, if it has one.
---@param groups {circulation: table, next: string?, previous: string?, startStation: string?, origin: string}[] All groups of the timetable,
---each with its next and its previous timetable, if it has them, or the station it starts at, and where it comes from.
---@param joining {next: string?, origin: string}[] The ones of them which join the train at that station.
---@param turnsAt fun(index: integer): boolean Returns whether the train changes its direction at the station of the given index.
---@return string[], table<string, TimetableJoinPlace>
function TimetableFile.orderJoins(timetables, number, index, locoNext, groups, joining, turnsAt)
	local count = #Utils.asTable(Utils.asTable(timetables[number]).stations)
	local isJoining = {}
	for i, group in ipairs(joining) do
		isJoining[group] = true
	end
	-- When the groups in the train already leave it: neither the ones left before, or here, nor the ones joining later.
	local onBoard, others = {}, {}
	for i, group in ipairs(groups) do
		local rank = getLeavingRank(timetables, number, locoNext, group)
		if not isJoining[group] and rank > index and (TimetableFile.findGroupJoin(timetables, number, group) or 0) < index then
			table.insert(onBoard, rank)
			table.insert(others, group.origin)
		end
	end
	-- The order wanted is the one at the first station: the locomotive is at the other end after an odd number of direction changes.
	local wanted, turned = getWantedPlaces(timetables[number], groups), false
	for i = 2, index do
		turned = turned ~= turnsAt(i)
	end
	local places, decidedBy = {}, {}
	for i, group in ipairs(joining) do
		local rank = getLeavingRank(timetables, number, locoNext, group)
		for j, other in ipairs(onBoard) do
			local first = math.min(rank, other)
			if rank ~= other and first < (decidedBy[group.origin] or math.huge) then
				decidedBy[group.origin] = first
				places[group.origin] = (rank < other) == leavesFromRear(index, first, count, turnsAt) and "rear" or "front"
			end
		end
	end
	local origins, ranks = getOrigins(timetables, number, locoNext, joining)
	for i, origin in ipairs(origins) do
		if not places[origin] and wanted[origin] and #others > 0 then
			local before, after = true, true
			for j, other in ipairs(others) do
				before = before and wanted[origin].last < wanted[other].first
				after = after and wanted[origin].first > wanted[other].last
			end
			if before or after then
				places[origin] = before ~= turned and "front" or "rear"
			end
		end
	end
	sortOrigins(origins, function(a, b)
		local atRear = places[a] == "rear"
		if atRear ~= (places[b] == "rear") then
			return atRear
		elseif ranks[a] ~= ranks[b] then
			-- The one leaving first is the farthest one at the end it is left from, so it is taken last there.
			local isLast = leavesFromRear(index, math.min(ranks[a], ranks[b]), count, turnsAt) == atRear
			return (ranks[a] < ranks[b]) ~= isLast
		elseif wanted[a] and wanted[b] then
			-- The one to stand the farthest at its end is taken last there.
			return (wanted[a].first < wanted[b].first) == (atRear ~= turned)
		end
	end)
	return origins, places
end

---Returns the groups of cars of the given timetable which join its train at its first station (see `TimetableFile.getOrigin()`): the ones
---coming from elsewhere than its locomotive, which brings the others, and not joining it on the way (see `TimetableFile.findJoinStation()`),
---each with where it comes from. A locomotive bringing no group comes alone to the cars of the place taken first (see `LocoChange`,
---`TimetableFile.orderOrigins()`), which is returned too: those do not join, and the others do.
---@param timetables table<string, table> The data of the timetables, by their numbers.
---@param number string The number of the timetable.
---@param locoOrigin string? Where the locomotive comes from, see `TimetableFile.getOrigin()`.
---@param groups {circulation: table, next: string?, previous: string?, startStation: string?, origin: string}[] The groups, each with its next
---and its previous timetable, if it has them, or the station it starts at, and where it comes from.
---@param locoNext string? The next timetable of the locomotive, if it has one.
---@return {circulation: table, previous: string?, startStation: string?, origin: string}[], string?
function TimetableFile.findStartJoins(timetables, number, locoOrigin, groups, locoNext)
	local atStart, brought = {}, false
	for i, group in ipairs(groups) do
		if group.origin == locoOrigin then
			brought = true
		elseif not TimetableFile.findGroupJoin(timetables, number, group) then
			table.insert(atStart, group)
		end
	end
	if brought then
		return atStart, nil
	end
	local first = TimetableFile.orderOrigins(timetables, number, locoNext, atStart)[1]
	local joins = {}
	for i, group in ipairs(atStart) do
		if group.origin ~= first then
			table.insert(joins, group)
		end
	end
	return joins, first
end

---@alias TimetableSplit {index: integer?, going: table[], staying: table[], stayingNext: string?, mixed: boolean}

---Returns where the groups of cars of the train of the given timetable leave it, each group the cars of one circulation (see `TimetableFile.PARTS`):
---the splits on the way, in the order of their stations (`index`, see `TimetableFile.findLeaveStation()`), each with the groups going on in the train
---and the ones left there, and then the split at the end (see `TimetableFile.splitGroups()`) of the groups still in the train. Returns also where
---groups join the train on the way (see `TimetableFile.findJoinStation()`), in the order of their stations: they are in it from there on,
---and a group left and one joining at the same station are left first.
---@param timetables table<string, table> The data of the timetables, by their numbers.
---@param number string The number of the timetable.
---@param locoNext string? The next timetable of the locomotive, if it has one.
---@param groups {circulation: table, next: string?, previous: string?, startStation: string?}[] The groups, each with its next and its previous
---timetable, if it has them, or the station it starts at (see `TimetableFile.findGroupJoin()`).
---@return TimetableSplit[], TimetableSplit, {index: integer, groups: table[]}[]
function TimetableFile.findSplits(timetables, number, locoNext, groups)
	local leaving, joining, indexes, seen = {}, {}, {}, {}
	local onBoard = {}
	for i, group in ipairs(groups) do
		local index = group.next and TimetableFile.findLeaveStation(timetables[number], timetables[group.next]) or nil
		if index then
			leaving[index] = leaving[index] or {}
			leaving[index][group] = true
		end
		local join = TimetableFile.findGroupJoin(timetables, number, group)
		if join then
			joining[join] = joining[join] or {}
			table.insert(joining[join], group)
		else
			table.insert(onBoard, group)
		end
		for j, at in ipairs({index or false, join or false}) do
			if at and not seen[at] then
				seen[at] = true
				table.insert(indexes, at)
			end
		end
	end
	table.sort(indexes)
	local splits, joins = {}, {}
	for i, index in ipairs(indexes) do
		if leaving[index] then
			local going, staying, rest = {}, {}, {}
			for j, group in ipairs(onBoard) do
				if leaving[index][group] then
					table.insert(staying, group)
				else
					table.insert(going, group.circulation)
					table.insert(rest, group)
				end
			end
			-- All left there go on to one timetable: the one of the first, which none other than it may be.
			local _, left, stayingNext, mixed = TimetableFile.splitGroups(nil, staying)
			if #staying > 0 then
				table.insert(splits, {index = index, going = going, staying = left, stayingNext = stayingNext, mixed = mixed})
			end
			onBoard = rest
		end
		if joining[index] then
			local joined = {}
			for j, group in ipairs(joining[index]) do
				table.insert(onBoard, group)
				table.insert(joined, group.circulation)
			end
			table.insert(joins, {index = index, groups = joined})
		end
	end
	local going, staying, stayingNext, mixed = TimetableFile.splitGroups(locoNext, onBoard)
	return splits, {going = going, staying = staying, stayingNext = stayingNext, mixed = mixed}, joins
end

---Returns how the groups of cars of a train go on once it has finished its timetable, each group the cars of one circulation (see `TimetableFile.PARTS`):
---the circulations of the groups staying with the locomotive, as they go on to its next timetable, or have none, as it, the ones of the groups
---left behind, the next timetable of these, and whether they go on to different timetables (or some of them to none), so that they cannot wait for one locomotive together.
---@param locoNext string? The next timetable of the locomotive, if it has one.
---@param groups {circulation: table, next: string?}[] The groups, each with its next timetable, if it has one.
---@return table[], table[], string?, boolean
function TimetableFile.splitGroups(locoNext, groups)
	local going, staying, stayingNext, mixed = {}, {}, nil, false
	for i, group in ipairs(groups) do
		if group.next == locoNext then
			table.insert(going, group.circulation)
		else
			if #staying > 0 and group.next ~= stayingNext then
				mixed = true
			end
			stayingNext = group.next
			table.insert(staying, group.circulation)
		end
	end
	return going, staying, stayingNext, mixed
end

---Returns the names of the vehicles of the given trainset (`trainset ... endtrainset`), in its order.
---@param trainset string? The trainset.
---@return string[]
function TimetableFile.getTrainsetVehicles(trainset)
	return Trainset.getNames(trainset)
end

---Adds to the given list what is wrong with the names of the vehicles of the trainsets of the given data of the file: of the circulations
---which are not disabled, and of the trainsets of no circulation. A name given twice, in one trainset or in two, regardless of the case
---of its letters, keeps the simulator from putting the trainset on the tracks.
---@param data table The data of the file.
---@param problems Message[] The list.
function TimetableFile.checkTrainsetVehicles(data, problems)
	-- Where each name has been seen first: the circulation, or the place in the list of the trainsets.
	local seen = {}
	local function check(trainset, owner, wrap)
		local own = {}
		for i, name in ipairs(TimetableFile.getTrainsetVehicles(trainset)) do
			local key = name:lower()
			local other = seen[key]
			if other then
				local where = other == owner and Message("trainsets.sameTrainset")
					or other.circulation and Message("trainsets.inCirculation", {circulation = other.circulation})
					or Message("trainsets.inList", {index = other.index})
				-- Once for a name given more than twice in one trainset.
				if not own[key] then
					table.insert(problems, wrap(Message("trainsets.duplicateVehicle", {vehicle = name, other = where})))
				end
				own[key] = true
			else
				seen[key] = owner
			end
		end
	end
	for i, circulation in ipairs(TimetableFile.getEnabledCirculations(data)) do
		local id = tostring(circulation.id)
		check(Utils.asTable(circulation.start).trainset, {circulation = id}, function(problem)
			return Message("circulations.problem", {circulation = id, problem = problem})
		end)
	end
	for i, trainset in ipairs(Utils.asTable(data.trainsets)) do
		check(trainset, {index = i}, function(problem)
			return Message("trainsets.problem", {index = i, problem = problem})
		end)
	end
end

---A trainset put on the tracks when the session starts: of a circulation, or of the given place in the list of the trainsets of no circulation;
---and `where` it is given, for the messages.
---@alias PlacedTrainset {trainset: Trainset, circulation: table?, index: integer?, where: Message}

---Returns the trainsets put on the tracks when the session starts: of the circulations starting on a track which are not disabled, and then
---of no circulation.
---@param data table The data of the file.
---@return PlacedTrainset[]
function TimetableFile.getPlacedTrainsets(data)
	local placed = {}
	for i, circulation in ipairs(TimetableFile.getEnabledCirculations(data)) do
		local start = Utils.asTable(circulation.start)
		local trainset = start.track and Trainset.parse(start.trainset)
		if trainset then
			table.insert(placed, {trainset = trainset, circulation = circulation, where = Message("trainsets.inCirculation", {circulation = tostring(circulation.id)})})
		end
	end
	for i, text in ipairs(Utils.asTable(data.trainsets)) do
		local trainset = Trainset.parse(text)
		if trainset then
			table.insert(placed, {trainset = trainset, index = i, where = Message("trainsets.inList", {index = i})})
		end
	end
	return placed
end

---Returns what is wrong with the place of the given trainset, where another one is put too, so that the simulator would put one into the other:
---they overlap on their track, or, if it is not known how long they are, they are put on the same track at the same distance. `nil` if nothing is.
---@param trainset Trainset The trainset.
---@param other PlacedTrainset The other one.
---@param vehicles VehicleCatalog? The vehicles of the simulator, if they are known.
---@return Message?
function TimetableFile.getPlaceProblem(trainset, other, vehicles)
	local overlapping = nil
	if vehicles then
		overlapping = vehicles:areOverlapping(trainset, other.trainset)
	end
	if overlapping then
		return Message("trainsets.overlap", {other = other.where})
	elseif overlapping == nil and trainset:getPlaceKey() == other.trainset:getPlaceKey() then
		return Message("trainsets.samePlace", {other = other.where})
	end
	return nil
end

---Adds to the given list which trainsets are put where another one before them is (see `TimetableFile.getPlacedTrainsets()`).
---@param data table The data of the file.
---@param problems Message[] The list.
---@param vehicles VehicleCatalog? The vehicles of the simulator, if they are known.
function TimetableFile.checkTrainsetPlaces(data, problems, vehicles)
	local placed = TimetableFile.getPlacedTrainsets(data)
	for i, own in ipairs(placed) do
		for j = 1, i - 1 do
			local problem = TimetableFile.getPlaceProblem(own.trainset, placed[j], vehicles)
			if problem then
				table.insert(problems, own.circulation and Message("circulations.problem", {circulation = tostring(own.circulation.id), problem = problem})
					or Message("trainsets.problem", {index = own.index, problem = problem}))
				break
			end
		end
	end
end

---Returns the time to turn around and the number given by the field `"return"` of the given timetable data, if any.
---@param data table The timetable data.
---@return number?, string?
function TimetableFile.readReturn(data)
	local value = data["return"]
	if type(value) == "number" then
		return value, nil
	elseif type(value) == "table" then
		return tonumber(value.turnaround), value.number
	end
	return nil, nil
end

---Returns a copy of the given timetable data, with its stations copied too, so that they can be changed: with the first station on the given track,
---where the train stands, if it is known. E.g. the data of a way back of a way back (see `mirror()`), or of the next timetable of a circulation.
---@param data table The timetable data, as for the command `ttd`.
---@param track string? The station track the train stands on at its first station, or `nil` to keep the one of the data.
---@return table
function TimetableFile.copyData(data, track)
	local copy = {}
	for key, value in pairs(data) do
		copy[key] = value
	end
	copy.stations = {}
	for i, station in ipairs(data.stations) do
		local stationCopy = {}
		for key, value in pairs(station) do
			stationCopy[key] = value
		end
		copy.stations[i] = stationCopy
	end
	copy.stations[1].track = track or copy.stations[1].track
	return copy
end

---Returns the number of the return timetable of the given train: the given one, or the other number of its pair. The letters stay,
---the first two digits, which tell the regions where the train starts and ends, swap (`X0` and `XX` go into each other, X being 1-9),
---and the last digit changes its parity, as the trains of the two directions have numbers of different parity: e.g. `MPE1213` and `MPE2112`,
---`ROJ11899` and `ROJ10898`. A number of fewer than three digits only changes its parity. Returns `nil` if the number has no digits to pair
---and none is given.
---@param timetableID string The timetable ID of the train.
---@param given string? The number given by the timetable.
---@return string?
function TimetableFile.getReturnNumber(timetableID, given)
	if given then
		return given
	end
	local letters, digits, rest = timetableID:match("^(%D*)(%d+)(.*)$")
	if not digits then
		return nil
	end
	if #digits >= 3 then
		local first, second = digits:sub(1, 1), digits:sub(2, 2)
		if second == "0" then
			second = first
		elseif first == second then
			second = "0"
		else
			first, second = second, first
		end
		digits = first .. second .. digits:sub(3)
	end
	-- Only the last digit changes, so nothing is carried: an even one goes up by one, an odd one down.
	local last = tonumber(digits:sub(-1))
	digits = digits:sub(1, -2) .. tostring(last % 2 == 0 and last + 1 or last - 1)
	return letters .. digits .. rest
end

---Returns the timetable data of the way back of the given one, from its final station to its first one: the stations in the opposite order,
---each with its stop, the travel times between them as on the way there, and their kilometers. The speed of each section stays on it:
---as it applies before the station (see `TimetableEntry.speed`), it moves to the other end of the section, and so does the number of tracks,
---which applies after it (see `TimetableEntry.tracks`). The first station has the given track, where the train stands, and the final one
---the track of the first station of the given timetable; the stations between have no track, as the trains of the other direction often stop
---on other ones. The header stays, and the field `"return"` gives the train its return back, under the number it has now, and keeps the given
---data in its field `original`: the way back of a way back is that data again, with all its tracks (see `copyData()`), rather than a mirror
---of a mirror, which would have lost the tracks of the stations between.
---@param data table The timetable data, as for the command `ttd`.
---@param timetableID string The timetable ID of the train now, the number of the return of its return.
---@param track string? The station track the train stands on at its final station.
---@return table
function TimetableFile.mirror(data, timetableID, track)
	local original = type(data["return"]) == "table" and data["return"].original
	if original then
		return TimetableFile.copyData(original, track)
	end
	local stations = data.stations
	local n = #stations
	-- The speed of the section up to each station, and the number of tracks past it, carried on where they are not given.
	local sectionSpeeds, sectionTracks = {}, {}
	for j = 1, n do
		sectionSpeeds[j] = stations[j].speed or sectionSpeeds[j - 1]
		sectionTracks[j] = stations[j].tracks or sectionTracks[j - 1]
	end
	local mirrored = {}
	local lastSpeed, lastTracks = nil, nil
	for i = 1, n do
		local j = n + 1 - i
		local original = stations[j]
		local station = {name = original.name, km = original.km}
		if i > 1 then
			station.travelTime = stations[j + 1].travelTime
		end
		if i > 1 and i < n then
			station.stopTime = original.stopTime
		end
		-- The section from this station on the way back is the one up to the next one on the way there.
		local speed = i == 1 and sectionSpeeds[n] or sectionSpeeds[j + 1]
		if speed ~= lastSpeed then
			station.speed, lastSpeed = speed, speed
		end
		local tracks = j > 1 and sectionTracks[j - 1] or nil
		if tracks and tracks ~= lastTracks then
			station.tracks, lastTracks = tracks, tracks
		end
		table.insert(mirrored, station)
	end
	mirrored[1].track = track
	mirrored[n].track = stations[1].track
	local turnaround = TimetableFile.readReturn(data)
	return {category = data.category, name = data.name, line = data.line, stations = mirrored, ["return"] = {turnaround = turnaround, number = timetableID, original = data}}
end

---Returns the given start of a timetable written the same way each time, e.g. `"09:40"` for `"9:40"`, or `"06:10+1"`, with the seconds
---only if there are any, or the given text as it is if it is not a valid start (see `TimetableFile.parseStart()`).
---@param text any The start.
---@return string
function TimetableFile.formatStart(text)
	local time, days = TimetableFile.parseStart(text)
	if not time then
		return tostring(text or "")
	end
	local result = time.s ~= 0 and time:strSeconds() or time:str()
	return days and string.format("%s+%d", result, days) or result
end

---Returns how long the given timetable takes from its start to its arrival at its final station, in seconds: the travel times, and the stops
---of the stations between.
---@param data table The timetable data.
---@return number
function TimetableFile.getDuration(data)
	local total = 0
	local stations = Utils.asTable(data.stations)
	for i, station in ipairs(stations) do
		if i > 1 then
			total = total + (tonumber(station.travelTime) or 0)
			if i < #stations then
				total = total + (tonumber(station.stopTime) or 0)
			end
		end
	end
	return total * 60
end

---Returns whether the given field of the station of the given place in a timetable of the given number of stations counts: not the travel time
---of the first station, which the train starts at, nor the stopping time of the first and the final one, as the train departs from the first one
---at the start of the timetable and ends at the final one.
---@param field string The field, e.g. `"stopTime"`.
---@param index integer The place of the station.
---@param count integer The number of the stations.
---@return boolean
function TimetableFile.isStationFieldUsed(field, index, count)
	if field == "travelTime" then
		return index > 1
	elseif field == "stopTime" then
		return index > 1 and index < count
	end
	return true
end

---Returns whether the train of the given timetable stops at the station of the given place: at the first and the final one, and where
---it has a stopping time longer than zero, as a train passes through a station with a stopping time of zero.
---@param stations table[] The stations of the timetable.
---@param index integer The place of the station.
---@return boolean
function TimetableFile.isStop(stations, index)
	return index == 1 or index == #stations or (tonumber(stations[index].stopTime) or 0) > 0
end

---Returns the arrival and the departure at each station of the given timetable, starting at the given time, as the server sets them
---(see `ServerTimetable`): an arrival where the train stops, and at the first and the final station, and a departure at each station but the final one.
---The train departs from the first station at the start: the fields which do not count are left out (see `TimetableFile.isStationFieldUsed()`).
---@param data table The timetable data.
---@param start Time The start.
---@return {arrival: Time?, departure: Time?}[]
function TimetableFile.getStationTimes(data, start)
	local times = {}
	local time = start
	local stations = Utils.asTable(data.stations)
	local count = #stations
	for i, station in ipairs(stations) do
		local travel = TimetableFile.isStationFieldUsed("travelTime", i, count) and tonumber(station.travelTime) or nil
		time = time + (travel or 0) * 60
		local stop = TimetableFile.isStationFieldUsed("stopTime", i, count) and tonumber(station.stopTime) or nil
		local arrival = (stop or i == 1 or i == count) and time or nil
		time = time + (stop or 0) * 60
		times[i] = {arrival = arrival, departure = i < count and time or nil}
	end
	return times
end

---Returns the stations of the given timetable, starting at the given time, as the entries of a `Timetable`, with their times
---(see `TimetableFile.getStationTimes()`).
---@param data table The timetable data.
---@param start Time The start.
---@return TimetableEntry[]
function TimetableFile.getEntries(data, start)
	local times = TimetableFile.getStationTimes(data, start)
	local entries = {}
	for i, station in ipairs(Utils.asTable(data.stations)) do
		entries[i] = {
			name = station.name,
			track = station.track,
			speed = tonumber(station.speed),
			km = station.km,
			tracks = station.tracks,
			arrival = times[i].arrival,
			departure = times[i].departure,
		}
	end
	return entries
end

---Returns the given time of day on the day nearest to the given time, so that the times of a timetable can be compared with the actual ones.
---For example, a timetable starting at 00:40 issued at 00:10 on day 1 starts on day 1, and one starting at 23:50 issued at 00:10 on day 1
---started on day 0.
---@param timeOfDay Time The time of day (day 0).
---@param now Time? The current time, or `nil` for day 0.
---@return Time
function TimetableFile.getStartTimeForDay(timeOfDay, now)
	if not now then
		return timeOfDay
	end
	local day = Time.DAY
	local time = timeOfDay + now.d * day
	local difference = time:getInt() - now:getInt()
	if difference > day / 2 then
		time = time - day
	elseif difference < -day / 2 then
		time = time + day
	end
	return time
end

---Returns the times of the given timetables, one after another as in a circulation: the start of each one, and its arrival at its final station
---(see `TimetableFile.getDuration()`), or, for a group of cars leaving its train on the way to its next timetable (see `TimetableFile.findLeaveStation()`),
---its arrival at that station, with the departure of the train from there (`departure`). The first one starts on the day nearest to the given time,
---or on day 0 without one; each next one on the day given by its start, or on the first day it can after the arrival of the timetable before it.
---Returns `nil` if a timetable is missing or has no valid start.
---@param timetables table<string, table> The data of the timetables, by their numbers.
---@param numbers string[] The numbers of the timetables, in their order.
---@param now Time? The current time.
---@return TimetableTimes?
function TimetableFile.findTimes(timetables, numbers, now)
	local times = {}
	local firstDay = nil
	local day = Time.DAY
	for i, number in ipairs(numbers) do
		local data = timetables[number]
		local timeOfDay, days = TimetableFile.parseStart(data and data.start)
		if not data or not timeOfDay then
			return nil
		end
		local start
		if i == 1 then
			start = TimetableFile.getStartTimeForDay(timeOfDay, now)
			firstDay = math.floor(start:getInt() / day) - (days or 0)
			start = Time({s = (firstDay + (days or 0)) * day + timeOfDay:getInt()})
		elseif days then
			start = Time({s = (firstDay + days) * day + timeOfDay:getInt()})
		else
			local arrival = times[i - 1].arrival:getInt()
			local candidate = math.floor(arrival / day) * day + timeOfDay:getInt()
			if candidate < arrival then
				candidate = candidate + day
			end
			start = Time({s = candidate})
		end
		local join = i > 1 and TimetableFile.findJoinStation(timetables[numbers[i - 1]], data) or nil
		if join and not days then
			-- On the day the train is at the station of the join after the arrival of the timetable before.
			local at = TimetableFile.getStationTimes(data, Time({s = 0}))[join]
			local offset = (at.arrival or at.departure):getInt()
			while start:getInt() + offset < times[i - 1].arrival:getInt() do
				start = start + Time.DAY
			end
			while start:getInt() + offset - Time.DAY >= times[i - 1].arrival:getInt() do
				start = start - Time.DAY
			end
		end
		times[i] = {start = start, arrival = start + TimetableFile.getDuration(data)}
		if join then
			times[i].joinAt = TimetableFile.getStationTimes(data, start)[join].departure
		end
		local leave = numbers[i + 1] and TimetableFile.findLeaveStation(data, timetables[numbers[i + 1]])
		local stationTimes = leave and TimetableFile.getStationTimes(data, start)[leave]
		if stationTimes and stationTimes.arrival then
			times[i].arrival, times[i].departure = stationTimes.arrival, stationTimes.departure
		end
	end
	return times
end

---Returns what is wrong with the given timetable, as far as it can be told without the map: a valid start, at least two stations, each with a name,
---its numbers being numbers, and, if the stations of the project are given, each station known with the track given.
---@param number string The number of the timetable.
---@param data table The timetable data.
---@param stations table<string, table<string, true>>? The stations of the project, with their tracks, if known.
---@return Message[]
function TimetableFile.checkTimetable(number, data, stations)
	local problems = {}
	if not TimetableFile.parseStart(data.start) then
		table.insert(problems, Message("circulations.badStart", {train = number}))
	end
	if type(data.stations) ~= "table" or #data.stations < 2 then
		table.insert(problems, Message("circulations.noStations", {train = number}))
	end
	for i, station in ipairs(Utils.asTable(data.stations)) do
		local name = station.name
		if type(name) ~= "string" or name == "" then
			table.insert(problems, Message("timetables.noStationName", {train = number, index = i}))
		elseif stations and not stations[name] then
			table.insert(problems, Message("timetables.unknownStation", {train = number, station = name}))
		elseif stations and station.track ~= nil and not stations[name][tostring(station.track)] then
			table.insert(problems, Message("timetables.unknownStationTrack", {train = number, station = name, track = tostring(station.track)}))
		end
		for j, field in ipairs(TimetableFile.NUMBER_FIELDS) do
			if station[field] ~= nil and type(station[field]) ~= "number" then
				table.insert(problems, Message("timetables.notNumber", {train = number, station = tostring(name), field = Message("timetables.field." .. field)}))
			end
		end
		local shuntingProblem = station.shunting ~= nil and TimetableFile.checkStationShunting(station.shunting, i, data.stations) or nil
		if shuntingProblem then
			table.insert(problems, Message("timetables.shunting", {train = number, station = tostring(name), problem = shuntingProblem}))
		end
	end
	return problems
end

---Returns the stations of the map which the train of the given timetable passes between two stops of its timetable, but which its timetable
---does not have (see `MapIndex:findMissingStation()`), each as a message. Only the stations on the map are told: a timetable has the whole
---way of its train, also its stations beyond the scenery, which are not on the map, e.g. for the passenger information at the stations.
---@param number string The number of the timetable.
---@param data table The timetable data.
---@param mapIndex MapIndex The index of the map.
---@return Message[]
function TimetableFile.findMissingStations(number, data, mapIndex)
	local problems = {}
	local list = Utils.asTable(data.stations)
	for i = 2, #list do
		local from, to = list[i - 1].name, list[i].name
		local before = list[i - 2] and list[i - 2].name
		local missing = type(from) == "string" and type(to) == "string" and mapIndex:findMissingStation(from, to, before) or nil
		if missing then
			table.insert(problems, Message("timetables.missingStation", {train = number, from = from, to = to, station = missing}))
		end
	end
	return problems
end

---Adds the stations of the map which the train of the given timetable passes between two stations of its timetable, but which its timetable
---does not have (see `TimetableFile.findMissingStations()`), where they are, as stations it passes without stopping. The travel time between
---the two is split between them in the ratio of their distances on the map (see `MapIndex:getNextStops()`), in whole minutes, and so is
---the kilometer, if both have one; the speed of the section is kept. Returns the names of the stations added, in the order of the timetable.
---@param data table The timetable data.
---@param mapIndex MapIndex The index of the map.
---@return string[]
function TimetableFile.addMissingStations(data, mapIndex)
	local added = {}
	local list = Utils.asTable(data.stations)
	data.stations = list
	local i = 2
	-- Each station added may still miss one before the next station: at most as many as the map has.
	local limit = 100
	while i <= #list and limit > 0 do
		local before = list[i - 2] and list[i - 2].name
		local from, to = list[i - 1], list[i]
		local missing = type(from.name) == "string" and type(to.name) == "string" and mapIndex:findMissingStation(from.name, to.name, before) or nil
		if missing then
			limit = limit - 1
			local first, second = nil, nil
			for j, stop in ipairs(mapIndex:getNextStops(from.name, before)) do
				first = first or (stop.name == missing and stop.distance or nil)
			end
			for j, stop in ipairs(mapIndex:getNextStops(missing, from.name)) do
				second = second or (stop.name == to.name and stop.distance or nil)
			end
			local share = (first and second and first + second > 0) and first / (first + second) or 0.5
			local station = {name = missing, speed = to.speed}
			local travel = tonumber(to.travelTime)
			if travel then
				station.travelTime = math.floor(travel * share + 0.5)
				to.travelTime = travel - station.travelTime
			end
			if type(from.km) == "number" and type(to.km) == "number" then
				station.km = math.floor((from.km + (to.km - from.km) * share) * 1000 + 0.5) / 1000
			end
			table.insert(list, i, station)
			table.insert(added, missing)
		else
			i = i + 1
		end
	end
	return added
end

---Returns whether the given two circulations may both have the same timetable: they are of the two different parts of the trains, a locomotive
---and cars, or both of cars, of two groups (see `TimetableFile.PARTS`). A circulation of the whole train shares its timetables with none.
---@param circulation table The circulation.
---@param other table The other circulation.
---@return boolean
function TimetableFile.canShare(circulation, other)
	local part, otherPart = TimetableFile.getPart(circulation), TimetableFile.getPart(other)
	return part ~= nil and otherPart ~= nil and (part ~= otherPart or part == "cars")
end

---Returns the circulation of the given list, other than the given one, which has the given timetable and may not share it with the given
---circulation (see `TimetableFile.canShare()`), or `nil` if there is none.
---@param circulations table[] The circulations, e.g. all of the file.
---@param circulation table The circulation the timetable is for.
---@param number string The number of the timetable.
---@return table?
function TimetableFile.findSharingConflict(circulations, circulation, number)
	for i, other in ipairs(circulations) do
		if other ~= circulation and not TimetableFile.canShare(circulation, other) then
			for j, otherNumber in ipairs(Utils.asTable(other.timetables)) do
				if otherNumber == number then
					return other
				end
			end
		end
	end
	return nil
end

---Returns whether the given value is a number of cars: a whole number greater than 0.
---@param value any The value.
---@return boolean
local function isCarCount(value)
	return type(value) == "number" and value >= 1 and value % 1 == 0
end

---Returns whether the given value is the ID of a track: a text which is not empty.
---@param value any The value.
---@return boolean
local function isTrackID(value)
	return type(value) == "string" and value ~= ""
end

---Returns what is wrong with the given action of the shunting of a train with its own locomotive, see `TimetableFile.checkStationShunting()`,
---or `nil`.
---@param action any The action.
---@return Message?
function TimetableFile.checkShuntingAction(action)
	if type(action) ~= "table" then
		return Message("timetables.shunting.badAction")
	end
	if action.leave ~= nil then
		if action.drop ~= nil or action.pickup ~= nil or action.count ~= nil or action.to ~= nil or action.couple ~= nil then
			return Message("timetables.shunting.badAction")
		elseif action.leave ~= true and not isCarCount(action.leave) then
			return Message("timetables.shunting.badLeave")
		end
		return nil
	end
	if action.drop ~= nil then
		if action.pickup ~= nil or action.count ~= nil or not isTrackID(action.to) then
			return Message("timetables.shunting.badAction")
		elseif not isCarCount(action.drop) then
			return Message("timetables.shunting.badCount")
		elseif action.couple ~= nil and type(action.couple) ~= "boolean" then
			return Message("timetables.shunting.badCouple")
		end
		return nil
	end
	if not isTrackID(action.pickup) or action.to ~= nil or action.couple ~= nil then
		return Message("timetables.shunting.badAction")
	elseif action.count ~= nil and not isCarCount(action.count) then
		return Message("timetables.shunting.badCount")
	end
	return nil
end

---Returns what is wrong with the shunting of the train with its own locomotive at the given station of its timetable (the `shunting` field
---of the station, see `TrainShunting` of the server), or `nil`. The shunting is a list of actions, done in their order: dropping the given
---number of the cars nearest to the locomotive on a track (`drop`, `to`), coupling them to the cars standing there if told so (`couple`),
---picking up the cars standing on a track (`pickup`), all of them or the given number of the ones at its end (`count`), or leaving the given
---number of the cars at the end of the train, or all of them with `true`, on the track it stands on (`leave`).
---It is done at a station where the train stops, but not at the last one, where it ends its run.
---@param shunting any The shunting.
---@param index integer The index of the station.
---@param stations table[] The stations of the timetable.
---@return Message?
function TimetableFile.checkStationShunting(shunting, index, stations)
	if type(shunting) ~= "table" or (#shunting == 0 and next(shunting) ~= nil) then
		return Message("timetables.shunting.notList")
	elseif index == #stations then
		return Message("timetables.shunting.lastStation")
	end
	if not TimetableFile.isStop(stations, index) then
		return Message("timetables.shunting.noStop")
	end
	for i, action in ipairs(shunting) do
		local problem = TimetableFile.checkShuntingAction(action)
		if problem then
			return Message("timetables.shunting.action", {index = i, problem = problem})
		end
	end
	return nil
end

---Returns the tracks the shunting of the given station of a timetable goes to, see `TimetableFile.checkStationShunting()`: each action's,
---with its index, for the actions which have one.
---@param station table The station.
---@return {index: integer, track: string}[]
function TimetableFile.getShuntingTracks(station)
	local tracks = {}
	if type(station.shunting) ~= "table" then
		return tracks
	end
	for i, action in ipairs(station.shunting) do
		local track = type(action) == "table" and (action.to or action.pickup) or nil
		if isTrackID(track) then
			table.insert(tracks, {index = i, track = track})
		end
	end
	return tracks
end

---@alias TimetableFileCheckOptions {stations: table<string, table<string, true>>?, mapIndex: MapIndex?, checkTimetable: (fun(number: string, data: table): Message?)?, checkStart: (fun(start: table, problem: fun(message: Message)))?, getShuntingSchematic: (fun(trackID: string): any)?, getStationForTrack: (fun(trackID: string): string?)?, vehicles: VehicleCatalog?}

---Returns what is wrong with the given data of the file, as far as it can be told without the map: each timetable (see `TimetableFile.checkTimetable()`),
---and each circulation which is not disabled: a unique ID, a known part (see `TimetableFile.PARTS`), timetables of the file which are in no other
---circulation of a locomotive or of the whole train, each starting at the station where the one before it ends (or, for a group of cars, at a station
---on its way where the train stops, see `TimetableFile.findLeaveStation()`), a locomotive for each timetable of cars,
---the names of the vehicles of a group of cars (`"vehicles"`), and a start: a track or an end of the scenery, the latter with a trainset and only
---for the whole train, which has the shape of a trainset, the names of the vehicles of the trainsets, given once each (see `TimetableFile.checkTrainsetVehicles()`),
---their places (see `TimetableFile.checkTrainsetPlaces()`, with `vehicles` for their lengths),
---the circulations starting together (see `TimetableFile.checkStartTogether()`), the groups of cars (see `TimetableFile.checkGroups()`),
---and the shunting programs (see `TimetableFile.checkShunting()`). The server checks more on the map, through the options:
---`mapIndex` for the stations of the map a timetable leaves out (see `TimetableFile.findMissingStations()`), `checkTimetable` for a timetable
---with its stations, `checkStart` for the start of each circulation, and `getShuntingSchematic` for the tracks of the shunting.
---@param data table The data of the file.
---@param options TimetableFileCheckOptions? The stations of the project with their tracks, if known, and the checks of the map.
---@return Message[]
function TimetableFile.check(data, options)
	options = options or {}
	local stations = options.stations
	local problems = {}
	local timetables = Utils.asTable(data.timetables)
	local keys = {}
	for number, _ in pairs(timetables) do
		table.insert(keys, number)
	end
	table.sort(keys)
	for i, number in ipairs(keys) do
		local timetableProblems = TimetableFile.checkTimetable(number, timetables[number], stations)
		for j, problem in ipairs(timetableProblems) do
			table.insert(problems, problem)
		end
		local mapProblem = #timetableProblems == 0 and options.checkTimetable and options.checkTimetable(number, timetables[number])
		if mapProblem then
			table.insert(problems, mapProblem)
		end
		if #timetableProblems == 0 and options.mapIndex then
			for j, problem in ipairs(TimetableFile.findMissingStations(number, timetables[number], options.mapIndex)) do
				table.insert(problems, problem)
			end
		end
		if #timetableProblems == 0 and options.getShuntingSchematic then
			for j, station in ipairs(timetables[number].stations) do
				for k, target in ipairs(TimetableFile.getShuntingTracks(station)) do
					if not options.getShuntingSchematic(target.track) then
						local problem = Message("timetables.shunting.action", {index = target.index, problem = Message("shunting.noShuntTarget", {track = target.track})})
						table.insert(problems, Message("timetables.shunting", {train = number, station = tostring(station.name), problem = problem}))
					end
				end
			end
		end
	end
	-- The circulations each timetable is in, by their parts: `whole` for the whole train.
	---@type table<string, {whole: string?, locomotive: string?, cars: string?}>
	local used = {}
	local ids, carsOf = {}, {}
	for i, circulation in ipairs(TimetableFile.getEnabledCirculations(data)) do
		local id = tostring(circulation.id)
		local function problem(message)
			table.insert(problems, Message("circulations.problem", {circulation = id, problem = message}))
		end
		if ids[id] then
			problem(Message("circulations.idTwice"))
		end
		ids[id] = true
		local part = TimetableFile.getPart(circulation)
		if circulation.part ~= nil and not part then
			problem(Message("circulations.badPart", {part = tostring(circulation.part)}))
		end
		local key = part or "whole"
		local numbers = Utils.asTable(circulation.timetables)
		if #numbers == 0 then
			problem(Message("circulations.noTimetables"))
		end
		for j, number in ipairs(numbers) do
			local places = used[number] or {}
			used[number] = places
			-- A circulation of the whole train shares its timetables with none, one of a locomotive with no other one of a locomotive;
			-- the ones of cars, each of a group, with one another.
			local other = places.whole or (key ~= "cars" and places[key]) or (key == "whole" and (places.locomotive or places.cars)) or nil
			if not timetables[number] then
				problem(Message("circulations.unknownTimetable", {train = number}))
			elseif other then
				problem(Message("circulations.timetableTwice", {train = number, other = other}))
			end
			places[key] = places[key] or id
			if part == "cars" and not carsOf[number] then
				carsOf[number] = problem
			end
		end
		for j = 2, #numbers do
			local previous, next = timetables[numbers[j - 1]], timetables[numbers[j]]
			local last = previous and type(previous.stations) == "table" and previous.stations[#previous.stations]
			local first = next and type(next.stations) == "table" and next.stations[1]
			local leave = part == "cars" and TimetableFile.findLeaveStation(previous, next) or nil
			local join = part == "cars" and not leave and TimetableFile.findJoinStation(previous, next) or nil
			if leave then
				-- Left on the way: where the train stops.
				local station = previous.stations[leave]
				if not TimetableFile.isStop(previous.stations, leave) then
					problem(Message("circulations.leaveWithoutStop", {train = numbers[j - 1], station = tostring(station.name), next = numbers[j]}))
				end
			elseif join then
				-- Taken on the way: where the train stops, from another track than its own.
				local station = next.stations[join]
				local values = {train = numbers[j], station = tostring(station.name), previous = numbers[j - 1]}
				if not TimetableFile.isStop(next.stations, join) then
					problem(Message("circulations.joinWithoutStop", values))
				end
				local waits = Utils.asTable(last).track
				if waits ~= nil and station.track ~= nil and tostring(waits) == tostring(station.track) then
					values.track = tostring(station.track)
					problem(Message("circulations.joinSameTrack", values))
				end
			elseif last and first and last.name ~= first.name then
				problem(Message("circulations.notContinuous", {next = numbers[j], station = tostring(first.name), previousEnd = tostring(last.name), previous = numbers[j - 1]}))
			end
		end
		-- A timetable starting before the one before it arrives: only with the day given, as it starts after it otherwise.
		local times = TimetableFile.findTimes(timetables, numbers, nil) or {}
		for j = 2, #times do
			if (times[j].joinAt or times[j].start):getInt() < times[j - 1].arrival:getInt() then
				problem(Message("circulations.startsBeforeArrival", {next = numbers[j], previous = numbers[j - 1]}))
			end
		end
		if circulation.parking ~= nil and (type(circulation.parking) ~= "number" or circulation.parking < 0) then
			problem(Message("circulations.badParking"))
		end
		if circulation.vehicles ~= nil and (part ~= "cars" or not TimetableFile.isNameList(circulation.vehicles)) then
			problem(Message("circulations.badVehicles"))
		end
		local start = Utils.asTable(circulation.start)
		if start.trainset ~= nil and (type(start.trainset) ~= "string" or not start.trainset:find("^%s*trainset") or not start.trainset:find("endtrainset%s*$")) then
			problem(Message("circulations.badTrainset"))
		end
		if part and not start.track then
			problem(Message("circulations.partStartTrack"))
		elseif not start.track and not start.sceneryEnd then
			problem(Message("circulations.noStart"))
		else
			if options.checkStart then
				options.checkStart(start, problem)
			end
			if not start.track and not start.trainset then
				problem(Message("circulations.noTrainset"))
			end
		end
	end
	TimetableFile.checkTrainsetVehicles(data, problems)
	TimetableFile.checkTrainsetPlaces(data, problems, options.vehicles)
	TimetableFile.checkStartTogether(data, problems)
	for i, circulation in ipairs(TimetableFile.findEmptyGroups(data)) do
		table.insert(problems, Message("circulations.problem", {circulation = tostring(circulation.id), problem = Message("circulations.groupEmpty")}))
	end
	TimetableFile.checkGroups(data, problems, options.getStationForTrack)
	for i, number in ipairs(Utils.tableGetSortedKeys(carsOf)) do
		if not used[number].locomotive then
			carsOf[number](Message("circulations.carsWithoutLocomotive", {train = number}))
		end
	end
	TimetableFile.checkShunting(Utils.asTable(data.shunting), options.getShuntingSchematic, problems, timetables, options.getStationForTrack)
	return problems
end

---Returns whether the given value is a list of names: of strings, not empty.
---@param value any The value.
---@return boolean
function TimetableFile.isNameList(value)
	if type(value) ~= "table" or #value == 0 then
		return false
	end
	for i, name in ipairs(value) do
		if type(name) ~= "string" or name == "" then
			return false
		end
	end
	return true
end

---Adds to the given list what is wrong with the circulations of the given data of the file which start together, coupled, on one track
---(see `TimetableFile.findStartPartners()`): more than one of them gives the trainset, or a group of cars names a vehicle (`"vehicles"`)
---which is not in the trainset given.
---@param data table The data of the file.
---@param problems Message[] The list.
function TimetableFile.checkStartTogether(data, problems)
	-- The circulations starting together with each circulation of a locomotive, the locomotive first.
	local together, order = {}, {}
	for i, pair in ipairs(TimetableFile.findStartPartners(data)) do
		if not together[pair.locomotive] then
			together[pair.locomotive] = {pair.locomotive}
			table.insert(order, pair.locomotive)
		end
		table.insert(together[pair.locomotive], pair.cars)
	end
	for i, locomotive in ipairs(order) do
		---The trainset given, and the circulation giving it.
		---@type string?, table?
		local trainset, giver = nil, nil
		for j, circulation in ipairs(together[locomotive]) do
			local own = Utils.asTable(circulation.start).trainset
			if own and giver then
				table.insert(problems, Message("circulations.problem", {circulation = tostring(circulation.id),
					problem = Message("circulations.twoTrainsetsTogether", {other = tostring(giver.id)})}))
			elseif own then
				trainset, giver = own, circulation
			end
		end
		local names = {}
		for j, name in ipairs(TimetableFile.getTrainsetVehicles(trainset)) do
			names[name:lower()] = true
		end
		for j, circulation in ipairs(together[locomotive]) do
			if trainset and TimetableFile.isNameList(circulation.vehicles) then
				for k, name in ipairs(circulation.vehicles) do
					if not names[name:lower()] then
						table.insert(problems, Message("circulations.problem", {circulation = tostring(circulation.id),
							problem = Message("circulations.vehicleNotInTrainset", {vehicle = name})}))
					end
				end
			end
		end
	end
end

---Returns the circulations of groups of cars, not disabled, which start with a trainset given in the file, but have none of its cars: the ones they
---name (`"vehicles"`) are not there, or, for the only group without names, which has all the cars no other group names, none are left. Of several
---groups without names none has any. The locomotive, which is the vehicle with a driver and its unit, is no car. A group whose cars are given by
---no trainset starting with it is left out, as they may be e.g. brought by a shunting program.
---@param data table The data of the file.
---@return table[]
function TimetableFile.findEmptyGroups(data)
	local empty = {}
	local circulations = TimetableFile.getEnabledCirculations(data)
	for i, giver in ipairs(circulations) do
		local start = Utils.asTable(giver.start)
		local first = Utils.asTable(giver.timetables)[1]
		local trainset = TimetableFile.getPart(giver) and start.track and first and type(start.trainset) == "string" and Trainset.parse(start.trainset)
		if trainset then
			local groups, unnamed = {}, {}
			for j, circulation in ipairs(circulations) do
				local other = Utils.asTable(circulation.start)
				if TimetableFile.getPart(circulation) == "cars" and other.track == start.track and Utils.asTable(circulation.timetables)[1] == first
					and (circulation == giver or not other.trainset) then
					table.insert(TimetableFile.isNameList(circulation.vehicles) and groups or unnamed, circulation)
				end
			end
			-- The cars, and the ones named by no group.
			local cars, left = {}, {}
			for j, vehicle in ipairs(trainset.vehicles) do
				cars[vehicle.name:lower()] = true
			end
			for j, place in ipairs(trainset:extendToUnits(trainset:getDriven())) do
				cars[trainset.vehicles[place].name:lower()] = nil
			end
			for name, _ in pairs(cars) do
				left[name] = true
			end
			for j, circulation in ipairs(groups) do
				local has = false
				for k, name in ipairs(circulation.vehicles) do
					has = has or cars[name:lower()] == true
					left[name:lower()] = nil
				end
				if not has then
					table.insert(empty, circulation)
				end
			end
			if #unnamed > 1 or not next(left) then
				Utils.tableAddInplace(empty, unnamed)
			end
		end
	end
	return empty
end

---Adds to the given list what is wrong with the groups of cars of the timetables of the given data of the file (see `TimetableFile.findSplits()`):
---the groups left behind, at the end or at a station on the way, going on to different timetables, a group staying with the locomotive whose
---vehicles are not known (see `TimetableFile.getGroupVehicles()`), as the locomotive keeps it by them, and a group joining its train
---at the first station (see `TimetableFile.findStartJoins()`) on the track of the train, unless the train is known to come to another track there
---by its timetable before: it backs to the group then (see `TrainShunting` of the server). A group starting on a track joins its first timetable
---on the way at the station of that track, if the given function tells it (see `TimetableFile.findJoinStation()`).
---@param data table The data of the file.
---@param problems Message[] The list.
---@param getStationForTrack (fun(trackID: string): string?)? Returns the station of a track, if the map is known.
function TimetableFile.checkGroups(data, problems, getStationForTrack)
	-- The circulation of the locomotive of each timetable and its place there, and the ones of the groups of cars.
	local locomotives, groups = {}, {}
	for i, circulation in ipairs(TimetableFile.getEnabledCirculations(data)) do
		local part = TimetableFile.getPart(circulation)
		for j, number in ipairs(Utils.asTable(circulation.timetables)) do
			if part == "locomotive" then
				locomotives[number] = locomotives[number] or {circulation = circulation, index = j}
			elseif part == "cars" then
				groups[number] = groups[number] or {}
				table.insert(groups[number], {circulation = circulation, index = j})
			end
		end
	end
	for i, number in ipairs(Utils.tableGetSortedKeys(groups)) do
		local places = groups[number]
		local locomotive = locomotives[number]
		local timetables = Utils.asTable(data.timetables)
		local list = {}
		for j, place in ipairs(places) do
			local numbers = Utils.asTable(place.circulation.timetables)
			local startStation = TimetableFile.getGroupStartStation(place.circulation, place.index, locomotive, getStationForTrack)
			table.insert(list, {circulation = place.circulation, next = numbers[place.index + 1], previous = numbers[place.index - 1], startStation = startStation,
				origin = TimetableFile.getOrigin(place.circulation, place.index)})
		end
		local locoOrigin = locomotive and TimetableFile.getOrigin(locomotive.circulation, locomotive.index) or nil
		local locoNext = locomotive and Utils.asTable(locomotive.circulation.timetables)[locomotive.index + 1] or nil
		local atStart = TimetableFile.findStartJoins(timetables, number, locoOrigin, list, locoNext)
		local firstStation = Utils.asTable(Utils.asTable(timetables[number]).stations)[1]
		local before = locomotive and Utils.asTable(locomotive.circulation.timetables)[locomotive.index - 1]
		local comesTo = before and Utils.asTable(Utils.asTable(timetables[before]).stations) or {}
		local trainTrack = Utils.asTable(comesTo[#comesTo]).track
		for j, group in ipairs(atStart) do
			local waits = group.previous and Utils.asTable(Utils.asTable(timetables[group.previous]).stations) or nil
			local track = waits and Utils.asTable(waits[#waits]).track or Utils.asTable(group.circulation.start).track
			local own = Utils.asTable(firstStation).track
			local backs = trainTrack ~= nil and tostring(trainTrack) ~= tostring(own)
			if track ~= nil and own ~= nil and tostring(track) == tostring(own) and not backs then
				table.insert(problems, Message("circulations.problem", {circulation = tostring(group.circulation.id),
					problem = Message("circulations.joinSameTrack", {train = number, station = tostring(Utils.asTable(firstStation).name),
					previous = tostring(group.previous or group.origin), track = tostring(own)})}))
			end
		end
		local splits, atEnd = TimetableFile.findSplits(timetables, number, locoNext, list)
		table.insert(splits, atEnd)
		for j, split in ipairs(splits) do
			-- On the way, or at the end.
			local station = split.index and tostring(Utils.asTable(timetables[number]).stations[split.index].name) or nil
			if split.mixed then
				local nexts = {}
				for k, group in ipairs(list) do
					for l, circulation in ipairs(split.staying) do
						if group.circulation == circulation then
							table.insert(nexts, group.next or "—")
						end
					end
				end
				local values = {train = number, station = station, trains = table.concat(nexts, ", ")}
				table.insert(problems, Message("circulations.problem", {circulation = tostring(split.staying[1].id),
					problem = Message(station and "circulations.leaveMixed" or "circulations.splitMixed", values)}))
			end
			if #split.going > 0 and #split.staying > 0 then
				for k, circulation in ipairs(split.going) do
					if #TimetableFile.getGroupVehicles(circulation) == 0 then
						table.insert(problems, Message("circulations.problem", {circulation = tostring(circulation.id),
							problem = Message(station and "circulations.leaveVehiclesUnknown" or "circulations.groupVehiclesUnknown", {train = number, station = station})}))
					end
				end
			end
		end
	end
end

---Returns the pairs of a circulation of a locomotive and one of cars of the given data of the file, not disabled, which start together: on the same
---track, with the same first timetable, the locomotive coupled to the cars as one trainset.
---@param data table The data of the file.
---@return {locomotive: table, cars: table}[]
function TimetableFile.findStartPartners(data)
	local found = {}
	local circulations = TimetableFile.getEnabledCirculations(data)
	for i, locomotive in ipairs(circulations) do
		local track = Utils.asTable(locomotive.start).track
		local first = Utils.asTable(locomotive.timetables)[1]
		if TimetableFile.getPart(locomotive) == "locomotive" and track and first then
			for j, cars in ipairs(circulations) do
				if TimetableFile.getPart(cars) == "cars" and Utils.asTable(cars.start).track == track and Utils.asTable(cars.timetables)[1] == first then
					table.insert(found, {locomotive = locomotive, cars = cars})
				end
			end
		end
	end
	return found
end

---Returns whether the given task of a shunting program is tied to a train (`"train"`): done after its arrival at the station of the program,
---taking the cars from its track, or before its departure from there, bringing the cars to its track (see `TimetableFile`).
---@param task table The task.
---@return boolean
function TimetableFile.isTrainTask(task)
	return type(task) == "table" and task.train ~= nil
end

---Returns the earliest starts of the given tasks of a shunting program, one after another: the first one on the day nearest to the given time
---(see `TimetableFile.getStartTimeForDay()`), or on day 0 without one; each next one on the day given by its start, counted from the day of
---the first one, or on the first day it can at or after the start of the task before it. A task tied to a train (see `TimetableFile.isTrainTask()`)
---has `false`: it starts by its train, and the next ones follow the last task with a time. Returns `nil` if a task has no valid start.
---@param tasks table[] The tasks.
---@param now Time? The current time.
---@return (Time|false)[]?
function TimetableFile.findShuntingTimes(tasks, now)
	local times = {}
	local firstDay, previous = nil, nil
	local day = Time.DAY
	for i, task in ipairs(tasks) do
		if TimetableFile.isTrainTask(task) then
			times[i] = false
		else
			local timeOfDay, days = TimetableFile.parseStart(type(task) == "table" and task.start)
			if not timeOfDay then
				return nil
			end
			local time
			if not firstDay then
				local start = TimetableFile.getStartTimeForDay(timeOfDay, now)
				firstDay = math.floor(start:getInt() / day) - (days or 0)
				time = Time({s = (firstDay + (days or 0)) * day + timeOfDay:getInt()})
			elseif days then
				time = Time({s = (firstDay + days) * day + timeOfDay:getInt()})
			else
				local candidate = math.floor(previous / day) * day + timeOfDay:getInt()
				if candidate < previous then
					candidate = candidate + day
				end
				time = Time({s = candidate})
			end
			times[i], previous = time, time:getInt()
		end
	end
	return times
end

---Returns the index of the station of the given timetable with the given name where its train stops after its arrival (`"arrival"`), or which
---it leaves after a stop or from its start (`"departure"`), or `nil` if there is none.
---@param data table The timetable data.
---@param station string The name of the station.
---@param at "arrival"|"departure" Which.
---@return integer?
function TimetableFile.findTrainStop(data, station, at)
	local stations = Utils.asTable(type(data) == "table" and data.stations)
	for i, entry in ipairs(stations) do
		if type(entry) == "table" and entry.name == station then
			if TimetableFile.isStop(stations, i) and ((at == "arrival" and i > 1) or (at == "departure" and i < #stations)) then
				return i
			end
		end
	end
	return nil
end

---Adds to the given list what is wrong with the given shunting programs (see `TimetableFile`): a unique ID, the locomotive and its home track,
---and at least one task, each with a valid start, or tied to a train (see `TimetableFile.checkTrainTask()`); the track of the cars and the target
---track, different from each other and from the home track, without the track of the train, which is the track of the cars after its arrival
---and the target track before its departure; and the kind of the cars, the number of them and whether they are coupled on the target track,
---if given. With `getShuntingSchematic` given, the tracks of each task have shunting targets on one schematic, and with `getStationForTrack`,
---a program with a task tied to a train has a station (see `TimetableFile.getShuntingStation()`), where the train stops.
---@param programs table[] The programs.
---@param getShuntingSchematic (fun(trackID: string): any)? Returns the schematic where the given track has a shunting target, if any.
---@param problems Message[] The list.
---@param timetables table<string, table>? The timetables of the file, by their numbers, if known.
---@param getStationForTrack (fun(trackID: string): string?)? Returns the name of the station of the given track, if any.
function TimetableFile.checkShunting(programs, getShuntingSchematic, problems, timetables, getStationForTrack)
	local ids = {}
	for i, program in ipairs(programs) do
		program = Utils.asTable(program)
		local id = tostring(program.id)
		local function problem(message)
			table.insert(problems, Message("shunting.program.problem", {program = id, problem = message}))
		end
		if ids[id] then
			problem(Message("shunting.program.idTwice"))
		end
		ids[id] = true
		if type(program.locomotive) ~= "string" or program.locomotive == "" then
			problem(Message("shunting.program.noLocomotive"))
		end
		local home = program.home
		if type(home) ~= "string" or home == "" then
			problem(Message("shunting.program.noHome"))
			home = nil
		end
		local tasks = Utils.asTable(program.tasks)
		if #tasks == 0 then
			problem(Message("shunting.program.noTasks"))
		end
		-- The station, only for the tasks tied to the trains.
		local station = nil
		for j, task in ipairs(tasks) do
			if getStationForTrack and TimetableFile.isTrainTask(task) then
				station = TimetableFile.getShuntingStation(program, getStationForTrack)
				if not station then
					problem(Message("shunting.program.noStation"))
				end
				break
			end
		end
		for j, task in ipairs(tasks) do
			task = Utils.asTable(task)
			local function taskProblem(message)
				problem(Message("shunting.program.taskProblem", {task = j, problem = message}))
			end
			local train = TimetableFile.isTrainTask(task)
			if train then
				TimetableFile.checkTrainTask(task, station, timetables, taskProblem)
			elseif not TimetableFile.parseStart(task.start) then
				taskProblem(Message("shunting.program.badStart"))
			end
			if task.cars ~= nil and TimetableFile.SHUNTING_CARS[task.cars] == nil then
				taskProblem(Message("shunting.program.badCars"))
			end
			if task.count ~= nil and task.count ~= TimetableFile.SHUNTING_FILL and (type(task.count) ~= "number" or task.count < 1 or task.count % 1 ~= 0) then
				taskProblem(Message("shunting.program.badCount"))
			end
			if task.pieces ~= nil and type(task.pieces) ~= "boolean" then
				taskProblem(Message("shunting.program.badPieces"))
			end
			if task.couple ~= nil and type(task.couple) ~= "boolean" then
				taskProblem(Message("shunting.program.badCouple"))
			end
			-- The tracks given: both, or the one which is not the track of the train.
			local tracks, given = {}, true
			for k, field in ipairs({"from", "to"}) do
				local trackID = task[field]
				local ofTrain = train and ((field == "from") == (task.at == "arrival"))
				if not ofTrain then
					if type(trackID) ~= "string" or trackID == "" then
						given = false
					else
						table.insert(tracks, trackID)
					end
				end
			end
			if train and task.at ~= "arrival" and task.at ~= "departure" then
				-- Which track is the track of the train is not known.
				given = true
			elseif not given then
				taskProblem(Message("shunting.program.noTracks"))
			elseif tracks[1] == tracks[2] or tracks[1] == home or tracks[2] == home then
				taskProblem(Message("shunting.sameTrack"))
			elseif home and getShuntingSchematic then
				local all = {home, tracks[1], tracks[2]}
				local schematic = nil
				for k, trackID in ipairs(all) do
					local shunting = getShuntingSchematic(trackID)
					if not shunting then
						taskProblem(Message("shunting.noShuntTarget", {track = trackID}))
						break
					elseif schematic and shunting ~= schematic then
						taskProblem(Message("shunting.otherSchematic", {tracks = table.concat(all, ", ")}))
						break
					end
					schematic = shunting
				end
			end
		end
	end
end

---Returns the name of the station of the given shunting program, where the trains of its tasks stop: the station of its home track, or, if that
---belongs to none, e.g. a siding, of the first track of its tasks which belongs to one, or `nil` if there is none.
---@param program table The program.
---@param getStationForTrack fun(trackID: string): string? Returns the name of the station of the given track, if any.
---@return string?
function TimetableFile.getShuntingStation(program, getStationForTrack)
	local tracks = {program.home}
	for i, task in ipairs(Utils.asTable(program.tasks)) do
		if type(task) == "table" then
			table.insert(tracks, task.from)
			table.insert(tracks, task.to)
		end
	end
	for i, trackID in ipairs(tracks) do
		local station = type(trackID) == "string" and trackID ~= "" and getStationForTrack(trackID)
		if station then
			return station
		end
	end
	return nil
end

---Tells the given function what is wrong with the given task tied to a train (see `TimetableFile.checkShunting()`): no start besides the train;
---the train among the timetables, if known, stopping at the station of the program, if known (see `TimetableFile.getShuntingStation()`);
---after its arrival or before its departure; the minutes; what its locomotive does, only after its arrival; and the track of the train left out.
---@param task table The task.
---@param station string? The station of the program.
---@param timetables table<string, table>? The timetables of the file, by their numbers.
---@param problem fun(message: Message) Takes a problem.
function TimetableFile.checkTrainTask(task, station, timetables, problem)
	local train = task.train
	if task.start ~= nil then
		problem(Message("shunting.program.startAndTrain"))
	end
	if task.at ~= "arrival" and task.at ~= "departure" then
		problem(Message("shunting.program.badAt"))
	end
	if task.minutes ~= nil and (type(task.minutes) ~= "number" or task.minutes < 0) then
		problem(Message("shunting.program.badMinutes"))
	end
	if task.trainLocomotive ~= nil and (task.at ~= "arrival" or not TimetableFile.SHUNTING_TRAIN_LOCOMOTIVE[task.trainLocomotive]) then
		problem(Message("shunting.program.badTrainLocomotive"))
	end
	if (task.at == "arrival" and task.from ~= nil) or (task.at == "departure" and task.to ~= nil) then
		problem(Message("shunting.program.trainTrackGiven"))
	end
	if type(train) ~= "string" or train == "" then
		problem(Message("shunting.program.noTrain"))
		return
	end
	local data = timetables and timetables[train]
	if timetables and not data then
		problem(Message("shunting.program.unknownTrain", {train = train}))
		return
	end
	if data and station and (task.at == "arrival" or task.at == "departure") and not TimetableFile.findTrainStop(data, station, task.at) then
		problem(Message("shunting.program.trainNotStopping", {train = train, station = station}))
	end
end

---Returns the commands of the given text, as the client reads them: each line a command, a trainset on several lines joined into one `st`
---command; empty lines and the ones starting with `#` are skipped.
---@param text string The text.
---@return string[]
function TimetableFile.readCommands(text)
	local commands, trainset = {}, nil
	for line in (text:gsub("\r", "") .. "\n"):gmatch("([^\n]*)\n") do
		line = Utils.strTrim(line)
		if line:find("^trainset") and line:find("endtrainset$") then
			-- A whole trainset in one line.
			table.insert(commands, "st " .. line)
		elseif line:find("^trainset") then
			trainset = line
		elseif line == "endtrainset" and trainset then
			table.insert(commands, "st " .. trainset .. " endtrainset")
			trainset = nil
		elseif line ~= "" and not line:find("^#") then
			if trainset then
				trainset = trainset .. " " .. line
			else
				table.insert(commands, line)
			end
		end
	end
	return commands
end

---Returns the data of the file of the timetables made of the given commands pasted into the client at the start of a session (`st`, `ttd`, `spe`):
---each `ttd` and `spe` gives a timetable and a circulation of it alone, starting on its track or at its end of the scenery, with the trainset
---given right before `ttd`, or right after `spe`, as the blocks are written so. The trainsets given to no timetable, e.g. of a shunting
---locomotive, go to `trainsets`. The other commands, e.g. `bc`, are left out.
---@param commands string[] The commands.
---@return table
function TimetableFile.fromCommands(commands)
	local data = {version = 1, timetables = {}, circulations = {}, trainsets = {}}
	-- The trainsets not taken yet, in their order, and the circulation started by `spe` last, which takes the trainset right after it.
	local trainsets, pendingEntry, previous = {}, nil, nil
	for i, command in ipairs(commands) do
		local name, rest = command:match("^(%S+)%s*(.*)$")
		local trainsetBefore = previous == "st" and not pendingEntry and #trainsets > 0
		if name == "st" then
			if pendingEntry then
				pendingEntry.start.trainset = rest
				pendingEntry = nil
			else
				table.insert(trainsets, rest)
			end
		elseif name == "ttd" then
			local track, number, time, timetable = rest:match("^(%S+)%s+(%S+)%s+(%S+)%s+(.+)$")
			if track then
				local timetableData = json.decode(timetable)
				timetableData.start = time
				data.timetables[number] = timetableData
				table.insert(data.circulations, {id = number, start = {track = track, trainset = trainsetBefore and table.remove(trainsets) or nil}, timetables = {number}})
			end
			pendingEntry = nil
		elseif name == "spe" then
			local schematic, exitID, number, time, timetable = rest:match("^(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(.+)$")
			if schematic then
				local timetableData = json.decode(timetable)
				timetableData.start = time
				data.timetables[number] = timetableData
				pendingEntry = {id = number, start = {sceneryEnd = schematic .. " " .. exitID}, timetables = {number}}
				table.insert(data.circulations, pendingEntry)
			end
		else
			pendingEntry = nil
		end
		previous = name
	end
	for i, trainset in ipairs(trainsets) do
		table.insert(data.trainsets, trainset)
	end
	if #data.trainsets == 0 then
		data.trainsets = nil
	end
	return data
end

---The keys of a timetable and of a station of it in the order they are written, see `TimetableFile.encode()`. The other keys come after them,
---in alphabetical order.
local TIMETABLE_KEYS = {"start", "category", "name", "line", "return", "groupOrder", "stations"}
local STATION_KEYS = {"name", "track", "km", "speed", "tracks", "travelTime", "stopTime", "shunting"}
local STATION_SHUNTING_KEYS = {"drop", "pickup", "leave", "count", "to", "couple"}
local CIRCULATION_KEYS = {"id", "disabled", "carrier", "parking", "start", "timetables"}
local START_KEYS = {"track", "sceneryEnd", "trainset"}
local SHUNTING_KEYS = {"id", "locomotive", "home", "tasks"}
local SHUNTING_TASK_KEYS = {"start", "train", "at", "minutes", "trainLocomotive", "from", "to", "cars", "count", "couple", "pieces"}

---Returns the given value as JSON, the keys of an object in the given order and then the other ones in alphabetical order, so that the file
---written changes only where its data has changed.
---@param value any The value.
---@param order string[]? The order of the keys of an object.
---@param indent string The indentation of the value.
---@param nested table<string, string[]>? The orders of the keys of the objects under each key.
---@return string
local function encodeValue(value, order, indent, nested)
	if type(value) ~= "table" then
		return json.encode(value)
	end
	local inner = indent .. "\t"
	if #value > 0 or next(value) == nil then
		local items = {}
		-- The items of an array take the order given for it, e.g. for the key it is under, or else the one of all the arrays.
		for i, item in ipairs(value) do
			table.insert(items, inner .. encodeValue(item, order or (nested and nested["[]"]), inner, nested))
		end
		if #items == 0 then
			return "[]"
		end
		return "[\n" .. table.concat(items, ",\n") .. "\n" .. indent .. "]"
	end
	local keys, seen = {}, {}
	if order then
		for i, key in ipairs(order) do
			if value[key] ~= nil then
				table.insert(keys, key)
				seen[key] = true
			end
		end
	end
	local rest = {}
	for key, _ in pairs(value) do
		if not seen[key] then
			table.insert(rest, key)
		end
	end
	table.sort(rest, function(a, b) return tostring(a) < tostring(b) end)
	for i, key in ipairs(rest) do
		table.insert(keys, key)
	end
	local items = {}
	for i, key in ipairs(keys) do
		local subOrder = nested and nested[key]
		table.insert(items, inner .. json.encode(tostring(key)) .. ": " .. encodeValue(value[key], subOrder, inner, nested))
	end
	return "{\n" .. table.concat(items, ",\n") .. "\n" .. indent .. "}"
end

---Returns the JSON of the given shunting program, its keys and the ones of its tasks in a fixed order, as the file has it (see `TimetableFile.encode()`):
---e.g. to tell whether a program has changed, or to send it.
---@param program table The program.
---@return string
function TimetableFile.encodeShuntingProgram(program)
	return encodeValue(program, SHUNTING_KEYS, "", {["[]"] = SHUNTING_TASK_KEYS})
end

---Returns the text of the file of the given data: JSON with the timetables in the order of their numbers, the keys of each one in a fixed order
---(see `TIMETABLE_KEYS`), the circulations in their order, and the shunting programs with their tasks in their order, so that the file changes
---only where its data has changed.
---@param data table The data of the file.
---@return string
function TimetableFile.encode(data)
	local lines = {}
	local function add(key, text)
		table.insert(lines, "\t" .. json.encode(key) .. ": " .. text)
	end
	add("version", json.encode(data.version or 1))
	local timetables = Utils.asTable(data.timetables)
	local numbers = {}
	for number, _ in pairs(timetables) do
		table.insert(numbers, number)
	end
	table.sort(numbers)
	local items = {}
	for i, number in ipairs(numbers) do
		table.insert(items, "\t\t" .. json.encode(number) .. ": " .. encodeValue(timetables[number], TIMETABLE_KEYS, "\t\t", {["[]"] = STATION_KEYS, shunting = STATION_SHUNTING_KEYS}))
	end
	add("timetables", #items > 0 and ("{\n" .. table.concat(items, ",\n") .. "\n\t}") or "{}")
	add("circulations", encodeValue(Utils.asTable(data.circulations), nil, "\t", {["[]"] = CIRCULATION_KEYS, start = START_KEYS}))
	if type(data.trainsets) == "table" and #data.trainsets > 0 then
		add("trainsets", encodeValue(data.trainsets, nil, "\t", nil))
	end
	if type(data.shunting) == "table" and #data.shunting > 0 then
		local programs = {}
		for i, program in ipairs(data.shunting) do
			-- The tasks are an array under the program: their keys are the order of the items of the arrays below it.
			table.insert(programs, "\t\t" .. encodeValue(program, SHUNTING_KEYS, "\t\t", {["[]"] = SHUNTING_TASK_KEYS}))
		end
		add("shunting", "[\n" .. table.concat(programs, ",\n") .. "\n\t]")
	end
	for key, value in pairs(data) do
		if key ~= "version" and key ~= "timetables" and key ~= "circulations" and key ~= "trainsets" and key ~= "shunting" then
			add(tostring(key), encodeValue(value, nil, "\t", nil))
		end
	end
	return "{\n" .. table.concat(lines, ",\n") .. "\n}\n"
end

return TimetableFile
