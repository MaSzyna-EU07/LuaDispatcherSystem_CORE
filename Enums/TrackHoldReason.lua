---Why a track is held by the dispatcher (see `TrackHold`), as the server tells it (`SET_TRACK_HOLD`).
---@enum TrackHoldReason
local TrackHoldReason = {
	-- The track a shunting locomotive takes the cars to.
	SHUNTING_TARGET = 0,
	-- The parking track of a train.
	PARKING = 1,
	-- Held by hand, e.g. for track works.
	DISPATCHER = 2,
	-- The track a shunting locomotive takes the cars from (since protocol 5.25).
	SHUNTING_CARS = 3,
	-- The head track a shunting locomotive pulls the cars to, and pushes them on from (since protocol 5.25).
	SHUNTING_HEAD = 4,
	-- A track of the way of a move past a semaphore showing the substitute signal (Sz), which sets no route (since protocol 5.26).
	SUBSTITUTE = 5,
	-- A track a locomotive running around its train goes to, behind the switches (since protocol 5.28).
	RUN_AROUND = 6,
}
return TrackHoldReason
