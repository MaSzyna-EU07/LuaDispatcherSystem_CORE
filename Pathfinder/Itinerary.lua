local Class = require("lua.core.class")
local Speed = require("lua.core.Enums.Speed")

---A tile-agnostic class which is the result of pathfinding.
---Itineraries are currently fully transient; this might change in the future but without compromising the automation (i.e. caching is a viable option).
---@class Itinerary : Class
---@overload fun(): Itinerary
local Itinerary = Class:derive("Itinerary")

function Itinerary:new()
    ---@type table<string, true>
    self.tracks = {}
    ---The tracks in the order of the path, from the semaphore onwards.
    ---@type string[]
    self.trackList = {}
    ---@type table<string, boolean>
    self.switches = {}
    ---The track of each switch, keyed by the switch IDs. A switch drawn without a track ID has none.
    ---@type table<string, string>
    self.switchesToTracks = {}
    ---@type string
    self.semaphore = nil
    ---@type Speed
    self.speed = nil
    ---@type boolean
    self.w24 = false
    ---The tracks the route leads to out of the schematic, shown by the W26 sign: `true` for suburban ones, `false` for long-distance ones,
    ---or `nil` if the route does not lead out of the schematic, see `Tile:leadsToSuburbanTracks()`.
    ---@type boolean?
    self.w26 = nil
    ---@type string|Speed
    self.next = nil
end

---Adds a track to this itinerary. Duplicates are ignored.
---@param name string The track ID.
function Itinerary:addTrack(name)
    if not self.tracks[name] then
        self.tracks[name] = true
        table.insert(self.trackList, name)
    end
end

---Adds a switch to this itinerary.
---@param name string The switch ID.
---@param state boolean `false` = "-", `true` = "+".
---@param track string? The track ID associated with this switch, `nil` for a switch drawn without one.
function Itinerary:addSwitch(name, state, track)
    self.switches[name] = state
    self.switchesToTracks[name] = track
end

---Sets the starting semaphore on this itinerary.
---@param name string The semaphore ID.
function Itinerary:setSemaphore(name)
    self.semaphore = name
end

---Sets the speed of this itinerary.
---@param speed integer The speed for the semaphore to display.
function Itinerary:setSpeed(speed)
    self.speed = speed
end

---Decreases the speed of this itinerary. Speeds like Ms2, Sz, etc. are untouched.
---@param speed integer The speed for the semaphore to be decreased to.
function Itinerary:decreaseSpeed(speed)
    self.speed = self.speed > 9 and math.min(self.speed, speed) or self.speed
end

---Sets whether to display the W24 sign when this itinerary is dispatched.
---@param w24 boolean Whether the W24 signal should be displayed.
function Itinerary:setW24(w24)
    self.w24 = w24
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

---Returns whether this Itinerary can be dispatched.
---@return boolean
function Itinerary:canBeDispatched()
    -- All tracks must be clear. They are checked in the order of the path, and the switches in the order of their IDs,
    -- so that the same problem is reported each time.
    for i, trackID in ipairs(self.trackList) do
        local track = _Obj:getTrack(trackID)
        -- Ms2 allows tracks to be occupied, but any reserved track will fail the check no matter what.
        if track and ((track.occupied and self.speed ~= Speed.MS2) or track.reserved) then
            _Log.write(string.format("Cannot dispatch itinerary from %s: track %s is occupied", self.semaphore, trackID))
            return false
        end
        if not track then
            _Log.write(string.format("WARNING: track `%s` not controlled!", trackID))
        end
    end
    -- We cannot switch a switch when a train is under it.
    -- This only really matters for shunting, but absolutely shouldn't be neglected.
    -- All switches of the route are checked, also the ones drawn without a track ID: only their track cannot be checked.
    for i, switchID in ipairs(_Utils.tableGetSortedKeys(self.switches)) do
        local trackID = self.switchesToTracks[switchID]
        local switch = _Obj:assertGetSwitch(switchID)
        -- A forced switch ("rozprucie") is out of service until it is unforced, so no signal may lead over it.
        if switch.forced then
            _Log.write(string.format("Cannot dispatch itinerary from %s: switch %s is forced", self.semaphore, switchID))
            return false
        end
        local track = trackID and _Obj:assertGetTrack(trackID)
        if track and not track:isClear() and switch.state ~= self.switches[switchID] then
            _Log.write(string.format("Cannot dispatch itinerary from %s: switch %s cannot be freely switched", self.semaphore, switchID))
            return false
        end
    end
    -- The semaphore must be displaying a stop signal.
    local semaphore = _Obj:assertGetSemaphore(self.semaphore)
    if not semaphore:isStop() then
        _Log.write(string.format("Cannot dispatch itinerary from %s: semaphore not displaying stop signal", self.semaphore))
        return false
    end
    return true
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
    for i, switch in ipairs(_Utils.tableGetSortedKeys(self.switches)) do
        _Obj:assertGetSwitch(switch):setState(self.switches[switch])
    end
    -- Dispatch the semaphore.
    semaphore:setW24(self.w24)
    semaphore:setW26(self.w26)
    semaphore:setSpeed(self.speed, _ResolveSemaphore(self.next))
end

---Prints diagnostic information for this itinerary.
function Itinerary:examine()
    _Log.write("Itinerary information:")
    _Log.write(" - Semaphore: " .. self.semaphore .. " (speed: " .. tostring(self.speed) .. ", W24: " .. tostring(self.w24) .. ", W26: " .. tostring(self.w26) .. ", next: " .. tostring(self.next) .. ")")
    _Log.write(" - Tracks: " .. table.concat(_Utils.tableGetSortedKeys(self.tracks), ", "))
    _Log.write(" - Switches:")
    for i, switch in ipairs(_Utils.tableGetSortedKeys(self.switches)) do
        _Log.write("   - " .. switch .. (self.switches[switch] and "+" or "-") .. " => " .. (self.switchesToTracks[switch] or "no track"))
    end
end

return Itinerary