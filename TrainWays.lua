local MapPathfinder = require("lua.core.Pathfinder.MapPathfinder")
local Severity = require("lua.core.Utils.LogSeverity")
local Utils = require("lua.core.utils")

---Finds where trains are and measures their ways through the schematics, in kilometers (see `RoutingInfo.km`):
---by the lengths of the schematics where they are given, otherwise by the semaphores on the way, one every `SchematicIndex.KM_PER_SEMAPHORE` kilometers.
---How far a train is from the entrance semaphore of a schematic is counted in semaphores, as it tells which signals the train sees.
local TrainWays = {}

---@class TrainPosition
---@field tile Tile A tile of the track the front of the train is on.
---@field dir integer The direction the train goes on that tile.

---@class TrainTarget
---@field schematic Schematic The schematic of the final station of the train, or of the end of the scenery it leaves through.
---@field exits string[]? The exits of that end the train may leave through, if its final station is not on the map, see `MapIndex:getSceneryEnd()`.

---@class TrainWay
---@field km number How many kilometers there are from the front of the train to the exit of the schematic it leaves it through.
---@field schematics Schematic[] The schematics the train goes through on that way, including that schematic.
---@field after MapPath The rest of its way after that schematic, through the schematics as a whole.
---@field exitIn string? The exit the train enters that schematic through, or `nil` if it is on that schematic already.
---@field exitOut string? The exit the train leaves that schematic through, if it is known from its way through the schematics.
---@field tracks table<string, true>? The tracks of its way through that schematic, known for a train on that schematic only (see `DispatcherTrain:getWayOut()`).

---Returns where the front of the given train may be and which way it may be going.
---If its front and direction are known, that is the only position. Otherwise, e.g. when the train has not moved since it got its timetable,
---each tile of a track it is on is taken in both directions of that track, as one of them is the way it will go.
---Returns an empty list if the train is nowhere to be found, as on the client, which does not follow the trains (see `ObjectsBase:getTrainHead()`).
---@param timetable Timetable The timetable of the train.
---@return TrainPosition[]
function TrainWays.getPositions(timetable)
	local head = _Obj:getTrainHead(timetable.id)
	if head and head.tile and head.dir then
		return {{tile = head.tile, dir = head.dir}}
	end
	-- The direction is not known. Count the tracks.
	local trackIDs = head and {head.track} or _Obj:getTrainTrackIDs(timetable.id)
	local positions = {}
	for i, trackID in ipairs(trackIDs) do
		for j, tile in ipairs(_MapIndex:getTrackTiles(trackID)) do
			for k, dir in ipairs(tile:getTrackDirections()) do
				table.insert(positions, {tile = tile, dir = dir})
			end
		end
	end
	return positions
end

---Returns where the way of the given train through the schematics ends: on the schematic of its final station, or, if that station is not
---on the map, at the end of the scenery it leaves through (see `MapIndex:getSceneryEnd()`). Returns `nil` if neither is known.
---@param timetable Timetable The timetable of the train.
---@return TrainTarget?
function TrainWays.getTarget(timetable)
	if not timetable:hasStations() then
		return nil
	end
	local schematic = _MapIndex:getSchematicForStation(timetable:getFinalStationName())
	if schematic then
		return {schematic = schematic}
	end
	local endSchematic, exits = _MapIndex:getSceneryEnd(timetable)
	if endSchematic then
		return {schematic = endSchematic, exits = exits}
	end
	return nil
end

---Returns whether the final station of the given train is on the given schematic, and so are all the other stations of its timetable on the map
---it has yet to go through (see `TrainWays.getWaypoints()`), so that its dispatcher leads the train there.
---@param timetable Timetable The timetable of the train.
---@param schematic Schematic The schematic.
---@return boolean
function TrainWays.endsOn(timetable, schematic)
	if not timetable:hasStations() or _MapIndex:getSchematicForStation(timetable:getFinalStationName()) ~= schematic then
		return false
	end
	for i, waypoint in ipairs(TrainWays.getWaypoints(timetable)) do
		if waypoint.schematic ~= schematic then
			return false
		end
	end
	return true
end

---Returns the stations of the given timetable on the map which the way of its train leads through before it gets to its final station,
---see `MapPathfinder:setWaypoints()`: from its current station on (see `Timetable.currentStation`), the ones which come one after another
---on the same schematic as one waypoint. The final station is not one if it is on the map, as the way leads there anyway. Nor is
---the current station once the train has arrived there or starts there, as it is never ahead of the train then: the train stands there,
---or has left it, its departure not being confirmed yet (see `ServerTimetable:onOtherTrackEntered()`).
---A train stops at a station if it has a stopping time there, as for `ServerTimetable.isStop()`.
---@param timetable Timetable The timetable of the train.
---@return MapWaypoint[]
function TrainWays.getWaypoints(timetable)
	local stations = timetable.stations
	local last = #stations
	if last > 0 and _MapIndex:getSchematicForStation(stations[last].name) then
		last = last - 1
	end
	local current = timetable.currentStation
	local currentEntry = stations[current]
	if currentEntry and (current == 1 or currentEntry.arrivalAct) then
		current = current + 1
	end
	---@type MapWaypoint[]
	local waypoints = {}
	for i = current, last do
		local entry = stations[i]
		local schematic = _MapIndex:getSchematicForStation(entry.name)
		local stops = entry.arrival ~= nil and entry.departure ~= entry.arrival
		local prev = waypoints[#waypoints]
		if schematic and prev and prev.schematic == schematic then
			table.insert(prev.names, entry.name)
			prev.stops = prev.stops or stops
			prev.lastStop = stops and i or prev.lastStop
		elseif schematic then
			table.insert(waypoints, {schematic = schematic, names = {entry.name}, stops = stops, lastStop = stops and i or nil})
		end
	end
	return waypoints
end

---Returns the tiles of the tracks of the final station of the given train on the given schematic, in the order they are tried as the end of its way:
---the track from its timetable first, then the other tracks of that station in the order of their names.
---Returns the track from the timetable as the second value, or `nil` if it has none or it is not on that station.
---@param timetable Timetable The timetable of the train.
---@param targetSchematic Schematic The schematic of the final station.
---@return Tile[], Tile?
function TrainWays.getFinalTileCandidates(timetable, targetSchematic)
	local finalEntry = timetable.stations[#timetable.stations]
	local station = targetSchematic.index.stations[finalEntry.name]
	if not station then
		return {}, nil
	end
	local preferred = finalEntry.track and station.tracks[finalEntry.track]
	local candidates = {preferred}
	for i, trackName in ipairs(Utils.tableGetSortedKeys(station.tracks)) do
		local stationTile = station.tracks[trackName]
		if stationTile ~= preferred then
			table.insert(candidates, stationTile)
		end
	end
	return candidates, preferred
end

---Where a train standing on a schematic starts its way from, see `MapPathfinder:setStartTile()`: the tile, where its front is,
---and whether it may change its direction there.
---@alias MapPathStart {tile: Tile, head: TrainHead?, canReverse: boolean}

---Returns the way of the given train from the given exit, or from the given tile, to its final station, through the schematics as a whole.
---The way leads through the other stations of its timetable on the map in their order (see `TrainWays.getWaypoints()`), the train changing
---its direction at them if it has to, and leaves out the ones it cannot lead through.
---Like the plan of a dispatcher (see `DispatcherTrain:getExitTile()`), the way leads to the track of the final station from the timetable,
---or to another track of that station if that one cannot be reached, or only to the schematic of that station if none can,
---as the way to a track may differ from the shortest way to its schematic. Returns `nil` if there is no way at all.
---Returns as the second value the track of the final station the way leads to, if it leads to one, and as the third one the track
---from the timetable, if it is on that station, so that the caller can tell that another one is taken. Returns as the fourth value
---the stations the way leaves out (see `MapPathfinder:getSkippedWaypoints()`).
---A train whose way ends on the schematic it starts on, as it has no other stations to go through, has a way of that schematic only.
---The stations on the schematics the train goes through before it enters that schematic, first on its way, are behind the exit it enters
---through, so the way does not lead through them, and does not leave them out either.
---@param timetable Timetable The timetable of the train.
---@param schematic Schematic The schematic the train enters.
---@param exitIn string? The exit it enters that schematic through, or `nil` if it starts there, e.g. a train which turns around there.
---@param start MapPathStart? Where the train standing on that schematic starts from, if it is known.
---@param log boolean? Whether to write the work of the pathfinder to the log, see `MapPathfinder:examine()`.
---@param before table<Schematic, true>? The schematics the train goes through before it enters that schematic, if known, e.g. while its routes
---are set far ahead of it, see `TrainWays.getWaysThrough()`.
---@return MapPath?, Tile?, Tile?, MapWaypoint[]
function TrainWays.getMapPath(timetable, schematic, exitIn, start, log, before)
	local trainTarget = TrainWays.getTarget(timetable)
	if not trainTarget then
		return nil, nil, nil, {}
	end
	local target = trainTarget.schematic
	local waypoints = TrainWays.getWaypoints(timetable)
	while before and waypoints[1] and before[waypoints[1].schematic] do
		table.remove(waypoints, 1)
	end
	---@param targetTile Tile?
	---@return MapPath?, MapWaypoint[]
	local function find(targetTile)
		local pathfinder = MapPathfinder(schematic, target)
		pathfinder:setTrain(timetable)
		pathfinder:setWaypoints(waypoints)
		pathfinder:setInboundExit(exitIn)
		if start then
			pathfinder:setStartTile(start.tile, start.head, start.canReverse)
		end
		if trainTarget.exits then
			pathfinder:setTargetExits(trainTarget.exits)
		end
		pathfinder:setTargetTile(targetTile)
		local path = pathfinder:findPath()
		if log then
			_Log.write(string.format("Target tile for the Map Pathfinder is: %s", targetTile and targetTile:getLocation() or "none"), Severity.DEBUG)
			pathfinder:examine()
		end
		return path, pathfinder:getSkippedWaypoints()
	end
	if trainTarget.exits then
		local path, skipped = find(nil)
		return path, nil, nil, skipped
	end
	-- The way only to the schematic of the final station, found once a way to a track leaves out a station, as a track which can be reached
	-- only from elsewhere must not make the way leave out a station it could lead through.
	local schematicPath, schematicSkipped = nil, nil
	local candidates, preferred = TrainWays.getFinalTileCandidates(timetable, target)
	for i, candidate in ipairs(candidates) do
		local path, skipped = find(candidate)
		if path and #skipped > 0 and not schematicSkipped then
			schematicPath, schematicSkipped = find(nil)
		end
		if path and (#skipped == 0 or #skipped <= #schematicSkipped) then
			return path, candidate, preferred, skipped
		end
	end
	if not schematicSkipped then
		schematicPath, schematicSkipped = find(nil)
	end
	return schematicPath, nil, preferred, schematicSkipped
end

---Returns the way of the given train past the given exit, from the schematic behind it, see `TrainWays.getMapPath()`, e.g. while the train
---is still on the schematic of the exit. The stations of that schematic, first on its way, are behind the exit, as the ones the train
---has not got to yet, or has gone through without stopping, so the way does not lead through them, and does not leave them out either.
---Returns `nil` if the exit leads nowhere or there is no way from there, and the other values as `TrainWays.getMapPath()` does.
---@param timetable Timetable The timetable of the train.
---@param exitTile Tile The exit.
---@return MapPath?, Tile?, Tile?, MapWaypoint[]
function TrainWays.getMapPathPast(timetable, exitTile)
	local destination = exitTile:getWarpDestination()
	if not destination then
		return nil, nil, nil, {}
	end
	local before = exitTile.schematic and {[exitTile.schematic] = true} or nil
	return TrainWays.getMapPath(timetable, destination.schematic, destination.warpID, nil, nil, before)
end

---Returns the stations of the given timetable where its train changes its direction on its way through the map (see `TrainWays.getMapPath()`),
---as the indices of the stations, from its first station on the map: the last station of each waypoint the way leads back from, where the train
---stops (see `MapWaypoint.lastStop`). A direction change where the train does not stop, as a stopgap, is not one of them.
---@param timetable Timetable The timetable of the train.
---@return table<integer, true>
function TrainWays.getReversalStops(timetable)
	local stops = {}
	local schematic = nil
	for i, entry in ipairs(timetable.stations) do
		schematic = _MapIndex:getSchematicForStation(entry.name)
		if schematic then
			break
		end
	end
	local path = schematic and TrainWays.getMapPath(timetable, schematic, nil)
	if path then
		for i, node in ipairs(path) do
			local stop = node.waypoint and node.waypoint.lastStop
			if node.reverses and node.exitIn and stop then
				stops[stop] = true
			end
		end
	end
	return stops
end

---Returns whether the way of the given train to its final station leads on from the given position the way it goes: out of the schematic
---of that position through the exit it goes to (see `SchematicIndex:countSemaphoresToExit()`), and on from there to the final station
---(see `TrainWays.getMapPath()`). Returns `true` if the final station is on the schematic of that position, as its dispatcher leads the train there.
---@param timetable Timetable The timetable of the train.
---@param position TrainPosition Where the front of the train is and which way it goes.
---@return boolean
function TrainWays.leadsOnFrom(timetable, position)
	local schematic = position.tile.schematic
	if TrainWays.endsOn(timetable, schematic) then
		return true
	end
	local _, exit = schematic.index:countSemaphoresToExit(position.tile, position.dir)
	local exitTile = exit and schematic.index:getExit(exit)
	if exitTile and exitTile:isSceneryEnd() then
		-- The way leads out of the scenery there only for a train which leaves it through that end.
		local target = TrainWays.getTarget(timetable)
		return target ~= nil and target.schematic == schematic and Utils.iTableGetValueIndex(target.exits or {}, exit) ~= nil
	end
	return exitTile ~= nil and TrainWays.getMapPathPast(timetable, exitTile) ~= nil
end

---Returns the number of semaphores on the way through the given node of a map path, or `nil` if it is not known,
---e.g. where the train changes its direction, as the routing information covers going forward only.
---@param node MapPathNode The node.
---@return integer?
function TrainWays.getNodeSemaphores(node)
	if node.reverses then
		return nil
	end
	local info = node.exitIn and node.exitOut and node.schematic.index:getRoutingInfo(node.exitIn, node.exitOut)
	return info and info.semaphores
end

---Returns how many kilometers the way through the given node of a map path is long, or `nil` if it is not known, see `RoutingInfo.km`:
---also where the train changes its direction, see `TrainWays.getNodeSemaphores()`.
---@param node MapPathNode The node.
---@return number?
function TrainWays.getNodeLength(node)
	if node.reverses then
		return nil
	end
	local info = node.exitIn and node.exitOut and node.schematic.index:getRoutingInfo(node.exitIn, node.exitOut)
	return info and info.km
end

---Follows the way of the given train from the given position up to the given schematic.
---Returns the number of semaphores and the kilometers up to the exit through which the train leaves the schematic before it, the way of the train
---through the schematics as a whole, the index of the node of the given schematic on it, and the schematics the train goes through before it.
---Returns `nil` if the train is on that schematic or its way does not lead there.
---@param timetable Timetable The timetable of the train.
---@param position TrainPosition Where the front of the train is and which way it goes.
---@param schematic Schematic The schematic.
---@return integer?, number?, MapPath?, integer?, Schematic[]?
local function followTo(timetable, position, schematic)
	local start = position.tile.schematic
	if start == schematic then
		return nil
	end
	local semaphores, exit = start.index:countSemaphoresToExit(position.tile, position.dir)
	local exitTile = exit and start.index:getExit(exit)
	if not semaphores or not exitTile or not exitTile:getWarpDestination() then
		return nil
	end
	local km = semaphores * start.index:getExitSectionLength(assert(exit))
	local path = TrainWays.getMapPathPast(timetable, exitTile)
	if not path then
		return nil
	end
	local schematics = {start}
	for i, node in ipairs(path) do
		if node.schematic == schematic then
			return semaphores, km, path, i, schematics
		end
		table.insert(schematics, node.schematic)
		local nodeSemaphores, nodeKm = TrainWays.getNodeSemaphores(node), TrainWays.getNodeLength(node)
		if not nodeSemaphores or not nodeKm then
			return nil
		end
		semaphores, km = semaphores + nodeSemaphores, km + nodeKm
	end
	return nil
end

---Returns the way of the given train through the given schematic, if it goes through it from the given exit to the other given one.
---The train must be on its way to the schematic. If its direction is not known, the direction in which its way leads through the schematic is taken.
---Returns `nil` otherwise, e.g. if it is on the schematic already, has passed it, or goes another way.
---@param timetable Timetable The timetable of the train.
---@param schematic Schematic The schematic.
---@param exitIn string? The exit the train must enter the schematic through, or `nil` if any one will do.
---@param exitOut string The exit the train must leave the schematic through.
---@return TrainWay?
function TrainWays.getWayThrough(timetable, schematic, exitIn, exitOut)
	for i, way in ipairs(TrainWays.getWaysThrough(timetable, schematic)) do
		if way.exitOut == exitOut and (not exitIn or way.exitIn == exitIn) then
			return way
		end
	end
	return nil
end

---Returns the ways of the given train through the given schematic, whichever exits they go through: one for each position the train may be in
---(see `TrainWays.getPositions()`) from which its way leads through that schematic, in their order, see `TrainWays.getWayThrough()`.
---@param timetable Timetable The timetable of the train.
---@param schematic Schematic The schematic.
---@return TrainWay[]
function TrainWays.getWaysThrough(timetable, schematic)
	local ways = {}
	if timetable:isFinished() then
		return ways
	end
	for i, position in ipairs(TrainWays.getPositions(timetable)) do
		local _, km, path, index, schematics = followTo(timetable, position, schematic)
		local node = path and path[index]
		local nodeKm = km and node and node.exitOut and TrainWays.getNodeLength(node)
		if nodeKm then
			assert(path)
			assert(schematics)
			assert(node)
			table.insert(schematics, schematic)
			local after = {}
			for j = index + 1, #path do
				table.insert(after, path[j])
			end
			table.insert(ways, {km = km + nodeKm, schematics = schematics, after = after, exitIn = node.exitIn, exitOut = node.exitOut})
		end
	end
	return ways
end

---Returns the number of semaphores the given train has to pass before it gets to the given exit of the given schematic,
---through which it enters that schematic. Returns `nil` if the train is on that schematic already, its timetable is finished,
---or its way does not lead there through that exit, e.g. also when the switches of the station it is on do not lead its way yet.
---@param timetable Timetable The timetable of the train.
---@param schematic Schematic The schematic.
---@param exitIn string The exit the train enters the schematic through.
---@return integer?
local function getDistanceToExit(timetable, schematic, exitIn)
	if timetable:isFinished() then
		return nil
	end
	for i, position in ipairs(TrainWays.getPositions(timetable)) do
		local semaphores, _, path, index = followTo(timetable, position, schematic)
		if path and path[index].exitIn == exitIn then
			return semaphores
		end
	end
	return nil
end

---Returns the number of semaphores the given train has to pass before it gets to the entrance semaphore of the given schematic,
---which it enters through the given exit (see `SchematicIndex.exitsToEntranceSemaphores`). The entrance semaphore itself is not counted.
---Returns `nil` if the train is on that schematic already, its way does not lead there through that exit, or that exit has no entrance semaphore.
---@param timetable Timetable The timetable of the train.
---@param schematic Schematic The schematic.
---@param exitIn string The exit the train enters the schematic through.
---@return integer?
function TrainWays.getDistanceToEntrance(timetable, schematic, exitIn)
	local before = schematic.index.semaphoresBeforeEntrance[exitIn]
	local distance = before and getDistanceToExit(timetable, schematic, exitIn)
	return distance and distance + before
end

---Returns the schematics the given train goes through before it enters the given schematic through the given exit, from the one its front
---is on, e.g. while its routes are set far ahead of it, so that the dispatcher of that schematic plans it while it is a few stations away
---(see `TrainWays.getMapPath()`). Returns `nil` if that is not known, e.g. as its front is on that schematic already.
---@param timetable Timetable The timetable of the train.
---@param schematic Schematic The schematic.
---@param exitIn string The exit the train enters the schematic through.
---@return table<Schematic, true>?
function TrainWays.getSchematicsBefore(timetable, schematic, exitIn)
	if timetable:isFinished() then
		return nil
	end
	for i, position in ipairs(TrainWays.getPositions(timetable)) do
		local _, _, path, index, schematics = followTo(timetable, position, schematic)
		if path and path[index].exitIn == exitIn then
			local before = {}
			for j, other in ipairs(assert(schematics)) do
				before[other] = true
			end
			return before
		end
	end
	return nil
end

---Returns whether the way of the given train, from where its front is now, leads into the given schematic through the given exit.
---Returns `false` also when that is not known, e.g. when the switches of the station the train is on do not lead its way yet.
---@param timetable Timetable The timetable of the train.
---@param schematic Schematic The schematic.
---@param exitIn string The exit.
---@return boolean
function TrainWays.leadsInThrough(timetable, schematic, exitIn)
	return getDistanceToExit(timetable, schematic, exitIn) ~= nil
end

return TrainWays
