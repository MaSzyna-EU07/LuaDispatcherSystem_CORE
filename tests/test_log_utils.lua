-- The log of CORE (`Utils/LogUtils.lua`): everything goes to the log of the simulator on the server, and only the errors to the console
-- on the client.
local T = dofile("lua/core/tests/helper.lua")
local LogUtils = require("lua.core.Utils.LogUtils")
local Severity = require("lua.core.Utils.LogSeverity")

---Sets the API of the simulator the log is written through, `nil` on the client. Set in `_G`, as only the server defines `_API`.
---@param api table?
local function setAPI(api)
	rawset(_G, "_API", api)
end

T.test("the client prints only the errors, and the server writes every line to the log of the simulator", function()
	local printed, logged = {}, {}
	local originalPrint = print
	print = function(line) table.insert(printed, line) end
	setAPI(nil)
	LogUtils.write("debug", Severity.DEBUG)
	LogUtils.write("info", Severity.INFO)
	LogUtils.write("wrong", Severity.ERROR)
	print = originalPrint
	assert(#printed == 1 and printed[1] == "LuaDispatcher -> [ERROR] wrong", table.concat(printed, "\n"))
	setAPI({log = function(_, line) table.insert(logged, line) end})
	LogUtils.write("debug", Severity.DEBUG)
	LogUtils.write("wrong", Severity.ERROR)
	setAPI(nil)
	assert(#logged == 2 and logged[1] == "LuaDispatcher -> [DEBUG] debug", table.concat(logged, "\n"))
end)

T.finish()
