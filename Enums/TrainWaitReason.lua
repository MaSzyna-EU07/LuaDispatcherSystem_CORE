---What the dispatcher of a schematic does with a train, or why the train does not get its next route there, as the statuses
---of the trains tell it (`SET_TRAIN_STATUS`). The train, station, track or semaphore a reason names, and a time it gives,
---are given with it.
---@enum TrainWaitReason
local TrainWaitReason = {
	-- All the routes of the train through the schematic are set.
	ROUTES_SET = 0,
	-- The train comes to the station named, where it stops.
	ARRIVING = 1,
	-- The train waits for its departure, at the time given.
	DEPARTURE = 2,
	-- The driver of the train changes the cab, until the time given.
	CAB_CHANGE = 3,
	-- The locomotive runs around the train.
	RUN_AROUND = 4,
	-- The train lets the train named pass.
	LETS_PASS = 5,
	-- Whether the train lets a faster train pass is decided when it is nearer.
	OVERTAKING_LATER = 6,
	-- Another train is in front of the train at the entrance.
	TRAIN_IN_FRONT = 7,
	-- The station track named, where the train is to stop, is taken.
	TRACK_TAKEN = 8,
	-- The train waits for its best route, which the train named clears.
	BEST_ROUTE = 9,
	-- The train named leaves first through the way of the train.
	LEAVING_FIRST = 10,
	-- The train waits for its way out in front of the station, as it has no place to wait on in it.
	WAITS_IN_FRONT = 11,
	-- The train waits to go onto the blockade named, for the reason its queue tells (`SET_BLOCKADE_QUEUE`).
	LINE = 12,
	-- The semaphore named can show only the substitute signal, which is lit when the train is in front of it.
	SUBSTITUTE = 13,
	-- No route to the place named is free, or the route cannot be set.
	NO_ROUTE = 14,
	-- The train has finished its timetable, and waits for its return timetable, from the time given.
	RETURN_PENDING = 15,
	-- The train cannot go on from the schematic, for the reason named, e.g. as its way out cannot be found: it waits where it has been
	-- put aside until the project is fixed.
	CANNOT_GO_ON = 16,
	-- The driver of the train cannot be told to change the cab, so the train cannot go the other way.
	CAB_PROBLEM = 17,
	-- The train is parked on the track named, or goes there or back, during a long layover, and comes back at the time given.
	PARKED = 18,
	-- The train waits until the shunting locomotive named has brought the cars of a shunting program to it (see `ShuntingProgram`).
	SHUNTING = 19,
	-- The train shunts with its own locomotive at its stop, dropping or picking up cars (see `TrainShunting`), as its timetable tells.
	TRAIN_SHUNTING = 20,
}
return TrainWaitReason
