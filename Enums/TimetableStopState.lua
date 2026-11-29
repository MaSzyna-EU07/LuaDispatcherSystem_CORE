---The state of a single station in a timetable, as seen from the train's progress.
---@enum TimetableStopState
local TimetableStopState = {
	PENDING = 0, -- The train has not got there yet.
	CURRENT = 1, -- The train is at this station right now (also its first station before departure and its final station after arrival).
	SERVED = 2, -- The train has already been there and left.
	SKIPPED = 3 -- The train has gone past this station, but it has not been detected there.
}
return TimetableStopState
