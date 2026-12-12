local Class = require("lua.core.class")
local TrackFollowerSwitchPolicy = require("lua.core.Pathfinder.TrackFollowerSwitchPolicy")
local Severity = require("lua.core.Utils.LogSeverity")
local DirUtils = require("lua.core.Utils.DirUtils")

---This is a simple class which wraps logic associated with "I want to see what's 5 tiles away" and can be utilized for scanning or other stuff.
---Think of it as a board game pawn which can move around the station schematics.
---@class TrackFollower : Class
---@overload fun(start: Tile, direction: integer): TrackFollower
local TrackFollower = Class:derive("TrackFollower")

---The problems in the tiles which have been reported, as `reported[tile][key] = true`, so that a scan going through the same place
---again and again (e.g. on each tick) does not report it each time. The keys are weak: the tiles are created again when their schematic
---is reloaded, so a problem which is still there after a reload is reported again.
---@type table<Tile, table<string, true>>
local reported = setmetatable({}, {__mode = "k"})

---Writes the given text to the log as a failure, unless it has been written for the given tile and key already.
---@param tile Tile The tile the problem is in.
---@param key string What the problem is, to tell the problems of one tile apart.
---@param text string The text.
local function reportOnce(tile, key, text)
    reported[tile] = reported[tile] or {}
    if reported[tile][key] then
        return
    end
    reported[tile][key] = true
    _Log.write(text .. " (reported once)", Severity.FAIL)
end

---Creates a Track Follower.
---@param start Tile The tile this Track Follower starts on.
---@param direction integer The direction this Track Follower will go towards. Actually can be the inverse of the source direction.
function TrackFollower:new(start, direction)
    self.tile = start
    -- TODO: Consider taking `sourceDir` and inverting it here instead to be even less misleading!
    self.direction = direction
    ---@alias PathNode {tile: Tile, dir1: integer?, dir2: integer?}
    ---@alias Path PathNode[]
    ---@type Path
    self.path = {}

    self.switchPolicy = TrackFollowerSwitchPolicy.NORMAL
    self.switchForceStop = false
    self.pathRecording = false
    ---The generator the `RANDOM` switch policy picks the directions with, see `:setRandom()`.
    ---@type Random?
    self.random = nil
end

---Sets the switch policy for this Track Follower.
---@param switchPolicy TrackFollowerSwitchPolicy The new policy to be obeyed.
function TrackFollower:setSwitchPolicy(switchPolicy)
    self.switchPolicy = switchPolicy
end

---Sets the generator which the `RANDOM` switch policy picks the directions with. Needed for that policy.
---@param random Random The generator, e.g. one derived for what the follower is used for (see `Random:derive()`).
function TrackFollower:setRandom(random)
    self.random = random
end

---Sets whether going the wrong way compared to the current switch position should stop the follower.
---@param switchForceStop boolean If `true`, the follower will stop on a tile crossing which would virtually force the switch to the other direction.
function TrackFollower:setSwitchForceStop(switchForceStop)
    self.switchForceStop = switchForceStop
end

---Sets whether this Track Follower is going to record the list of tiles it went through and directions.
---@param pathRecording boolean Whether the path recording should be enabled.
function TrackFollower:setPathRecording(pathRecording)
    self.pathRecording = pathRecording
end

---Returns the list of tiles this follower has went through.
---Requires `:setPathRecording(true)` to be called before moving.
---@return Path
function TrackFollower:getPath()
    return self.path
end

---Attempts to move this follower to the next tile in its current direction.
---If the follower cannot advance, either because of a missing track or the switch policy, `false` is returned.
---Otherwise returns `true`.
---@return boolean
function TrackFollower:step()
    -- Record the first tile if recording is enabled.
    if self.pathRecording and #self.path == 0 then
        table.insert(self.path, {tile = self.tile})
    end
    -- Deduce the source direction. It will be useful later.
    local sourceDir = DirUtils.invertDir(self.direction)
    -- Check the switch policy and reject movement if applicable.
    if self.switchPolicy == TrackFollowerSwitchPolicy.STOP and self.tile:isSwitch() then
        -- Stopped by any switch
        return false
    end
    if self.switchPolicy == TrackFollowerSwitchPolicy.STOP_DIVERGING and #self.tile:getPossibleTrackDirections(sourceDir) > 1 then
        -- Stopped by a diverging switch
        return false
    end
    if self.switchForceStop and self.tile:isSwitch() and not self.tile:hasTraversibleTrackInDirection(sourceDir) then
        -- Stopped by the switch switched the other way
        return false
    end
    -- Check if we are on a warp/exit tile and we are not heading out of it, and if so, perform the warp.
    if self.tile:isExitPoint() and self.tile:getWarpExitDirection() ~= self.direction then
        if self.tile:isSceneryEnd() then
            -- The track goes on to a portal, out of the scenery: nothing is behind it.
            return false
        end
        local destination = self.tile:getWarpDestination()
        if not destination then
            reportOnce(self.tile, "warp", string.format("Warp destination not found at %s (dir=%s)", self.tile:getLocation(), self.direction))
            -- Tile does not lead to a valid destination. End the scan here.
            return false
        end
        -- The exit can be anywhere on the new schematic, and at any angle too!
        local dir = destination:getWarpExitDirection()
        if not dir then
            reportOnce(destination, "exit", string.format("No direction to go towards - probably an improperly set exit tile at %s", destination:getLocation()))
            return false
        end
        self.tile = destination
        self.direction = dir
    else
        -- Determine the next direction in a classic way. Remember to follow the policy!
        local dir
        if self.switchPolicy == TrackFollowerSwitchPolicy.RANDOM then
            dir = assert(self.random, "The RANDOM switch policy needs a generator, see TrackFollower:setRandom()"):pick(self.tile:getPossibleTrackDirections(sourceDir))
        elseif self.switchPolicy == TrackFollowerSwitchPolicy.PLUS then
            dir = self:getPlusDirection(sourceDir)
        else
            dir = self.tile:getNextTrackDirection(sourceDir)
        end
        if not dir then
            -- Dead end.
            return false
        end
        self.direction = dir
    end
    -- Move forward.
    local nextTile = self.tile:getNeighbor(self.direction)
    if not nextTile then
        -- We've reached the edge of the schematic. Dead end.
        reportOnce(self.tile, "edge" .. self.direction, string.format("No nextTile at %s (dir=%s)", self.tile:getLocation(), self.direction))
        return false
    end
    self.tile = nextTile
    -- Record the new tile if recording is enabled.
    if self.pathRecording then
        self.path[#self.path].dir2 = self.direction
        table.insert(self.path, {tile = self.tile, dir1 = DirUtils.invertDir(self.direction)})
    end
    return true
end

---Returns the direction to go towards from the current tile with all its switches in the "+" (normal) position.
---If only one direction is possible, it is returned whatever the switch positions. Returns `nil` at a dead end.
---@private
---@param sourceDir integer The direction the follower has come from.
---@return integer?
function TrackFollower:getPlusDirection(sourceDir)
    local dirs = self.tile:getPossibleTrackDirections(sourceDir)
    if #dirs <= 1 then
        return dirs[1]
    end
    for i, dir in ipairs(dirs) do
        local allPlus = true
        for suffix, state in pairs(self.tile:getSwitchStatesForDirections(sourceDir, dir)) do
            allPlus = allPlus and state
        end
        if allPlus then
            return dir
        end
    end
end

---Performs a step until the provided function returns `true` or until the follower gets stuck.
---Throws an error after 10,000 iterations, which means there's a very possible infinite loop.
---@param fn fun(tile: Tile): boolean The steps will continue until this function returns `true`. Its only argument is its current tile.
function TrackFollower:stepUntil(fn)
    local n = 0
    repeat
        local continue = self:step()
        if not continue then
            break
        end
        n = n + 1
        assert(n < 10000, "Infinite loop")
    until fn(self.tile)
end

---Returns the current tile this follower is on.
---@return Tile
function TrackFollower:getTile()
    return self.tile
end

return TrackFollower