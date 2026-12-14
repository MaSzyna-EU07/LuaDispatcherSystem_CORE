local Class = require("lua.core.class")
local SearchQueue = require("lua.core.Pathfinder.SearchQueue")
local TrackFollower = require("lua.core.Pathfinder.TrackFollower")
local Itinerary = require("lua.core.Pathfinder.Itinerary")
local Route = require("lua.core.Pathfinder.Route")
local Severity = require("lua.core.Utils.LogSeverity")
local PathMode = require("lua.core.Enums.PathMode")
local SemaphoreType = require("lua.core.Enums.SemaphoreType")
local Speed = require("lua.core.Enums.Speed")
local Utils = require("lua.core.utils")
local TrackHold = require("lua.core.TrackHold")
local DirUtils = require("lua.core.Utils.DirUtils")
local TrackHoldReason = require("lua.core.Enums.TrackHoldReason")

---@class Pathfinder : Class
---@overload fun(start: Tile, target: Tile): Pathfinder
local Pathfinder = Class:derive("Pathfinder")

---Creates a new Pathfinder.
---@param start Tile The starting tile.
---@param target Tile The tile to target.
function Pathfinder:new(start, target)
	self.start = start
	self.target = target
	self.speed = 160
	self.mode = PathMode.TRAIN
	self.electrified = false
	self.ignoreOccupied = false
	---Whether the route is for the substitute signal (Sz) lit by hand, see `:setSubstitute()`.
	self.substitute = false
	---The key of the one the route is for (see `TrackHold.getKey()`), so that it keeps off the tracks held for others, or `nil` for a route set
	---by the dispatcher by hand, which may go anywhere.
	---@type string?
	self.holder = nil

	-- Each entry in this table is an exploration possibility.
	--
	-- The entries are keyed per tile AND THEN per the direction that tile has been entered from (`dirFrom`), because the same tile
	-- can be passed in different directions (for example, a crossing or a loop) and each of them leads to different tiles.
	--
	-- `prevDirFrom` is the `dirFrom` of the entry on the previous tile (the neighbor in the `dirFrom` direction), used for tracing the route back at the end.
	-- It is `nil` only for the starting entry.
	--
	-- Total cost is calculated like this: `total = base + heuristic`.
	-- `base` is the sum of the costs of all steps taken so far, each multiplied by the speed penalty for that step.
	-- Every step costs more than zero, so `base` strictly increases along any path.
	--
	-- `order` is the number of the entry in the order the entries have been set, see `SearchQueue`.
	-- `tile` is the tile of the entry, so that the entry can be found again when it comes out of `open`.
	-- `w24` tells whether the last semaphore passed, whose signal the tile is under, can show the W24 sign (see `Tile.semaphoreNoW24`):
	-- a tile which makes the semaphore show it (`Tile.targetW24`) can be entered only then.
	-- `beyond` tells whether the path has gone past a semaphore after the first one, so that the tile is not under the signal of the first one
	-- (see `:setSubstitute()`).
	---@alias PathfinderEntry {cost: {base: number, heuristic: number, total: number}, explored: boolean, speed: integer, w24: boolean, beyond: boolean, dirFrom: integer, prevDirFrom: integer?, order: integer?, tile: Tile?}
	---@type table<Tile, table<integer, PathfinderEntry>>
	self.tiles = {}
	---@type integer?
	self.targetDirFrom = nil -- Stores the direction the target tile has been entered from after pathfinding is complete.
	---The entries to be explored. An entry replaced by a cheaper one for its tile and direction, or explored already, is skipped.
	self.open = SearchQueue()

	self:createInitialPossibility()
end

---Sets the dispatching mode for this Pathfinder. This affects the possible paths and the displayed signal.
---@param mode PathMode The mode to be set.
function Pathfinder:setMode(mode)
	self.mode = mode
end

---Sets whether this Pathfinder is for an electric train. If so, it will not pathfind through non-electrified tiles.
---@param electrified boolean The electrification mode to be set.
function Pathfinder:setElectrified(electrified)
	self.electrified = electrified
end

---Sets whether this Pathfinder should ignore the current track state (occupation or reservation).
---Useful if you want to find itineraries now and store them for later or partially dispatch a train.
---@param ignoreOccupied boolean Whether the occupancy should be ignored.
function Pathfinder:setIgnoreOccupied(ignoreOccupied)
	self.ignoreOccupied = ignoreOccupied
end

---Sets whether the route is for the substitute signal (Sz) the dispatcher lights by hand on the first semaphore: under its signal,
---the path may go over occupied tracks and forced switches ("rozprucie"), but a forced switch, or one whose track is occupied, is gone over
---only as it lies, as it cannot be thrown. The tracks held for others are kept off, and so are the reserved ones (see `Itinerary.substitute`).
---Past the next semaphore, the path is found as for any route. The first itinerary shows Sz (see `:getItineraries()`).
---@param substitute boolean Whether the route is for Sz.
function Pathfinder:setSubstitute(substitute)
	self.substitute = substitute
end

---Sets who the route is for, so that it keeps off the tracks the dispatcher holds for others (see `TrackHold`), unless the track state
---is ignored (see `:setIgnoreOccupied()`).
---@param holder string? The key of the holder, see `TrackHold.getKey()`, or `nil` for a route set by hand.
function Pathfinder:setHolder(holder)
	self.holder = holder
end

---Returns a pathfinder entry for the specified combination of tile and the direction it has been entered from, or `nil` if it is not there.
---@private
---@param tile Tile? The tile to be searched for.
---@param dirFrom integer? The direction the tile has been entered from.
---@return PathfinderEntry?
function Pathfinder:getEntry(tile, dirFrom)
	return tile and dirFrom and self.tiles[tile] and self.tiles[tile][dirFrom]
end

---Sets a pathfinder entry for the specified combination of tile and the direction it has been entered from.
---@private
---@param tile Tile The tile to be used.
---@param dirFrom integer The direction the tile has been entered from.
---@param entry PathfinderEntry The pathfinder entry to be saved.
function Pathfinder:setEntry(tile, dirFrom, entry)
	entry.tile, entry.dirFrom = tile, dirFrom
	self.tiles[tile] = self.tiles[tile] or {}
	self.tiles[tile][dirFrom] = entry
	self.open:push(entry)
end



---Returns the direction the specified tile has been entered from with the lowest total cost so far, or `nil` if this tile has not been reached at all.
---@private
---@param tile Tile The tile to be checked.
---@return integer?
function Pathfinder:getBestDirFrom(tile)
	local bestDirFrom, bestEntry = nil, nil
	for dirFrom, entry in pairs(self.tiles[tile] or {}) do
		if not bestEntry or SearchQueue.isBefore(entry, bestEntry) then
			bestDirFrom, bestEntry = dirFrom, entry
		end
	end
	return bestDirFrom
end

---Creates the initial possibility starting from this Pathfinder's first tile.
---@private
function Pathfinder:createInitialPossibility()
	assert(Utils.tableIsEmpty(self.tiles), "Attempted to create initial possibilities for a non-empty pathfinder!")
	local dir = assert(self.start:getSemaphoreDirection() or self.start:getWarpExitDirection(), string.format("First tile %s must be a semaphore or an exit! (if you're reading this that means it isn't lol)", self.start:getLocation()))
	local dirFrom = DirUtils.invertDir(dir)
	self:setEntry(self.start, dirFrom, {cost = {base = 0, heuristic = self:getHeuristic(self.start), total = self:getHeuristic(self.start)}, explored = false, speed = math.huge, w24 = not self.start.semaphoreNoW24, beyond = false, dirFrom = dirFrom})
end

---Does a single step of the pathfinding procedure.
---Returns `true` if we've found the target tile (this also sets the `targetDirFrom` field), `false` if there are no tiles left to explore, and `nil` if the pathfinder should keep going.
---@return boolean?
function Pathfinder:findPathStep()
	-- Find the unexplored tile with the lowest cost and explore it.
	local tile, dirFrom = self:getNextUnexploredTile()
	if not tile or not dirFrom then
		return false
	end
	self:exploreTile(tile, dirFrom)
	if tile == self.target then
		self.targetDirFrom = dirFrom
		return true
	end
end

---Finds the best path considering the constraints.
---Returns the path if it has been found, `nil` otherwise.
---Throws an error after 100,000 iterations, which means there's a very possible infinite loop.
---@return Path?
function Pathfinder:findPath()
	local n = 0
	while true do
		local result = self:findPathStep()
		if result == false then
			_Log.write(string.format("Path from %s to %s not found!", self.start:getLocation(), self.target:getLocation()), Severity.FAIL)
			return
		elseif result == true then
			_Log.write(string.format("Path from %s to %s found!", self.start:getLocation(), self.target:getLocation()), Severity.SUCCESS)
			break
		end
		-- Infinite loop check
		n = n + 1
		assert(n < 100000, "Pathfinder took too long!!!")
	end

	-- If we've got here, we've found the path !!
	local path = assert(self:getPath(self.target, self.targetDirFrom), "Could not trace the found path back to the starting tile!")
	--_Log.write("Path found:", Severity.SUCCESS)
	for i, node in ipairs(path) do
		--_Log.write(string.format("    %s: pos=%s,%s dirs=%s,%s", i, node.tile.x, node.tile.y, node.dir1, node.dir2), Severity.SUCCESS)
	end
	return path
end

---Explores the possibilities for the specified tile entered from the specified direction and registers new entries if anything new is found.
---If this combination is not in the tile list or is marked as already explored, returns without doing anything.
---@param tile Tile The tile to be explored.
---@param dirFrom integer The direction the tile has been entered from.
function Pathfinder:exploreTile(tile, dirFrom)
	local entry = self:getEntry(tile, dirFrom)
	if not entry or entry.explored then
		return
	end
	-- Get all directions we can go towards
	local directions = tile:getPossibleTrackDirections(dirFrom)
	for i, direction in ipairs(directions) do
		local nextTile = tile:getNeighbor(direction)
		local nextDirFrom = DirUtils.invertDir(direction)
		local existingEntry = self:getEntry(nextTile, nextDirFrom)
		local boundary = nextTile and self:isBoundary(nextTile, direction)
		local w24 = entry.w24
		if nextTile and boundary then
			w24 = not nextTile.semaphoreNoW24
		end
		-- Under the substitute signal of the first semaphore, the occupied tracks and the forced switches are gone over, see `:setSubstitute()`.
		local beyond = entry.beyond or (boundary and true or false)
		local relaxed = self.substitute and not beyond
		-- Explored entries are final. Reopening one would change the parent of an entry which may already have descendants,
		-- and that can create a cycle in the chain which `:getPath()` follows.
		-- A tile which needs the W24 sign is not entered under the signal of a semaphore which has none.
		if nextTile and not (existingEntry and existingEntry.explored) and nextTile:isTargetForW24(w24) and self:canEnterTile(nextTile, tile, relaxed)
			and (not self.substitute or entry.beyond or self:keepsSwitches(tile, dirFrom, direction)) then
			-- Check the maximum speed for the PREVIOUS tile, as we don't know where we'll go from the tile we are stepping on.
			-- A speed restriction stays in force until the next semaphore.
			local speed = math.min(entry.speed, tile:getSpeedForDirections(dirFrom, direction))
			if speed < entry.speed then
				_Log.write(string.format("Tile %s reduces speed from %s to %s", tile:getLocation(), entry.speed, speed), Severity.DEBUG)
			end
			-- Calculate the cost of this step: a switch, also a double one, costs more than a plain track.
			local stepCost = nextTile:isSwitch() and 4 or 1
			-- Penalize slow steps: the cost is multiplied by how many times slower than the train's maximum speed this step is.
			stepCost = stepCost * math.max(self.speed / speed, 1)
			-- For each neighbor tile that exists, make a new entry to fill stuff into.
			local nextEntry = {
				cost = {base = entry.cost.base + stepCost, heuristic = self:getHeuristic(nextTile), total = nil},
				explored = false,
				speed = speed,
				w24 = w24,
				beyond = beyond,
				dirFrom = nextDirFrom,
				prevDirFrom = dirFrom
			}
			-- Also check if we will reset the maximum speed on this tile, if it's a new semaphore tile.
			if boundary then
				nextEntry.speed = math.huge
			end
			-- Calculate the total cost.
			nextEntry.cost.total = nextEntry.cost.base + nextEntry.cost.heuristic
			-- Check if we've already been on that tile.
			-- In such case, only consider the less costly option. In other words, if we've just discovered a less optimal option, discard it.
			if not existingEntry or nextEntry.cost.total < existingEntry.cost.total then
				self:setEntry(nextTile, nextDirFrom, nextEntry)
			end
		end
	end
	-- This entry has been explored. That's it.
	entry.explored = true
end

---Returns the heuristic cost for the specified tile for this pathfinder.
---@private
---@param tile Tile The tile for which to calculate the heuristic.
---@return number
function Pathfinder:getHeuristic(tile)
	local dx, dy = math.abs(self.target.x - tile.x), math.abs(self.target.y - tile.y)
	return math.sqrt(dx * dx + dy * dy) * 2
end

---Returns the next unexplored pair (tile, the direction it has been entered from) with the lowest cost, the one set first of equal ones.
---If there are no entries to explore left, returns `nil, nil`.
---The pair stays unexplored, so calling this again before `:exploreTile()` returns the same pair again.
---@return Tile?, integer?
function Pathfinder:getNextUnexploredTile()
	local entry = self.open:peek(Pathfinder.isCurrentEntry, self)
	if not entry then
		return nil, nil
	end
	return entry.tile, entry.dirFrom
end

---Returns whether the given entry is still the one of its tile and direction, not replaced by a cheaper one, see `SearchQueue:peek()`.
---@private
---@param entry PathfinderEntry The entry.
---@return boolean
function Pathfinder:isCurrentEntry(entry)
	return self:getEntry(entry.tile, entry.dirFrom) == entry
end

---Returns whether the given switch tile, gone through from the first given direction to the second one, keeps its switches as they lie,
---if they cannot be thrown: a forced switch ("rozprucie"), or one whose track is occupied (see `:setSubstitute()`). Any other tile does.
---@private
---@param tile Tile The tile.
---@param dirFrom integer The direction the tile is entered from.
---@param direction integer The direction the tile is left in.
---@return boolean
function Pathfinder:keepsSwitches(tile, dirFrom, direction)
	if not tile:isSwitch() or not (tile:isSwitchForced() or tile:isTrackOccupied()) then
		return true
	end
	for suffix, state in pairs(tile:getSwitchStatesForDirections(dirFrom, direction)) do
		local switch = tile.switchID and _Obj:getSwitch(tile.switchID .. suffix)
		if switch and switch.state ~= state then
			_Log.write(string.format("At %s: Switch cannot be thrown!", tile:getLocation()), Severity.DEBUG)
			return false
		end
	end
	return true
end

---Returns whether this Pathfinder can enter the specified tile.
---@private
---@param tile Tile The tile to be entered.
---@param prevTile Tile? The previous tile that this tile is entered from.
---@param relaxed boolean? Whether the tile is under the substitute signal lit by hand, so that it may be occupied, or a forced switch,
---see `:setSubstitute()`.
---@return boolean
function Pathfinder:canEnterTile(tile, prevTile, relaxed)
	if tile:isEmpty() then
		-- We've reached a desert.
		_Log.write(string.format("At %s: Empty tile!", tile:getLocation()), Severity.DEBUG)
		return false
	end
	if not self.ignoreOccupied then
		if relaxed then
			-- Under the substitute signal lit by hand, only a reserved track is kept off, see `:setSubstitute()`.
			if tile:isTrackReserved() then
				_Log.write(string.format("At %s: Track reserved!", tile:getLocation()), Severity.DEBUG)
				return false
			end
		elseif self.mode == PathMode.TRAIN and tile:isTrackClear() == false then
			-- The track is for sure occupied when in train mode.
			_Log.write(string.format("At %s: Track occupied!", tile:getLocation()), Severity.DEBUG)
			return false
		elseif self.mode == PathMode.SHUNT and tile:isTrackClear() and prevTile and prevTile ~= self.start and prevTile:isTrackClear() == false then
			-- We went past the occupied segment when shunting. Unfortunately current technology doesn't permit us to jump over a train...
			-- A shunting route may end on an occupied track (e.g. to couple to cars), but not go through it.
			-- The semaphore the route starts on is skipped, as its tile may belong to the track the vehicle is on.
			_Log.write(string.format("At %s: Went past a train in shunting mode!", tile:getLocation()), Severity.DEBUG)
			return false
		end
		-- A track the dispatcher holds for another move is taken, both to go over and to stop on. A route set by hand may take it,
		-- unless it is held for the way past a substitute signal, which is a route without a reservation (see `Itinerary:getProblems()`).
		local hold = tile:getTrackHold()
		if TrackHold.isOthers(hold, self.holder) and (self.holder or assert(hold).reason == TrackHoldReason.SUBSTITUTE) then
			_Log.write(string.format("At %s: Track held for another move!", tile:getLocation()), Severity.DEBUG)
			return false
		end
		-- A forced switch ("rozprucie") cannot be passed until it is unforced. Like the occupancy, this is temporary,
		-- so it is checked only when dispatching, and not when planning or indexing (which ignore the occupancy).
		if tile:isSwitchForced() and not relaxed then
			_Log.write(string.format("At %s: Switch forced!", tile:getLocation()), Severity.DEBUG)
			return false
		end
	end
	if not tile:isPathModeAllowed(self.mode) then
		-- The track is not allowing this dispatching mode (i.e. forbids shunting or trains)
		_Log.write(string.format("At %s: Mode forbidden!", tile:getLocation()), Severity.DEBUG)
		return false
	end
	if self.electrified and not tile.electrified then
		-- The track is not electrified while pathfinding for an electric train.
		_Log.write(string.format("At %s: Not electrified!", tile:getLocation()), Severity.DEBUG)
		return false
	end
	return true
end

---Returns whether the given tile, gone through in the given direction, starts the part of the route under the signal of its semaphore,
---i.e. ends an itinerary: a semaphore of that direction, but not a shunting one (Tm) for a train, as a train does not keep to it.
---@param tile Tile The tile.
---@param direction integer The direction the tile is left in.
---@return boolean
function Pathfinder:isBoundary(tile, direction)
	return tile:isSemaphore() and tile:getSemaphoreDirection() == direction and (self.mode == PathMode.SHUNT or tile.semaphoreType ~= SemaphoreType.TM)
end

---Returns the already calculated path to the following tile entered from the specified direction.
---If the direction is not specified, the cheapest way of reaching that tile found so far is used.
---Returns `nil` if the specified tile hasn't been explored and as such found a way to,
---or if the path cannot be traced back to the starting tile (a broken or cyclic chain of entries).
---@param tile Tile The tile to be calculated from.
---@param dirFrom integer? The direction the tile has been entered from.
---@return Path?
function Pathfinder:getPath(tile, dirFrom)
	dirFrom = dirFrom or self:getBestDirFrom(tile)
	if not dirFrom or not self:getEntry(tile, dirFrom) then
		return
	end
	-- Work our way backwards.
	---@type Path
	local path = {}
	---@type table<PathfinderEntry, true>
	local visited = {}
	local curTile, curDirFrom = tile, dirFrom
	while true do
		local entry = self:getEntry(curTile, curDirFrom)
		if not entry then
			_Log.write(string.format("Path tracing failed: tile %s entered from direction %s has not been reached by the pathfinder!", curTile:getLocation(), curDirFrom), Severity.ERROR)
			return
		end
		-- Never loop forever, even if the entry chain is broken.
		if visited[entry] then
			_Log.write(string.format("Path tracing failed: tile %s entered from direction %s visited twice!", curTile:getLocation(), curDirFrom), Severity.ERROR)
			return
		end
		visited[entry] = true
		table.insert(path, 1, {tile = curTile, dir1 = curDirFrom, dir2 = path[1] and DirUtils.invertDir(path[1].dir1)})
		-- Only the starting entry has no previous entry. The path can pass through the starting tile again in a different direction.
		if not entry.prevDirFrom then
			break
		end
		local prevTile = curTile:getNeighbor(curDirFrom)
		if not prevTile then
			_Log.write(string.format("Path tracing failed: tile %s has no neighbor in direction %s!", curTile:getLocation(), curDirFrom), Severity.ERROR)
			return
		end
		curTile, curDirFrom = prevTile, entry.prevDirFrom
	end
	return path
end

---Extends the specified path to the next semaphore.
---@param path Path The path to be extended.
function Pathfinder:extendPath(path)
	local follower = TrackFollower(path[#path].tile, DirUtils.invertDir(path[#path].dir1))
	follower:setPathRecording(true)
	follower:stepUntil(function(tile) return tile ~= self.start and tile:isSemaphore() and (tile:getSemaphoreDirection() == follower.direction or (self.mode == PathMode.SHUNT and not tile.semaphoreAllowShunt and tile:getSemaphoreDirection() ~= follower.direction)) end)
	-- Add the traversed tiles to the path.
	for i, node in ipairs(follower:getPath()) do
		--_Log.write(string.format("%s : %s,%s", node.tile:getLocation(), node.dir1 or "-", node.dir2 or "-"))
		if i == 1 then
			path[#path].dir2 = node.dir2
		else
			table.insert(path, node)
		end
	end
end

---Returns the speed announced by the signal of a route which ends on the given tile, not on a semaphore: a stop in front of a buffer,
---the speed behind an end of the scenery (see `Tile.sceneryEndSpeed`), or no limit otherwise.
---@param tile Tile The last tile of the route.
---@return number
function Pathfinder.getSpeedAtEnd(tile)
	if tile:isBuffer() then
		return 0
	end
	if tile:isSceneryEnd() then
		return tile.sceneryEndSpeed
	end
	return math.huge
end

---Generates a list of itineraries based on the specified path.
---The path should be extended with `:extendPath()` first.
---@param path Path The path that will be turned into itineraries.
---@return Itinerary[]
function Pathfinder:getItineraries(path)
	---@type Itinerary[]
	local itineraries = {}
	-- Whether the semaphore of the current itinerary has no W24 sign.
	local itinerarySemaphoreNoW24 = false
	-- Iterate through all tiles.
	for i, node in ipairs(path) do
		local boundary = node.dir2 ~= nil and self:isBoundary(node.tile, node.dir2)
		-- If we are at the end of an itinerary, the previous itinerary gets its next semaphore assigned: the semaphore on the last tile
		-- only if it faces the train. A shunting move also ends in front of the back of a semaphore which does not let it on
		-- (see `:extendPath()`): it stops there, and that semaphore leads the other way, e.g. an entrance one, whose previous one is on the line.
		if (boundary or i == #path) and i > 1 then
			local facing = boundary or (node.dir1 ~= nil and node.tile:isSemaphore() and node.tile:getSemaphoreDirection() == DirUtils.invertDir(node.dir1))
			if node.tile:isSemaphore() and not facing then
				itineraries[#itineraries]:setNext(0)
			else
				itineraries[#itineraries]:setNext(not node.tile.semaphoreOwnShield and node.tile.semaphoreID or Pathfinder.getSpeedAtEnd(node.tile))
			end
		end
		-- Make a new itinerary if we have crossed an itinerary boundary (a semaphore).
		if boundary and i < #path then
			local itinerary = Itinerary()
			itinerary.holder = self.holder
			-- The first itinerary of a route for the substitute signal lit by hand shows it, see `:setSubstitute()`.
			itinerary.substitute = self.substitute and #itineraries == 0
			table.insert(itineraries, itinerary)
			itinerarySemaphoreNoW24 = node.tile.semaphoreNoW24
		end
		local itinerary = assert(itineraries[#itineraries], "First tile is not a valid tile for an itinerary! Must be a semaphore!")
		-- Determine which tracks should be reserved.
		if i < #path then
			local track = node.tile.trackID
			if track then
				itinerary:addTrack(track, node.tile)
			end
		end
		-- Check if we have to consider a switch state on this tile.
		local switchStates = node.tile:getSwitchStatesForDirections(node.dir1, node.dir2)
		for suffix, state in pairs(switchStates) do
			if node.tile.switchID then
				itinerary:addSwitch(node.tile.switchID .. suffix, state, node.tile.trackID, node.tile)
			else
				_Log.write(string.format("Tile at %s does not have a switch ID, the switch is skipped", node.tile:getLocation()), Severity.WARNING)
			end
		end
		-- Check if we are going through a W24 tile, which the semaphore shows if it can: the path extended past the target may lead
		-- to one under the signal of a semaphore which cannot, see `PathfinderEntry.w24`.
		if node.tile.targetW24 and not itinerarySemaphoreNoW24 then
			itinerary:setW24(true)
		end
		-- The train shows the Pc2 signal on the track of the opposite direction also where the semaphore cannot show the W24 sign.
		if node.tile.targetW24 then
			itinerary:setPc2(true)
		end
		-- Check if we are leaving the schematic through an exit point, which tells the tracks for the W26 sign.
		if node.tile.warpID and node.tile:isExitPoint() then
			itinerary:setW26(node.tile:leadsToSuburbanTracks())
		end
		-- First tile determines the semaphore.
		if boundary then
			itinerary:setSemaphore(assert(node.tile.semaphoreID, "Missing semaphore on starting tile!"), node.tile)
			if self.mode == PathMode.TRAIN then
				itinerary:setSpeed((node.tile.semaphoreAllowTrain and not itinerary.substitute) and math.huge or Speed.SZ)
			elseif self.mode == PathMode.SHUNT then
				itinerary:setSpeed(Speed.MS2)
			end
		end
		-- Decrease the speed if necessary.
		itinerary:decreaseSpeed(node.tile:getSpeedForDirections(node.dir1, node.dir2))
	end
	return itineraries
end

---Combines `:findPath()`, `:extendPath()` and `:getItineraries()` into one function, and returns the route found.
---Returns `nil` if the pathfinding fails.
---@return Route?
function Pathfinder:findRoute()
	local path = self:findPath()
	if not path then
		return
	end
	self:extendPath(path)
	return Route(self:getItineraries(path))
end

return Pathfinder