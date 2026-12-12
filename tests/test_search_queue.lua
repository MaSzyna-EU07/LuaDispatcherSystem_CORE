-- The queue of a search of CORE (`SearchQueue.lua`), of both pathfinders: the cheapest entry first, the one added first of equal ones,
-- and the entries explored or replaced skipped.
local T = dofile("lua/core/tests/helper.lua")
local SearchQueue = require("lua.core.Pathfinder.SearchQueue")
local SpeedUtils = require("lua.core.Utils.SpeedUtils")

T.test("the cheapest entry goes first, the one added first of equal ones, and the explored and replaced ones are skipped", function()
	local queue = SearchQueue()
	local current = {}
	local function isCurrent(owner, entry) return owner[entry.place] == entry end
	local function add(place, cost)
		local entry = {place = place, cost = {total = cost}, explored = false}
		current[place] = entry
		queue:push(entry)
		return entry
	end
	add("a", 5)
	add("b", 3)
	add("c", 3)
	add("a", 1)
	local order = {}
	while true do
		local entry = queue:peek(isCurrent, current)
		if not entry then
			break
		end
		table.insert(order, entry.place .. entry.cost.total)
		entry.explored = true
	end
	assert(table.concat(order, ",") == "a1,b3,c3", table.concat(order, ","))
end)

T.test("a speed below 10 km/h is the code of a signal, not a real speed", function()
	assert(SpeedUtils.isSignalCode(0) and SpeedUtils.isSignalCode(6) and SpeedUtils.isSignalCode(9))
	assert(not SpeedUtils.isSignalCode(10) and not SpeedUtils.isSignalCode(40) and not SpeedUtils.isSignalCode(math.huge))
end)

T.finish()
