local Class = require("lua.core.class")

---A route found by the pathfinder: its itineraries in their order, each one from a semaphore to the next one (see `Itinerary`).
---A route set in part has the semaphore where the rest of it starts, see `rest`.
---@class Route : Class
---@overload fun(itineraries: Itinerary[], rest: string?): Route
local Route = Class:derive("Route")

---Creates a new route from the given itineraries.
---@param itineraries Itinerary[] The itineraries, in the order of the route.
---@param rest string? The semaphore where the rest of the route starts, if this is only a part of it.
function Route:new(itineraries, rest)
    ---The itineraries, in the order of the route.
    ---@type Itinerary[]
    self.itineraries = itineraries
    ---The semaphore where the rest of the route starts, if this is only a part of it, e.g. up to the semaphore whose way on is taken.
    ---@type string?
    self.rest = rest
end

---Returns the number of the itineraries of this route.
---@return integer
function Route:count()
    return #self.itineraries
end

---Returns the semaphore this route starts from, or `nil` if it has no itineraries.
---@return string?
function Route:getStartSemaphore()
    local first = self.itineraries[1]
    return first and first.semaphore
end

---Returns the first track of this route, which a train enters when it passes the semaphore it starts from, or `nil` if there is none.
---@return string?
function Route:getFirstTrack()
    local first = self.itineraries[1]
    return first and first.trackList[1]
end

---Returns the last track of the given itinerary of this route, the one in front of the semaphore of the next one, or `nil` if there is none.
---@param index integer The index of the itinerary.
---@return string?
function Route:getLastTrackOf(index)
    local itinerary = self.itineraries[index]
    return itinerary and itinerary.trackList[#itinerary.trackList]
end

---Returns the tracks of this route in their order.
---@return string[]
function Route:getTrackList()
    local list = {}
    for i, itinerary in ipairs(self.itineraries) do
        for j, trackID in ipairs(itinerary.trackList) do
            table.insert(list, trackID)
        end
    end
    return list
end

---Returns the tracks of this route as a set.
---@return table<string, true>
function Route:getTracks()
    ---@type table<string, true>
    local tracks = {}
    for i, itinerary in ipairs(self.itineraries) do
        for trackID, _ in pairs(itinerary.tracks) do
            tracks[trackID] = true
        end
    end
    return tracks
end

---Returns the lowest speed of this route.
---@return number
function Route:getSpeed()
    local speed = math.huge
    for i, itinerary in ipairs(self.itineraries) do
        speed = math.min(speed, itinerary.speed)
    end
    return speed
end

---Returns everything which keeps this route from being set now, in its order: the problems of each itinerary
---(see `Itinerary:getProblems()`), each one once.
---@return ItineraryProblem[]
function Route:getProblems()
    local problems, seen = {}, {}
    for i, itinerary in ipairs(self.itineraries) do
        for j, problem in ipairs(itinerary:getProblems()) do
            -- The same problem is told once, e.g. a track of two itineraries: the texts are compared, as each problem is a message of its own.
            if not seen[tostring(problem.text)] then
                seen[tostring(problem.text)] = true
                table.insert(problems, problem)
            end
        end
    end
    return problems
end

---Returns the part of this route from its start up to the given itinerary, without it: the route up to the semaphore that itinerary
---starts from, which is where the rest starts.
---@param index integer The index of the first itinerary left out.
---@return Route
function Route:upTo(index)
    local part = {}
    for i = 1, index - 1 do
        table.insert(part, self.itineraries[i])
    end
    local next = self.itineraries[index]
    return Route(part, next and next.semaphore or self.rest)
end

---Returns the rest of this route from the given itinerary on.
---@param index integer The index of the first itinerary of the rest.
---@return Route
function Route:from(index)
    local rest = {}
    for i = index, #self.itineraries do
        table.insert(rest, self.itineraries[i])
    end
    return Route(rest, self.rest)
end

---Returns this route up to its last semaphore, where the rest starts, or `nil` if it has only one itinerary, e.g. as the train
---stands in front of that semaphore already.
---@return Route?
function Route:withoutLast()
    if #self.itineraries < 2 then
        return nil
    end
    return self:upTo(#self.itineraries)
end

---Prints diagnostic information for each itinerary of this route.
function Route:examine()
    for i, itinerary in ipairs(self.itineraries) do
        itinerary:examine()
    end
end

return Route
