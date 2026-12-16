local Message = require("lua.core.Message")
local TrackHoldHolder = require("lua.core.Enums.TrackHoldHolder")

---A track held by the dispatcher (see `TrackHolds` of the server): no route is set over it, and it is not reserved, but no other
---move takes it, neither going over it nor stopping on it, until the one it is held for has done with it, or the dispatcher releases it.
---Unlike a route, a hold is not known to the simulator: it is kept by the server, and shown by the client (`SET_TRACK_HOLD`).
---@alias TrackHold {holder: TrackHoldHolder, id: string, reason: TrackHoldReason}
local TrackHold = {}

---The texts of the holders, see `TrackHold.describe()`.
local HOLDER_TEXTS = {
	[TrackHoldHolder.TRAIN] = "trackHold.holder.train",
	[TrackHoldHolder.SHUNTING] = "trackHold.holder.shunting",
	[TrackHoldHolder.PARKING] = "trackHold.holder.parking",
	[TrackHoldHolder.DISPATCHER] = "trackHold.holder.dispatcher",
}

---Returns the message telling who the given hold is for, e.g. "manewry SM42-550".
---@param hold {holder: TrackHoldHolder, id: string} The hold, or just who it is for.
---@return Message
function TrackHold.describe(hold)
	return Message(HOLDER_TEXTS[hold.holder], {id = hold.id})
end

---Returns the key of the given holder, by which a hold is told from the holds of others, e.g. by the pathfinder (see `Pathfinder:setHolder()`).
---@param holder TrackHoldHolder Who.
---@param id string The ID of the train, the locomotive, or of the dispatcher.
---@return string
function TrackHold.getKey(holder, id)
	return tostring(holder) .. ":" .. id
end

---Returns the holder and its ID of the given key, see `TrackHold.getKey()`.
---@param key string The key.
---@return TrackHoldHolder, string
function TrackHold.parseKey(key)
	local holder, id = key:match("^(%d+):(.*)$")
	return assert(tonumber(holder), "Bad holder key: " .. key), id
end

---Returns whether the given hold is for someone else than the holder of the given key.
---@param hold TrackHold? The hold.
---@param key string? The key of the holder, see `TrackHold.getKey()`, or `nil` for nobody.
---@return boolean
function TrackHold.isOthers(hold, key)
	return hold ~= nil and TrackHold.getKey(hold.holder, hold.id) ~= key
end

return TrackHold
