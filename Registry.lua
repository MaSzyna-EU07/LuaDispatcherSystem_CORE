local Class = require("lua.core.class")
local Utils = require("lua.core.utils")

---A collection of the objects of one kind, keyed by their IDs, e.g. the tracks. `Objects` of each side keeps one for each kind,
---and its typed functions (e.g. `_Obj:getTrack()`) pass through to it.
---The IDs of some kinds are case-insensitive (the tracks, the switches, the semaphores, as the simulator names its events in lowercase):
---they are kept in lowercase, and the list of the IDs gives them so.
---The kind of the objects is the parameter of the class: a field holding the tracks is a `Registry<Track>`, so that `:get()` gives a `Track?`.
---@class Registry<T> : Class
---@overload fun(kind: string, lowercase: boolean?): Registry
local Registry = Class:derive("Registry")

---Creates an empty collection.
---@param kind string The name of the kind of the objects, for the error messages, e.g. `"track"`.
---@param lowercase boolean? Whether the IDs are case-insensitive.
function Registry:new(kind, lowercase)
	self.kind = kind
	self.lowercase = lowercase
	---The objects, keyed by their IDs, in lowercase for a case-insensitive kind.
	---@type table<string, T>
	self.items = {}
end

---Returns the key the given ID is kept under.
---@private
---@param id string The ID.
---@return string
function Registry:getKey(id)
	return self.lowercase and Utils.deviceKey(id) or id
end

---Puts the given object into this collection under the given ID, replacing the one there, and returns it.
---@param id string The ID.
---@param item T The object.
---@return T
function Registry:set(id, item)
	self.items[self:getKey(id)] = item
	return item
end

---Removes the object of the given ID from this collection, if it is there.
---@param id string The ID.
function Registry:remove(id)
	self.items[self:getKey(id)] = nil
end

---Returns the object of the given ID, or `nil` if there is none or no ID is given.
---The ID is `string|nil` rather than `string?`, which LuaLS takes for `string` in a generic class.
---@param id string|nil The ID.
---@return T?
function Registry:get(id)
	return id and self.items[self:getKey(id)]
end

---Returns the object of the given ID, or throws an error if there is none.
---@param id string|nil The ID, see `:get()`.
---@return T
function Registry:assertGet(id)
	local item = self:get(id)
	assert(item ~= nil, string.format("Tried to access a nonexistent %s: %s", self.kind, tostring(id)))
	return item
end

---Returns the objects of this collection, keyed by their IDs (in lowercase for a case-insensitive kind), to go through them in no order.
---@return table<string, T>
function Registry:getItems()
	return self.items
end

---Returns the IDs of the objects in this collection, sorted alphabetically: in lowercase for a case-insensitive kind.
---@return string[]
function Registry:getList()
	return Utils.tableGetSortedKeys(self.items)
end

---Removes all objects from this collection.
function Registry:clear()
	Utils.emptyTable(self.items)
end

return Registry
