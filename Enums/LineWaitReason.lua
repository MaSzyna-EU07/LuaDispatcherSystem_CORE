---Why a train waiting to go onto a blockade has not been let onto it, as the queues of the blockades tell it (`SET_BLOCKADE_QUEUE`).
---The train or the station a reason names is given with it (see `LineQueueEntry.by`).
---@enum LineWaitReason
local LineWaitReason = {
	-- Another train goes onto the blockade first, the one named.
	TURN = 0,
	-- The track of the blockade is closed.
	CLOSED = 1,
	-- A train goes the other way on the blockade.
	OTHER_WAY = 2,
	-- A route onto the blockade has been set from its other end.
	ROUTE_FROM_OTHER_END = 3,
	-- The blockade leads only the other way.
	ONE_WAY = 4,
	-- The station at the other end of the blockade, the one named, has no track for the train.
	NO_ROOM_BEHIND = 5,
	-- The next station of the train, the one named, has no place for it to wait on for its way out, onto a line it cannot go onto now:
	-- the train waits at the station before it.
	NO_ROOM_AHEAD = 6,
	-- The way of the train up to the blockade is taken.
	WAY_TAKEN = 7,
}
return LineWaitReason
