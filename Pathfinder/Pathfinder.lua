local Class = require("lua.core.class")
local Heap = require("lua.core.Heap")
local TrackFollower = require("lua.core.Pathfinder.TrackFollower")
local Itinerary = require("lua.core.Pathfinder.Itinerary")
local Route = require("lua.core.Pathfinder.Route")
local Severity = require("lua.core.Utils.LogSeverity")
local PathMode = require("lua.core.Enums.PathMode")
local SemaphoreType = require("lua.core.Enums.SemaphoreType")
local Speed = require("lua.core.Enums.Speed")

---@class Pathfinder : Class
---@overload fun(start: Tile, target: Tile): Pathfinder
local Pathfinder = Class:derive("Pathfinder")

---Returns whether the first entry is explored before the second one: it costs less, or the same and has been set earlier.
---@param a PathfinderEntry The first entry.
---@param b PathfinderEntry The second entry.
---@return boolean
function Pathfinder.isEntryBefore(a, b)
    if a.cost.total ~= b.cost.total then
        return a.cost.total < b.cost.total
    end
    return a.order < b.order
end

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
    -- `order` is the number of the entry in the order the entries have been set. Of the entries with the same cost, the one set first
    -- is explored first, so that the search does not depend on the order in which `pairs()` goes through the tiles, which changes from run to run.
    -- `tile` is the tile of the entry, so that the entry can be found again when it comes out of `open`.
    -- `w24` tells whether the last semaphore passed, whose signal the tile is under, can show the W24 sign (see `Tile.semaphoreNoW24`):
    -- a tile which makes the semaphore show it (`Tile.targetW24`) can be entered only then.
    ---@alias PathfinderEntry {cost: {base: number, heuristic: number, total: number}, explored: boolean, speed: integer, w24: boolean, dirFrom: integer, prevDirFrom: integer?, order: integer?, tile: Tile?}
    ---@type table<Tile, table<integer, PathfinderEntry>>
    self.tiles = {}
    ---@type integer?
    self.targetDirFrom = nil -- Stores the direction the target tile has been entered from after pathfinding is complete.
    ---The number of entries set so far, see `PathfinderEntry.order`.
    self.entryCount = 0
    ---The entries to be explored, the next one on the top (see `Pathfinder.isEntryBefore()`).
    ---An entry replaced by a cheaper one for its tile and direction, or explored already, stays there and is skipped when it comes out.
    ---@type Heap<PathfinderEntry>
    self.open = Heap(Pathfinder.isEntryBefore)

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
    self.entryCount = self.entryCount + 1
    entry.order = self.entryCount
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
        if not bestEntry or Pathfinder.isEntryBefore(entry, bestEntry) then
            bestDirFrom, bestEntry = dirFrom, entry
        end
    end
    return bestDirFrom
end

---Creates the initial possibility starting from this Pathfinder's first tile.
---@private
function Pathfinder:createInitialPossibility()
    assert(_Utils.tableIsEmpty(self.tiles), "Attempted to create initial possibilities for a non-empty pathfinder!")
    local dir = assert(self.start:getSemaphoreDirection() or self.start:getWarpExitDirection(), string.format("First tile %s must be a semaphore or an exit! (if you're reading this that means it isn't lol)", self.start:getLocation()))
    local dirFrom = _Dir.invertDir(dir)
    self:setEntry(self.start, dirFrom, {cost = {base = 0, heuristic = self:getHeuristic(self.start), total = self:getHeuristic(self.start)}, explored = false, speed = math.huge, w24 = not self.start.semaphoreNoW24, dirFrom = dirFrom})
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
        local nextDirFrom = _Dir.invertDir(direction)
        local existingEntry = self:getEntry(nextTile, nextDirFrom)
        -- A semaphore of this direction starts the part of the route under its signal.
        local boundary = nextTile and nextTile:isSemaphore() and nextTile:getSemaphoreDirection() == direction and (self.mode == PathMode.SHUNT or nextTile.semaphoreType ~= SemaphoreType.TM)
        local w24 = entry.w24
        if nextTile and boundary then
            w24 = not nextTile.semaphoreNoW24
        end
        -- Explored entries are final. Reopening one would change the parent of an entry which may already have descendants,
        -- and that can create a cycle in the chain which `:getPath()` follows.
        -- A tile which needs the W24 sign is not entered under the signal of a semaphore which has none.
        if nextTile and not (existingEntry and existingEntry.explored) and (w24 or not nextTile.targetW24) and self:canEnterTile(nextTile, tile) then
            -- Check the maximum speed for the PREVIOUS tile, as we don't know where we'll go from the tile we are stepping on.
            -- A speed restriction stays in force until the next semaphore.
            local speed = math.min(entry.speed, tile:getSpeedForDirections(dirFrom, direction))
            if speed < entry.speed then
                _Log.write(string.format("Tile %s reduces speed from %s to %s", tile:getLocation(), entry.speed, speed))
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
    -- Drop the entries which have been explored or replaced by cheaper ones from the top.
    while true do
        local entry = self.open:peek()
        if not entry then
            return nil, nil
        end
        if not entry.explored and self:getEntry(entry.tile, entry.dirFrom) == entry then
            return entry.tile, entry.dirFrom
        end
        self.open:pop()
    end
end

---Returns whether this Pathfinder can enter the specified tile.
---@private
---@param tile Tile The tile to be entered.
---@param prevTile Tile? The previous tile that this tile is entered from.
---@return boolean
function Pathfinder:canEnterTile(tile, prevTile)
    if tile:isEmpty() then
        -- We've reached a desert.
        _Log.write(string.format("At %s: Empty tile!", tile:getLocation()))
        return false
    end
    if not self.ignoreOccupied then
        if self.mode == PathMode.TRAIN and tile:isTrackClear() == false then
            -- The track is for sure occupied when in train mode.
            _Log.write(string.format("At %s: Track occupied!", tile:getLocation()))
            return false
        elseif self.mode == PathMode.SHUNT and tile:isTrackClear() and prevTile and prevTile ~= self.start and prevTile:isTrackClear() == false then
            -- We went past the occupied segment when shunting. Unfortunately current technology doesn't permit us to jump over a train...
            -- A shunting route may end on an occupied track (e.g. to couple to cars), but not go through it.
            -- The semaphore the route starts on is skipped, as its tile may belong to the track the vehicle is on.
            _Log.write(string.format("At %s: Went past a train in shunting mode!", tile:getLocation()))
            return false
        end
        -- A forced switch ("rozprucie") cannot be passed until it is unforced. Like the occupancy, this is temporary,
        -- so it is checked only when dispatching, and not when planning or indexing (which ignore the occupancy).
        if tile:isSwitchForced() then
            _Log.write(string.format("At %s: Switch forced!", tile:getLocation()))
            return false
        end
    end
    if not tile:isPathModeAllowed(self.mode) then
        -- The track is not allowing this dispatching mode (i.e. forbids shunting or trains)
        _Log.write(string.format("At %s: Mode forbidden!", tile:getLocation()))
        return false
    end
    if self.electrified and not tile.electrified then
        -- The track is not electrified while pathfinding for an electric train.
        _Log.write(string.format("At %s: Not electrified!", tile:getLocation()))
        return false
    end
    return true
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
    if not self:getEntry(tile, dirFrom) then
        return
    end
    ---@cast dirFrom integer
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
        table.insert(path, 1, {tile = curTile, dir1 = curDirFrom, dir2 = path[1] and _Dir.invertDir(path[1].dir1)})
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
    local follower = TrackFollower(path[#path].tile, _Dir.invertDir(path[#path].dir1))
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
        local boundary = node.tile:isSemaphore() and node.tile:getSemaphoreDirection() == node.dir2 and (self.mode == PathMode.SHUNT or node.tile.semaphoreType ~= SemaphoreType.TM)
        -- If we are at the end of an itinerary, the previous itinerary gets its next semaphore assigned.
        if (boundary or i == #path) and i > 1 then
            itineraries[#itineraries]:setNext(not node.tile.semaphoreOwnShield and node.tile.semaphoreID or Pathfinder.getSpeedAtEnd(node.tile))
        end
        -- Make a new itinerary if we have crossed an itinerary boundary (a semaphore).
        if boundary and i < #path then
            table.insert(itineraries, Itinerary())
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
                _Log.write(string.format("WARNING: Tile at %s does not have a switch ID - switch skipped!", node.tile:getLocation()))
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
                itinerary:setSpeed(node.tile.semaphoreAllowTrain and math.huge or Speed.SZ)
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