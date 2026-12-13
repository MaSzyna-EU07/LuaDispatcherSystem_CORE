---Why a track is held by the dispatcher (see `TrackHold`), as the server tells it (`SET_TRACK_HOLD`).
---@enum TrackHoldReason
local TrackHoldReason = {
	-- The track a shunting locomotive takes the cars to.
	SHUNTING_TARGET = 0,
	-- The parking track of a train.
	PARKING = 1,
	-- Held by hand, e.g. for track works.
	DISPATCHER = 2,
}
return TrackHoldReason
