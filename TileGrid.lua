local Class = require("lua.core.class")
local Tile = require("lua.core.Tile")
local Utils = require("lua.core.utils")
local Pathfinder = require("lua.core.Pathfinder.Pathfinder")
local TrackFollower = require("lua.core.Pathfinder.TrackFollower")
local Severity = require("lua.core.Utils.LogSeverity")
local PathMode = require("lua.core.Enums.PathMode")
local SemaphoreType = require("lua.core.Enums.SemaphoreType")

---Returns the locations of the given tiles as they are written in the log, e.g. `ST(1, 2), ST(3, 2)`, or `none` if there are none.
---@param tiles Tile[] The tiles.
---@return string
local function tileList(tiles)
	local locations = {}
	for i, tile in ipairs(tiles) do
		locations[i] = tile:getLocation()
	end
	return #locations > 0 and table.concat(locations, ", ") or "none"
end

---A grid of tiles, which a schematic is made of: `Schematic` derives from it. Once the grid has been indexed (see `SchematicIndex`),
---the paths on it are found by its functions, on both sides.
---The tiles are kept column by column (`tiles[x][y]`), both coordinates counted from 1. A side which derives from it provides
---`findSchematic()` and `getExitTile()`, through which the shared `Tile` code resolves the warps.
---@class TileGrid : Class
---@overload fun(shortcut: string?): TileGrid
local TileGrid = Class:derive("TileGrid")

---Creates a new grid of the default size, with no tiles yet (see `:fill()` and `:deserialize()`).
---@param shortcut string? The shortcut of the schematic.
function TileGrid:new(shortcut)
	self.name = ""
	self.shortcut = shortcut
	self.w, self.h = 25, 10
	---The length of the line drawn on this schematic in kilometers, if it is given, e.g. for a line schematic with fewer block sections drawn
	---than there are: the server measures the ways through the schematic by it instead of by the semaphores drawn.
	---@type number?
	self.length = nil
	---@type Tile[][]
	self.tiles = {}
	---The index of what is drawn on this grid, which the paths on it are found by. Each side makes it, see `SchematicIndex`.
	---@type SchematicIndex
	---@diagnostic disable-next-line: assign-type-mismatch
	self.index = nil
end

---Fills this grid with empty tiles, replacing the ones it has.
function TileGrid:fill()
	self.tiles = {}
	for x = 1, self.w do
		self.tiles[x] = {}
		for y = 1, self.h do
			-- A tile takes the `Schematic` it is on, so that the code of each side reaches the fields of its own schematic through it
			-- (e.g. `tile.schematic.index` on the server). LuaLS does not take a `TileGrid` for a `Schematic`, which derives from it,
			-- hence the cast; it holds, as only `Schematic` creates its tiles. It only tells LuaLS the type and changes nothing when it runs.
			self.tiles[x][y] = Tile(self --[[@as Schematic]], x, y)
		end
	end
end

---Returns whether the given coordinates lie within this grid.
---@param x integer The X coordinate.
---@param y integer The Y coordinate.
---@return boolean
function TileGrid:isTileInBounds(x, y)
	return Utils.isPointInsideBox(x, y, 1, 1, self.w - 1, self.h - 1)
end

---Returns a tile from this grid based on coordinates, or `nil` if no tile lies at that location.
---@param x integer X coordinate of the tile.
---@param y integer Y coordinate of the tile.
---@return Tile?
function TileGrid:getTile(x, y)
	return self.tiles[x] and self.tiles[x][y]
end

---Returns a tile from this grid based on coordinates, or throws an error if no tile lies at that location.
---@param x integer X coordinate of the tile.
---@param y integer Y coordinate of the tile.
---@return Tile
function TileGrid:assertGetTile(x, y)
	-- Only the tile: `assert()` returns its message too, which would go on as another argument, e.g. `list:insert(grid:assertGetTile(x, y))`.
	local tile = assert(self:getTile(x, y), string.format("There is no tile at %s(%s, %s)", self.shortcut, x, y))
	return tile
end

---Calls the given function for each tile of this grid, column by column, from the left, each one from the top,
---with the coordinates of the tile in the grid, which its own `x` and `y` may not match for a moment, e.g. while the editor moves tiles.
---@param f fun(tile: Tile, x: integer, y: integer) The function.
function TileGrid:forEachTile(f)
	for x = 1, self.w do
		for y = 1, self.h do
			f(self.tiles[x][y], x, y)
		end
	end
end

---Returns the first tile of this grid, in the order of `:forEachTile()`, for which the given function returns `true`, or `nil` if there is none.
---@param predicate fun(tile: Tile): boolean The function.
---@return Tile?
function TileGrid:findTile(predicate)
	for x = 1, self.w do
		for y = 1, self.h do
			local tile = self.tiles[x][y]
			if predicate(tile) then
				return tile
			end
		end
	end
end

---Returns another schematic of the same project, or `nil` if there is none with that shortcut.
---The shared `Tile` code resolves warps through this function. Each side provides it.
---@param shortcut string The schematic shortcut.
---@return TileGrid?
function TileGrid:findSchematic(shortcut)
	error(string.format("%s does not provide findSchematic()", self.type))
end

---Returns the exit point tile with the given ID on this schematic, or `nil` if there is none.
---The shared `Tile` code resolves warps through this function. Each side provides it.
---@param exitID string The exit point ID.
---@return Tile?
function TileGrid:getExitTile(exitID)
	error(string.format("%s does not provide getExitTile()", self.type))
end

---Serializes this grid to be saved to a file: its name, shortcut, length if given, size and tiles, keyed by `"x,y"`.
---@return table
function TileGrid:serialize()
	local t = {
		name = self.name,
		shortcut = self.shortcut,
		length = self.length,
		w = self.w,
		h = self.h,
		tiles = {}
	}
	self:forEachTile(function(tile, x, y)
		t.tiles[tostring(x) .. "," .. tostring(y)] = tile:serialize()
	end)
	return t
end

---Restores this grid from the data saved to a file (see `:serialize()`): its name, length, size and tiles, replacing the ones it has.
---The shortcut is not read: it names the schematic, which the server keeps under it, so a side which can change it (the editor) reads it itself.
---@param t table The saved data.
function TileGrid:deserialize(t)
	self.name = t.name
	self.length = t.length
	self.w, self.h = t.w, t.h
	self.tiles = {}
	for x = 1, self.w do
		self.tiles[x] = {}
		for y = 1, self.h do
			-- See `:fill()` for the cast.
			local tile = Tile(self --[[@as Schematic]], x, y)
			tile:deserialize(t.tiles[tostring(x) .. "," .. tostring(y)])
			self.tiles[x][y] = tile
		end
	end
end

---Attempts to pathfind between two given tracks on this schematic with the given path mode.
---Returns the route on success, `nil` on failure. The route can be passed to `:setRoute()` to set it.
---@param track1 string The ID of the first track to pathfind from. This would usually be a track a train is on.
---@param track2 string The ID of the destination track to pathfind to.
---@param mode PathMode The mode of the dispatching: whether to display a train or a shunting signal.
---@param ignoreOccupied boolean? Whether track occupancy should be ignored.
---@param head TrainHead? Where the front of the train is. If it is on the first track and its direction is known, the semaphore in front of the train is tried first.
---@param allowReverse boolean? If the direction of the train is known, whether the semaphores behind the train can be tried as well, e.g. when the train can change direction there.
---@param electrified boolean? Whether the train takes its power from the overhead line, so that the path goes only over electrified tracks.
---@param holder string? Who the route is for, so that it keeps off the tracks held for others (see `Pathfinder:setHolder()`); `nil` by hand.
---@return Route?
function TileGrid:pathfind(track1, track2, mode, ignoreOccupied, head, allowReverse, electrified, holder)
	self:say(string.format("Finding path from %s to %s...", track1, track2), Severity.INFO)
	local track1Info = self.index:getTrack(track1)
	if not track1Info or not self.index:getTrack(track2) then
		self:say("Failed: Not all tracks exist", Severity.FAIL)
		-- If any of the tracks doesn't exist, we're out.
		return nil
	end
	local target = self:getPathTarget(track2, mode)
	if not target then
		self:say("Failed: Target point not found", Severity.FAIL)
		-- We cannot pathfind there.
		return nil
	end
	-- Attempt to pathfind from any of the semaphores on the starting track.
	for i, tile in ipairs(self:getPathStartTilesForTrain(track1, track1Info, mode, head, allowReverse)) do
		self:say(string.format("Attempting with %s...", tile.semaphoreID), Severity.INFO)
		local route = self:pathfindTiles(tile, target, mode, ignoreOccupied, electrified, holder)
		if route then
			-- Hooray! The route has been found!
			return route
		end
	end
	self:say("Failed: Pathfinding failed for all semaphores", Severity.FAIL)
	-- Nothing worked... :(
	return nil
end

---Returns the tile of the given track which a path in the given mode leads to: its train target or its shunting target.
---A train path never leads to a shunting target: trains ignore the shunting signals, so the train would go on past it.
---Returns `nil` if the track is not on this schematic or has no such target.
---@param trackID string The track ID.
---@param mode PathMode The mode of the dispatching: whether to display a train or a shunting signal.
---@return Tile?
function TileGrid:getPathTarget(trackID, mode)
	local trackInfo = self.index:getTrack(trackID)
	if not trackInfo then
		return nil
	end
	if mode == PathMode.TRAIN then
		return trackInfo.trainTarget
	end
	return trackInfo.shuntTarget
end

---Returns `true` if a path can be found between two given tracks on this schematic with the given path mode.
---Unlike `:pathfind()`, no itineraries are generated, so this check can be used freely for planning.
---@param track1 string? The ID of the first track to pathfind from.
---@param track2 string? The ID of the destination track to pathfind to.
---@param mode PathMode The mode of the dispatching: whether to display a train or a shunting signal.
---@param ignoreOccupied boolean? Whether track occupancy should be ignored.
---@param head TrainHead? Where the front of the train is, if the train is on the first track. Restricts the semaphores like in `:pathfind()`.
---@param allowReverse boolean? If the direction of the train is known, whether the semaphores behind the train can be used as well.
---@param electrified boolean? Whether the train takes its power from the overhead line, so that the path goes only over electrified tracks,
---as in `:pathfind()`.
---@return boolean
function TileGrid:canReach(track1, track2, mode, ignoreOccupied, head, allowReverse, electrified)
	if not track1 or not track2 then
		return false
	end
	local track1Info = self.index:getTrack(track1)
	local target = self:getPathTarget(track2, mode)
	if not track1Info or not target then
		return false
	end
	for i, tile in ipairs(self:getPathStartTilesForTrain(track1, track1Info, mode, head, allowReverse)) do
		local pathfinder = self:newPathfinder(tile, target, mode, ignoreOccupied, electrified)
		if pathfinder:findPath() then
			return true
		end
	end
	return false
end

---Returns the semaphore tiles on the given track which a path in the given mode can start from.
---Shunting semaphores cannot start a train path.
---@private
---@param trackInfo TrackIndexData The track to get the semaphores from.
---@param mode PathMode The mode of the dispatching: whether to display a train or a shunting signal.
---@return Tile[]
function TileGrid:getPathStartTiles(trackInfo, mode)
	local tiles = {}
	for i, semaphoreID in ipairs(trackInfo.semaphoreIDs) do
		local tile = self.index:getSemaphore(semaphoreID)
		if tile and tile:isSemaphore() and (mode == PathMode.SHUNT or tile.semaphoreType ~= SemaphoreType.TM) then
			table.insert(tiles, tile)
		end
	end
	return tiles
end

---Returns the semaphore tiles on the given track which a path in the given mode can start from, the one in front of the train first.
---If the direction of the train is not known, all of them are returned, in the same order as in `:getPathStartTiles()`.
---If it is known, the semaphores behind the train are returned only if `allowReverse` is set.
---@param trackID string The ID of the track.
---@param trackInfo TrackIndexData The track to get the semaphores from.
---@param mode PathMode The mode of the dispatching: whether to display a train or a shunting signal.
---@param head TrainHead? Where the front of the train is.
---@param allowReverse boolean? Whether the semaphores behind the train should be returned too.
---@return Tile[]
function TileGrid:getPathStartTilesForTrain(trackID, trackInfo, mode, head, allowReverse)
	local tiles = self:getPathStartTiles(trackInfo, mode)
	if not head then
		return tiles
	end
	if head.track ~= trackID or not head.tile or head.tile.schematic ~= self then
		self:say(string.format("Direction of the train on %s unknown, trying all semaphores", trackID), Severity.INFO)
		return tiles
	end
	local ahead = self:getSemaphoreTileAhead(trackInfo, head)
	local result = {}
	for i, tile in ipairs(tiles) do
		if tile == ahead then
			table.insert(result, 1, tile)
		elseif allowReverse then
			table.insert(result, tile)
		end
	end
	self:say(string.format("Semaphore in front of the train on %s: %s, other ones %s", trackID, ahead and ahead.semaphoreID or "none", allowReverse and "allowed" or "skipped"), Severity.INFO)
	return result
end

---Returns the tile of the first semaphore guarding the track of the given train front, which the train is heading towards.
---Follows the track from the boundary the train has entered it through, with the switches as they are now.
---Returns `nil` if there is no such semaphore, e.g. when the track ends with a buffer or leads to another track without a semaphore.
---@param trackInfo TrackIndexData The track the front of the train is on.
---@param head TrainHead Where the front of the train is. The `tile` and `dir` fields must be present.
---@return Tile?
function TileGrid:getSemaphoreTileAhead(trackInfo, head)
	local guarding = {}
	for i, semaphoreID in ipairs(trackInfo.semaphoreIDs) do
		guarding[semaphoreID] = true
	end
	local tile = assert(head.tile, "The direction of the train must be known")
	local dir = assert(head.dir, "The direction of the train must be known")
	local follower = TrackFollower(tile, dir)
	for i = 1, 1000 do
		-- The semaphore tile itself may already belong to the next track.
		if tile:isSemaphore() and guarding[tile.semaphoreID] and tile:getSemaphoreDirection() == dir then
			return tile
		end
		if tile.trackID and tile.trackID ~= head.track then
			return nil
		end
		local moved = follower:step()
		if not moved then
			return nil
		end
		tile, dir = follower:getTile(), follower.direction
	end
end

---Attempts to pathfind between two given tiles on this schematic with the given path mode.
---Returns the route on success, `nil` on failure. The route can be passed to `:setRoute()` to set it.
---@param tile1 Tile The first tile to pathfind from. Must be a semaphore tile.
---@param tile2 Tile The destination tile to pathfind to.
---@param mode PathMode The mode of the dispatching: whether to display a train or a shunting signal.
---@param ignoreOccupied boolean? Whether track occupancy should be ignored.
---@param electrified boolean? Whether the train takes its power from the overhead line, so that the path goes only over electrified tracks.
---@param holder string? Who the route is for, so that it keeps off the tracks held for others (see `Pathfinder:setHolder()`); `nil` by hand.
---@return Route?
function TileGrid:pathfindTiles(tile1, tile2, mode, ignoreOccupied, electrified, holder)
	if not tile1:isSemaphore() then
		-- The first tile must be a semaphore.
		return nil
	end
	if mode == PathMode.TRAIN and tile1.semaphoreType == SemaphoreType.TM then
		-- Shunting semaphores cannot start a train path. Same rule as in `:getPathStartTiles()`.
		return nil
	end
	-- Summon a pathfinder and let it find the path...
	return self:newPathfinder(tile1, tile2, mode, ignoreOccupied, electrified, holder):findRoute()
end

---Attempts to find the way for the substitute signal (Sz) the dispatcher lights by hand on the semaphore of the first given tile,
---to the second given tile, see `Pathfinder:setSubstitute()`. Returns the route, whose first itinerary shows Sz, or `nil` if there is none.
---@param tile1 Tile The tile of the semaphore.
---@param tile2 Tile The tile to get to.
---@param holder string Who the way is for, see `Pathfinder:setHolder()`.
---@return Route?
function TileGrid:pathfindSubstitute(tile1, tile2, holder)
	if not tile1:isSemaphore() or not tile1.semaphoreAllowSz then
		return nil
	end
	local pathfinder = self:newPathfinder(tile1, tile2, PathMode.TRAIN, false, nil, holder)
	pathfinder:setSubstitute(true)
	return pathfinder:findRoute()
end

---Returns a pathfinder between the two given tiles in the given mode, the same for planning (`:canReach()`) and for routing (`:pathfindTiles()`).
---@private
---@param tile1 Tile The tile to start from.
---@param tile2 Tile The tile to get to.
---@param mode PathMode The mode of the dispatching.
---@param ignoreOccupied boolean? Whether track occupancy should be ignored.
---@param electrified boolean? Whether the path goes only over electrified tracks.
---@param holder string? Who the path is for, see `Pathfinder:setHolder()`.
---@return Pathfinder
function TileGrid:newPathfinder(tile1, tile2, mode, ignoreOccupied, electrified, holder)
	local pathfinder = Pathfinder(tile1, tile2)
	pathfinder:setMode(mode)
	pathfinder:setIgnoreOccupied(ignoreOccupied == true)
	pathfinder:setElectrified(electrified == true)
	pathfinder:setHolder(holder)
	return pathfinder
end

---Returns `true` if the schematic can find a path between all tiles in this order.
---All provided tiles must be a part of this schematic.
---@param tiles Tile[] A list of tiles to find a path through.
---@param mode PathMode The mode of the dispatching: whether to display a train or a shunting signal.
---@param head TrainHead? Where the front of the train is, if the train is on the first tile's track. Restricts the start of the path like in `:pathfind()`.
---@param allowReverse boolean? If the direction of the train is known, whether it can start backwards.
---@param electrified boolean? Whether the train takes its power from the overhead line, so that the path goes only over electrified tracks.
---@return boolean
function TileGrid:doesPathExist(tiles, mode, head, allowReverse, electrified)
	self:say(string.format("Checking whether path exists between the following tiles: %s", tileList(tiles)), Severity.DEBUG)
	if #tiles == 2 and tiles[1].warpID and tiles[2].warpID and not head then
		-- Try a more general example by using the index, which knows also whether an electric train can go that way.
		local routingInfo = self.index:getRoutingInfo(tiles[1].warpID, tiles[2].warpID)
		local result = routingInfo and routingInfo.traversable and (not electrified or routingInfo.electrified) or false
		self:say(string.format("The answer is: %s!", result and "yes" or "no"), Severity.DEBUG)
		return result
	end
	-- Custom list of tiles - do it on the fly.
	-- TODO: Caching?
	for i = 1, #tiles - 1 do
		local tile1 = tiles[i]
		local tile2 = tiles[i + 1]
		-- The direction of the train matters only where it is now.
		local startHead = i == 1 and head or nil
		if not self:canReach(tile1.trackID, tile2.trackID, mode, true, startHead, allowReverse, electrified) then
			self:say(string.format("No path found between %s and %s! The answer is: no!", tile1:getLocation(), tile2:getLocation()), Severity.DEBUG)
			return false
		end
	end
	self:say("The answer is: yes!", Severity.DEBUG)
	return true
end

---Sends an information about this schematic to the log.
---@param text string The message to be written.
---@param severity LogSeverity The message severity.
function TileGrid:say(text, severity)
	_Log.write(string.format("%s: %s", self.shortcut, text), severity)
end

return TileGrid
