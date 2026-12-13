local Class = require("lua.core.class")
local Severity = require("lua.core.Utils.LogSeverity")
local Speed = require("lua.core.Enums.Speed")
local SpeedUtils = require("lua.core.Utils.SpeedUtils")
local BlockadeDirection = require("lua.core.Enums.BlockadeDirection")
local Message = require("lua.core.Message")
local Utils = require("lua.core.utils")
local TrackHold = require("lua.core.TrackHold")
local TrackHoldReason = require("lua.core.Enums.TrackHoldReason")

---A tile-agnostic class which is the result of pathfinding.
---Itineraries are currently fully transient; this might change in the future but without compromising the automation (i.e. caching is a viable option).
---@class Itinerary : Class
---@overload fun(): Itinerary
local Itinerary = Class:derive("Itinerary")

---Something which keeps an itinerary from being dispatched, see `Itinerary:getProblems()`: what it is, and the tiles of the path it is on,
---to be shown on the schematic.
---@alias ItineraryProblem {text: Message, tiles: Tile[]}

function Itinerary:new()
	---@type table<string, true>
	self.tracks = {}
	---The tracks in the order of the path, from the semaphore onwards.
	---@type string[]
	self.trackList = {}
	---The tiles of the path on each track, keyed by the track ID, to show the problems with the track on them (see `:getProblems()`).
	---@type table<string, Tile[]>
	self.trackTiles = {}
	---@type table<string, boolean>
	self.switches = {}
	---The track of each switch, keyed by the switch IDs. A switch drawn without a track ID has none.
	---@type table<string, string>
	self.switchesToTracks = {}
	---The tile of each switch, keyed by the switch IDs.
	---@type table<string, Tile>
	self.switchTiles = {}
	---The tile of the semaphore.
	---@type Tile?
	self.semaphoreTile = nil
	---@type string
	self.semaphore = nil
	---@type Speed
	self.speed = nil
	---@type boolean
	self.w24 = false
	---Whether the route leads onto the track of the opposite direction (a tile with `Tile.targetW24`), so that the train shows the Pc2 signal
	---at its head there, whether the semaphore can show the W24 sign or not.
	self.pc2 = false
	---The tracks the route leads to out of the schematic, shown by the W26 sign: `true` for suburban ones, `false` for long-distance ones,
	---or `nil` if the route does not lead out of the schematic, see `Tile:leadsToSuburbanTracks()`.
	---@type boolean?
	self.w26 = nil
	---@type string|Speed
	self.next = nil
	---The key of who the route is for, as the pathfinder has been told it (see `Pathfinder:setHolder()`), or `nil` for a route set by hand:
	---the tracks held for others are kept off (see `:getProblems()`).
	---@type string?
	self.holder = nil
	---Whether this itinerary is for the substitute signal (Sz) the dispatcher lights by hand (see `Pathfinder:setSubstitute()`): it is set
	---over occupied tracks, forced switches and the line track behind it whatever its state, but not over a reserved track or one held
	---for others, nor does it throw a switch which cannot be thrown (see `:getProblems()`).
	self.substitute = false
end

---Adds a track to this itinerary. Duplicates are ignored, but their tiles are kept.
---@param name string The track ID.
---@param tile Tile? The tile of the path on that track.
function Itinerary:addTrack(name, tile)
	if not self.tracks[name] then
		self.tracks[name] = true
		table.insert(self.trackList, name)
		self.trackTiles[name] = {}
	end
	if tile then
		table.insert(self.trackTiles[name], tile)
	end
end

---Adds a switch to this itinerary.
---@param name string The switch ID.
---@param state boolean `false` = "-", `true` = "+".
---@param track string? The track ID associated with this switch, `nil` for a switch drawn without one.
---@param tile Tile? The tile of the switch.
function Itinerary:addSwitch(name, state, track, tile)
	self.switches[name] = state
	self.switchesToTracks[name] = track
	self.switchTiles[name] = tile
end

---Sets the starting semaphore on this itinerary.
---@param name string The semaphore ID.
---@param tile Tile? The tile of the semaphore.
function Itinerary:setSemaphore(name, tile)
	self.semaphore = name
	self.semaphoreTile = tile
end

---Sets the speed of this itinerary.
---@param speed integer The speed for the semaphore to display.
function Itinerary:setSpeed(speed)
	self.speed = speed
end

---Decreases the speed of this itinerary. Speeds like Ms2, Sz, etc. are untouched.
---@param speed integer The speed for the semaphore to be decreased to.
function Itinerary:decreaseSpeed(speed)
	self.speed = not SpeedUtils.isSignalCode(self.speed) and math.min(self.speed, speed) or self.speed
end

---Sets whether to display the W24 sign when this itinerary is dispatched.
---@param w24 boolean Whether the W24 signal should be displayed.
function Itinerary:setW24(w24)
	self.w24 = w24
end

---Sets whether the route leads onto the track of the opposite direction, see `pc2`.
---@param pc2 boolean Whether it does.
function Itinerary:setPc2(pc2)
	self.pc2 = pc2
end

---Sets the tracks the route leads to out of the schematic, shown by the W26 sign, see `w26`.
---@param w26 boolean? `true` for suburban tracks, `false` for long-distance ones, `nil` if the route does not lead out of the schematic.
function Itinerary:setW26(w26)
	self.w26 = w26
end

---Sets the next semaphore or speed on this itinerary.
---@param next string|integer The next semaphore ID or speed.
function Itinerary:setNext(next)
	self.next = next
end

---Returns what keeps this itinerary from being dispatched now, in the order of the path, or an empty list if nothing does:
---the line track behind it (see `:getLineProblem()`), a track which is reserved, held for someone else (see `TrackHold`; for a route set
---by hand, only a track of the way past a substitute signal, as the dispatcher may set a route over the others), or occupied (unless
---the route is for shunting, Ms2),
---a forced switch ("rozprucie"), a switch which would have to be thrown while its track is not clear or is held for the way past
---a substitute signal (see `TrackHoldReason.SUBSTITUTE`), and the semaphore if it does not
---show a stop signal. An itinerary for the substitute signal lit by hand (see `.substitute`) does not mind the line track behind it,
---the occupied tracks, nor a forced switch which lies as it should. The tracks are checked in the order of the path, and the switches in the order of their IDs, so that the same
---problems are found each time.
---@return ItineraryProblem[]
function Itinerary:getProblems()
	---@type ItineraryProblem[]
	local problems = {}
	local lineProblem = not self.substitute and self:getLineProblem()
	if lineProblem then
		table.insert(problems, lineProblem)
	end
	for i, trackID in ipairs(self.trackList) do
		local track = _Obj:getTrack(trackID)
		local tiles = self.trackTiles[trackID] or {}
		if not track then
			_Log.write(string.format("Track `%s` not controlled", trackID), Severity.WARNING)
		elseif track.reserved then
			local semaphore = track.semaphore
			local text = semaphore and Message("itinerary.reservedBy", {track = trackID, semaphore = semaphore.id}) or Message("itinerary.reserved", {track = trackID})
			table.insert(problems, {text = text, tiles = tiles})
		elseif self:isHeldForOthers(trackID) then
			local hold = assert(_Obj:getTrackHold(trackID))
			table.insert(problems, {text = Message("itinerary.held", {track = trackID, holder = TrackHold.describe(hold)}), tiles = tiles})
		elseif track.occupied and self.speed ~= Speed.MS2 and not self.substitute then
			local train = _Obj:getTrackTrain(track)
			local text = train and Message("itinerary.occupiedBy", {track = trackID, train = train}) or Message("itinerary.occupied", {track = trackID})
			table.insert(problems, {text = text, tiles = tiles})
		end
	end
	-- We cannot switch a switch when a train is under it.
	-- This only really matters for shunting, but absolutely shouldn't be neglected.
	-- All switches of the route are checked, also the ones drawn without a track ID: only their track cannot be checked.
	for i, switchID in ipairs(Utils.tableGetSortedKeys(self.switches)) do
		local trackID = self.switchesToTracks[switchID]
		local switch = _Obj:assertGetSwitch(switchID)
		local tiles = {self.switchTiles[switchID]}
		local track = trackID and _Obj:assertGetTrack(trackID)
		-- A forced switch ("rozprucie") is out of service until it is unforced, so no signal may lead over it.
		if switch.forced and not (self.substitute and switch.state == self.switches[switchID]) then
			table.insert(problems, {text = Message("itinerary.switchForced", {switch = switchID}), tiles = tiles})
		elseif track and (not track:isClear() or Itinerary.isSubstituteHeld(trackID)) and switch.state ~= self.switches[switchID] then
			table.insert(problems, {text = Message("itinerary.switchTrackNotClear", {switch = switchID, track = trackID}), tiles = tiles})
		end
	end
	-- The semaphore must be displaying a stop signal.
	local semaphore = _Obj:assertGetSemaphore(self.semaphore)
	if not semaphore:isStop() then
		table.insert(problems, {text = Message("itinerary.semaphoreNotStop", {semaphore = self.semaphore}), tiles = {self.semaphoreTile}})
	end
	return problems
end

---Returns whether the given track is held for the way past a semaphore showing the substitute signal (see `TrackHoldReason.SUBSTITUTE`),
---so that no switch is thrown under it.
---@param trackID string The track.
---@return boolean
function Itinerary.isSubstituteHeld(trackID)
	local hold = _Obj.getTrackHold and _Obj:getTrackHold(trackID)
	return hold ~= nil and hold.reason == TrackHoldReason.SUBSTITUTE
end

---Returns whether the given track is held for someone else than the one this route is for, so that it is not set (see `:getProblems()`).
---@private
---@param trackID string The track.
---@return boolean
function Itinerary:isHeldForOthers(trackID)
	local hold = _Obj.getTrackHold and _Obj:getTrackHold(trackID)
	if not TrackHold.isOthers(hold, self.holder) then
		return false
	end
	return self.holder ~= nil or assert(hold).reason == TrackHoldReason.SUBSTITUTE
end

---Returns what keeps this itinerary from leading onto the line track behind it, or `nil` if nothing does: a closed track
---(see `ObjectsBase:isLineClosedFor()`), unless a train is admitted onto it, as the route may be for that train, or a blockade set the other way than the train goes onto it (see `MapIndex:getBlockadeEntry()`),
---shown on the tiles of that line track. A blockade set off (`BlockadeDirection.OFF`) lets the trains in either way. This holds for
---every route, also one asked for by hand; the dispatchers turn the blockade for their trains before (see `DispatcherTrain:letOntoLine()`).
---@return ItineraryProblem?
function Itinerary:getLineProblem()
	for i, trackID in ipairs(self.trackList) do
		-- Only the server indexes the blockades.
		---@diagnostic disable-next-line: undefined-global
		local blockade, direction = _MapIndex:getBlockadeEntry(trackID)
		local tiles = self.trackTiles[trackID] or {}
		if blockade and _Obj:isLineClosedFor(blockade) then
			return {text = Message("itinerary.blockadeClosed", {blockade = blockade.id}), tiles = tiles}
		elseif blockade and blockade.direction ~= direction and blockade.direction ~= BlockadeDirection.OFF then
			return {text = Message("itinerary.blockadeOtherWay", {blockade = blockade.id}), tiles = tiles}
		end
	end
	return nil
end

---Returns what keeps this itinerary from being dispatched now, the first problem found by `:getProblems()`, or `nil` if nothing does.
---@return ItineraryProblem?
function Itinerary:getProblem()
	local problem = self:getProblems()[1]
	if problem then
		_Log.write(string.format("Cannot dispatch itinerary from %s: %s", self.semaphore, problem.text), Severity.INFO)
	end
	return problem
end

---Returns whether this Itinerary can be dispatched, and the first problem if it cannot, see `:getProblem()`.
---@return boolean, ItineraryProblem?
function Itinerary:canBeDispatched()
	local problem = self:getProblem()
	return problem == nil, problem
end

---Dispatches this Itinerary if it can be dispatched.
function Itinerary:dispatch()
	if not self:canBeDispatched() then
		return
	end
	local semaphore = _Obj:assertGetSemaphore(self.semaphore)
	assert(self.speed, "Speed missing")
	-- Reserve all tracks, each one after the previous one of the path, so that the tracks know the order of the route.
	local prev = nil
	for i, trackID in ipairs(self.trackList) do
		local track = _Obj:assertGetTrack(trackID)
		track:reserve(semaphore, prev)
		prev = track
	end
	-- Switch all switches, in the order of their IDs, so that the simulator gets the same events each time.
	for i, switch in ipairs(Utils.tableGetSortedKeys(self.switches)) do
		_Obj:assertGetSwitch(switch):setState(self.switches[switch])
	end
	-- Dispatch the semaphore.
	semaphore:setW24(self.w24)
	-- The substitute signal shows no W26 sign, as it sets no route (see `SubstituteWays`).
	-- (Not `and`/`or`: `false` is the sign of the long-distance tracks.)
	if self.speed == Speed.SZ then
		semaphore:setW26(nil)
	else
		semaphore:setW26(self.w26)
	end
	semaphore:setSpeed(self.speed, _ResolveSemaphore(self.next))
end

---Prints diagnostic information for this itinerary.
function Itinerary:examine()
	_Log.write("Itinerary information:", Severity.DEBUG)
	_Log.write(" - Semaphore: " .. self.semaphore .. " (speed: " .. tostring(self.speed) .. ", W24: " .. tostring(self.w24) .. ", W26: " .. tostring(self.w26) .. ", next: " .. tostring(self.next) .. ")", Severity.DEBUG)
	_Log.write(" - Tracks: " .. table.concat(Utils.tableGetSortedKeys(self.tracks), ", "), Severity.DEBUG)
	_Log.write(" - Switches:", Severity.DEBUG)
	for i, switch in ipairs(Utils.tableGetSortedKeys(self.switches)) do
		_Log.write("   - " .. switch .. (self.switches[switch] and "+" or "-") .. " => " .. (self.switchesToTracks[switch] or "no track"), Severity.DEBUG)
	end
end

return Itinerary