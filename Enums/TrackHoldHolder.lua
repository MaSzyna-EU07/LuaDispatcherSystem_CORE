---Who a track is held for by the dispatcher (see `TrackHold`), as the server tells it (`SET_TRACK_HOLD`).
---@enum TrackHoldHolder
local TrackHoldHolder = {
	-- A train, by its timetable ID.
	TRAIN = 0,
	-- A shunting locomotive, by its name in the scenery.
	SHUNTING = 1,
	-- The parking of a train, by its timetable ID.
	PARKING = 2,
	-- The dispatcher, by hand.
	DISPATCHER = 3,
}
return TrackHoldHolder
