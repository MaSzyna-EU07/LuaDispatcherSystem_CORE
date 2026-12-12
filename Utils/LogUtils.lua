local Severity = require("lua.core.Utils.LogSeverity")

---Functions for dealing with logs.
local LogUtils = {}

---Writes a line to the MaSzyna's log file, or to its log of the errors, or to the console depending on the API availability.
---@param line string The line.
---@param isError boolean? Whether the line goes to the log of the errors.
local function output(line, isError)
	local api = _API
	if api then
		-- Server mode
		if isError then
			api:errorLog(line)
		else
			api:log(line)
		end
	else
		-- Client mode
		print(line)
	end
end

---Writes a message to the MaSzyna's log file or to the console depending on the API availability. The client writes only the errors,
---e.g. the problems of the project found when it is indexed (see `MapIndex`), as the rest would flood the console each time.
---@param text string The message to be printed.
---@param severity LogSeverity The severity.
function LogUtils.write(text, severity)
	if not _API and severity ~= Severity.ERROR then
		return
	end
	output("LuaDispatcher -> [" .. (severity or Severity.DEBUG) .. "] " .. text)
end

---Writes an error to the MaSzyna's log of the errors (`errors.txt`), which the simulator also writes to its log file, or to the console
---depending on the API availability.
---@param text string The message to be printed.
function LogUtils.writeError(text)
	output("LuaDispatcher -> [" .. Severity.ERROR .. "] " .. text, true)
end

return LogUtils