local Class = require("lua.core.class")
local TimetableStopState = require("lua.core.Enums.TimetableStopState")

---A timetable of a single train: its stations with planned and actual times, and the train's progress through them.
---
---This is the part shared by the server and the client. The server extends it to build it from the timetable data,
---track the train and export the timetable to the simulator. The client fills it in with the data sent by the server.
---A timetable can also have no stations at all, if only the train number is known (e.g. when the timetable comes from the scenario file).
---@class Timetable : Class
---@overload fun(id: string): Timetable
local Timetable = Class:derive("Timetable")

---@class TimetableEntry
---@field name string Station name.
---@field track string? Track this train should stop on or go through. The train is not guaranteed to go exactly there, though.
---@field arrival Time? The arrival time. May be absent if the train is not stopping there.
---@field arrivalAct Time? The actual arrival time. Counted when the train enters the station track.
---@field departure Time? The departure time. May be absent if this is the final stop.
---@field departureAct Time? The actual departure time. Counted when the train leaves the station track.
---@field speed integer? Specifies a new maximum speed. Due to how MaSzyna works, this applies BEFORE the station, not after it.
---@field km number? Kilometer this station is on.
---@field tracks 1|2? If specified, specifies the new amount of tracks on the route past this station.
-- TODO: Add a line number
-- TODO: Add radio channel number
-- TODO: Add blockade type
-- TODO: Add station type
-- TODO: Add station description

---The priority of each train category: 3 for express and long-distance trains, 2 for regional trains.
local CATEGORY_PRIORITIES = {
    EIC = 3, EIP = 3, EC = 3, EN = 3, IC = 3, TLK = 3, MP = 3, EX = 3,
    R = 2, RE = 2, OS = 2, KD = 2, KS = 2, KM = 2, SKM = 2,
}
---The priority by the first letter of the train number, if its category is not known.
local LETTER_PRIORITIES = {E = 3, M = 3, R = 2}
---The maximum speeds of the trains which have no speed in their timetables, in km/h, by their priority.
Timetable.DEFAULT_SPEEDS = {[1] = 80, [2] = 120, [3] = 160}

---Creates a new, empty Timetable.
---@param id string Timetable ID (train number).
function Timetable:new(id)
    self.id = id
    -- TODO: Add loco type, loco haul and required brake force to the timetable data
    ---@type string?
    self.category = nil
    ---@type string?
    self.name = nil
    ---@type string?
    self.line = nil
    ---@type TimetableEntry[]
    self.stations = {}
    self.currentStation = 1 -- Index of the current station, or the next station.
end

--####################################################--
---------------- M O D I F I C A T I O N ---------------
--####################################################--

---Sets the timetable header.
---Removes all stations and resets the progress, as this means that a new timetable has been issued for this train.
---The stations should be filled in with `:setStop()` afterwards.
---@param category string? The train category.
---@param name string? The train name.
---@param line string? The train line.
function Timetable:setHeader(category, name, line)
    self.category = category
    self.name = name
    self.line = line
    self.stations = {}
    self.currentStation = 1
end

---Sets the planned data of a single station.
---@param index integer The station index, starting from 1.
---@param entry TimetableEntry The station data.
function Timetable:setStop(index, entry)
    self.stations[index] = entry
end

---Sets the actual arrival and departure times of a single station. Does nothing if there is no such station.
---@param index integer The station index, starting from 1.
---@param arrivalAct Time? The actual arrival time, if the train has arrived.
---@param departureAct Time? The actual departure time, if the train has departed.
function Timetable:setStopProgress(index, arrivalAct, departureAct)
    local entry = self.stations[index]
    if not entry then
        return
    end
    entry.arrivalAct = arrivalAct
    entry.departureAct = departureAct
end

---Sets the station the train is currently at or heading to.
---@param index integer The station index, starting from 1.
function Timetable:setCurrentStation(index)
    self.currentStation = index
end

--##########################################--
---------------- Q U E R I E S ---------------
--##########################################--

---Returns whether this timetable has any stations, i.e. whether more than just the train number is known.
---@return boolean
function Timetable:hasStations()
    return #self.stations > 0
end

---Returns the name of the first station in this timetable. The timetable must have at least one station.
---@return string
function Timetable:getFirstStationName()
    return self.stations[1].name
end

---Returns the name of the final station in this timetable. The timetable must have at least one station.
---@return string
function Timetable:getFinalStationName()
    return self.stations[#self.stations].name
end

---Returns `true` if the train has arrived to the final station.
---@return boolean
function Timetable:isFinished()
    local finalEntry = self.stations[#self.stations]
    return finalEntry ~= nil and finalEntry.arrivalAct ~= nil
end

---Returns whether this train is going through the specified station.
---@param station string The station name.
---@return boolean
function Timetable:hasStation(station)
    for i, entry in ipairs(self.stations) do
        if entry.name == station then
            return true
        end
    end
    return false
end

---Returns the list of entries of this timetable with the specified station.
---There can be more than one, for example if the train turns around and goes through the station again.
---@param station string The station name.
---@return TimetableEntry[]
function Timetable:getStationEntries(station)
    local entries = {}
    for i, entry in ipairs(self.stations) do
        if entry.name == station then
            table.insert(entries, entry)
        end
    end
    return entries
end

---Returns the state of the station with the given index, based on the actual times and the current station.
---@param index integer The station index, starting from 1.
---@return TimetableStopState
function Timetable:getStopState(index)
    local entry = self.stations[index]
    if entry and entry.departureAct then
        return TimetableStopState.SERVED
    end
    if index == self.currentStation then
        -- The train is at its first station before departing, even though no arrival has been recorded there.
        -- The final station stays current after the arrival, as the train stands there.
        if entry and (entry.arrivalAct or index == 1) then
            return TimetableStopState.CURRENT
        end
        return TimetableStopState.PENDING
    end
    if index < self.currentStation then
        -- Normally a station which has been left has its departure time, but the train could have been seen there only on the arrival.
        return entry and entry.arrivalAct and TimetableStopState.SERVED or TimetableStopState.SKIPPED
    end
    return TimetableStopState.PENDING
end

---Returns the priority of this train: the higher, the more important it is to let it go first.
---It comes from the category of the train, or the first letter of its number if the category is not known:
---3 for express and long-distance trains (`E`, `M`), 2 for regional trains (`R`), 1 for the other ones (e.g. freight trains, `T`).
---@return integer
function Timetable:getPriority()
    local category = self.category and CATEGORY_PRIORITIES[self.category:upper()]
    return category or LETTER_PRIORITIES[self.id:sub(1, 1):upper()] or 1
end

---Returns whether this train is a regional one (see `:getPriority()`), which takes the suburban tracks where there are any.
---@return boolean
function Timetable:isRegional()
    return self:getPriority() == 2
end

---Returns the maximum speed of this train in km/h: the last one given in this timetable up to the current station,
---the first one given after it if there is none, or a default speed for its priority (see `Timetable.DEFAULT_SPEEDS`).
---@return number
function Timetable:getMaxSpeed()
    local speed = nil
    for i, entry in ipairs(self.stations) do
        if entry.speed and (i <= self.currentStation or not speed) then
            speed = entry.speed
        end
        if i >= self.currentStation and speed then
            break
        end
    end
    return speed or Timetable.DEFAULT_SPEEDS[self:getPriority()]
end

---Returns how many seconds this train needs to go the given distance at its maximum speed.
---@param km number The distance, in kilometers.
---@return number
function Timetable:getRunningTime(km)
    return km / self:getMaxSpeed() * 3600
end

---Returns how many seconds this train will stand at the given stations, by this timetable.
---Only the stations it has not left yet count. At a station where it has arrived, only the time left to its departure counts.
---The stop time is added together for all specified stations.
---@param stations table<string, true> The station names.
---@param now Time The current time.
---@return number
function Timetable:getStoppingTime(stations, now)
    local total = 0
    for i, entry in ipairs(self.stations) do
        if stations[entry.name] and not entry.departureAct and entry.arrival and entry.departure then
            local from = entry.arrivalAct and math.max(entry.arrival:getInt(), now:getInt()) or entry.arrival:getInt()
            total = total + math.max(entry.departure:getInt() - from, 0)
        end
    end
    return total
end

--######################################--
---------------- D E B U G ---------------
--######################################--

---Prints the current state of this timetable to the log.
function Timetable:examine()
    _Log.write("========================================================================================================")
    _Log.write("        > Timetable for train: " .. self.id)
    _Log.write("                         | Arrival             | Departure           |       |       |       |       ")
    _Log.write("     Station             | Plan  | Act   | +/- | Plan  | Act   | +/- | Track | Speed | Km    | Tracks")
    _Log.write("-------------------------|-------|-------|-----|-------|-------|-----|-------|-------|-------|-------")
    for i, station in ipairs(self.stations) do
        local strCurrent = self.currentStation == i and ">>>" or "   "
        local strStation = _Utils.strPad(station.name, 20)
        local strArr = _Utils.strPad(station.arrival and _Time.timeToStrRJ(station.arrival) or "  |  ", 7)
        local strArrAct = _Utils.strPad(station.arrivalAct and _Time.timeToStrRJ(station.arrivalAct) or "", 7)
        local arrDelay = station.arrival and station.arrivalAct and (station.arrivalAct - station.arrival):getInt()
        local strArrDelay = _Utils.strPad(arrDelay and (arrDelay >= 60 and "+" .. math.floor(arrDelay / 60) or tostring(math.floor(arrDelay / 60))) or "", 5)
        local strDep = _Utils.strPad(station.departure and _Time.timeToStrRJ(station.departure) or "", 7)
        local strDepAct = _Utils.strPad(station.departureAct and _Time.timeToStrRJ(station.departureAct) or "", 7)
        local depDelay = station.departure and station.departureAct and (station.departureAct - station.departure):getInt()
        local strDepDelay = _Utils.strPad(depDelay and (depDelay >= 60 and "+" .. math.floor(depDelay / 60) or tostring(math.floor(depDelay / 60))) or "", 5)
        local strTrack = _Utils.strPad(station.track or "", 5)
        local strSpeed = _Utils.strPad(station.speed and tostring(station.speed) or "", 5)
        local strKm = _Utils.strPad(station.km and tostring(station.km) or "", 7)
        local strTracks = _Utils.strPad(station.tracks and tostring(station.tracks) or "", 5)
        _Log.write(string.format("%s %s |%s|%s|%s|%s|%s|%s| %s | %s |%s| %s", strCurrent, strStation, strArr, strArrAct, strArrDelay, strDep, strDepAct, strDepDelay, strTrack, strSpeed, strKm, strTracks))
    end
    _Log.write("========================================================================================================")
end

---Sends an information about this timetable to the log.
---@param text string The message to be written.
---@param severity LogSeverity? The message severity.
function Timetable:say(text, severity)
    _Log.write(string.format("%s: %s", self.id, text), severity)
end

return Timetable
