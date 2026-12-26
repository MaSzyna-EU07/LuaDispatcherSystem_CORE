local Class = require("lua.core.class")
local Severity = require("lua.core.Utils.LogSeverity")
local BlockadeDirection = require("lua.core.Enums.BlockadeDirection")
local Utils = require("lua.core.utils")
local DirUtils = require("lua.core.Utils.DirUtils")

---Represents an index of the entire map. Indexes relations between schematics.
---Indexing is done once per reload and allows various elements to directly fetch data about certain states
---without having to recalculate it each time. It is built from the indexes of the schematics (see `SchematicIndex`), so that both sides
---can have it. The blockades (`:generateBlockadeEntries()`) and the isolated circuits of the simulator (`:hasSimCircuit()`) are known
---only on the server.
---@class MapIndex : Class
---@overload fun(): MapIndex
local MapIndex = Class:derive("MapIndex")

---A stop found from another one along the tracks (see `MapIndex:getNextStops()`): its name, and how far it is, in tiles.
---@alias MapIndexStop {name: string, distance: number}

---A station or a halt on a schematic (see `MapIndex:getStations()`): its name, whether any of its tiles there has the number of a track, and
---the platform of each track which has one, by the number of the track.
---@alias SchematicStation {name: string, hasTracks: boolean, platforms: table<string, string>}

---Creates a new, empty Map Index. Call `:generate()` to fill it.
function MapIndex:new()
	self:clear()
end

---Empties this index.
---@private
function MapIndex:clear()
	---The schematic which owns each station, keyed by the station name.
	---@type table<string, Schematic>
	self.stationSchematics = {}
	---The schematic where each track has a shunting target, keyed by the track ID.
	---@type table<string, Schematic>
	self.shuntingSchematics = {}
	---The station each track belongs to, keyed by the track ID.
	---@type table<string, string>
	self.trackStations = {}
	---The track of each switch, `false` for a switch drawn without one, keyed by the switch ID (with `ab` or `cd` of a double switch),
	---see `:getSwitchTrack()`.
	---@type table<string, string|false>
	self.switchTracks = {}
	---The first tile of each track on each schematic it is on, in the order of the schematics, keyed by the track ID, see `:getTrackTiles()`.
	---@type table<string, Tile[]>
	self.trackTiles = {}
	---The IDs of the entrance semaphores of all schematics, see `:isEntranceSemaphore()`.
	---@type table<string, true>
	self.entranceSemaphores = {}
	---The tracks each track meets, on any schematic or through an exit, keyed by the track IDs.
	---@type table<string, table<string, true>>
	self.trackNeighbors = {}
	---The IDs of all tracks which meet another track, in alphabetical order.
	---@type string[]
	self.trackIDs = {}
	---The blockade a train enters from each track at an end of it, and the way it goes on it then, keyed by the track ID in lowercase,
	---see `:getBlockadeEntry()`.
	---@type table<string, {blockadeID: string, direction: BlockadeDirection}>
	self.blockadeEntries = {}
	---The usable length of each track given in the editor, in meters, keyed by the track ID, see `:getTrackLength()`.
	---@type table<string, number>
	self.trackLengths = {}
	---The length of each track the simulator has given, `false` for none, keyed by the track ID, see `:getTrackLength()`.
	---@type table<string, number|false>
	self.simTrackLengths = {}
	---The ends of the scenery the trains may leave through towards each station behind them, keyed by the station name,
	---see `:getSceneryEnd()`.
	---@type table<string, Tile[]>
	self.sceneryEnds = {}
	---For each station behind an end of the scenery the trains may come in through, all the stations behind that end (the first one
	---in the order of the schematics and the exit IDs, if there are more), keyed by the station name, see `:getSceneryEnd()`.
	---@type table<string, table<string, true>>
	self.sceneryEntryStations = {}
	---Whether each name of the tiles (`Tile.stationName`) is a station or a halt, see `:getStopKind()`.
	---@type table<string, "station"|"halt">
	self.stopKinds = {}
	---The tiles of each name, on all schematics.
	---@type table<string, Tile[]>
	self.stopTiles = {}
	---The station of each schematic which has only one, which a train is at as soon as it is on that schematic, see `:getStopAt()`.
	---@type table<Schematic, string>
	self.schematicStations = {}
	---The stations and the halts on each schematic, found when they are asked for first, see `:getStations()`.
	---@type table<Schematic, SchematicStation[]>
	self.stationLists = {}
	---The ways from each stop, found when they are asked for first, see `:getWays()`.
	---@type table<string, table<string, number>[]>
	self.stopWays = {}
end

---Generates this index from the given schematics, which have been indexed (see `SchematicIndex`).
---Must be called again whenever any schematic has been (re)loaded, as the index refers to its tiles.
---Where something is on more than one schematic, the first one of them in the given order is used.
---@param schematics Schematic[] The schematics, e.g. in the order of their shortcuts.
function MapIndex:generate(schematics)
	self:clear()
	for i, schematic in ipairs(schematics) do
		local index = schematic.index
		if index then
			for station, data in pairs(index.stations) do
				self.stationSchematics[station] = self.stationSchematics[station] or schematic
				self.stopTiles[station] = Utils.tableAdd(self.stopTiles[station] or {}, data.tiles)
				if data.hasStationTrack then
					self.stopKinds[station] = "station"
				else
					self.stopKinds[station] = self.stopKinds[station] or "halt"
				end
			end
			for trackID, trackData in pairs(index.tracks) do
				-- A track can be on more than one schematic (e.g. where a station meets a line), and it can have a shunting target
				-- or belong to a station only on one of them.
				if trackData.shuntTarget then
					self.shuntingSchematics[trackID] = self.shuntingSchematics[trackID] or schematic
				end
				if trackData.stationID then
					self.trackStations[trackID] = self.trackStations[trackID] or trackData.stationID
				end
				self.trackLengths[trackID] = self.trackLengths[trackID] or trackData.length
				if trackData.tiles[1] then
					self.trackTiles[trackID] = self.trackTiles[trackID] or {}
					table.insert(self.trackTiles[trackID], trackData.tiles[1])
				end
			end
			for switchID, tile in pairs(index.switches or {}) do
				if self.switchTracks[switchID] == nil then
					self.switchTracks[switchID] = tile.trackID or false
				end
			end
			for exitID, semaphoreID in pairs(index.exitsToEntranceSemaphores) do
				self.entranceSemaphores[semaphoreID] = true
			end
			for trackID, boundaries in pairs(index.boundaries) do
				for neighborID, _ in pairs(boundaries) do
					self:addTrackNeighbors(trackID, neighborID)
				end
			end
			for exitID, tile in pairs(index.exits) do
				local destination = tile.trackID and tile.warp and tile.warpTargetID and tile:getWarpDestination()
				if destination and destination.trackID and destination.trackID ~= tile.trackID then
					self:addTrackNeighbors(tile.trackID, destination.trackID)
				end
			end
			-- In the order of the exit IDs, so that the ends are tried in the same order each time.
			for j, exitID in ipairs(Utils.tableGetSortedKeys(index.exits)) do
				local tile = index.exits[exitID]
				if tile:isSceneryEnd() and tile.sceneryEndOut then
					if tile.sceneryEndStations then
						for k, station in ipairs(tile.sceneryEndStations) do
							self.sceneryEnds[station] = self.sceneryEnds[station] or {}
							table.insert(self.sceneryEnds[station], tile)
						end
					end
				end
				if tile:isSceneryEnd() and tile.sceneryEndIn then
					local behind = {}
					if tile.sceneryEndStations then
						for k, station in ipairs(tile.sceneryEndStations) do
							behind[station] = true
						end
						for k, station in ipairs(tile.sceneryEndStations) do
							self.sceneryEntryStations[station] = self.sceneryEntryStations[station] or behind
						end
					end
				end
			end
		end
	end
	for i, station in ipairs(Utils.tableGetSortedKeys(self.sceneryEnds)) do
		local tiles = self.sceneryEnds[station]
		for j = 2, #tiles do
			if tiles[j].schematic ~= tiles[1].schematic then
				_Log.write(string.format("Station %s is behind the ends of the scenery on schematics %s and %s: the trains towards it leave through the ones on %s", station, tiles[1].schematic.shortcut, tiles[j].schematic.shortcut, tiles[1].schematic.shortcut), Severity.ERROR)
				break
			end
		end
		if self.stationSchematics[station] then
			_Log.write(string.format("Station %s is behind an end of the scenery on schematic %s, but it is on schematic %s too: the trains go to the one on the map", station, tiles[1].schematic.shortcut, self.stationSchematics[station].shortcut), Severity.ERROR)
		end
	end
	self.trackIDs = Utils.tableGetSortedKeys(self.trackNeighbors)
	-- A name is a station if it is one on any schematic, so the stations of each schematic are known only now.
	for i, schematic in ipairs(schematics) do
		local station = nil
		for name, _ in pairs(schematic.index and schematic.index.stations or {}) do
			if self.stopKinds[name] == "station" then
				-- More than one station on a schematic: none of them takes the whole schematic.
				station = station == nil and name or false
			end
		end
		if station then
			self.schematicStations[schematic] = station
		end
	end
	_Log.write("Map index generated", Severity.SUCCESS)
end

---Indexes the tracks at the ends of the blockades (see `Blockade:getEntryTrack()`). Must be called again whenever the blockades have been
---generated, see `_GenerateSchematicLinks()`. A blockade of one block section is left out, as the way a train goes on it cannot be told
---by its track. Where a track is at the end of more than one blockade, the first one in the order of `Objects:getBlockadeList()` is used.
---Only the server makes the blockades.
function MapIndex:generateBlockadeEntries()
	self.blockadeEntries = {}
	for i, id in ipairs(_Obj:getBlockadeList()) do
		local blockade = _Obj:assertGetBlockade(id)
		-- Only the blockades of the server have their blocks.
		---@diagnostic disable-next-line: undefined-field
		if #blockade.blocks >= 2 then
			for j, direction in ipairs({BlockadeDirection.FORWARD, BlockadeDirection.BACKWARD}) do
				---@diagnostic disable-next-line: undefined-field
				local key = Utils.deviceKey(blockade:getEntryTrack(direction).id)
				self.blockadeEntries[key] = self.blockadeEntries[key] or {blockadeID = id, direction = direction}
			end
		end
	end
end

---Marks the two given tracks as meeting each other.
---@private
---@param track1 string The first track ID.
---@param track2 string The second track ID.
function MapIndex:addTrackNeighbors(track1, track2)
	self.trackNeighbors[track1] = self.trackNeighbors[track1] or {}
	self.trackNeighbors[track1][track2] = true
	self.trackNeighbors[track2] = self.trackNeighbors[track2] or {}
	self.trackNeighbors[track2][track1] = true
end

---Returns the schematic which owns the specified station by name.
---If no schematic contains this station, returns `nil`.
---@param station string The station name:
---@return Schematic?
function MapIndex:getSchematicForStation(station)
	return self.stationSchematics[station]
end

---Returns the end of the scenery the given train leaves through, as its final station is not on the map: the schematic of that end
---and the IDs of the exits of that end the train may leave through (see `Tile.sceneryEndStations`, `Tile.sceneryEndOut`), e.g. both tracks
---of a double-track line, the way through which is picked as any other (see `MapPathfinder:setTargetExits()`). The end is the one behind
---which the first station of its timetable after its last station on the map lies, or else the next one which is behind an end.
---A train with no station on the map, going through the scenery, has come in through an end: the one behind which the first station
---of its timetable lies, of the ends the trains may come in through. The stations behind that end are passed over then, so that it does not
---go back out through the end it has come in through.
---Returns `nil` if its final station is on the map, or no station of its timetable after its last station on the map is behind an end.
---@param timetable Timetable The timetable of the train.
---@return Schematic?, string[]?
function MapIndex:getSceneryEnd(timetable)
	local stations = timetable.stations
	if #stations == 0 or self.stationSchematics[stations[#stations].name] then
		return nil
	end
	local last = 0
	for i, entry in ipairs(stations) do
		if self.stationSchematics[entry.name] then
			last = i
		end
	end
	if last == 0 then
		local behind = nil
		for i, entry in ipairs(stations) do
			behind = behind or self.sceneryEntryStations[entry.name]
			if behind and behind[entry.name] then
				last = i
			end
		end
	end
	for i = last + 1, #stations do
		local tiles = self.sceneryEnds[stations[i].name]
		if tiles then
			local schematic = tiles[1].schematic
			local exits = {}
			for j, tile in ipairs(tiles) do
				if tile.schematic == schematic then
					table.insert(exits, assert(tile.warpID))
				end
			end
			return schematic, exits
		end
	end
	return nil
end

---Returns the schematic where the specified track has a shunting target, i.e. where shunting moves to and from it are dispatched.
---A track can be on more than one schematic (e.g. where a station meets a line), and it can have a shunting target only on one of them.
---If there is no such schematic, returns `nil`.
---@param trackID string The track ID.
---@return Schematic?
function MapIndex:getShuntingSchematicForTrack(trackID)
	return self.shuntingSchematics[trackID]
end

---Returns the name of the station which the specified track belongs to, or `nil` if it belongs to none.
---A track can be on more than one schematic (e.g. where a station meets a line), and it can belong to a station only on one of them,
---so the first schematic where it does is used.
---@param trackID string The track ID.
---@return string?
function MapIndex:getStationForTrack(trackID)
	return self.trackStations[trackID]
end

---Returns the length of the given track in meters, to tell whether a train fits on it: its usable length given in the editor
---(`Tile.trackLength`), or else the length of its isolated circuit, if the simulator tells it (see `API:isolatedGetLength()`),
---which may be longer, as it reaches up to the switches. Returns `nil` if it is not known.
---@param trackID string The track ID.
---@return number?
function MapIndex:getTrackLength(trackID)
	local length = self.trackLengths[trackID]
	if length then
		return length
	end
	if not self:hasSimCircuit(trackID) then
		return nil
	end
	return self.simTrackLengths[trackID] or nil
end

---Returns whether the simulator has an isolated circuit of the given track, i.e. one with a track of the scenery in it, so that it tells
---when a train is on it. Returns `nil` if the simulator cannot tell it (see `API:canReadTrackLength()`). Only on the server.
---@param trackID string The track ID.
---@return boolean?
function MapIndex:hasSimCircuit(trackID)
	-- Only the server has the simulator.
	---@diagnostic disable-next-line: undefined-global
	if not _API:canReadTrackLength() then
		return nil
	end
	if self.simTrackLengths[trackID] == nil then
		-- The simulator keeps the names of the isolated circuits in lowercase, as it reads the scenery so.
		---@diagnostic disable-next-line: undefined-global
		self.simTrackLengths[trackID] = _API:isolatedGetLength(Utils.deviceKey(trackID)) or false
	end
	return self.simTrackLengths[trackID] ~= false
end

---Returns the IDs of the tracks of the given schematic which have no isolated circuit in the simulator (see `:hasSimCircuit()`),
---in alphabetical order: no train is ever seen on them, so that the routes through them are never released. Returns an empty list
---if the simulator cannot tell it. Only on the server.
---@param schematic Schematic The schematic, which has been indexed.
---@return string[]
function MapIndex:findTracksWithoutSimCircuit(schematic)
	local missing = {}
	for i, trackID in ipairs(Utils.tableGetSortedKeys(assert(schematic.index).tracks)) do
		if self:hasSimCircuit(trackID) == false then
			table.insert(missing, trackID)
		end
	end
	return missing
end

---Returns the track the given switch is on, or `nil` if it is drawn without one, or not drawn at all.
---@param switchID string The switch ID, with `ab` or `cd` of a double switch.
---@return string?
function MapIndex:getSwitchTrack(switchID)
	return self.switchTracks[switchID] or nil
end

---Returns the first tile of the given track on each schematic it is on, in the order of the schematics given to `:generate()`,
---e.g. to find where a train on that track may be (see `TrainWays.getPositions()`).
---@param trackID string The track ID.
---@return Tile[]
function MapIndex:getTrackTiles(trackID)
	return self.trackTiles[trackID] or {}
end

---Returns whether the given semaphore is the entrance semaphore of a station on any schematic, the first one a train coming from an exit meets
---(see `SchematicIndex.exitsToEntranceSemaphores`).
---@param semaphoreID string The ID of the semaphore, as it is drawn.
---@return boolean
function MapIndex:isEntranceSemaphore(semaphoreID)
	return self.entranceSemaphores[semaphoreID] == true
end

---Returns the IDs of the tracks the given track meets, on any schematic or through an exit, in alphabetical order.
---@param trackID string The track ID.
---@return string[]
function MapIndex:getTrackNeighbors(trackID)
	return Utils.tableGetSortedKeys(self.trackNeighbors[trackID] or {})
end

---Returns the blockade which a train enters from the given track, at one of its ends, and the way the train goes on it then
---(see `Blockade:getEntryTrack()`), or `nil` if the track is not at an end of a blockade, e.g. the track of an exit to a line
---without a blockade.
---@param trackID string? The track ID, e.g. of the exit tile through which a train leaves a station.
---@return Blockade?, BlockadeDirection?
function MapIndex:getBlockadeEntry(trackID)
	local entry = trackID and self.blockadeEntries[Utils.deviceKey(trackID)]
	local blockade = entry and _Obj:getBlockade(entry.blockadeID)
	if not entry or not blockade then
		return nil
	end
	return blockade, entry.direction
end

---Returns the IDs of all tracks which meet another track, in alphabetical order.
---@return string[]
function MapIndex:getTrackIDs()
	return self.trackIDs
end

---Returns whether the given name of the tiles is a station or a halt, or `nil` if it is neither. A name is a station if one of its tiles
---has the number of a track of a station; otherwise it is a halt, e.g. on the schematic of a line, also on a schematic with switches, e.g.
---a halt with a siding of a line, or within a junction. A train passes through each station on its way, which its timetable must have,
---and through the halts, which it has only where the train stops.
---@param name string? The name.
---@return ("station"|"halt")?
function MapIndex:getStopKind(name)
	return name and self.stopKinds[name] or nil
end

---Returns the stations and the halts on the given schematic, the ones named on its tiles (`Tile.stationName`), from the left. The name of
---the schematic is not taken for one, e.g. on the schematic of a line. The list is the one of this index, so it must not be changed.
---@param schematic Schematic The schematic. If it has not been indexed yet, it has no stations.
---@return SchematicStation[]
function MapIndex:getStations(schematic)
	local list = self.stationLists[schematic]
	if list then
		return list
	end
	list = {}
	if schematic.index then
		local stations = schematic.index.stations
		for name, data in pairs(stations) do
			table.insert(list, {name = name, hasTracks = data.hasStationTrack, platforms = data.platforms})
		end
		-- The tiles are indexed column by column, so the first one of each station is the leftmost one.
		table.sort(list, function(a, b)
			local tileA, tileB = stations[a.name].tiles[1], stations[b.name].tiles[1]
			return tileA.x < tileB.x or (tileA.x == tileB.x and tileA.y < tileB.y)
		end)
	end
	self.stationLists[schematic] = list
	return list
end

---Returns the stop the given tile is at: its name, or the station of its schematic, the only one on it, as a train is at a station as soon
---as it is on its schematic, also on a track without its name, e.g. a main track.
---@private
---@param tile Tile The tile.
---@return string?
function MapIndex:getStopAt(tile)
	return tile.stationName or (tile.schematic and self.schematicStations[tile.schematic])
end

---Returns the ways from the given stop, found once: for each way a train can leave it, the stops it comes to, with their distances: the halts
---on it and the first station, past which the way is not followed, and the stations behind an end of the scenery it reaches, in their order.
---The tracks are followed through the switches both ways and through the arrows between the schematics, never turning back.
---@private
---@param name string The stop.
---@return table<string, number>[]
function MapIndex:getWays(name)
	if self.stopWays[name] then
		return self.stopWays[name]
	end
	local ways = {}
	if self.stopTiles[name] then
		for i, tile in ipairs(self.stopTiles[name]) do
			for j, dir in ipairs(tile:getTrackDirections()) do
				local way = self:followWay(name, tile, dir)
				if next(way) then
					table.insert(ways, way)
				end
			end
		end
	end
	self.stopWays[name] = ways
	return ways
end

---Follows the tracks from the given tile of the given stop in the given direction, and returns the stops it comes to with their distances,
---see `:getWays()`. The tiles are followed, not the tracks, so that it works also on the schematics whose tracks have no IDs yet.
---@private
---@param name string The stop.
---@param start Tile The tile.
---@param startDir integer The direction.
---@return table<string, number>
function MapIndex:followWay(name, start, startDir)
	local found = {}
	local function record(stop, distance)
		if not found[stop] or found[stop] > distance then
			found[stop] = distance
		end
	end
	local queue, head = {}, 1
	local visited = {}
	local function push(tile, dir, distance)
		if not tile or not tile:isTrack() or not tile:hasTrackInDirection(DirUtils.invertDir(dir)) then
			return
		end
		visited[tile] = visited[tile] or {}
		if visited[tile][dir] then
			return
		end
		visited[tile][dir] = true
		table.insert(queue, {tile = tile, dir = dir, distance = distance})
	end
	push(start:getNeighbor(startDir), startDir, 1)
	while queue[head] do
		local state = queue[head]
		head = head + 1
		local tile, distance = state.tile, state.distance
		local stop = self:getStopAt(tile)
		local passes = true
		if stop and stop ~= name then
			record(stop, distance)
			-- A way is not followed past a station.
			passes = self.stopKinds[stop] ~= "station"
		end
		if passes then
			if tile:isExitPoint() and tile:getWarpExitDirection() ~= state.dir then
				if tile:isSceneryEnd() then
					-- Out of the scenery: the stations behind it, in their order.
					if tile.sceneryEndStations then
						for k, behind in ipairs(tile.sceneryEndStations) do
							record(behind, distance + k)
						end
					end
				else
					local destination = tile:getWarpDestination()
					local dir = destination and destination:getWarpExitDirection()
					if destination and dir then
						push(destination:getNeighbor(dir), dir, distance + 1)
					end
				end
			else
				for k, dir in ipairs(tile:getPossibleTrackDirections(DirUtils.invertDir(state.dir))) do
					push(tile:getNeighbor(dir), dir, distance + 1)
				end
			end
		end
	end
	return found
end

---Returns the stops which may come after the given one in a timetable, nearest first: the ones of the ways from it (see `:getWays()`), but not
---of the ways towards the stop before it, as the train does not turn back. Returns an empty list for a stop which is not on the map.
---Used by the editor of the timetables of the client to suggest the next stops.
---@param name string? The stop.
---@param previous string? The stop before it in the timetable, if any.
---@return MapIndexStop[]
function MapIndex:getNextStops(name, previous)
	if not name or not self.stopKinds[name] then
		return {}
	end
	local best = {}
	for i, way in ipairs(self:getWays(name)) do
		if not (previous and way[previous]) then
			for stop, distance in pairs(way) do
				if stop ~= previous and (not best[stop] or best[stop] > distance) then
					best[stop] = distance
				end
			end
		end
	end
	local stops = {}
	for stop, distance in pairs(best) do
		table.insert(stops, {name = stop, distance = distance})
	end
	table.sort(stops, function(a, b)
		if a.distance ~= b.distance then
			return a.distance < b.distance
		end
		return a.name < b.name
	end)
	return stops
end

---Returns the station which a train going from the first given stop to the second one passes, but which is not between them in its timetable:
---the second one is not of the stops after the first one, but of the ones after one of their stations. Returns `nil` if there is none, also
---if either stop is not on the map, or the second one cannot be found from the first one at all.
---@param from string The stop the train leaves.
---@param to string The next stop of its timetable.
---@param previous string? The stop before the first one in the timetable, if any.
---@return string?
function MapIndex:findMissingStation(from, to, previous)
	if not self.stopKinds[from] then
		return nil
	end
	local stops = self:getNextStops(from, previous)
	for i, stop in ipairs(stops) do
		if stop.name == to then
			return nil
		end
	end
	for i, stop in ipairs(stops) do
		if self.stopKinds[stop.name] == "station" then
			for j, after in ipairs(self:getNextStops(stop.name, from)) do
				if after.name == to then
					return stop.name
				end
			end
		end
	end
	return nil
end

return MapIndex
