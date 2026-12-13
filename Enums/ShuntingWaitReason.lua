---What a shunting program waits for, or does, as the server tells it (`SET_SHUNTING_PROGRAM`). The track, train or problem a reason names,
---and a time it gives, are given with it.
---@enum ShuntingWaitReason
local ShuntingWaitReason = {
	-- The time of the task, given.
	TIME = 0,
	-- The locomotive on the home track named.
	LOCOMOTIVE = 1,
	-- The train named, which has not come to the station yet, at the time given if known.
	TRAIN = 2,
	-- The train named stands at the station: the task starts at the time given, the minutes after its arrival or before its departure.
	TRAIN_TIME = 3,
	-- The locomotive of the train named leaving its cars.
	TRAIN_LOCOMOTIVE = 4,
	-- The moves of the task are planned, once the direction of the locomotive, or of the train, is known.
	PLANNING = 5,
	-- The route of a move waits for the train named, which goes first.
	ROUTE = 6,
	-- A move to the track named goes on.
	MOVE = 7,
	-- The locomotive couples to the cars.
	COUPLING = 8,
	-- The locomotive is uncoupled from the cars.
	UNCOUPLING = 9,
	-- The program is paused for the problem named.
	PROBLEM = 10,
	-- The track named, with whom it is held for, is held for another move, e.g. by another shunting locomotive (since protocol 5.25).
	TRACK_HELD = 11,
}
return ShuntingWaitReason
