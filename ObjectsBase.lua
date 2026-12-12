local Class = require("lua.core.class")
local Registry = require("lua.core.Registry")

---The objects of the devices which the shared code reaches through `_Obj` (e.g. `Tile:getTrack()`, `Itinerary`): the tracks, the switches,
---the semaphores and the blockades, each kind in a `Registry`. `Objects` of the server and of the client derive from it, and add the objects
---of their own and the functions which make the objects, as each side has its own classes of them.
---@class ObjectsBase : Class
---@overload fun(): ObjectsBase
local ObjectsBase = Class:derive("ObjectsBase")

---Creates the collections of the devices, empty. The IDs of the tracks, the switches and the semaphores are case-insensitive.
function ObjectsBase:new()
	---@type Registry<Blockade>
	self.blockades = Registry("blockade")
	---@type Registry<Track>
	self.tracks = Registry("track", true)
	---@type Registry<Switch>
	self.switches = Registry("switch", true)
	---@type Registry<Semaphore>
	self.semaphores = Registry("semaphore", true)
end

---Returns a Blockade based on its simulation name, or `nil` if it's not found.
---@param name string? Blockade ID.
---@return Blockade?
function ObjectsBase:getBlockade(name)
	return self.blockades:get(name)
end

---Returns a Blockade based on its simulation name, or throws an error if it's not found.
---@param name string Blockade ID.
---@return Blockade
function ObjectsBase:assertGetBlockade(name)
	return self.blockades:assertGet(name)
end

---Returns a Track based on its simulation name, or `nil` if it is not found.
---@param name string? For example: `"Eb_It2"`. Case-insensitive.
---@return Track?
function ObjectsBase:getTrack(name)
	return self.tracks:get(name)
end

---Returns a Track based on its simulation name, or throws an error if it is not found.
---@param name string For example: `"Eb_It2"`. Case-insensitive.
---@return Track
function ObjectsBase:assertGetTrack(name)
	return self.tracks:assertGet(name)
end

---Returns a Switch based on its simulation name, or `nil` if it is not found.
---@param name string? For example: `"Eb_39"`. Case-insensitive.
---@return Switch?
function ObjectsBase:getSwitch(name)
	return self.switches:get(name)
end

---Returns a Switch based on its simulation name, or throws an error if it is not found.
---@param name string For example: `"Eb_39"`. Case-insensitive.
---@return Switch
function ObjectsBase:assertGetSwitch(name)
	return self.switches:assertGet(name)
end

---Returns a Semaphore based on its simulation name, or `nil` if it is not found.
---@param name string? For example: `"Eb_A"`. Case-insensitive.
---@return Semaphore?
function ObjectsBase:getSemaphore(name)
	return self.semaphores:get(name)
end

---Returns a Semaphore based on its simulation name, or throws an error if it is not found.
---@param name string For example: `"Eb_A"`. Case-insensitive.
---@return Semaphore
function ObjectsBase:assertGetSemaphore(name)
	return self.semaphores:assertGet(name)
end

---Returns the timetable ID of the train on the given track, to tell which train keeps a route from being set (see `Itinerary:getProblems()`),
---or `nil` if it is not known. Only the server knows the trains on its tracks, so only its `Objects` tells them.
---@param track Track The track.
---@return string?
function ObjectsBase:getTrackTrain(track)
	return nil
end

---Returns a list of blockade IDs, sorted alphabetically.
---@return string[]
function ObjectsBase:getBlockadeList()
	return self.blockades:getList()
end

---Returns a list of track IDs, sorted alphabetically: in lowercase.
---@return string[]
function ObjectsBase:getTrackList()
	return self.tracks:getList()
end

---Returns a list of switch IDs, sorted alphabetically: in lowercase.
---@return string[]
function ObjectsBase:getSwitchList()
	return self.switches:getList()
end

---Returns a list of semaphore IDs, sorted alphabetically: in lowercase.
---@return string[]
function ObjectsBase:getSemaphoreList()
	return self.semaphores:getList()
end

return ObjectsBase
