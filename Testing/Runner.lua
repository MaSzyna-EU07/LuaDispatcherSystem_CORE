-- Runs the test files of a repository, `tests/test_*.lua`, and the ones of CORE, `lua/core/tests/test_*.lua`, each one in its own LuaJIT
-- process, so that the stand-ins of one file do not leak into another. Prints the output of each file, then a summary, and exits
-- with a non-zero code if any file has failed. Each repository calls it from its `tests/run.lua`, run from the repository root.
local Runner = {}

---Returns the names of the test files in the given folder, sorted.
---@param folder string The folder, with `/` as the separator.
---@return string[]
local function listTests(folder)
	local windows = package.config:sub(1, 1) == "\\"
	local list = assert(io.popen(windows and string.format('dir /b "%s\\test_*.lua" 2>nul', folder:gsub("/", "\\")) or string.format("ls %s/test_*.lua 2>/dev/null", folder)))
	local names = {}
	for line in list:lines() do
		table.insert(names, line:match("([^/\\]+)$"))
	end
	list:close()
	table.sort(names)
	return names
end

---Runs the test files of the repository, then the ones of CORE, and exits.
function Runner.run()
	local interpreter = arg[-1] or "luajit"
	local paths = {}
	for i, name in ipairs(listTests("tests")) do
		table.insert(paths, {path = "tests/" .. name, shown = name})
	end
	for i, name in ipairs(listTests("lua/core/tests")) do
		table.insert(paths, {path = "lua/core/tests/" .. name, shown = "core/" .. name})
	end
	local failed = {}
	for i, test in ipairs(paths) do
		print(test.shown)
		-- Flush, so that the name appears before the output of the child process.
		io.stdout:flush()
		local result = os.execute(string.format('"%s" "%s"', interpreter, test.path))
		if not (result == 0 or result == true) then
			table.insert(failed, test.shown)
		end
	end
	print(string.rep("-", 40))
	if #failed == 0 then
		print(string.format("All %d test files passed.", #paths))
	else
		print(string.format("%d of %d test files failed: %s", #failed, #paths, table.concat(failed, ", ")))
	end
	os.exit(#failed == 0 and 0 or 1)
end

return Runner
