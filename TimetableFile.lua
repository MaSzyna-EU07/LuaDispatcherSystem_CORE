local Time = require("lua.core.Time")
local TimeUtils = require("lua.core.Utils.TimeUtils")
local json = require("lua.core.json")
local Message = require("lua.core.Message")

---The file of the timetables and the circulations of the trains of a project, e.g. `lk2dev_timetables.json` next to `lk2dev.json`, as the server
---and the client read, check and write it, so that the client shows what the server does (see `Circulations` of the server):
---`{"version": 1, "timetables": {<number>: <timetable>}, "circulations": [<circulation>], "trainsets": [<trainset>]}`.
---A timetable is the data of the command `ttd`, with its start: `"09:40"`, or `"06:10+1"` for the given number of days after the first timetable
---of its circulation. Without the days, a timetable starts on the first day it can after the arrival of the timetable before it.
---A circulation: `{"id": "EN57-1", "start": {"track": ...} or {"sceneryEnd": "<schematic> <exit>"}, with "trainset" maybe, "timetables": [<number>, ...]}`.
local TimetableFile = {}

---The fields of a station of a timetable which are numbers, in the order they are written.
TimetableFile.NUMBER_FIELDS = {"km", "speed", "tracks", "travelTime", "stopTime"}

---@alias TimetableTimes {start: Time, arrival: Time}[]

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
---with the driver, or of the first one, e.g. `"10 poj., EP07-1036'23"`, or `nil` if it has no vehicles.
---@param trainset string? The trainset.
---@return string?
function TimetableFile.describeTrainset(trainset)
	if type(trainset) ~= "string" then
		return nil
	end
	local count, first, driven = 0, nil, nil
	-- Each vehicle: `node <range> <range> <name> dynamic <directory> <skin> <type> <offset> <driver> ...`.
	for name, driver in trainset:gmatch("node%s+%S+%s+%S+%s+(%S+)%s+dynamic%s+%S+%s+%S+%s+%S+%s+%S+%s+(%S+)") do
		count = count + 1
		first = first or name
		if not driven and driver:find("driver$") then
			driven = name
		end
	end
	if count == 0 then
		return nil
	end
	return string.format("%d poj., %s", count, driven or first)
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
	local stations = type(data.stations) == "table" and data.stations or {}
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

---Returns the arrival and the departure at each station of the given timetable, starting at the given time, as the server sets them
---(see `ServerTimetable`): an arrival where the train stops, and at the first and the final station, and a departure at each station but the final one.
---@param data table The timetable data.
---@param start Time The start.
---@return {arrival: Time?, departure: Time?}[]
function TimetableFile.getStationTimes(data, start)
	local times = {}
	local time = start
	local stations = type(data.stations) == "table" and data.stations or {}
	for i, station in ipairs(stations) do
		time = time + (tonumber(station.travelTime) or 0) * 60
		local stop = tonumber(station.stopTime)
		local arrival = (stop or i == 1 or i == #stations) and time or nil
		time = time + (stop or 0) * 60
		times[i] = {arrival = arrival, departure = i < #stations and time or nil}
	end
	return times
end

---Returns the given time of day on the day nearest to the given time, see `ServerTimetable.getStartTimeForDay()`.
---@param timeOfDay Time The time of day (day 0).
---@param now Time? The current time, or `nil` for day 0.
---@return Time
function TimetableFile.getStartTimeForDay(timeOfDay, now)
	if not now then
		return timeOfDay
	end
	local day = 24 * 3600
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
---(see `TimetableFile.getDuration()`). The first one starts on the day nearest to the given time, or on day 0 without one; each next one on the day
---given by its start, or on the first day it can after the arrival of the timetable before it. Returns `nil` if a timetable is missing
---or has no valid start.
---@param timetables table<string, table> The data of the timetables, by their numbers.
---@param numbers string[] The numbers of the timetables, in their order.
---@param now Time? The current time.
---@return TimetableTimes?
function TimetableFile.findTimes(timetables, numbers, now)
	local times = {}
	local firstDay = nil
	local day = 24 * 3600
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
		times[i] = {start = start, arrival = start + TimetableFile.getDuration(data)}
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
	for i, station in ipairs(type(data.stations) == "table" and data.stations or {}) do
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
	end
	return problems
end

---@alias TimetableFileCheckOptions {stations: table<string, table<string, true>>?, checkTimetable: (fun(number: string, data: table): Message?)?, checkStart: (fun(start: table, problem: fun(message: Message)))?}

---Returns what is wrong with the given data of the file, as far as it can be told without the map: each timetable (see `TimetableFile.checkTimetable()`),
---and each circulation: a unique ID, timetables of the file which are in no other circulation, each starting at the station where the one before it ends,
---and a start: a track or an end of the scenery, the latter with a trainset, which has
---the shape of a trainset. The server checks more on the map, through the options: `checkTimetable` for a timetable with its stations,
---and `checkStart` for the start of each circulation.
---@param data table The data of the file.
---@param options TimetableFileCheckOptions? The stations of the project with their tracks, if known, and the checks of the map.
---@return Message[]
function TimetableFile.check(data, options)
	options = options or {}
	local stations = options.stations
	local problems = {}
	local timetables = type(data.timetables) == "table" and data.timetables or {}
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
	end
	local ids, used = {}, {}
	for i, circulation in ipairs(type(data.circulations) == "table" and data.circulations or {}) do
		local id = tostring(circulation.id)
		local function problem(message)
			table.insert(problems, Message("circulations.problem", {circulation = id, problem = message}))
		end
		if ids[id] then
			problem(Message("circulations.idTwice"))
		end
		ids[id] = true
		local numbers = type(circulation.timetables) == "table" and circulation.timetables or {}
		if #numbers == 0 then
			problem(Message("circulations.noTimetables"))
		end
		for j, number in ipairs(numbers) do
			if not timetables[number] then
				problem(Message("circulations.unknownTimetable", {train = number}))
			elseif used[number] then
				problem(Message("circulations.timetableTwice", {train = number, other = used[number]}))
			end
			used[number] = used[number] or id
		end
		for j = 2, #numbers do
			local previous, next = timetables[numbers[j - 1]], timetables[numbers[j]]
			local last = previous and type(previous.stations) == "table" and previous.stations[#previous.stations]
			local first = next and type(next.stations) == "table" and next.stations[1]
			if last and first and last.name ~= first.name then
				problem(Message("circulations.notContinuous", {next = numbers[j], station = tostring(first.name), previousEnd = tostring(last.name), previous = numbers[j - 1]}))
			end
		end
		local start = type(circulation.start) == "table" and circulation.start or {}
		if start.trainset ~= nil and (type(start.trainset) ~= "string" or not start.trainset:find("^%s*trainset") or not start.trainset:find("endtrainset%s*$")) then
			problem(Message("circulations.badTrainset"))
		end
		if not start.track and not start.sceneryEnd then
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
	return problems
end

---The keys of a timetable and of a station of it in the order they are written, see `TimetableFile.encode()`. The other keys come after them,
---in alphabetical order.
local TIMETABLE_KEYS = {"start", "category", "name", "line", "return", "stations"}
local STATION_KEYS = {"name", "track", "km", "speed", "tracks", "travelTime", "stopTime", "runAround"}
local CIRCULATION_KEYS = {"id", "start", "timetables"}
local START_KEYS = {"track", "sceneryEnd", "trainset"}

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
		for i, item in ipairs(value) do
			table.insert(items, inner .. encodeValue(item, nested and nested["[]"], inner, nested))
		end
		if #items == 0 then
			return "[]"
		end
		return "[\n" .. table.concat(items, ",\n") .. "\n" .. indent .. "]"
	end
	local keys, seen = {}, {}
	for i, key in ipairs(order or {}) do
		if value[key] ~= nil then
			table.insert(keys, key)
			seen[key] = true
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

---Returns the text of the file of the given data: JSON with the timetables in the order of their numbers, the keys of each one in a fixed order
---(see `TIMETABLE_KEYS`), and the circulations in their order, so that the file changes only where its data has changed.
---@param data table The data of the file.
---@return string
function TimetableFile.encode(data)
	local lines = {}
	local function add(key, text)
		table.insert(lines, "\t" .. json.encode(key) .. ": " .. text)
	end
	add("version", json.encode(data.version or 1))
	local timetables = type(data.timetables) == "table" and data.timetables or {}
	local numbers = {}
	for number, _ in pairs(timetables) do
		table.insert(numbers, number)
	end
	table.sort(numbers)
	local items = {}
	for i, number in ipairs(numbers) do
		table.insert(items, "\t\t" .. json.encode(number) .. ": " .. encodeValue(timetables[number], TIMETABLE_KEYS, "\t\t", {["[]"] = STATION_KEYS}))
	end
	add("timetables", #items > 0 and ("{\n" .. table.concat(items, ",\n") .. "\n\t}") or "{}")
	add("circulations", encodeValue(type(data.circulations) == "table" and data.circulations or {}, nil, "\t", {["[]"] = CIRCULATION_KEYS, start = START_KEYS}))
	if type(data.trainsets) == "table" and #data.trainsets > 0 then
		add("trainsets", encodeValue(data.trainsets, nil, "\t", nil))
	end
	for key, value in pairs(data) do
		if key ~= "version" and key ~= "timetables" and key ~= "circulations" and key ~= "trainsets" then
			add(tostring(key), encodeValue(value, nil, "\t", nil))
		end
	end
	return "{\n" .. table.concat(lines, ",\n") .. "\n}\n"
end

return TimetableFile
