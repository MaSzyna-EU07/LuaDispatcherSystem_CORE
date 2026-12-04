-- The cases of a test file and its summary. The helper of each repository (`tests/helper.lua`) adds its stand-ins to it,
-- and the helper of CORE (`lua/core/tests/helper.lua`) too. Each test file runs in its own process, see `Testing/Runner.lua`.
local Test = {count = 0, failures = 0}

---Runs a single test case. A test fails when it throws an error (e.g. a failed `assert`).
---@param name string The test name.
---@param fn function The test body.
function Test.test(name, fn)
	Test.count = Test.count + 1
	local ok, err = pcall(fn)
	if not ok then
		Test.failures = Test.failures + 1
	end
	print((ok and "  PASS " or "  FAIL ") .. name .. (ok and "" or ("\n       " .. tostring(err))))
end

---Prints the summary of this file and exits with a non-zero code if anything failed.
function Test.finish()
	print(string.format("  %d/%d passed", Test.count - Test.failures, Test.count))
	os.exit(Test.failures == 0 and 0 or 1)
end

return Test
