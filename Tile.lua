local Class = require("lua.core.class")
local Severity = require("lua.core.Utils.LogSeverity")
local PathMode = require("lua.core.Enums.PathMode")
local SemaphoreType = require("lua.core.Enums.SemaphoreType")
local Protocol = require("lua.core.Protocol")
local Utils = require("lua.core.utils")
local DirUtils = require("lua.core.Utils.DirUtils")
local TrackHoldReason = require("lua.core.Enums.TrackHoldReason")

---@class Tile : Class
---@overload fun(schematic: Schematic, x: integer, y: integer): Tile
local Tile = Class:derive("Tile")

---Creates a new Tile.
---The schematic is a `Schematic`, a `TileGrid` which provides `findSchematic()` and `getExitTile()`.
---@param schematic Schematic The station schematic this Tile is a part of.
---@param x integer The X coordinate of this tile.
---@param y integer The Y coordinate of this tile.
function Tile:new(schematic, x, y)
	self.schematic = schematic
	self.x, self.y = x, y
	self.size = 14
	self.offset = 0

	---@type string
	self.id = "" -- Tile ID, which determines its appearance and some logic.
	self.electrified = true -- Whether the track on this tile is electrified.
	---@type string?
	self.trackID = nil -- Track ID for this tile.
	---@type string?
	self.switchID = nil -- Switch ID for this tile.
	self.switchFlip = false -- Whether the switch's sides are flipped ("+" means left/right, "-" means straight).
	self.switchFlipABCD = false -- Whether the double switch's sides are flipped (`ab` is on the right side, `cd` is on the left side).
	---@type string?
	self.semaphoreID = nil -- Semaphore ID for this tile.
	---@type SemaphoreType
	self.semaphoreType = SemaphoreType.SEM -- Semaphore type for this tile.
	self.semaphoreAllowTrain = false -- Whether this tile's semaphore can display a clear signal for non-shunting trains.
	self.semaphoreAllowShunt = false -- Whether this tile's semaphore can display a shunting signal.
	self.semaphoreAllowSz = false -- Whether this tile's semaphore can display an Sz signal.
	self.semaphoreShape = false -- Whether this tile's semaphore is a shape semaphore.
	self.semaphoreNoW24 = false -- Whether this tile's semaphore is UNABLE to display the W24 sign.
	self.semaphoreFake = false -- Whether this tile's semaphore is just a mirror of the same semaphore on a different tile.
	self.semaphoreNoDanger = false -- Whether this tile's semaphore has no danger light (next semaphore must be displaying a >=100 speed).
	self.semaphoreOwnShield = false -- Whether this tile's semaphore has its own shield signal and thus should not be considered as a next semaphore when deciding which signal should be used.
	---@type table<integer, integer>
	self.semaphoreShortSpeed = {} -- The tile's short speeds. Maps speeds on the next semaphore to maximum speeds on this semaphore.
	self.semaphoreFourPhase = false -- Whether this tile's semaphore is four phase (when two semaphores ahead are S1, this one will display a fake reduced speed next).
	---@type string|Speed?
	self.semaphoreNext = nil -- The default next speed or semaphore when the pathfinder doesn't specify one.
	---@type string[]?
	self.semaphoreRepeaters = nil -- IDs of the repeaters ("powtarzacze", e.g. warning shields) showing this semaphore's signal, for sceneries which do not link them on their own.
	---@type string?
	self.stationName = nil -- The station name for this track. Should be used only for target tiles.
	---@type string?
	self.stationTrack = nil -- The track number for this track on its station. Should be used only for target tiles.
	---@type string?
	self.stationPlatform = nil -- The platform number for this track on its station. Should be used only for target tiles.
	---@type string[]?
	self.stationBoards = nil -- The names of the models of the scenery which are the platform boards of this track on its station (see `PlatformBoards` of the server).
	---@type number?
	self.trackLength = nil -- The usable length of this track in meters, between its semaphores or clearance points, if it is given (station tracks).
	self.maxSpeed = math.huge -- The maximum speed for this Tile. Is `math.huge` if no limit is specified.
	self.maxSpeedPlus = math.huge -- Maximum speed for this Tile when the switch on this Tile is set to `true` ("+"), or when a double switch is set straight. Is `math.huge` if no limit is specified.
	self.maxSpeedMinus = math.huge -- Maximum speed for this Tile when the switch on this Tile is set to `false` ("-"), or when a double switch is set to a curve. Is `math.huge` if no limit is specified.
	self.trainTarget = false -- Whether this Tile can be used as a target for train paths.
	self.shuntTarget = false -- Whether this Tile can be used as a target for shunting paths.
	self.parkingTrack = false -- Whether the track of this Tile is a parking track: a train of a circulation with a long layover is parked there (see `Parking` of the server).
	self.parkingCarrier = nil -- The carrier whose trains alone are parked on the parking track of this Tile, e.g. "KM"; none for a track of nobody, where any train is.
	self.locoTrack = false -- Whether the track of this Tile is a locomotive track: a locomotive of a circulation of its own waits there between its trains (see `LocoChange` of the server).
	self.targetW24 = false -- Whether this Tile's target will make its pathfinding semaphore display a W24 signal.
	self.forbidTrain = false -- Whether this Tile is excluded from pathfinding train signals.
	self.forbidShunt = false -- Whether this Tile is excluded from pathfinding shunting signals.
	---@type string?
	self.blockadeID = nil -- The ID of this blockade.
	---@type string?
	self.warp = nil -- An index (shortcut) of the schematic to jump to when this tile is clicked.
	---@type string?
	self.warpID = nil -- A unique ID of this exit point.
	---@type string?
	self.warpTargetID = nil -- The ID of the exit point on the target schematic this exit point leads to.
	self.warpSuburban = false -- Whether this exit point leads to suburban tracks, which the regional trains take, instead of long-distance ones.
	self.sceneryEnd = false -- Whether this exit point is an end of the scenery, leading to no schematic: the track behind it ends with a portal, where the trains leave the simulation.
	---@type string[]?
	self.sceneryEndStations = nil -- The stations behind this end of the scenery: a train whose timetable goes on to one of them after its last station on the map leaves through it.
	self.sceneryEndOut = false -- Whether the trains may leave the scenery through this end of it.
	self.sceneryEndIn = false -- Whether the trains may come into the scenery through this end of it.
	self.sceneryEndSpeed = math.huge -- The speed behind this end of the scenery, which the signal of a route leading out through it announces. Is `math.huge` if no limit is specified.
	---@type string?
	self.sceneryEndSpawnTrack = nil -- The track of the scenery (a track node, not an isolated circuit) the trains coming in through this end of the scenery are put on, within the isolated circuit of its track, so that the server sees them.
	---@type number?
	self.sceneryEndSpawnOffset = nil -- How far along that track the trains are put, in meters. Is `nil` for the start of it.
	self.sceneryEndSpawnReversed = false -- Whether the trains are put on that track the other way round, see the `reversed` of a trainset.
	---@type string?
	self.command = nil -- A command to be sent to the server when this tile is right clicked.
end

---Returns whether this Tile is empty.
---@return boolean
function Tile:isEmpty()
	return self.id == ""
end

---Returns whether this Tile is a track, regardless of its type or what else is with it.
---@return boolean
function Tile:isTrack()
	return self:getData().tracks ~= nil
end

---Returns whether this Tile is a switch, regardless of its type.
---@return boolean
function Tile:isSwitch()
	return self:getData().dirs ~= nil
end

---Returns whether this Tile is a double switch ("rozjazd krzyżowy").
---@return boolean
function Tile:isDoubleSwitch()
	return self:getData().doubleSwitch
end

---Returns whether this Tile is a semaphore.
---@return boolean
function Tile:isSemaphore()
	return self:getData().semaphore ~= nil
end

---Returns whether this Tile is a blockade generator.
---@return boolean
function Tile:isBlockadeGenerator()
	return self:getData().blockade ~= nil
end

---Returns whether this Tile is an exit point.
---@return boolean
function Tile:isExitPoint()
	return self:getData().exit ~= nil
end

---Returns whether this Tile is an end of the scenery (see `sceneryEnd`): an exit point leading to no schematic.
---@return boolean
function Tile:isSceneryEnd()
	return self.sceneryEnd and self:isExitPoint()
end

---Returns whether this Tile is a buffer.
---@return boolean
function Tile:isBuffer()
	return self:getData().buffer ~= nil
end

--######################################--
---------------- L O G I C ---------------
--######################################--

---Returns the strigified position of this Tile, including its X and Y coordinates as well as the schematic shortcut it's on.
---@return string
function Tile:getLocation()
	return string.format("%s(%s, %s)", self.schematic.shortcut, self.x, self.y)
end

---Returns tile data coming from its ID.
---@return TileData
function Tile:getData()
	return _TileDB:getTile(self.id)
end

---Returns the neighbor tile in the provided direction, or `nil` if we're out of bounds.
---@param dir integer The direction for which the tile should be returned.
---@return Tile?
function Tile:getNeighbor(dir)
	return self.schematic:getTile(self.x + DirUtils.DIRS[dir].x, self.y + DirUtils.DIRS[dir].y)
end

---Returns `true` if this Tile has a track in that direction.
---@param dir integer The direction for the track to be looked for.
---@return boolean
function Tile:hasTrackInDirection(dir)
	local data = self:getData()
	return data.tracks and Utils.getBit(data.tracks, dir) or false
end

---Returns `true` if this Tile has a track in the specified direction, taking the switch state into account.
---@param dir integer The direction for the track to be looked for.
---@return boolean
function Tile:hasTraversibleTrackInDirection(dir)
	if not self:hasTrackInDirection(dir) then
		return false
	end
	local data = self:getData()
	if not data.dirs then
		-- No switch.
		return true
	end
	local dirData = data.dirs[dir]
	if not dirData then
		-- This direction is not governed by the switch.
		return true
	end
	local switchState = self:getSwitch(self:flipSwitchSuffix(dirData:sub(1, #dirData - 1)))
	local expectedState = dirData:sub(#dirData) == "+"
	return switchState == nil or (switchState.state ~= self.switchFlip) == expectedState
end

---Returns a list of directions for pathfinders to be able to go towards, starting from this tile.
---@return integer[]
function Tile:getTrackDirections()
	local results = {}
	for i = 1, 8 do
		if self:hasTrackInDirection(i) then
			table.insert(results, i)
		end
	end
	return results
end

---Returns a list of directions this tile is currently traversible in. Takes switch state into account.
---@return integer[]
function Tile:getTraversibleTrackDirections()
	local results = {}
	for i = 1, 8 do
		if self:hasTraversibleTrackInDirection(i) then
			table.insert(results, i)
		end
	end
	return results
end

---Returns a list of 0 to 3 directions for pathfinders to be able to go towards, when going from the specified direction.
---@param sourceDir integer The direction from which we are going from.
---@return integer[]
function Tile:getPossibleTrackDirections(sourceDir)
	local straight = DirUtils.invertDir(sourceDir)
	local left = (straight - 2) % 8 + 1
	local right = straight % 8 + 1
	local results = {}
	if self:hasTrackInDirection(straight) then
		table.insert(results, straight)
	end
	if self:hasTrackInDirection(left) then
		table.insert(results, left)
	end
	if self:hasTrackInDirection(right) then
		table.insert(results, right)
	end
	return results
end

---Returns a direction for pathfinders to go towards, when going from the specified direction, depending on the switch states.
---Returns `nil` if we hit a dead end.
---@param sourceDir integer The direction from which we are going from.
---@return integer?
function Tile:getNextTrackDirection(sourceDir)
	local straight = DirUtils.invertDir(sourceDir)
	if self:hasTraversibleTrackInDirection(straight) then
		return straight
	end
	local left = (straight - 2) % 8 + 1
	if self:hasTraversibleTrackInDirection(left) then
		return left
	end
	local right = straight % 8 + 1
	if self:hasTraversibleTrackInDirection(right) then
		return right
	end
end

---Returns `true` if this Tile is behind a switch which is switched the other way and shares the track ID with this Tile. 
---@param sourceDir integer? If specified, only the directions coming from the specified direction will be considered.
---@return boolean
function Tile:isDimmedBySwitch(sourceDir)
	if not self.trackID then
		return false
	end
	local dirs = sourceDir and {self:getNextTrackDirection(sourceDir)} or self:getTraversibleTrackDirections()
	for i, dir in ipairs(dirs) do
		local tile = self:getNeighbor(dir)
		if tile and tile.trackID == self.trackID then
			local invDir = DirUtils.invertDir(dir)
			if tile:isSwitch() and not tile:hasTraversibleTrackInDirection(invDir) then
				return true -- Direct check
			elseif tile:isDimmedBySwitch(invDir) then
				return true -- Indirect check
			end
		end
	end
	return false
end

---Returns whether this Tile is a target for the specified path mode.
---@param mode PathMode The path mode to be checked against.
---@return boolean
function Tile:isTargetForMode(mode)
	if mode == PathMode.TRAIN then
		return self.trainTarget
	elseif mode == PathMode.SHUNT then
		return self.shuntTarget
	end
	return false
end

---Returns whether this Tile is a valid target for whether the semaphore pathfinding to it has a W24 signal.
---@param w24 boolean Whether the initial semaphore can display the W24 signal.
---@return boolean
function Tile:isTargetForW24(w24)
	return w24 or not self.targetW24
end

---Returns whether this Tile is traversible by the specified path mode.
---@param mode PathMode The path mode to be checked against.
---@return boolean
function Tile:isPathModeAllowed(mode)
	if mode == PathMode.TRAIN then
		return not self.forbidTrain
	elseif mode == PathMode.SHUNT then
		return not self.forbidShunt
	end
	return true
end

---Returns the track object in the simulation.
---If no track ID is specified for this tile, the function will return `nil`.
---@return Track?
function Tile:getTrack()
	return self.trackID and _Obj:getTrack(self.trackID)
end

---Returns whether this tile's track is occupied, or `nil` if no track is specified for this tile.
---@return boolean?
function Tile:isTrackOccupied()
	local track = self:getTrack()
	return track and track.occupied
end

---Returns whether this tile's track is reserved, or `nil` if no track is specified for this tile.
---@return boolean?
function Tile:isTrackReserved()
	local track = self:getTrack()
	return track and track.reserved
end

---Returns whether a route is set over this tile's track: it is reserved, or held for the way past a semaphore showing the substitute signal,
---which reserves nothing (see `TrackHoldReason.SUBSTITUTE`). Returns `nil` if no track is specified for this tile.
---@return boolean?
function Tile:isTrackOnRoute()
	local track = self:getTrack()
	if not track then
		return nil
	end
	local hold = self:getTrackHold()
	return track.reserved or (hold ~= nil and hold.reason == TrackHoldReason.SUBSTITUTE)
end

---Returns the hold of this tile's track by the dispatcher (see `TrackHold`), if it is held, as the server keeps it (see `Objects:getTrackHold()`)
---or the client has been told.
---@return TrackHold?
function Tile:getTrackHold()
	if not self.trackID or not _Obj.getTrackHold then
		return nil
	end
	return _Obj:getTrackHold(self.trackID)
end

---Returns whether this tile's track is neither occupied nor reserved, or `nil` if no track is specified for this tile.
---@return boolean?
function Tile:isTrackClear()
	local track = self:getTrack()
	return track and not (track.occupied or track.reserved)
end

---Returns this tile's switch, or `nil` if no switch is specified for this tile.
---@param suffix "ab"|"cd"? Used for double switches, where the suffix determines which subswitch state should be returned.
---@return Switch?
function Tile:getSwitch(suffix)
	return self.switchID and _Obj:getSwitch(self.switchID .. (suffix or ""))
end

---Returns whether this tile's switch has been forcefully switched, or `nil` if no switch is specified for this tile.
---@return boolean?
function Tile:isSwitchForced()
	local main = self:getSwitch()
	local ab = self:getSwitch("ab")
	local cd = self:getSwitch("cd")
	return (main and main.forced) or (ab and ab.forced) or (cd and cd.forced)
end

---Returns the direction towards which this tile's semaphore is pointing, or `nil` if there's no semaphore.
---@return integer?
function Tile:getSemaphoreDirection()
	return self:getData().semaphore
end

---If this Tile is a semaphore, returns the track ID on the tile in front of it.
---Returns `nil` if this Tile is not a semaphore or there's no track in front of it.
---@return string?
function Tile:getSemaphorePrevTrackID()
	local prevTile = self:isSemaphore() and self:getNeighbor(DirUtils.invertDir(assert(self:getSemaphoreDirection()))) or nil
	return prevTile and prevTile.trackID
end

---Returns this tile's semaphore, or `nil` if no semaphore is specified for this tile.
---@return Semaphore?
function Tile:getSemaphore()
	return self.semaphoreID and _Obj:getSemaphore(self.semaphoreID)
end

---Returns whether this tile's semaphore is displaying a stop signal (S1 or Ms1), or `nil` if there's no semaphore.
---@return boolean?
function Tile:isSemaphoreStop()
	local semaphore = self:getSemaphore()
	return semaphore and semaphore:isStop()
end

---Returns whether any itinerary can ever be reserved by this semaphore.
---@return boolean
function Tile:isSemaphoreControllable()
	return self.semaphoreAllowTrain or self.semaphoreAllowShunt or self.semaphoreAllowSz
end

---Returns the direction towards which this tile's blockade is pointing, or `nil` if there's no blockade.
---@return integer?
function Tile:getBlockadeDirection()
	return self:getData().blockade
end

---Returns this tile's blockade, or `nil` if no blockade is specified for this tile.
---@return Blockade?
function Tile:getBlockade()
	return self.blockadeID and _Obj:getBlockade(self.blockadeID)
end

---Returns the current maximum speed on this Tile, or `math.huge` if there is no speed limit.
---@return number
function Tile:getSpeed()
	local main = self:getSwitch()
	local ab = self:getSwitch("ab")
	local cd = self:getSwitch("cd")
	return self:getSpeedForSwitchStates({[""] = main and main.state, ab = ab and ab.state, cd = cd and cd.state})
end

---Returns the maximum speed on this Tile were the switches in the specified states, or `math.huge` if there is no speed limit.
---@param states table<""|"ab"|"cd", boolean?>
---@return number
function Tile:getSpeedForSwitchStates(states)
	local speed = self.maxSpeed
	if self:isSwitch() then
		local switchSpeed
		if self:isDoubleSwitch() then
			-- A double switch is set straight when both its switches are in the same position, like a single switch in the "+" position.
			switchSpeed = states["ab"] == states["cd"] and self.maxSpeedPlus or self.maxSpeedMinus
		else
			switchSpeed = states[""] and self.maxSpeedPlus or self.maxSpeedMinus
		end
		speed = math.min(speed, switchSpeed)
	end
	return speed
end

---Returns the maximum speed on this Tile when going from dir1 to dir2, or `math.huge` if no speed limit exists for that relation.
---@param dir1 integer? First direction.
---@param dir2 integer? Second direction.
---@return number
function Tile:getSpeedForDirections(dir1, dir2)
	return self:getSpeedForSwitchStates(self:getSwitchStatesForDirections(dir1, dir2))
end

---Given two directions, if this Tile is a switch tile, returns a table mapping switch suffixes to their states for this Tile.
---@param dir1 integer? First direction.
---@param dir2 integer? Second direction.
---@return table<""|"ab"|"cd", boolean?>
function Tile:getSwitchStatesForDirections(dir1, dir2)
	local switchStates = {}
	local data = self:getData()
	if not data.dirs then
		return switchStates
	end
	-- Each direction entry is the switch suffix followed by its state, e.g. `"ab+"`.
	local dirs = {dir1, dir2}
	for i = 1, 2 do
		local dirData = dirs[i] and data.dirs[dirs[i]]
		if dirData then
			switchStates[self:flipSwitchSuffix(dirData:sub(1, -2))] = (dirData:sub(-1) == "+") ~= self.switchFlip
		end
	end
	return switchStates
end

---Returns a flipped double switch suffix if the `switchFlipABCD` property is set on this tile.
---@param suffix ""|"ab"|"cd"? The switch suffix to be flipped.
---@return string?
function Tile:flipSwitchSuffix(suffix)
	if not suffix or suffix == "" or not self.switchFlipABCD then
		return suffix
	end
	return suffix == "ab" and "cd" or "ab"
end

---Returns the destination tile, if this Tile is a warp tile and the destinations are properly set.
---@return Tile?
function Tile:getWarpDestination()
	if self:isSceneryEnd() then
		-- An end of the scenery leads to no schematic.
		return
	end
	if not self.warp or not self.warpTargetID then
		-- No warp specified
		_Log.write("Warp destination search failed: no warp specified", Severity.INFO)
		return
	end
	local schematic = self.schematic:findSchematic(self.warp)
	if not schematic then
		-- Warp is to an invalid schematic
		_Log.write(string.format("Warp destination search failed: target schematic `%s` not found", self.warp), Severity.INFO)
		return
	end
	local destination = schematic:getExitTile(self.warpTargetID)
	if not destination then
		-- Exit not found on the target schematic
		_Log.write(string.format("Warp destination search failed: target exit point `%s` not found on schematic `%s`", self.warpTargetID, schematic.shortcut), Severity.INFO)
		return
	end
	return destination
end

---Returns whether this exit point leads to suburban tracks: it says so, or the exit point it leads to does (see `warpSuburban`),
---so that marking either arrow of a link is enough.
---@return boolean
function Tile:leadsToSuburbanTracks()
	if self.warpSuburban then
		return true
	end
	local destination = self:getWarpDestination()
	return destination ~= nil and destination.warpSuburban
end

---Returns the direction the pathfinder should go in order to properly get out of the warp tile.
---Returns `nil` if there's no such direction or this is not a warp tile.
---@return integer?
function Tile:getWarpExitDirection()
	if not self:isExitPoint() then
		return
	end
	local result = nil
	for i, dir in ipairs(self:getTrackDirections()) do
		local neighbor = self:getNeighbor(dir)
		if neighbor and neighbor:hasTrackInDirection(DirUtils.invertDir(dir)) then
			if result then
				-- Multiple directions found, this is an error state.
				return
			end
			result = dir
		end
	end
	return result
end

--################################################--
---------------- S I M U L A T I O N ---------------
--################################################--

---Sends a command to the server to change the state of this tile's track.
---@param state "free"|"busy"|"res" The new state for this track to be set.
function Tile:sendTrackState(state)
	if self.trackID then
		_Com:sendCommand("t " .. self.trackID .. " " .. state)
	end
end

---Sends a command to the server to change this tile's switch state.
---@param state boolean `false` is the "-" position, `true` is the "+" position.
---@param suffix "ab"|"cd"? Used for double switches, where the suffix determines which subswitch state should be changed.
function Tile:sendSwitchState(state, suffix)
	if self.switchID then
		_Com:sendCommand("j " .. self.switchID .. (suffix or "") .. " " .. Protocol.Command.encodeSwitchState(state))
	end
end

---Sends a command to the server to unforce tile's switch. ("kasowanie rozprucia rozjazdu")
function Tile:sendSwitchUnforce()
	if self.switchID then
		-- A double switch consists of the `ab` and `cd` switches, and only these exist on the server.
		if self:isDoubleSwitch() then
			_Com:sendCommand("ju " .. self.switchID .. "ab")
			_Com:sendCommand("ju " .. self.switchID .. "cd")
		else
			_Com:sendCommand("ju " .. self.switchID)
		end
	end
end

---Sends a command to the server to set the speeds on this tile's semaphore.
---@param this Speed|number The current speed to be displayed, in km/h, or one of `Speed`.
---@param next Speed|number|string? The next speed, in km/h or one of `Speed`, or the next semaphore ID to be displayed.
---@param extras "w24"? An additional token to be sent, for example to show W24.
function Tile:sendSemaphoreState(this, next, extras)
	if self.semaphoreID then
		local nextToken = next and (" " .. Protocol.Command.encodeNext(next)) or ""
		_Com:sendCommand("s " .. self.semaphoreID .. " " .. Protocol.Command.encodeSpeed(this) .. nextToken .. (extras and (" " .. extras) or ""))
	end
end

---Sends a command to the server to display the stop speed on this tile's semaphore.
function Tile:sendSemaphoreStop()
	self:sendSemaphoreState(0)
end

---Sends a command to the server to cancel this tile's semaphore's itinerary.
function Tile:sendSemaphoreUnreserve()
	if self.semaphoreID then
		_Com:sendCommand("su " .. self.semaphoreID)
	end
end

---Sends a command to the server to change this tile's blockade direction.
---@param direction BlockadeDirection? The target blockade direction.
function Tile:sendBlockadeDirection(direction)
	if self.blockadeID then
		_Com:sendCommand("b " .. self.blockadeID .. " " .. Protocol.Command.encodeBlockadeDirection(direction))
	end
end

---Sends a command to the server to close or open the track of this tile's blockade.
---@param closed boolean Whether the track is to be closed.
function Tile:sendBlockadeClosed(closed)
	if self.blockadeID then
		_Com:sendCommand("bc " .. self.blockadeID .. " " .. (closed and "1" or "0"))
	end
end

---Sends a command to the server to send a command to the train on this tile's track.
---@param str string The command string.
---@param num1 number? The first number.
---@param num2 number? The second number.
function Tile:sendTrainCommand(str, num1, num2)
	if self.trackID then
		_Com:sendCommand("tc " .. self.trackID .. " " .. str .. (num1 and (" " .. num1) or "") .. (num2 and (" " .. num2) or ""))
	end
end

---Sends a custom specified command to the server.
function Tile:sendCustomCommand()
	if self.command then
		_Com:sendCommand(self.command)
	end
end

--####################################--
---------------- D A T A ---------------
--####################################--

---Serializes this Tile's data to be saved. If this Tile is empty, `nil` is returned to save space.
---@return table?
function Tile:serialize()
	if self.id == "" then
		return nil
	end
	local t =  {
		id = _TileDB:idToString(self.id),
		--electrified = self.electrified,
		trackID = self.trackID,
		switchID = self.switchID,
		switchFlip = self.switchFlip or nil,
		switchFlipABCD = self.switchFlipABCD or nil,
		semaphoreID = self.semaphoreID,
		semaphoreType = self.semaphoreType ~= SemaphoreType.SEM and self.semaphoreType or nil,
		semaphoreAllowTrain = self.semaphoreAllowTrain or nil,
		semaphoreAllowShunt = self.semaphoreAllowShunt or nil,
		semaphoreAllowSz = self.semaphoreAllowSz or nil,
		semaphoreShape = self.semaphoreShape or nil,
		semaphoreNoW24 = self.semaphoreNoW24 or nil,
		semaphoreFake = self.semaphoreFake or nil,
		semaphoreNoDanger = self.semaphoreNoDanger or nil,
		semaphoreOwnShield = self.semaphoreOwnShield or nil,
		semaphoreShortSpeed = not Utils.tableIsEmpty(self.semaphoreShortSpeed) and Utils.stringifyKeys(self.semaphoreShortSpeed) or nil,
		semaphoreFourPhase = self.semaphoreFourPhase or nil,
		semaphoreNext = self.semaphoreNext,
		semaphoreRepeaters = self.semaphoreRepeaters,
		stationName = self.stationName,
		stationTrack = self.stationTrack,
		stationPlatform = self.stationPlatform,
		stationBoards = self.stationBoards,
		trackLength = self.trackLength,
		maxSpeed = self.maxSpeed ~= math.huge and self.maxSpeed or nil,
		maxSpeedPlus = self.maxSpeedPlus ~= math.huge and self.maxSpeedPlus or nil,
		maxSpeedMinus = self.maxSpeedMinus ~= math.huge and self.maxSpeedMinus or nil,
		trainTarget = self.trainTarget or nil,
		shuntTarget = self.shuntTarget or nil,
		parkingTrack = self.parkingTrack or nil,
		parkingCarrier = self.parkingCarrier,
		locoTrack = self.locoTrack or nil,
		targetW24 = self.targetW24 or nil,
		forbidTrain = self.forbidTrain or nil,
		forbidShunt = self.forbidShunt or nil,
		blockadeID = self.blockadeID,
		warp = self.warp,
		warpID = self.warpID,
		warpTargetID = self.warpTargetID,
		warpSuburban = self.warpSuburban or nil,
		sceneryEnd = self.sceneryEnd or nil,
		sceneryEndStations = self.sceneryEndStations,
		sceneryEndOut = self.sceneryEndOut or nil,
		sceneryEndIn = self.sceneryEndIn or nil,
		sceneryEndSpeed = self.sceneryEndSpeed ~= math.huge and self.sceneryEndSpeed or nil,
		sceneryEndSpawnTrack = self.sceneryEndSpawnTrack,
		sceneryEndSpawnOffset = self.sceneryEndSpawnOffset,
		sceneryEndSpawnReversed = self.sceneryEndSpawnReversed or nil,
		command = self.command
	}
	if not self.electrified then
		-- TODO: Figure out a way how to convert (true, false) into (nil, false) in a single expression.
		t.electrified = false
	end
	return t
end

---Returns the given list of the stations behind an end of the scenery (see `Tile.sceneryEndStations`), or of the platform boards of a track
---(see `Tile.stationBoards`), as a list of names, without spaces around them,
---or `nil` if there is none: also from a text with the names separated by commas, as a project edited by hand may have it.
---@param value any The value read from the project.
---@return string[]?
function Tile.readStationList(value)
	if type(value) == "string" then
		value = Utils.strSplit(value, ",")
	end
	if type(value) ~= "table" then
		return nil
	end
	local names = {}
	for i, name in ipairs(value) do
		name = Utils.strTrim(tostring(name))
		if name ~= "" then
			table.insert(names, name)
		end
	end
	return #names > 0 and names or nil
end

---Deserializes previously saved Tile's data and loads it into this tile.
---@param t table? Data to be deserialized. `nil` will make nothing happen.
function Tile:deserialize(t)
	if not t then
		return
	end
	self.id = t.id or ""
	self.electrified = t.electrified ~= false
	self.trackID = t.trackID
	self.switchID = t.switchID
	self.switchFlip = t.switchFlip == true
	self.switchFlipABCD = t.switchFlipABCD == true
	self.semaphoreID = t.semaphoreID
	self.semaphoreType = t.semaphoreType or SemaphoreType.SEM
	self.semaphoreAllowTrain = t.semaphoreAllowTrain == true
	self.semaphoreAllowShunt = t.semaphoreAllowShunt == true
	self.semaphoreAllowSz = t.semaphoreAllowSz == true
	self.semaphoreShape = t.semaphoreShape == true
	self.semaphoreNoW24 = t.semaphoreNoW24 == true
	self.semaphoreFake = t.semaphoreFake == true
	self.semaphoreNoDanger = t.semaphoreNoDanger == true
	self.semaphoreOwnShield = t.semaphoreOwnShield == true
	self.semaphoreShortSpeed = t.semaphoreShortSpeed and (type(t.semaphoreShortSpeed) == "table" and Utils.numifyKeys(t.semaphoreShortSpeed) or {[0] = t.semaphoreShortSpeed}) or {}
	self.semaphoreFourPhase = t.semaphoreFourPhase == true
	self.semaphoreNext = t.semaphoreNext
	self.semaphoreRepeaters = t.semaphoreRepeaters
	self.stationName = t.stationName
	self.stationTrack = t.stationTrack
	self.stationPlatform = t.stationPlatform
	self.stationBoards = Tile.readStationList(t.stationBoards)
	self.trackLength = t.trackLength
	self.maxSpeed = t.maxSpeed or math.huge
	self.maxSpeedPlus = t.maxSpeedPlus or math.huge
	self.maxSpeedMinus = t.maxSpeedMinus or math.huge
	self.trainTarget = t.trainTarget == true
	self.shuntTarget = t.shuntTarget == true
	self.parkingTrack = t.parkingTrack == true
	self.parkingCarrier = t.parkingCarrier
	self.locoTrack = t.locoTrack == true
	self.targetW24 = t.targetW24 == true
	self.forbidTrain = t.forbidTrain == true
	self.forbidShunt = t.forbidShunt == true
	self.blockadeID = t.blockadeID
	self.warp = t.warp
	self.warpID = t.warpID
	self.warpTargetID = t.warpTargetID
	self.warpSuburban = t.warpSuburban == true
	self.sceneryEnd = t.sceneryEnd == true
	self.sceneryEndStations = Tile.readStationList(t.sceneryEndStations)
	self.sceneryEndOut = t.sceneryEndOut == true
	self.sceneryEndIn = t.sceneryEndIn == true
	self.sceneryEndSpeed = t.sceneryEndSpeed or math.huge
	self.sceneryEndSpawnTrack = t.sceneryEndSpawnTrack
	self.sceneryEndSpawnOffset = t.sceneryEndSpawnOffset
	self.sceneryEndSpawnReversed = t.sceneryEndSpawnReversed == true
	self.command = t.command
end

return Tile
