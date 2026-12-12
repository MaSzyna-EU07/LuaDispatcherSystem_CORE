local Class = require("lua.core.class")
local Heap = require("lua.core.Heap")

---An entry of a search: its cost so far, whether it has been explored, and its number in the order the entries have been added.
---@alias SearchEntry {cost: {total: number}, explored: boolean, order: integer?}

---The entries of a search to be explored, the cheapest one first, of the tiles (see `Pathfinder`) or of the schematics (see `MapPathfinder`
---of the server). Of the entries with the same cost, the one added first goes first, so that the search does not depend on the order in which
---`pairs()` goes through anything, which changes from run to run. An entry explored already, or replaced by a cheaper one, stays in the queue
---and is skipped when it comes to the top, see `:peek()`.
---@class SearchQueue : Class
---@overload fun(): SearchQueue
local SearchQueue = Class:derive("SearchQueue")

---Returns whether the first entry is explored before the second one: it costs less, or the same and has been added earlier.
---@param a SearchEntry The first entry.
---@param b SearchEntry The second entry.
---@return boolean
function SearchQueue.isBefore(a, b)
    if a.cost.total ~= b.cost.total then
        return a.cost.total < b.cost.total
    end
    return a.order < b.order
end

---Creates an empty queue.
function SearchQueue:new()
    ---The number of entries added so far, see `SearchEntry.order`.
    self.count = 0
    ---The entries, see `SearchQueue.isBefore()`. Not `Heap<SearchEntry>`, as LuaLS does not find the methods of a generic class then.
    ---@type Heap
    self.heap = Heap(SearchQueue.isBefore)
end

---Adds the given entry, giving it its number in the order, see `SearchEntry.order`.
---@param entry SearchEntry The entry.
function SearchQueue:push(entry)
    self.count = self.count + 1
    entry.order = self.count
    self.heap:push(entry)
end

---Returns the next entry to be explored, without taking it out: the cheapest one which has not been explored yet and is still the one
---of its place, as the given method of the given owner tells. The others are dropped from the top. Returns `nil` if there is none left.
---@generic T : SearchEntry
---@param isCurrent fun(owner: any, entry: T): boolean Returns whether the entry has not been replaced by another one.
---@param owner any The owner of the method, e.g. the pathfinder.
---@return T?
function SearchQueue:peek(isCurrent, owner)
    while true do
        ---@type SearchEntry?
        local entry = self.heap:peek()
        if not entry then
            return nil
        end
        if not entry.explored and isCurrent(owner, entry) then
            return entry
        end
        self.heap:pop()
    end
end

return SearchQueue
