-- The helpers of CORE `utils.lua` which the server or the client use.
local T = dofile("lua/core/tests/helper.lua")
local utils = require("lua.core.utils")

T.test("a value is mapped from one range onto another, and clamped to it only by `mapc`", function()
	assert(utils.map(1, 0, 0, 0.4, 0.2) == 0.5 and utils.mapc(1, 0, 0, 0.4, 0.2) == 0.5)
	assert(utils.map(1, 0, 0, 0.4, 0.8) == -1, "past the end")
	assert(utils.mapc(1, 0, 0, 0.4, 0.8) == 0 and utils.mapc(1, 0, 0, 0.4, -0.4) == 1, "clamped at both ends")
end)

T.finish()
