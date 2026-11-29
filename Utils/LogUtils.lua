local Severity = require("lua.core.Utils.LogSeverity")

---Functions for dealing with logs.
local LogUtils = {}

---Writes a message to the MaSzyna's log file or to the console depending on the API availability.
---@param text string The message to be printed.
---@param severity LogSeverity? The severity.
function LogUtils.write(text, severity)
	if _API then
		-- Server mode
		_API:log("LuaDispatcher -> [" .. (severity or Severity.DEBUG) .. "] " .. text)
	else
		-- Client mode
		print("LuaDispatcher -> [" .. (severity or Severity.DEBUG) .. "] " .. text)
	end
end

return LogUtils