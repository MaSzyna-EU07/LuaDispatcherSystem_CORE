-- utils.lua by jakubg1
-- version for OpenSMCE (might consider expanding this so that they get their own repository)

-- LOVE2D ships the `utf8` library. LuaJIT embedded in the simulator does not, so the bundled implementation is used there.
local hasUtf8, utf8 = pcall(require, "utf8")
if not hasUtf8 then
	utf8 = require("lua.core.utf8")
end
local json = require("lua.core.json")

local utils = {}

---Where the directory of the program is mounted when it is fused (see `utils.getDirListing()`): the root, so that the paths stay the same.
_FSPrefix = ""

---@alias Shortcut {key: string, shift: boolean?, ctrl: boolean?}
---@alias RawColor [number, number, number]

--################################################--
---------------- F I L E S Y S T E M ---------------
--################################################--

---Loads a file from a given path and returns its contents, or `nil` if the file has not been found.
---@param path string The path to the file.
---@param binary boolean? Whether its bytes are left as they are, also on Windows, e.g. of an image.
---@return string?
function utils.loadFile(path, binary)
	local file, err = io.open(path, binary and "rb" or "r")
	if not file then
		return
	end
	local contents = file:read("*a")
	file:close()
	return contents
end

---Returns whether there is a file of the given path, which can be read.
---@param path string The path.
---@return boolean
function utils.fileExists(path)
	local file = io.open(path, "r")
	if not file then
		return false
	end
	file:close()
	return true
end

---Saves a file to the given path with the given contents. Errors out if the file cannot be created.
---@param path string The path to the file.
---@param data string The contents of the file.
---@param append boolean? If set to `true`, the data will be appended at the end of the file, if it exists.
function utils.saveFile(path, data, append)
	local file = io.open(path, append and "a" or "w")
	assert(file, string.format("SAVE FILE FAIL: %s", path))
	file:write(data)
	file:close()
end

---Loads a file from a given path and interprets it as JSON data. Returns `nil` if the file doesn't exist. Errors out if the file does not contain valid JSON data.
---@param path string The path to the file.
---@return table?
function utils.loadJson(path)
	local contents = utils.loadFile(path)
	if not contents then
		return nil
	end
	return utils.decodeJson(contents, path)
end

---Interprets the given text as JSON data. Errors out if it is not valid JSON.
---@param contents string The text.
---@param name string The name of where the text comes from, e.g. the path of its file, for the error messages.
---@return table
function utils.decodeJson(contents, name)
	local success, data = pcall(function() return json.decode(contents) end)
	assert(success, string.format("JSON error: %s: %s", name, data))
	assert(data, string.format("Could not JSON-decode: %s, error in file contents", name))
	return data
end

---Saves a file to the given path with the given contents, converted and beautified in JSON format. Errors out if the file cannot be created.
---@param path string The path to the file.
---@param data table The contents of the file.
function utils.saveJson(path, data)
	utils.saveFile(path, utils.jsonBeautify(json.encode(data)))
end

---Returns a list of directories and/or files in a given path.
---@param path string The path to the folder of which contents should be checked.
---@param filter string? `"dir"` will only list directories, `"file"` will only list files, `"all"` (default) will list both.
---@param extFilter string? If provided, files will have to end with this string in order to be listed. For example, `".json"` will only list `.json` files.
---@param recursive boolean? If set, files and directories will be checked recursively. Otherwise, only directories and files in this exact folder will be listed.
---@param pathRec string? Internal usage. Don't set.
---@return string[]
function utils.getDirListing(path, filter, extFilter, recursive, pathRec)
	-- filter can be "all", "dir" for directories only or "file" for files only.
	filter = filter or "all"
	pathRec = pathRec or ""

	local result = {}
	-- If it's compiled /fused/, this piece of code is needed to be able to read the external files
	if love.filesystem.isFused() then
		local success = love.filesystem.mount(love.filesystem.getSourceBaseDirectory(), _FSPrefix)
		if not success then
			local msg = string.format("Failed to read contents of folder: \"%s\". Report this error to a developer.", path)
			error(msg)
		end
	end
	-- Now we can access the directory regardless of whether it's fused or not.
	local items = love.filesystem.getDirectoryItems(path .. "/" .. pathRec)
	-- Each folder will get a / character on the end BUT ONLY IN "ALL" FILTER so it's easier to tell whether this is a file or a directory.
	for i, item in ipairs(items) do
		local p = path .. "/" .. pathRec .. item
		if not love.filesystem.getInfo(p) then
			print("File " .. p .. " doesn't exist DESPITE BEING LISTED - skipping!")
		elseif love.filesystem.getInfo(p).type == "directory" then
			if filter == "all" then
				table.insert(result, pathRec .. item .. "/")
			elseif filter == "dir" then
				table.insert(result, pathRec .. item)
			end
			if recursive then
				for j, file in ipairs(utils.getDirListing(path, filter, extFilter, true, pathRec .. item .. "/")) do
					table.insert(result, file)
				end
			end
		else
			if filter == "all" or filter == "file" and (not extFilter or utils.strEndsWith(item, extFilter)) then
				table.insert(result, pathRec .. item)
			end
		end
	end
	-- Unmount it so we don't get into safety problems.
	if pathRec == "" then
		love.filesystem.unmount(love.filesystem.getSourceBaseDirectory())
	end
	return result
end

--########################################--
---------------- T A B L E S ---------------
--########################################--

---Returns `true` if the provided value is in the table.
---@param t table The table to be checked.
---@param v any The value to be checked. The function will return `true` if this value is inside the `t` table.
---@return boolean
function utils.isValueInTable(t, v)
	for i, n in pairs(t) do
		if n == v then
			return true
		end
	end
	return false
end

---Returns the index of the first occurence of the provided value in the given table.
---Returns `nil` if the value is not found.
---Don't use this on keyed tables!
---@param t table The table to be checked.
---@param v any The value to be found in the table `t`.
---@return integer?
function utils.iTableGetValueIndex(t, v)
	for i = 1, #t do
		if t[i] == v then
			return i
		end
	end
end

---Removes the first occurence of the value `v` from the table `t`. Don't use this on keyed tables!
---Returns the removed value.
---@param t table The table to be checked.
---@param v any The value to be removed from the table `t`.
---@return any?
function utils.iTableRemoveFirstValue(t, v)
	local i = utils.iTableGetValueIndex(t, v)
	if i then
		return table.remove(t, i)
	end
end

---Removes duplicate values from table `t`.
---@param t table The table to have duplicate values removed.
function utils.tableRemoveDuplicatesInplace(t)
	local values = {}
	local i = 1
	while t[i] do
		if not values[t[i]] then
			values[t[i]] = true
			i = i + 1
		else
			table.remove(t, i)
		end
	end
end

---Returns a table with combined entries of both tables. Duplicates are not removed.
---@param t1 table The first table.
---@param t2 table The second table.
---@return table
function utils.tableAdd(t1, t2)
	local t = {}
	utils.tableAddInplace(t, t1)
	utils.tableAddInplace(t, t2)
	return t
end

---Adds all entries from `t2` to the table `t1`. Duplicates are not removed.
---@param t1 table The first table.
---@param t2 table The second table.
function utils.tableAddInplace(t1, t2)
	for i, v in ipairs(t2) do
		table.insert(t1, v)
	end
end

---Creates and returns a shallow copy of the given table.
---@param t table The table to be copied.
---@return table
function utils.copyTable(t)
	-- TODO: Add a new parameter which is the copy depth
	local new = {}
	for k, v in pairs(t) do
		new[k] = v
	end
	return new
end

---Removes all elements from the given table. Useful for reducing the table footprint.
---@param t table The table to be emptied.
function utils.emptyTable(t)
	for k, v in pairs(t) do
		t[k] = nil
	end
end

---Returns the given value if it is a table, and an empty table otherwise, e.g. for a field of data read from a file which may be missing
---or of another type.
---@param value any The value.
---@return table
function utils.asTable(value)
	return type(value) == "table" and value or {}
end

---Returns `true` if the table does not contain any keys.
---@param t table The potentially empty table.
---@return boolean
function utils.tableIsEmpty(t)
	for k, v in pairs(t) do
		return false
	end
	return true
end

---Returns true if all values of keys in table `t` match values of keys in table `e`.
---@param t table The table to be checked against.
---@param e table The table specifying the requirements for table `t` to pass.
---@return boolean
function utils.tableMatch(t, e)
	for k, v in pairs(e) do
		if t[k] ~= v then
			return false
		end
	end
	return true
end

---Returns the amount of all keys in table `t`.
---@param t table The table of which the keys will be counted.
---@return integer
function utils.tableCountKeys(t)
	local n = 0
	for k, v in pairs(t) do
		n = n + 1
	end
	return n
end

---Turns all keys in table `t` to strings and returns a new table.
---@param t table The table to stringify the keys for.
---@return table
function utils.stringifyKeys(t)
	local r = {}
	for k, v in pairs(t) do
		r[tostring(k)] = v
	end
	return r
end

---Turns all keys in table `t` to numbers if possible and returns a new table.
---@param t table The table to numify the keys for.
---@return table
function utils.numifyKeys(t)
	local r = {}
	for k, v in pairs(t) do
		r[tonumber(k) or k] = v
	end
	return r
end

---Returns a list of all keys in table `t`, sorted alphabetically.
---@generic T
---@param t table<T, any> The table from which the keys will be sourced.
---@return T[]
function utils.tableGetSortedKeys(t)
	local keys = {}
	for k, v in pairs(t) do
		table.insert(keys, k)
	end
	table.sort(keys)
	return keys
end

---Removes all dead objects from the table `t`. By dead objects we mean objects that have their `delQueue` field set to `true`.
---The table must be a list-like. Other keysets are not supported.
---@param t table The table to be cleaned up.
function utils.removeDeadObjects(t)
	for i = #t, 1, -1 do
		if t[i].delQueue then
			table.remove(t, i)
		end
	end
end

--##########################################--
---------------- S T R I N G S ---------------
--##########################################--

---Returns the given ID of a track, a switch or a semaphore in the form it is compared in, which the simulator also names their events
---in (e.g. `eb_it2:busy`): in lowercase, as these IDs are case-insensitive (see `Registry`).
---@param id string The ID, e.g. `"Eb_It2"`.
---@return string
function utils.deviceKey(id)
	return string.lower(id)
end

---Splits a string `s` with the delimiter being `k` and returns a list of results.
---@param s string A string to be split.
---@param k string A delimiter which determines where to split `s`.
---@return string[]
function utils.strSplit(s, k)
	local result = {}
	local l = k:len()
	while true do
		local n = s:find(k, 1, true)
		if n then
			table.insert(result, s:sub(1, n - 1))
			s = s:sub(n + l)
		else
			table.insert(result, s)
			return result
		end
	end
end

---Combines a table of strings together to produce a string and returns the result.
---@param t table A table of strings to be combined.
---@param k string A delimiter which will separate the terms.
---@return string
function utils.strJoin(t, k)
	return table.concat(t, k)
end

---Replaces `a` with `b` in string `s`.
---@param s string The string to be modified.
---@param a string Phrase to be replaced.
---@param b string Phrase to be inserted.
---@return string
function utils.strReplace(s, a, b)
	return utils.strJoin(utils.strSplit(s, a), b)
end

---Returns the given name if it is free, or else the first free one with a number after it, from `_2` on, e.g. `"A_2"` for `"A"`. A number the name
---already has is raised instead of getting another one after it: `"A_3"` for `"A_2"`. Only one of up to two digits is taken for such a number,
---as a longer one may be the number of a real vehicle, e.g. `"ET22_836"`.
---@param name string The name.
---@param taken table<string, any> The names taken, as the keys of a table, in lower case if the case does not matter.
---@param ignoreCase boolean? Whether the case of the letters does not matter.
---@return string
function utils.getFreeName(name, taken, ignoreCase)
	local base, number = name:match("^(.+)_([1-9]%d?)$")
	base, number = base or name, tonumber(number) or 1
	local free = name
	while taken[ignoreCase and free:lower() or free] do
		number = number + 1
		free = base .. "_" .. number
	end
	return free
end

---Returns `true` if the string `s` contains the clause `c`.
---@param s string The string to be searched.
---@param c string The expected string to be found in `s`.
---@return boolean
function utils.strContains(s, c)
	return s:find(c) ~= nil
end

---Returns `true` if the string `s` starts with the clause `c`.
---@param s string The string to be searched.
---@param c string The expected beginning of the string `s`.
---@return boolean
function utils.strStartsWith(s, c)
	return s:sub(1, c:len()) == c
end

---Returns `true` if the string `s` ends with the clause `c`.
---@param s string The string to be searched.
---@param c string The expected ending of the string `s`.
---@return boolean
function utils.strEndsWith(s, c)
	return s:sub(s:len() - c:len() + 1) == c
end

---Trims whitespace from both the beginning and the end of a given string, and returns the result.
---Currently supported whitespace characters are `" "` and `"\t"`.
---@param s string A string to be truncated.
---@return string
function utils.strTrim(s)
	-- truncate leading whitespace
	while s:sub(1, 1) == " " or s:sub(1, 1) == "\t" do
		s = s:sub(2)
	end
	-- truncate trailing whitespace
	while s:sub(s:len(), s:len()) == " " or s:sub(s:len(), s:len()) == "\t" do
		s = s:sub(1, s:len() - 1)
	end

	return s
end

---Returns the first line in the string `s` which contains the clause `c`.
---Returns `nil` if no such line has been found.
---@param s string The string to be searched.
---@param c string The expected beginning of any of the lines of the string `s`.
---@return string?
function utils.strFindLine(s, c)
	local pos = s:find(c, 1, true)
	if pos then
		local pos1 = s:len() - s:reverse():find("\n", s:len() - pos, true)
		local pos2 = s:find("\n", pos, true)
		return s:sub(pos1 + 2, pos2 - 1)
	end
end

---Pads string `s` with character `c` so that its total length is `n`.
---Padding appears on the right side (text is aligned left) and too long strings are trimmed.
---@param s string The input string.
---@param n integer How many characters should there be in total.
---@param c string? The character (or a sequence of characters) to be added. Defaults to spaces.
---@return string
function utils.strPad(s, n, c)
	c = (c and utf8.len(c) > 0) and c or " "
	s = s .. c:rep(math.ceil((n - utf8.len(s)) / utf8.len(c)))
	return s:sub(1, (utf8.offset(s, n + 1) or s:len() + 1) - 1)
end

---A simple function which makes JSON formatting nicer.
---@param s string Raw JSON input to be formatted.
---@return string
function utils.jsonBeautify(s)
	local indent = 0
	local ret = "" -- returned string
	local ln = "" -- current line
	local strMode = false -- if we're inside a string chain (")
	local strEscape = false -- if we are going to escape the following character

	for i = 1, s:len() do
		local pc = s:sub(i-1, i-1) -- previous character
		local c = s:sub(i, i) -- this character
		local nc = s:sub(i+1, i+1) -- next character
		local strModePrev = false -- so we don't switch this back off on the way

		if not strMode and c == "\"" then
			strMode = true
			strModePrev = true
		end
		if strMode then -- strings are not JSON syntax, so they omit the formatting rules
			ln = ln .. c
			if strEscape then
				strEscape = false
			else
				if c == "\\" then
					strEscape = true
				else
					if not strModePrev and c == "\"" then
						strMode = false
					end
				end
			end
		else
			if (c == "]" or c == "}") and not (pc == "[" or pc == "{") then
				indent = indent - 1
				ret = ret .. ln .. "\n"
				ln = string.rep("\t", indent)			-- NEWLINE
			end
			ln = ln .. c
			if c == ":" then
				ln = ln .. " " -- spacing after colons, for more juice
			end
			if c == "," then
				ret = ret .. ln .. "\n"
				ln = string.rep("\t", indent)			-- NEWLINE
			end
			if (c == "[" or c == "{") and not (nc == "]" or nc == "}") then
				indent = indent + 1
				ret = ret .. ln .. "\n"
				ln = string.rep("\t", indent)			-- NEWLINE
			end
		end
	end

	ret = ret .. ln .. "\n"

	return ret
end

--####################################--
---------------- M A T H ---------------
--####################################--

---Returns `true` if the given position is inside of a box of given position and size.
---If the point lies anywhere on the box's edge, the check will still pass.
---@param x number The X coordinate of the point which is checked against.
---@param y number The Y coordinate of the point which is checked against.
---@param bx number The X position of the top left corner of the box.
---@param by number The Y position of the top left corner of the box.
---@param bw number The width of the box.
---@param bh number The height of the box.
---@return boolean
function utils.isPointInsideBox(x, y, bx, by, bw, bh)
	return x >= bx and y >= by and x <= (bx + bw) and y <= (by + bh)
end

---Clamps a number `n` into range `<a, b>`.
---@param n number The number to be clamped.
---@param a number? The minimum possible value. Defaults to `0`.
---@param b number? The maximum possible value. Defaults to `1`.
---@return number
function utils.clamp(n, a, b)
	return math.min(math.max(n, a or 0), b or 1)
end

---Interpolates a number from `a` to `b` based on time `t`.
---When `t = 0`, `a` is returned, and when `t = 1`, `b` is returned.
---@param a number The value for `t = 0`.
---@param b number The value for `t = 1`.
---@param t number The time parameter.
---@return number
function utils.lerp(a, b, t)
	return a * (1 - t) + b * t
end

---Interpolates a number from `a` to `b` based on time `t` in range from `t1` to `t2`.
---@param a number The value for `t = t1`.
---@param b number The value for `t = t2`.
---@param t1 number The time for which `a` is returned.
---@param t2 number The time for which `b` is returned.
---@param t number The time parameter.
---@return number
function utils.map(a, b, t1, t2, t)
	return utils.lerp(a, b, (t - t1) / (t2 - t1))
end

---Interpolates a number from `a` to `b` based on **clamped** time `t` in range from `t1` to `t2`.
---The result for `t < t1` is the same as `t = t1`, and the result for `t > t2` is the same as `t = t2`.
---@param a number The value for `t <= t1`.
---@param b number The value for `t >= t2`.
---@param t1 number The time for which `a` is returned.
---@param t2 number The time for which `b` is returned.
---@param t number The time parameter.
---@return number
function utils.mapc(a, b, t1, t2, t)
	return utils.lerp(a, b, utils.clamp((t - t1) / (t2 - t1)))
end

---Returns `true` or `false` depending on whether `b`-th bit of number `n` is a `1` or a `0`.
---@param n integer The number to be checked.
---@param b integer The bit of the number `n` to be checked.
---@return boolean
function utils.getBit(n, b)
	return math.floor((n % (2 ^ b)) / (2 ^ (b - 1))) ~= 0
end

---Returns an angle from the provided list that is the closest to the specified angle.
---Angles are provided in radians, loop around at `pi*2` and should be normalized before being passed to this function.
---If no angles are provided, returns `angle` itself to ensure a number is always returned.
---@param angle number The angle to find the closest angle to.
---@param angles number[] The angles to pick from.
---@return number
function utils.getClosestAngle(angle, angles)
	local closest = nil
	local diff = math.huge
	for i, tested in ipairs(angles) do
		local d = math.pi - math.abs((angle - tested) % (math.pi * 2) - math.pi)
		if d < diff then
			closest = tested
			diff = d
		end
	end
	return closest or angle
end

--##########################################################--
---------------- L O V E 2 D - S P E C I F I C ---------------
--##########################################################--

---Returns whether the Shift key is pressed.
---@return boolean
function utils.isShiftPressed()
	return love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift")
end

---Returns whether the Ctrl key is pressed.
---@return boolean
function utils.isCtrlPressed()
	return love.keyboard.isDown("lctrl") or love.keyboard.isDown("rctrl")
end

return utils