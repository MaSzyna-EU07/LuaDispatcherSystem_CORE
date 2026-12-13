---The state of a shunting program (see `ShuntingProgram`), as the server tells it (`SET_SHUNTING_PROGRAM`).
---@enum ShuntingProgramState
local ShuntingProgramState = {
	-- The current task waits to start, for the reason given (see `ShuntingWaitReason`).
	READY = 0,
	-- The current task goes on.
	RUNNING = 1,
	-- The current task has failed or been stopped, for the reason given, until the program is resumed or the task skipped.
	PAUSED = 2,
	-- The program has been stopped.
	STOPPED = 3,
	-- All the tasks have been done.
	DONE = 4,
}
return ShuntingProgramState
