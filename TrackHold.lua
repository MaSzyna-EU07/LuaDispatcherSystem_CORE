---A track held by the dispatcher (see `TrackHolds` of the server): no route is set over it, and it is not reserved, but no other
---move takes it, neither going over it nor stopping on it, until the one it is held for has done with it, or the dispatcher releases it.
---Unlike a route, a hold is not known to the simulator: it is kept by the server, and shown by the client (`SET_TRACK_HOLD`).
---@alias TrackHold {holder: TrackHoldHolder, id: string, reason: TrackHoldReason}
local TrackHold = {}

---Returns the key of the given holder, by which a hold is told from the holds of others, e.g. by the pathfinder (see `Pathfinder:setHolder()`).
---@param holder TrackHoldHolder Who.
---@param id string The ID of the train, the locomotive, or of the dispatcher.
---@return string
function TrackHold.getKey(holder, id)
	return tostring(holder) .. ":" .. id
end

---Returns whether the given hold is for someone else than the holder of the given key.
---@param hold TrackHold? The hold.
---@param key string? The key of the holder, see `TrackHold.getKey()`, or `nil` for nobody.
---@return boolean
function TrackHold.isOthers(hold, key)
	return hold ~= nil and TrackHold.getKey(hold.holder, hold.id) ~= key
end

return TrackHold
