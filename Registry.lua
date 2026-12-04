local Class = require("lua.core.class")

---A collection of the objects of one kind, keyed by their IDs, e.g. the tracks. `Objects` of each side keeps one for each kind,
---and its typed functions (e.g. `_Obj:getTrack()`) pass through to it.
---The IDs of some kinds are case-insensitive (the tracks, the switches, the semaphores, as the simulator names its events in lowercase):
---they are kept in lowercase, and the list of the IDs gives them so.
---@class Registry : Class
---@overload fun(kind: string, lowercase: boolean?): Registry
local Registry = Class:derive("Registry")

---Creates an empty collection.
---@param kind string The name of the kind of the objects, for the error messages, e.g. `"track"`.
---@param lowercase boolean? Whether the IDs are case-insensitive.
function Registry:new(kind, lowercase)
	self.kind = kind
	self.lowercase = lowercase
	---The objects, keyed by their IDs, in lowercase for a case-insensitive kind.
	---@type table<string, any>
	self.items = {}
end

---Returns the key the given ID is kept under.
---@private
---@param id string The ID.
---@return string
function Registry:getKey(id)
	return self.lowercase and string.lower(id) or id
end

---Puts the given object into this collection under the given ID, replacing the one there, and returns it.
---@generic T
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
---@param id string? The ID.
---@return any
function Registry:get(id)
	return id and self.items[self:getKey(id)]
end

---Returns the object of the given ID, or throws an error if there is none.
---@param id string? The ID.
---@return any
function Registry:assertGet(id)
	local item = self:get(id)
	assert(item ~= nil, string.format("Tried to access a nonexistent %s: %s", self.kind, tostring(id)))
	return item
end

---Returns the IDs of the objects in this collection, sorted alphabetically: in lowercase for a case-insensitive kind.
---@return string[]
function Registry:getList()
	return _Utils.tableGetSortedKeys(self.items)
end

---Removes all objects from this collection.
function Registry:clear()
	_Utils.emptyTable(self.items)
end

return Registry
