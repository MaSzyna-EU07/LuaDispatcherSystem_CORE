-- The collection of the objects of one kind of CORE (`Registry.lua`), which `Objects` of each side keeps for each kind.
local T = dofile("lua/core/tests/helper.lua")
local Registry = require("lua.core.Registry")

T.test("an object is found by its ID, and nothing for another ID or no ID", function()
	local registry = Registry("timetable")
	local item = {}
	assert(registry:set("ROJ1", item) == item)
	assert(registry:get("ROJ1") == item and registry:get("roj1") == nil and registry:get("ROJ2") == nil and registry:get(nil) == nil)
	assert(registry:assertGet("ROJ1") == item and select("#", registry:assertGet("ROJ1")) == 1)
	local ok, err = pcall(registry.assertGet, registry, "ROJ2")
	assert(not ok and tostring(err):find("Tried to access a nonexistent timetable: ROJ2", 1, true), tostring(err))
end)

T.test("the IDs of a case-insensitive kind match in any case, and are listed in lowercase", function()
	local registry = Registry("track", true)
	local a, b = registry:set("Eb_It2", {}), registry:set("Ab_1", {})
	assert(registry:get("eb_it2") == a and registry:get("EB_IT2") == a and registry:assertGet("AB_1") == b)
	assert(table.concat(registry:getList(), " ") == "ab_1 eb_it2", table.concat(registry:getList(), " "))
	local replacement = registry:set("EB_IT2", {})
	assert(registry:get("Eb_It2") == replacement and #registry:getList() == 2, "the object is replaced, whatever the case of its ID")
end)

T.test("objects are removed one by one or all at once", function()
	local registry = Registry("semaphore", true)
	registry:set("A", {}); registry:set("B", {})
	registry:remove("a")
	assert(registry:get("A") == nil and registry:get("B") ~= nil)
	registry:remove("X")
	registry:clear()
	assert(#registry:getList() == 0 and next(registry.items) == nil)
end)

T.finish()
