local Class = require("lua.core.class")
local Severity = require("lua.core.Utils.LogSeverity")
local PathMode = require("lua.core.Enums.PathMode")
local SchematicIndex = require("lua.core.SchematicIndex")
local SearchQueue = require("lua.core.Pathfinder.SearchQueue")
local Utils = require("lua.core.utils")

-- The cost of a way is the time the train needs to go it, in seconds: the fastest way is taken, see `MapPathfinder:getPassingTime()`.
---The extra cost of a way on which the train changes its direction, in seconds.
local DIRECTION_CHANGE_COST = 5 * 60
---The extra cost of a direction change of a train which is not bidirectional, e.g. when the locomotive has to run around its train, in seconds.
local DIRECTION_CHANGE_COST_ONE_WAY = 20 * 60
---The extra cost of a direction change at a station where the train does not stop (see `MapWaypoint.stops`), in seconds: so high that
---it changes its direction there only when it cannot go on otherwise, so that it does not get stuck.
local NO_STOP_DIRECTION_CHANGE_COST = 2 * 3600
---The extra cost of leaving out a station of the timetable (see `MapPathfinder:setWaypoints()`), in seconds: more than any way through the map,
---so that a station is left out only when the way cannot lead through it, e.g. one the train has passed already without it being marked.
local SKIP_COST = 24 * 3600
---The extra cost of going on the track of the opposite direction (W24), in seconds.
local OPPOSITE_TRACK_COST = 5 * 60
---How many times longer a way through a schematic counts for a train on the tracks of the other kind: a regional train
---on long-distance tracks, or another train on suburban ones (see `Tile.warpSuburban`). A factor rather than a fixed cost,
---so that where there are no tracks of the train's kind, all the ways count the same and the fastest one is still taken.
local OTHER_TRACKS_FACTOR = 3

---Returns whether a way can lead through the given exit of the given schematic: an exit of a schematic where routes are set needs a track,
---as the routes lead to it and the plans of the trains coming through it start from it (see `SchematicIndex:checkExits()`).
---A way through an exit without one would end there, the train stopping in front of it.
---@param tile Tile The exit tile.
---@param schematic Schematic The schematic of that tile.
---@return boolean
local function isExitUsable(tile, schematic)
	return tile.trackID ~= nil or not schematic.index.hasControllableSemaphores
end

---Returns whether the given train may leave through the given exit onto the line behind it: not onto a closed track
---(see `ObjectsBase:isLineClosedFor()`), unless it is admitted onto it, nor onto a blockade which leads only the other way
---(see `MapIndex:getBlockadeEntry()`), as the train would never be let onto it (see `DispatcherTrain:letOntoLine()`).
---Only the server knows the blockades, so on the client each train may leave through each exit.
---@param tile Tile The exit tile the train leaves through.
---@param timetableID string? The timetable ID of the train, if it is known.
---@return boolean
local function canLeaveOntoLine(tile, timetableID)
	local blockade, direction = _MapIndex:getBlockadeEntry(tile.trackID)
	if not blockade then
		return true
	end
	if _Obj:isLineClosedFor(blockade, timetableID) then
		return false
	end
	-- Only the blockades of the server tell whether they lead both ways.
	---@diagnostic disable-next-line: undefined-field
	return blockade.bidirectional or blockade.direction == direction
end

---@class MapPathfinder : Class
---@overload fun(start: Schematic, target: Schematic): MapPathfinder
local MapPathfinder = Class:derive("MapPathfinder")

---A station of the timetable the way of the train leads through, see `MapPathfinder:setWaypoints()`: its schematic, the names of the stations
---of the timetable on it which come one after another (`names`), and whether the train stops at any of them (`stops`), so that it may change
---its direction there at the usual cost, with the index of the last one it stops at in the timetable (`lastStop`).
---@alias MapWaypoint {schematic: Schematic, names: string[], stops: boolean, lastStop: integer?}

---A schematic on the way of a train: the exits it enters it through and leaves it through, whether it changes its direction there to leave it
---(`reverses`), and the waypoint it reaches there, if any (`waypoint`).
---@alias MapPathNode {schematic: Schematic, exitIn: string?, exitOut: string?, reverses: boolean?, waypoint: MapWaypoint?}
---@alias MapPath MapPathNode[]

---The direction changes found possible, see `MapPathfinder:canReverseAt()`, for each index of a schematic, so that the ones of an index made
---again, e.g. after the schematic has been edited, are found anew.
---@type table<SchematicIndex, table<string, boolean>>
local reversalCache = setmetatable({}, {__mode = "k"})

---Returns the key of the entries of a schematic, see `MapPathfinder.schematics`.
---@param exitIn string? The inbound exit.
---@param reached integer The number of the waypoints reached.
---@param at integer? The index of the waypoint reached on that schematic.
---@return string
local function getEntryKey(exitIn, reached, at)
	return string.format("%s#%d#%s", exitIn or "", reached, at or "")
end

---Creates a new Map Pathfinder.
---Unlike the regular Pathfinder, this one pathfinds between schematics.
---@param start Schematic The starting schematic.
---@param target Schematic The target schematic.
function MapPathfinder:new(start, target)
	self.start = start
	self.startInboundExit = nil
	self.startTile = nil -- The tile the train is on, used to check which exits it can reach if it does not come from any of them.
	---@type TrainHead?
	self.startHead = nil -- Where the front of the train is, so that the check respects its direction.
	self.startAllowReverse = false
	self.target = target
	self.targetTile = nil -- More precise information for the pathfinder
	---The exits of the target schematic the train is to leave it through, if it goes out of the scenery there, see `:setTargetExits()`.
	---@type string[]?
	self.targetExits = nil
	---The exit of the target schematic the found way leaves it through, if the train goes out of the scenery there.
	---@type string?
	self.targetExitOut = nil
	---Whether the train changes its direction on the target schematic to leave it through `targetExitOut`.
	self.targetReverses = false
	---The maximum speed of the train, in km/h, see `:setSpeed()`.
	self.speed = 160
	---Whether the train takes the suburban tracks, see `:setSuburban()`.
	self.suburban = false
	self.mode = PathMode.TRAIN
	self.bidirectional = true
	---Whether the train takes its power from the overhead line, so that the way goes only over electrified tracks, see `:setElectrified()`.
	self.electrified = false
	---The timetable ID of the train, if it is known, for the closed tracks it is admitted onto, see `:setTrain()`.
	---@type string?
	self.timetableID = nil
	---The stations the way leads through, in their order, before it gets to the target, see `:setWaypoints()`.
	---@type MapWaypoint[]
	self.waypoints = {}
	---The waypoints the found way leaves out, as it cannot lead through them, see `:getSkippedWaypoints()`.
	---@type MapWaypoint[]
	self.skipped = {}

	-- Each entry in this table is an exploration possibility.
	--
	-- The entries are keyed per schematic AND THEN per that schematic's inbound exit and the waypoints reached (see `getEntryKey()`), because a route
	-- can incorporate going through a single schematic multiple times from different directions (for example, if we are turning around at the next
	-- station and have to backtrack a bit), and the same schematic and exit is another possibility once more waypoints have been reached.
	--
	-- `cost.total` is the time the train needs to get there, in seconds, with the extra costs, see `:getWayCost()`.
	--
	-- `reached` is the number of the waypoints reached, and `at` the index of the one reached on this schematic, if any, where the train
	-- may change its direction (see `:canPassSchematic()`).
	--
	-- `prev` is the previous entry, used for tracing the route back at the end: the one of the schematic before, left through `exitOut`,
	-- the train changing its direction there if `reverses` is set, or the one of the same schematic before the waypoint `skips` has been left out.
	--
	-- `order` is the number of the entry in the order the entries have been set, see `SearchQueue`.
	-- `schematic` and `exitIn` are where the entry is, so that it can be found again when it comes out of `open`.
	---@alias MapPathfinderEntry {cost: {total: number}, explored: boolean, reached: integer, at: integer?, prev: MapPathfinderEntry?, exitOut: string?, reverses: boolean?, skips: integer?, order: integer?, schematic: Schematic?, exitIn: string?}
	---@type table<Schematic, table<string, MapPathfinderEntry>>
	self.schematics = {}
	---The entry of the target schematic the way ends with, after pathfinding is complete.
	---@type MapPathfinderEntry?
	self.targetEntry = nil
	---The entries to be explored. An entry replaced by a cheaper one for its schematic and exit, or explored already, is skipped.
	self.open = SearchQueue()
end

---Returns a pathfinder entry for the specified combination of schematic, its inbound exit and the waypoints reached, or `nil` if it is not there.
---@private
---@param schematic Schematic The schematic to be searched for.
---@param exit string? The inbound exit to be searched for.
---@param reached integer The number of the waypoints reached.
---@param at integer? The index of the waypoint reached on that schematic.
---@return MapPathfinderEntry?
function MapPathfinder:getEntry(schematic, exit, reached, at)
	return self.schematics[schematic] and self.schematics[schematic][getEntryKey(exit, reached, at)]
end

---Sets a pathfinder entry for the specified combination of schematic and its inbound exit, and the waypoints reached the entry tells.
---@private
---@param schematic Schematic The schematic to be used.
---@param exit string? The schematic's inbound exit to be saved into.
---@param entry MapPathfinderEntry The pathfinder entry to be saved.
function MapPathfinder:setEntry(schematic, exit, entry)
	entry.schematic, entry.exitIn = schematic, exit
	self.schematics[schematic] = self.schematics[schematic] or {}
	self.schematics[schematic][getEntryKey(exit, entry.reached, entry.at)] = entry
	self.open:push(entry)
end

---Sets the given pathfinder entry like `:setEntry()`, unless one which is as cheap or cheaper is there already.
---@private
---@param schematic Schematic The schematic.
---@param exit string? The schematic's inbound exit.
---@param entry MapPathfinderEntry The pathfinder entry.
function MapPathfinder:offerEntry(schematic, exit, entry)
	local rival = self:getEntry(schematic, exit, entry.reached, entry.at)
	if not rival or entry.cost.total < rival.cost.total then
		self:setEntry(schematic, exit, entry)
	end
end

---Returns how many waypoints the train has reached when it gets onto the given schematic, having reached the given number of them before,
---and the index of the one it reaches there, if any: the next one, if it is on that schematic.
---@private
---@param schematic Schematic The schematic.
---@param reached integer The number of the waypoints reached before.
---@return integer, integer?
function MapPathfinder:getReachedOn(schematic, reached)
	local waypoint = self.waypoints[reached + 1]
	if waypoint and waypoint.schematic == schematic then
		return reached + 1, reached + 1
	end
	return reached, nil
end

---Sets the starting inbound exit for the starting schematic for this Map Pathfinder.
---@param exitIn string? The exit to be considered as the entrance for this Pathfinder.
function MapPathfinder:setInboundExit(exitIn)
	self.startInboundExit = exitIn
end

---Sets the tile the train is on in the starting schematic.
---If the train does not come from any exit (no inbound exit is set), only the exits it can reach from this tile are considered.
---@param tile Tile? The tile the train is on.
---@param head TrainHead? Where the front of the train is. If it is on the tile's track, the train must reach the exit going forward, unless `allowReverse` is set.
---@param allowReverse boolean? Whether the train can go backwards from the tile.
function MapPathfinder:setStartTile(tile, head, allowReverse)
	self.startTile = tile
	self.startHead = head
	self.startAllowReverse = allowReverse == true
end

---Sets the stations of the timetable the way leads through, in their order, before it gets to the target, see `TrainWays.getWaypoints()`:
---a timetable may lead the train round on purpose, also with a direction change, to call at a given station. The train may change its
---direction where it reaches one of them, on a schematic where routes are set, to leave through the exit it has come in through, or through
---one it cannot get to from there directly, e.g. onto a line which runs alongside the one it has come by. At a station where it does not stop,
---that costs so much that it does so only when it cannot go on otherwise. A waypoint which the way cannot lead through is left out,
---see `:getSkippedWaypoints()`.
---@param waypoints MapWaypoint[] The waypoints, of which no two in a row are on the same schematic.
function MapPathfinder:setWaypoints(waypoints)
	self.waypoints = waypoints
end

---Returns the waypoints the found way leaves out, as it cannot lead through them, see `:setWaypoints()`.
---@return MapWaypoint[]
function MapPathfinder:getSkippedWaypoints()
	return self.skipped
end

---Sets the target tile to target in the target schematic.
---@param tile Tile? The target tile.
function MapPathfinder:setTargetTile(tile)
	self.targetTile = tile
end

---Sets the exits of the target schematic, ends of the scenery (see `Tile:isSceneryEnd()`), the train is to leave it through, instead of
---a tile on it to get to: the way leads out through the one of them which it can get to from where it enters that schematic, or from
---where it stands there. Of more of them, the one with the lowest cost is taken, see `:getWayCost()`.
---@param exits string[] The IDs of the exits.
function MapPathfinder:setTargetExits(exits)
	self.targetExits = exits
end

---Sets the maximum speed of the train, in km/h. The way the train needs the least time for is taken, see `:getPassingTime()`.
---@param speed number The speed.
function MapPathfinder:setSpeed(speed)
	self.speed = speed
end

---Sets whether the train takes the suburban tracks (see `Tile.warpSuburban`), as a regional train does, or the long-distance ones.
---A way on the tracks of the other kind is taken only if it is faster even though it counts `OTHER_TRACKS_FACTOR` times longer.
---@param suburban boolean Whether the train takes the suburban tracks.
function MapPathfinder:setSuburban(suburban)
	self.suburban = suburban
end

---Sets whether the train takes its power from the overhead line: the way then goes only through the schematics an electric train can pass
---(see `RoutingInfo.electrified`), and only over electrified tracks on the start and the target schematic.
---@param electrified boolean Whether the train is electric.
function MapPathfinder:setElectrified(electrified)
	self.electrified = electrified
end

---Sets the speed, the kind of tracks and the drive of the given train, see `:setSpeed()`, `:setSuburban()` and `:setElectrified()`.
---A train whose consist is not known, e.g. one not yet put on the tracks, is taken for one which is not electric, as by `DispatcherTrain:isElectric()`.
---@param timetable Timetable The timetable of the train.
function MapPathfinder:setTrain(timetable)
	self:setSpeed(timetable:getMaxSpeed())
	self:setSuburban(timetable:isRegional())
	self:setElectrified(_Obj:isTrainElectric(timetable.id) == true)
	self.timetableID = timetable.id
end

---Sets the dispatching mode for this MapPathfinder. This affects the possible paths and the displayed signal.
---@param mode PathMode The mode to be set.
function MapPathfinder:setMode(mode)
	self.mode = mode
end

---Sets whether this MapPathfinder is for a bidirectional train (loco only, EMU/DMU, push-pull...). If so, the direction change will be more permissible and less penalized.
---@param bidirectional boolean The bidirectionality mode to be set.
function MapPathfinder:setBidirectional(bidirectional)
	self.bidirectional = bidirectional
end

---Creates the initial possibility starting from this MapPathfinder's first tile.
---@private
function MapPathfinder:createInitialPossibility()
	assert(Utils.tableIsEmpty(self.schematics), "Attempted to create initial possibilities for a non-empty pathfinder!")
	local reached, at = self:getReachedOn(self.start, 0)
	self:setEntry(self.start, self.startInboundExit, {cost = {total = 0}, explored = false, reached = reached, at = at})
end

---Does a single step of the pathfinding procedure.
---Returns `true` if we've found the target schematic (this also sets the `targetEntry` field), `false` if there are no tiles left to explore, and `nil` if the pathfinder should keep going.
---The target is found only once all the waypoints have been reached or left out (see `:setWaypoints()`). A train which stands on the target
---schematic then needs no way through the other ones: its way is that schematic only.
---@return boolean?
function MapPathfinder:findPathStep()
	-- Create the initial possibility if we don't have anything yet.
	if Utils.tableIsEmpty(self.schematics) then
		self:createInitialPossibility()
	end
	-- Find the unexplored entry with the lowest cost and explore it.
	local entry = self:getNextUnexploredEntry()
	if not entry then
		return false
	end
	local schematic, exitIn = assert(entry.schematic), entry.exitIn
	if schematic == self.target and entry.reached == #self.waypoints then
		if self.targetExits then
			-- The train goes out of the scenery there, also if it starts on that schematic.
			local exitOut, reverses = self:pickTargetExit(schematic, exitIn, entry.at)
			if exitOut then
				self.targetEntry = entry
				self.targetExitOut = exitOut
				self.targetReverses = reverses
				return true
			end
		elseif not exitIn or not self.targetTile or schematic:doesPathExist({schematic.index:getExit(exitIn), self.targetTile}, self.mode, nil, nil, self.electrified) then
			-- We've taken a winner!
			self.targetEntry = entry
			return true
		end
	end
	self:exploreEntry(entry)
end

---Finds the best path considering the constraints.
---Returns the path if it has been found, `nil` otherwise.
---Throws an error after 100,000 iterations, which means there's a very possible infinite loop.
---@return MapPath?
function MapPathfinder:findPath()
	local n = 0
	while true do
		local result = self:findPathStep()
		if result == false then
			_Log.write("Path not found!", Severity.FAIL)
			return
		elseif result == true then
			_Log.write("Path found!", Severity.SUCCESS)
			break
		end
		-- Infinite loop check
		n = n + 1
		assert(n < 100000, "MapPathfinder took too long!!!")
	end

	-- If we've got here, we've found the path !!
	local path = assert(self:getPath(assert(self.targetEntry)), "Could not trace the found path back to the starting schematic!")
	_Log.write("Path found:", Severity.SUCCESS)
	for i, node in ipairs(path) do
		_Log.write(string.format("  - %s%s%s%s", node.exitIn and ("[" .. node.exitIn .. "] => ") or "", node.schematic.shortcut, node.exitOut and (" => [" .. node.exitOut .. "]") or "", node.reverses and ", changing the direction" or ""), Severity.SUCCESS)
	end
	-- Only for the debugging: a way from an exit leaves out the stations behind it, e.g. while the train is still a few stations away.
	-- The callers tell the stations really left out, e.g. the plan of a dispatcher (see `DispatcherTrain:getExitTile()`).
	for i, waypoint in ipairs(self.skipped) do
		_Log.write(string.format("  The way does not lead through %s", table.concat(waypoint.names, ", ")), Severity.DEBUG)
	end
	return path
end

---Explores the specified entry and registers new entries if anything new is found.
---@private
---@param entry MapPathfinderEntry The entry: a schematic, the exit the train enters it through (`nil` means we are starting at that schematic), and the waypoints reached.
function MapPathfinder:exploreEntry(entry)
	local schematic, exitIn = assert(entry.schematic), entry.exitIn
	-- Get all directions we can go towards
	-- The exits are taken in the order of their IDs, so that of the ways with the same cost, the same one is kept each time.
	local exits = schematic.index:getExits()
	for i, exit in ipairs(Utils.tableGetSortedKeys(exits)) do
		local tile = exits[exit]
		local nextTile = tile:getWarpDestination()
		local nextSchematic = nextTile and nextTile.schematic
		local nextExit = nextTile and nextTile.warpID -- Inbound exit on the next schematic
		-- TODO: Fetch the list of tiles to be traversed on that schematic. It can be more than just the exits.
		local passable, reverses = false, false
		if nextTile and nextSchematic and nextExit and isExitUsable(tile, schematic) and isExitUsable(nextTile, nextSchematic)
			and canLeaveOntoLine(tile, self.timetableID) then
			passable, reverses = self:canPassSchematic(schematic, exitIn, exit, entry.at)
		end
		if passable and nextTile and nextSchematic and nextExit then -- TODO: Add `:canEnter...()` for checking whether we can go there at all or anything extra is needed
			-- For each neighbor schematic that exists, make a new entry to fill stuff into, unless a better one already exists.
			local cost = entry.cost.total + self:getWayCost(schematic, exitIn, exit, reverses)
			if reverses then
				cost = cost + self:getDirectionChangeCost(exitIn, entry.at)
			end
			local reached, at = self:getReachedOn(nextSchematic, entry.reached)
			self:offerEntry(nextSchematic, nextExit, {cost = {total = cost}, explored = false, reached = reached, at = at, prev = entry, exitOut = exit, reverses = reverses or nil})
		end
	end
	-- The next waypoint may be left out, if the way cannot lead through it. If the one after it is on this schematic, it is reached here.
	if entry.reached < #self.waypoints then
		local reached, at = self:getReachedOn(schematic, entry.reached + 1)
		local skipEntry = {cost = {total = entry.cost.total + SKIP_COST}, explored = false, reached = reached, at = at or entry.at, prev = entry, skips = entry.reached + 1}
		self:offerEntry(schematic, exitIn, skipEntry)
	end
	-- This entry has been explored. That's it.
	entry.explored = true
end

---Returns the extra cost of a direction change of the train on a schematic it enters through the given exit (`nil` if it starts there),
---where it reaches the given waypoint, if any: higher where it does not stop, see `NO_STOP_DIRECTION_CHANGE_COST`.
---@private
---@param exitIn string? The exit the train enters the schematic through.
---@param at integer? The index of the waypoint the train reaches there.
---@return number
function MapPathfinder:getDirectionChangeCost(exitIn, at)
	if exitIn and at and not self.waypoints[at].stops then
		return NO_STOP_DIRECTION_CHANGE_COST
	end
	-- Only the train starting here or reaching a station of its timetable can do it: elsewhere, the routing information covers going forward only.
	return self.bidirectional and DIRECTION_CHANGE_COST or DIRECTION_CHANGE_COST_ONE_WAY
end

---Returns the exit of the target schematic out of the scenery (see `:setTargetExits()`) the train can leave through, having entered
---that schematic through the given exit, or starting there: the one with the lowest cost of them (see `:getWayCost()`), the first
---one given of equal ones, and whether the train changes its direction there to leave through it. Returns `nil` if it can leave through none of them.
---@private
---@param schematic Schematic The target schematic.
---@param exitIn string? The exit the train enters it through, or `nil` if it starts there.
---@param at integer? The index of the waypoint the train reaches on that schematic, if any.
---@return string?, boolean
function MapPathfinder:pickTargetExit(schematic, exitIn, at)
	local best, bestCost, bestReverses = nil, math.huge, false
	if self.targetExits then
		for i, exitOut in ipairs(self.targetExits) do
			local tile = schematic.index:getExit(exitOut)
			local passable, reverses = false, false
			if tile and isExitUsable(tile, schematic) then
				passable, reverses = self:canPassSchematic(schematic, exitIn, exitOut, at)
			end
			if passable then
				local cost = self:getWayCost(schematic, exitIn, exitOut, reverses) + (reverses and self:getDirectionChangeCost(exitIn, at) or 0)
				if cost < bestCost then
					best, bestCost, bestReverses = exitOut, cost, reverses
				end
			end
		end
	end
	return best, bestReverses
end

---Returns the cost of going through the given schematic between the given exits, to the next schematic or out of the scenery: the time
---the train needs for it (see `:getPassingTime()`), `OTHER_TRACKS_FACTOR` times longer if the exit leads to the tracks of the other kind
---(see `Tile:leadsToSuburbanTracks()`), with the extra cost of going on the track of the opposite direction (W24).
---@private
---@param schematic Schematic The schematic.
---@param exitIn string? The exit the train enters it through, or `nil` if it starts there.
---@param exitOut string The exit it leaves through.
---@param reverses boolean? Whether the train changes its direction there, see `:getPassingTime()`.
---@return number
function MapPathfinder:getWayCost(schematic, exitIn, exitOut, reverses)
	local tile = assert(schematic.index:getExit(exitOut))
	local time = self:getPassingTime(schematic, exitIn, exitOut, reverses)
	if tile:leadsToSuburbanTracks() ~= self.suburban then
		time = time * OTHER_TRACKS_FACTOR
	end
	if tile.targetW24 then
		time = time + OPPOSITE_TRACK_COST
	end
	return time
end

---Returns the next unexplored entry with the lowest cost, the one set first of equal ones.
---If there are no entries left to explore, returns `nil`.
---@private
---@return MapPathfinderEntry?
function MapPathfinder:getNextUnexploredEntry()
	return self.open:peek(MapPathfinder.isCurrentEntry, self)
end

---Returns whether the given entry is still the one of its schematic and exit, not replaced by a cheaper one, see `SearchQueue:peek()`.
---@private
---@param entry MapPathfinderEntry The entry.
---@return boolean
function MapPathfinder:isCurrentEntry(entry)
	return self:getEntry(assert(entry.schematic), entry.exitIn, entry.reached, entry.at) == entry
end

---Returns how many seconds the train needs to go through the given schematic between the given exits: each section of the way
---(see `RoutingInfo.speeds`) is as long as `SchematicIndex.getSectionLength()` says, and the train goes it at the speed limit of the section,
---or at its own maximum speed if that is lower. A way without such sections, e.g. on a line without block signals, counts as one
---section without a limit, so that no schematic is passed for free. The schematic the train starts on is passed for free,
---as its way there is not known, and so is the schematic it goes to. A way on which the train changes its direction counts as one section
---without a limit too, as the routing information covers going forward only.
---@private
---@param schematic Schematic The schematic.
---@param exitIn string? The exit the train enters the schematic through, or `nil` if it starts there.
---@param exitOut string The exit it leaves the schematic through.
---@param reverses boolean? Whether the train changes its direction there.
---@return number
function MapPathfinder:getPassingTime(schematic, exitIn, exitOut, reverses)
	if not exitIn then
		return 0
	end
	local speeds = not reverses and schematic.index:assertGetRoutingInfo(exitIn, exitOut).speeds or {}
	local km = SchematicIndex.getSectionLength(schematic.length, #speeds)
	local hours = 0
	for i, speed in ipairs(speeds) do
		hours = hours + km / math.min(speed, self.speed)
	end
	if #speeds == 0 then
		hours = km / self.speed
	end
	return hours * 3600
end

---Returns whether this MapPathfinder can pass through the specified schematic,
---and whether the train has to change its direction there to do so.
---A train which comes in through an exit changes its direction only where it reaches a waypoint (see `:setWaypoints()`), on a schematic
---where routes are set, see `:canReverseAt()`.
---@private
---@param schematic Schematic The schematic to pathfind through.
---@param exitIn string? The inbound exit of the schematic.
---@param exitOut string The outbound exit of the schematic.
---@param at integer? The index of the waypoint the train reaches there, if any.
---@return boolean, boolean
function MapPathfinder:canPassSchematic(schematic, exitIn, exitOut, at)
	if not exitIn then
		-- The train is starting here. If we know where it stands, it must be able to get to that exit.
		if schematic == self.start and self.startTile then
			local tileOut = schematic.index:getExit(exitOut)
			if not tileOut then
				return false, false
			end
			if schematic:doesPathExist({self.startTile, tileOut}, self.mode, self.startHead, false, self.electrified) then
				return true, false
			end
			-- If the direction of the train is known, the semaphores behind it are tried only now, and using them is a direction change.
			if self.startAllowReverse and schematic:doesPathExist({self.startTile, tileOut}, self.mode, self.startHead, true, self.electrified) then
				return true, self.startHead ~= nil
			end
			return false, false
		end
		return true, false
	end
	local tileIn = schematic.index:getExit(exitIn)
	local tileOut = schematic.index:getExit(exitOut)
	if not tileIn or not tileOut then
		-- Both tiles should exist. If they don't, abort.
		return false, false
	end
	local info = schematic.index:assertGetRoutingInfo(exitIn, exitOut)
	-- There must be a physical track between the two exits, and an electric train cannot go there without the overhead line.
	if exitIn ~= exitOut and info.traversable and (not self.electrified or info.electrified) then
		return true, false
	end
	-- Where the train reaches a station of its timetable, it may change its direction to go on.
	if at and schematic.index.hasControllableSemaphores and self:canReverseAt(schematic, self.waypoints[at], tileIn, tileOut) then
		return true, true
	end
	return false, false
end

---Returns whether the train, which enters the given schematic through the given exit tile and reaches the given waypoint there, can change
---its direction on a track of one of the stations of that waypoint to leave through the other given exit tile: it can get onto that track,
---and get from it to that exit. The direction of the train is not known on the way there, so each of these is checked in any direction.
---The results are kept for each index of a schematic, as they do not change while the tracks do not.
---@private
---@param schematic Schematic The schematic.
---@param waypoint MapWaypoint The waypoint.
---@param tileIn Tile The exit tile the train enters through.
---@param tileOut Tile The exit tile the train leaves through.
---@return boolean
function MapPathfinder:canReverseAt(schematic, waypoint, tileIn, tileOut)
	if not tileIn.trackID or not tileOut.trackID then
		return false
	end
	local key = string.format("%s|%s|%s|%s", table.concat(waypoint.names, "|"), tileIn.warpID, tileOut.warpID, tostring(self.electrified))
	local cache = reversalCache[schematic.index] or {}
	reversalCache[schematic.index] = cache
	if cache[key] == nil then
		cache[key] = false
		for i, name in ipairs(waypoint.names) do
			local station = schematic.index.stations[name]
			if station then
				for j, trackName in ipairs(Utils.tableGetSortedKeys(station.tracks)) do
					local tile = station.tracks[trackName]
					local canGetOn = not cache[key] and schematic:doesPathExist({tileIn, tile}, self.mode, nil, nil, self.electrified)
					if canGetOn and schematic:doesPathExist({tile, tileOut}, self.mode, nil, nil, self.electrified) then
						cache[key] = true
					end
				end
			end
		end
	end
	return cache[key]
end

---Returns the path which ends with the given entry, and remembers the waypoints it leaves out, see `:getSkippedWaypoints()`.
---Returns `nil` if the path cannot be traced back to the starting schematic (a cyclic chain of entries).
---@private
---@param entry MapPathfinderEntry The entry the path ends with.
---@return MapPath?
function MapPathfinder:getPath(entry)
	-- Work our way backwards. The entries made by leaving out a waypoint are on the same node as the one before them: the node goes on
	-- from the last of them (`last`), and has been entered through the first one (`first`), which tells the exit it has been entered from.
	---@type {first: MapPathfinderEntry, last: MapPathfinderEntry}[]
	local nodes = {}
	---@type table<MapPathfinderEntry, true>
	local visited = {}
	self.skipped = {}
	local sameAsNext = false
	local curEntry = entry
	while curEntry do
		-- Never loop forever, even if the entry chain is broken.
		if visited[curEntry] then
			_Log.write(string.format("Path tracing failed: %s(%s) visited twice!", tostring(curEntry.schematic and curEntry.schematic.shortcut), tostring(curEntry.exitIn)), Severity.ERROR)
			return
		end
		visited[curEntry] = true
		if sameAsNext then
			nodes[1].first = curEntry
		else
			table.insert(nodes, 1, {first = curEntry, last = curEntry})
		end
		if curEntry.skips then
			table.insert(self.skipped, 1, self.waypoints[curEntry.skips])
		end
		sameAsNext = curEntry.skips ~= nil
		curEntry = curEntry.prev
	end
	---@type MapPath
	local path = {}
	for i, node in ipairs(nodes) do
		local nextNode = nodes[i + 1]
		table.insert(path, {
			schematic = assert(node.last.schematic), exitIn = node.last.exitIn, exitOut = nextNode and nextNode.first.exitOut,
			reverses = nextNode and nextNode.first.reverses, waypoint = node.last.at and self.waypoints[node.last.at]
		})
	end
	-- A way out of the scenery leaves the target schematic through the exit picked, see `:pickTargetExit()`.
	if self.targetExitOut then
		path[#path].exitOut = self.targetExitOut
		path[#path].reverses = self.targetReverses or nil
	end
	return path
end

---Prints internal state of this Map Pathfinder for debugging purposes.
function MapPathfinder:examine()
	_Log.write(string.format("State of MapPathfinder from %s to %s:", self.start.shortcut, self.target.shortcut), Severity.DEBUG)
	_Log.write("- Schematics:", Severity.DEBUG)
	-- In the order the entries have been set, so that the log is the same each time.
	local list = {}
	for schematic, entries in pairs(self.schematics) do
		for key, entry in pairs(entries) do
			table.insert(list, {schematic = schematic, exitIn = entry.exitIn, entry = entry})
		end
	end
	table.sort(list, function(a, b) return a.entry.order < b.entry.order end)
	for i, item in ipairs(list) do
		local entry = item.entry
		local prev = entry.prev
		local prevText = prev and string.format("%s(%s)", tostring(prev.schematic and prev.schematic.shortcut), tostring(prev.exitIn)) or "none"
		_Log.write(string.format("  - %s(%s) -> cost: %s, reached: %d, explored: %s, prev: %s", item.schematic.shortcut, tostring(item.exitIn), entry.cost.total, entry.reached, entry.explored, prevText), Severity.DEBUG)
	end
end

return MapPathfinder