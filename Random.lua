local Class = require("lua.core.class")

---A generator of random numbers with its own state, which gives the same numbers for the same seed.
---
---A decision should take its numbers from a generator derived for it (`:derive()`), keyed by what it is about, e.g. the train
---and the station. Such a generator depends only on the seed of its parent and the keys, not on the numbers the parent
---or any other generator has given before. So a decision comes out the same when it is made again, whatever happened
---in between and in whatever order, e.g. when a session is replayed with the same seed.
---
---The numbers come from the Park–Miller generator (multiplier 48271, modulus 2^31 - 1). It needs only arithmetic on numbers,
---whose products fit in a double exactly, so it gives the same numbers in the simulator, in LÖVE and in the tests.
---It is good enough for decisions, not for anything which needs secure numbers.
---@class Random : Class
---@overload fun(seed: integer): Random
local Random = Class:derive("Random")

local MODULUS = 2147483647
local MULTIPLIER = 48271
---How many numbers a derived generator skips before giving any, so that close seeds do not give close first numbers.
local WARM_UP = 4

---Creates a new generator.
---@param seed integer The seed. Any integer; it is brought into the range of the generator.
function Random:new(seed)
    self.seed = seed
    self.state = math.floor(seed) % (MODULUS - 1) + 1
end

---Returns the seed of this generator.
---@return integer
function Random:getSeed()
    return self.seed
end

---Advances the state of this generator and returns it, an integer from 1 to 2^31 - 2.
---@private
---@return integer
function Random:next()
    self.state = self.state * MULTIPLIER % MODULUS
    return self.state
end

---Returns a random number from 0 (inclusive) to 1 (exclusive).
---@return number
function Random:float()
    return (self:next() - 1) / (MODULUS - 1)
end

---Returns a random integer from `a` to `b`, both inclusive.
---@param a integer The lowest number.
---@param b integer The highest number. Must not be lower than `a`.
---@return integer
function Random:int(a, b)
    assert(b >= a, string.format("Random:int(%s, %s): the range is empty", a, b))
    return a + math.floor(self:float() * (b - a + 1))
end

---Returns a random element of the given list, or `nil` if it is empty.
---@generic T
---@param list T[] The list.
---@return T?
function Random:pick(list)
    if #list == 0 then
        return nil
    end
    return list[self:int(1, #list)]
end

---Shuffles the given list in place, each order being equally likely, and returns it.
---@generic T
---@param list T[] The list.
---@return T[]
function Random:shuffle(list)
    for i = #list, 2, -1 do
        local j = self:int(1, i)
        list[i], list[j] = list[j], list[i]
    end
    return list
end

---Returns a random index of the given list of weights, each one being as likely as its weight.
---For example, `{1, 2, 3}` gives `1` 1/6 of the time, `2` 2/6 of the time and `3` 3/6 of the time.
---@param weights number[] The weights. Must not be negative, and at least one must be positive.
---@return integer
function Random:weighted(weights)
    local total = 0
    for i, weight in ipairs(weights) do
        total = total + weight
    end
    assert(total > 0, "Random:weighted(): no positive weight")
    local n = self:float() * total
    for i, weight in ipairs(weights) do
        if n < weight then
            return i
        end
        n = n - weight
    end
    -- Only reached through rounding errors.
    return #weights
end

---Returns a new generator for the given keys, e.g. `random:derive("overtaking", "TMS1", "Sul", "EIC1")`.
---It depends only on the seed of this generator and the keys, not on the numbers this generator has given.
---@param ... string|number The keys.
---@return Random
function Random:derive(...)
    -- The djb2 hash of the seed and the keys, separated so that e.g. ("ab", "c") and ("a", "bc") differ, modulo 2^32.
    local hash = 5381
    local text = tostring(self.seed)
    for i = 1, select("#", ...) do
        text = text .. "\0" .. tostring((select(i, ...)))
    end
    for i = 1, #text do
        hash = (hash * 33 + text:byte(i)) % 4294967296
    end
    local random = Random(hash)
    for i = 1, WARM_UP do
        random:next()
    end
    return random
end

return Random
