local Message = require("lua.core.Message")
local TimetableFile = require("lua.core.TimetableFile")
local Trainset = require("lua.core.Trainset")
local Utils = require("lua.core.utils")

---The circulations a train is made of (see `TimetableFile.PARTS`): on which part of its way each of them is in it, and in what order they stand,
---which can be changed where nothing depends on it.
---
---The groups of cars starting together stand as in their trainset. The ones coming from elsewhere are put at one end of the train or at the other
---by where they leave it (see `TimetableFile.orderJoins()`), and if they all leave it together, as the timetable has it (`"groupOrder"`).
local TrainGroups = {}

---A circulation in a train: the place of the timetable in it, the indices of the stations of the timetable where it joins the train and leaves it,
---the timetables before and after it, and where it comes from, see `TimetableFile.getOrigin()`.
---@alias TrainGroup {circulation: table, index: integer, from: integer, to: integer, previous: string?, next: string?, startStation: string?, origin: string}

---What is known of the map: the station of a track, the stations of the timetable of the given number where its train changes its direction,
---by their indices, and whether cars change it when they go on from the station of the given index of a timetable by another one, from its station of
---the given index.
---@alias TrainGroupsMap {getStationForTrack: (fun(trackID: string): string?)?, getReversals: (fun(number: string): table<integer, true>)?, turnsBetween: (fun(previous: string, leave: integer, number: string, join: integer): boolean)?}

---A change of the order of the groups: of the timetable (`order`), or of the trainset of the given start of a circulation.
---@alias TrainGroupsMove {order: string[]?, start: table?, trainset: string?}

---Returns the places of the vehicles of each of the given groups of cars in the given trainset: the ones it names, or, for the only one without
---names, all the cars no other one names (see `TimetableFile.findEmptyGroups()`).
---@param trainset Trainset The trainset.
---@param groups TrainGroup[] The groups.
---@return table<TrainGroup, integer[]>
local function findPlaces(trainset, groups)
	local owners, places, rest = {}, {}, nil
	local unnamed = 0
	for i, group in ipairs(groups) do
		places[group] = {}
		if TimetableFile.isNameList(group.circulation.vehicles) then
			for j, name in ipairs(group.circulation.vehicles) do
				owners[name:lower()] = owners[name:lower()] or group
			end
		else
			rest, unnamed = group, unnamed + 1
		end
	end
	local driven = {}
	for i, place in ipairs(trainset:extendToUnits(trainset:getDriven())) do
		driven[place] = true
	end
	for i, vehicle in ipairs(trainset.vehicles) do
		local owner = owners[vehicle.name:lower()] or (unnamed == 1 and not driven[i] and rest) or nil
		if owner then
			table.insert(places[owner], i)
		end
	end
	return places
end

---Returns the trainset the given groups, coming from one start, start with, and the start which gives it, or `nil` if it is not known.
---@param data table The data of the file.
---@param group TrainGroup One of the groups.
---@return Trainset?, table?
local function findTrainset(data, group)
	local track, first = Utils.asTable(group.circulation.start).track, Utils.asTable(group.circulation.timetables)[1]
	for i, circulation in ipairs(TimetableFile.getEnabledCirculations(data)) do
		local start = Utils.asTable(circulation.start)
		if start.trainset and start.track == track and Utils.asTable(circulation.timetables)[1] == first then
			return Trainset.parse(start.trainset), start
		end
	end
	return nil, nil
end

---Returns the given list the other way round.
---@generic T
---@param list T[] The list.
---@return T[]
local function reverse(list)
	local reversed = {}
	for i = #list, 1, -1 do
		table.insert(reversed, list[i])
	end
	return reversed
end

---Sorts the given groups, which start together, as they stand from the locomotive in their trainset, if it is known: the locomotive leads it from
---its front unless it stands behind them.
---@param data table The data of the file.
---@param groups TrainGroup[] The groups.
local function sortByTrainset(data, groups)
	local trainset = findTrainset(data, groups[1])
	if not trainset then
		return
	end
	local places = findPlaces(trainset, groups)
	local positions, last = {}, 0
	for i, group in ipairs(groups) do
		positions[group] = (places[group][1] or #trainset.vehicles + 1) + i / 1000
		last = math.max(last, places[group][1] or 0)
	end
	local driven = trainset:getDriven()[1]
	local behind = driven ~= nil and driven > last
	table.sort(groups, function(a, b)
		if behind then
			return positions[a] > positions[b]
		end
		return positions[a] < positions[b]
	end)
end

---Returns the given groups, which come from one place and join the train of the given timetable at one station, as they stand from its locomotive
---there: as in their trainset, or as in the train they have come by (see `TrainGroups.find()`), the other way round if the way back begins there.
---@param data table The data of the file.
---@param number string The number of the timetable.
---@param groups TrainGroup[] The groups.
---@param map TrainGroupsMap What is known of the map.
---@param seen table<string, true> The timetables being looked at, as a file which is wrong may have them follow each other in a circle.
---@return TrainGroup[]
local function sortFromOrigin(data, number, groups, map, seen)
	local previous = groups[1] and groups[1].previous
	if #groups < 2 or previous and seen[previous] then
		return groups
	elseif not previous then
		sortByTrainset(data, groups)
		return groups
	end
	local _, before = TrainGroups.find(data, previous, map, seen)
	local sorted, leave = {}, 1
	for i, other in ipairs(before) do
		for j, group in ipairs(groups) do
			if group.circulation == other.circulation then
				table.insert(sorted, group)
				leave = other.to
			end
		end
	end
	local turned = map.turnsBetween ~= nil and map.turnsBetween(previous, leave, number, groups[1].from)
	local reversals = map.getReversals and map.getReversals(previous) or {}
	for i = 2, leave - 1 do
		turned = turned ~= (reversals[i] == true)
	end
	return turned and reverse(sorted) or sorted
end

---Returns the place of the given timetable in the given circulation, on its whole way, or `nil` if the circulation does not have it.
---@param circulation table The circulation.
---@param number string The number of the timetable.
---@param count integer The number of the stations of the timetable.
---@return TrainGroup?
local function findPlace(circulation, number, count)
	local numbers = Utils.asTable(circulation.timetables)
	for i, other in ipairs(numbers) do
		if other == number then
			return {circulation = circulation, index = i, from = 1, to = count, previous = numbers[i - 1], next = numbers[i + 1],
				origin = TimetableFile.getOrigin(circulation, i)}
		end
	end
	return nil
end

---Finds where the given group of cars joins the train of the given timetable and where it leaves it.
---@param timetables table<string, table> The data of the timetables, by their numbers.
---@param number string The number of the timetable.
---@param group TrainGroup The group.
---@param leader TrainGroup? The circulation of the locomotive, if there is one.
---@param map TrainGroupsMap What is known of the map.
local function findWay(timetables, number, group, leader, map)
	group.startStation = TimetableFile.getGroupStartStation(group.circulation, group.index, leader, map.getStationForTrack)
	group.from = TimetableFile.findGroupJoin(timetables, number, group) or 1
	group.to = group.next and TimetableFile.findLeaveStation(timetables[number], timetables[group.next]) or group.to
end

---Returns the circulation of the whole train or of the locomotive of the given timetable, the first one which is not disabled, or `nil`
---if there is none.
---@param data table The data of the file.
---@param number string The number of the timetable.
---@param count integer The number of the stations of the timetable.
---@return TrainGroup?
local function findLeader(data, number, count)
	for i, circulation in ipairs(TimetableFile.getEnabledCirculations(data)) do
		local place = TimetableFile.getPart(circulation) ~= "cars" and findPlace(circulation, number, count)
		if place then
			return place
		end
	end
	return nil
end

---Returns the circulations the train of the given timetable is made of: the one of the whole train or of its locomotive, if there is one,
---and the ones of the groups of cars, in their order from the locomotive as the train leaves its first station; the ones joining it on the way stand
---where they will. The disabled circulations are left out.
---@param data table The data of the file.
---@param number string The number of the timetable.
---@param map TrainGroupsMap What is known of the map.
---@param seen table<string, true>? The timetables being looked at already, see `sortFromOrigin()`.
---@return TrainGroup?, TrainGroup[]
function TrainGroups.find(data, number, map, seen)
	local path = {[number] = true}
	for other, _ in pairs(seen or {}) do
		path[other] = true
	end
	local timetables = Utils.asTable(data.timetables)
	local count = #Utils.asTable(Utils.asTable(timetables[number]).stations)
	local leader = findLeader(data, number, count)
	---@type TrainGroup[]
	local groups = {}
	for i, circulation in ipairs(TimetableFile.getEnabledCirculations(data)) do
		local group = TimetableFile.getPart(circulation) == "cars" and findPlace(circulation, number, count)
		if group then
			findWay(timetables, number, group, leader, map)
			table.insert(groups, group)
		end
	end
	if not leader then
		return nil, groups
	end
	local reversals = map.getReversals and map.getReversals(number) or {}
	local function turnsAt(index)
		return reversals[index] == true
	end
	-- The groups joining the train at each station, and the ones in it from the start.
	local joins = {[1] = TimetableFile.findStartJoins(timetables, number, leader.origin, groups, leader.next)}
	local joinsAtStart = {}
	for i, group in ipairs(joins[1]) do
		joinsAtStart[group] = true
	end
	local order = {}
	for i, group in ipairs(groups) do
		if group.from > 1 then
			joins[group.from] = joins[group.from] or {}
			table.insert(joins[group.from], group)
		elseif not joinsAtStart[group] then
			table.insert(order, group)
		end
	end
	order = sortFromOrigin(data, number, order, map, path)
	local turned = false
	for index = 1, count do
		-- Where the train turns, its locomotive goes to its other end.
		turned = turned ~= (index > 1 and turnsAt(index))
		if joins[index] and #joins[index] > 0 then
			local origins, places = TimetableFile.orderJoins(timetables, number, index, leader.next, groups, joins[index], turnsAt)
			for i, origin in ipairs(origins) do
				local joined = {}
				for j, group in ipairs(joins[index]) do
					if group.origin == origin then
						table.insert(joined, group)
					end
				end
				joined = sortFromOrigin(data, number, joined, map, path)
				joined = turned and reverse(joined) or joined
				local atEnd = (places[origin] == "rear") ~= turned
				for j, group in ipairs(joined) do
					table.insert(order, atEnd and #order + 1 or j, group)
				end
			end
		end
	end
	return leader, order
end

---Returns the place of the given circulation in the train of the given timetable, also of a disabled one, as if it were in it, or `nil`
---if the circulation does not have the timetable.
---@param data table The data of the file.
---@param number string The number of the timetable.
---@param circulation table The circulation.
---@param map TrainGroupsMap What is known of the map.
---@return TrainGroup?
function TrainGroups.findOne(data, number, circulation, map)
	local timetables = Utils.asTable(data.timetables)
	local count = #Utils.asTable(Utils.asTable(timetables[number]).stations)
	local group = findPlace(circulation, number, count)
	if group and TimetableFile.getPart(circulation) == "cars" then
		findWay(timetables, number, group, findLeader(data, number, count), map)
	end
	return group
end

---Returns the station the given circulation starts at, where its cars join the train of its first timetable, and the one it ends at.
---@param data table The data of the file.
---@param circulation table The circulation.
---@param map TrainGroupsMap What is known of the map.
---@return string?, string?
function TrainGroups.getEnds(data, circulation, map)
	local timetables, numbers = Utils.asTable(data.timetables), Utils.asTable(circulation.timetables)
	local first = Utils.asTable(Utils.asTable(timetables[numbers[1]]).stations)
	local last = Utils.asTable(Utils.asTable(timetables[numbers[#numbers]]).stations)
	local start = numbers[1] and TrainGroups.findOne(data, numbers[1], circulation, map)
	return Utils.asTable(first[start and start.from or 1]).name, Utils.asTable(last[#last]).name
end

---Returns whether the two given groups are in the same trains until they end, so that they never leave one without the other.
---@param a TrainGroup
---@param b TrainGroup
---@return boolean
local function endTogether(a, b)
	local first, second = Utils.asTable(a.circulation.timetables), Utils.asTable(b.circulation.timetables)
	if #first - a.index ~= #second - b.index then
		return false
	end
	for i = 1, #first - a.index do
		if first[a.index + i] ~= second[b.index + i] then
			return false
		end
	end
	return true
end

---Returns how the two given groups, which start together, next to each other, change places in their trainset, or `nil` and why they cannot.
---@param data table The data of the file.
---@param a TrainGroup
---@param b TrainGroup
---@param all TrainGroup[] All the groups starting there.
---@return TrainGroupsMove?, Message?
local function planTrainsetMove(data, a, b, all)
	local trainset, start = findTrainset(data, a)
	local places = trainset and findPlaces(trainset, all)
	local first, second = places and places[a] or {}, places and places[b] or {}
	if first[1] and second[1] and first[1] > second[1] then
		first, second = second, first
	end
	-- Each in one piece, and nothing between the two.
	if not trainset or #first == 0 or #second == 0 or first[#first] - first[1] >= #first or second[#second] - second[1] >= #second
		or second[1] ~= first[#first] + 1 then
		return nil, Message("trainGroups.apart", {group = tostring(a.circulation.id), other = tostring(b.circulation.id)})
	end
	local vehicles = {}
	for i = 1, first[1] - 1 do
		table.insert(vehicles, trainset.vehicles[i])
	end
	for i, list in ipairs({second, first}) do
		for j, place in ipairs(list) do
			table.insert(vehicles, trainset.vehicles[place])
		end
	end
	for i = second[#second] + 1, #trainset.vehicles do
		table.insert(vehicles, trainset.vehicles[i])
	end
	trainset:arrange(vehicles)
	return {start = start, trainset = trainset:render()}, nil
end

---Returns how the given group of cars changes places with the next one in the train of the given timetable (see `TrainGroups.find()`), with all the
---groups coming with it from elsewhere than the other one, or `nil` and why it cannot be done: the order matters for where the groups leave
---the train, now or later, or it follows from elsewhere. Nothing is changed, see `TrainGroups.move()`.
---@param data table The data of the file.
---@param number string The number of the timetable.
---@param circulation table The circulation of the group.
---@param step -1|1 -1 towards the locomotive, 1 away from it.
---@param map TrainGroupsMap What is known of the map.
---@return TrainGroupsMove? move
---@return Message? reason `nil` also if there is no other group on that side.
function TrainGroups.planMove(data, number, circulation, step, map)
	local _, groups = TrainGroups.find(data, number, map)
	local place = nil
	for i, group in ipairs(groups) do
		place = group.circulation == circulation and i or place
	end
	local group, other = groups[place or 0], groups[(place or 0) + step]
	if not place or not other then
		return nil, nil
	end
	-- The groups coming from one place stay together.
	local moved, passed, all = {}, {}, {}
	for i, member in ipairs(groups) do
		if member.origin == group.origin then
			table.insert(all, member)
		end
		if group.origin == other.origin and member == group or group.origin ~= other.origin and member.origin == group.origin then
			table.insert(moved, member)
		elseif member == other or group.origin ~= other.origin and member.origin == other.origin then
			table.insert(passed, member)
		end
	end
	for i, a in ipairs(moved) do
		for j, b in ipairs(passed) do
			if a.to ~= b.to or not endTogether(a, b) then
				return nil, Message("trainGroups.leaveApart", {group = tostring(a.circulation.id), other = tostring(b.circulation.id)})
			end
		end
	end
	if group.origin == other.origin then
		if group.previous then
			return nil, Message("trainGroups.comeTogether", {group = tostring(circulation.id), other = tostring(other.circulation.id), train = group.previous})
		end
		return planTrainsetMove(data, group, other, all)
	end
	local isMoved, order = {}, {}
	for i, member in ipairs(moved) do
		isMoved[member] = true
	end
	local function add(list)
		for i, member in ipairs(list) do
			table.insert(order, tostring(member.circulation.id))
		end
	end
	for i, member in ipairs(groups) do
		if member == passed[1] then
			add(step < 0 and moved or passed)
			add(step < 0 and passed or moved)
		elseif not isMoved[member] and member.origin ~= other.origin then
			add({member})
		end
	end
	-- Whether the groups would stand so, joining the train as they do.
	local timetable = data.timetables[number]
	local previous = timetable.groupOrder
	timetable.groupOrder = order
	local _, found = TrainGroups.find(data, number, map)
	timetable.groupOrder = previous
	for i, member in ipairs(found) do
		if tostring(member.circulation.id) ~= order[i] then
			return nil, Message("trainGroups.cannotJoin", {group = tostring(circulation.id), other = tostring(other.circulation.id)})
		end
	end
	return {order = order}, nil
end

---Changes the order of the groups of the train of the given timetable as told, see `TrainGroups.planMove()`.
---@param data table The data of the file.
---@param number string The number of the timetable.
---@param move TrainGroupsMove The change.
function TrainGroups.move(data, number, move)
	if move.start then
		move.start.trainset = move.trainset
	else
		data.timetables[number].groupOrder = move.order
	end
end

return TrainGroups
