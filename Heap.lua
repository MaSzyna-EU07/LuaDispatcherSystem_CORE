local Class = require("lua.core.class")

---A binary heap: a priority queue which gives back the smallest of its items first.
---What is smaller is told by the function given when the heap is created. Adding an item and taking the smallest one out
---both take a logarithmic time. Items which are equal by that function come out in no particular order,
---so a function which tells all items apart (e.g. by the order they have been added as the last criterion) makes the order fixed.
---@class Heap<T> : Class
---@overload fun(isBefore: fun(a: T, b: T): boolean): Heap<T>
local Heap = Class:derive("Heap")

---Creates a new, empty heap.
---@param isBefore fun(a: T, b: T): boolean Returns whether the first item goes out before the second one.
function Heap:new(isBefore)
    self.isBefore = isBefore
    ---The items, each one going out no later than its children at `2 * i` and `2 * i + 1`.
    ---@type T[]
    self.items = {}
end

---Returns the number of items in this heap.
---@return integer
function Heap:size()
    return #self.items
end

---Returns whether this heap has no items.
---@return boolean
function Heap:isEmpty()
    return #self.items == 0
end

---Returns the smallest item of this heap without taking it out, or `nil` if the heap is empty.
---@return T?
function Heap:peek()
    return self.items[1]
end

---Adds an item to this heap.
---@param item T The item. Must not be `nil`.
function Heap:push(item)
    local items = self.items
    local i = #items + 1
    items[i] = item
    -- Move the item up while it goes out before its parent.
    while i > 1 do
        local parent = math.floor(i / 2)
        if not self.isBefore(items[i], items[parent]) then
            break
        end
        items[i], items[parent] = items[parent], items[i]
        i = parent
    end
end

---Takes the smallest item out of this heap and returns it, or returns `nil` if the heap is empty.
---@return T?
function Heap:pop()
    local items = self.items
    local count = #items
    if count == 0 then
        return nil
    end
    local top = items[1]
    items[1] = items[count]
    items[count] = nil
    count = count - 1
    -- Move the item put on the top down while one of its children goes out before it.
    local i = 1
    while true do
        local left, right = 2 * i, 2 * i + 1
        local smallest = i
        if left <= count and self.isBefore(items[left], items[smallest]) then
            smallest = left
        end
        if right <= count and self.isBefore(items[right], items[smallest]) then
            smallest = right
        end
        if smallest == i then
            break
        end
        items[i], items[smallest] = items[smallest], items[i]
        i = smallest
    end
    return top
end

return Heap
