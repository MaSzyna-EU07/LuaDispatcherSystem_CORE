-- The trainsets (CORE `Trainset.lua`): the text read and written again as it was, and the vehicles moved, turned, removed, put in and coupled.
local T = dofile("lua/core/tests/helper.lua")
local Trainset = require("lua.core.Trainset")

---Returns the text of a vehicle.
local function node(name, coupling, driver, offset, load)
	return string.format("node -1 0 %s dynamic pkp\\x skin type %s %s %s %s enddynamic", name, offset or "0", driver or "nobody", coupling, load or "0")
end

---Returns the trainset of the given vehicles.
local function trainset(...)
	return assert(Trainset.parse("trainset x t1 0 0 " .. table.concat({...}, " ") .. " endtrainset"))
end

---Returns the vehicles in short: their names, `'` for the ones turned, `>` and `<` for a driver in the cab at the front end or at the rear one,
---and the couplings between them.
local function short(set)
	local parts = {}
	for i, v in ipairs(set.vehicles) do
		local driver = v.driver == "headdriver" and ">" or v.driver == "reardriver" and "<" or ""
		parts[i] = v.name .. (Trainset.isTurned(v) and "'" or "") .. driver .. " " .. v.coupling
	end
	return table.concat(parts, " ")
end

---A locomotive and three cars.
local function train()
	return trainset(node("L", 3, "headdriver"), node("A", 115), node("B", 99), node("C", 0))
end

T.test("a trainset is written as it was read, with what is not known kept", function()
	local texts = {
		"trainset none t1 -0.1 5 reversed " .. node("A", "3.WH25") .. " " .. node("B", "0.WH25", "headdriver", "-1", "40 coal") .. " endtrainset",
		"trainset none t1 0 0 assignment pl a \"b c\" endassignment " .. node("A", "-3", nil, "2.5", "0 destination x") .. " endtrainset",
		"trainset none t1 0 0 endtrainset",
	}
	for i, text in ipairs(texts) do
		assert(assert(Trainset.parse(text)):render() == text, assert(Trainset.parse(text)):render())
	end
	local set = assert(Trainset.parse(texts[1]))
	local first, second = set.vehicles[1], set.vehicles[2]
	assert(set.reversed and set.track == "t1" and set.velocity == "5" and #set.vehicles == 2 and not set:hasUnknownVehicles())
	assert(first.coupling == "3" and first.parameters == "WH25" and not first.loadType and second.load == "40" and second.loadType == "coal")
	assert(select(2, set:render(true):gsub("\n", "")) == 3)
	assert(Trainset.parse(texts[1]:gsub(" ", "\n\t")):render() == texts[1])
	assert(#assert(Trainset.parse(texts[2])).vehicles[1].rest == 2)
end)

T.test("a text which is not a trainset is not read, and a vehicle not understood is told", function()
	for i, text in ipairs({"", "ttd A R1", "trainset x t1 0 0", "trainset x " .. node("A", 0) .. " endtrainset"}) do
		assert(not Trainset.parse(text), text)
	end
	assert(not Trainset.parse(nil))
	assert(not Trainset.parse(train():render() .. " " .. train():render()), "two trainsets")
	local text = "trainset x t1 0 0 node -1 0 a dynamic b endtrainset"
	local set = assert(Trainset.parse(text))
	assert(set:hasUnknownVehicles() and set:render() == text)
end)

T.test("the vehicles moved keep the coupling to the ones they stay next to, and the last one has none", function()
	local set = train()
	assert(set:move({4}, -1) and short(set) == "L> 3 A 99 C 99 B 0", short(set))
	assert(set:move({3}, 1) and short(set) == "L> 3 A 99 B 99 C 0", short(set))
	set = train()
	assert(set:move({2, 3}, 1) and short(set) == "L> 3 C 99 A 115 B 0", short(set))
	assert(not set:move({3, 4}, 1), "at the end already")
	assert(set:move({2, 4}, -1) and short(set):find("^C"), short(set))
end)

T.test("a unit coupled permanently is moved and removed as a whole", function()
	local function unit()
		return trainset(node("L", 3, "headdriver"), node("U1", 131), node("U2", 131), node("U3", 3), node("A", 0))
	end
	local set = unit()
	assert(#set:getUnits() == 3 and table.concat(set:extendToUnits({3}), ",") == "2,3,4")
	assert(set:move({3}, 1) and short(set) == "L> 3 A 3 U1 131 U2 131 U3 0", short(set))
	assert(set:move({2}, 1) and short(set) == "L> 3 U1 131 U2 131 U3 3 A 0", short(set))
	assert(#assert(set:removeVehicles({2})) == 3 and short(set) == "L> 3 A 0", short(set))
	assert(not set:removeVehicles({1, 2}) and #set.vehicles == 2, "one stays at least")
	assert(Trainset.getCoupling(trainset(node("A", -3), node("B", 0)).vehicles[1]) == 131)
end)

T.test("the vehicles removed leave the ones around them coupled", function()
	local set = train()
	set:removeVehicles({3})
	assert(short(set) == "L> 3 A 99 C 0", short(set))
	set:removeVehicles({3})
	assert(short(set) == "L> 3 A 0", short(set))
	-- Cars without a locomotive keep the coupling at their end.
	set = trainset(node("A", 3), node("B", 3), node("C", 35))
	set:removeVehicles({3})
	assert(short(set) == "A 3 B 35", short(set))
end)

T.test("a vehicle turned keeps its driver looking the same way, alone and with a part of the train", function()
	local set = train()
	assert(set:turn({1, 2}) and short(set) == "L'< 3 A' 115 B 99 C 0", short(set))
	assert(set:turn({1, 2}) and short(set) == "L> 3 A 115 B 99 C 0", short(set))
	assert(#assert(set:turnPart({})) == 4 and short(set) == "C' 99 B' 115 A' 3 L'< 0", short(set))
	assert(set:turnPart({}) and short(set) == "L> 3 A 115 B 99 C 0", short(set))
	assert(table.concat(assert(set:turnPart({2, 4})), ",") == "2,3,4" and short(set) == "L> 3 C' 99 B' 115 A' 0", short(set))
	-- A multiple unit driven from its first cab.
	set = trainset(node("RA", 131, "headdriver"), node("S", 131), node("RB", 0, nil, "-1"))
	assert(set:turn({1}) and short(set) == "RB> 131 S' 131 RA' 0", short(set))
	assert(set:turnPart({}) and short(set) == "RA> 131 S 131 RB' 0", short(set))
	-- The unit goes to the other end of the train with its driver.
	set = trainset(node("RA", 131, "headdriver"), node("RB", 3, nil, "-1"), node("A", 0))
	assert(set:turnPart({}) and short(set) == "A' 3 RB> 131 RA' 0", short(set))
	-- A gap in the place of the direction.
	set = trainset(node("L", 3, "headdriver"), node("A", 0, nil, "5"))
	assert(not set:turn({2}) and not set:turnPart({}) and short(set) == "L> 3 A 0")
end)

T.test("the vehicles of another trainset are put in, coupled with what both sides have, without a second driver", function()
	local set = train()
	local places, without = set:insert(trainset(node("M", 3, "headdriver"), node("D", 0)), 4)
	assert(table.concat(places, ",") == "5,6" and without[1] == "M" and short(set) == "L> 3 A 115 B 99 C 3 M 3 D 0", short(set))
	set = train()
	places, without = set:insert(trainset(node("D", 115), node("E", 0)), 2)
	assert(#without == 0 and table.concat(places, ",") == "3,4" and short(set) == "L> 3 A 115 D 115 E 115 B 99 C 0", short(set))
	set = trainset(node("A", 3), node("B", 3))
	places = set:insert(trainset(node("L", 0, "headdriver")), 0)
	assert(places[1] == 1 and short(set) == "L> 3 A 3 B 0", short(set))
	-- Not into a unit.
	set = trainset(node("U1", 131), node("U2", 0))
	assert(set:insert(trainset(node("A", 0)), 1)[1] == 3, short(set))
end)

T.test("a part is copied with its units, the last vehicle keeping what it has been joined by, and the trainset itself does not change", function()
	local set = train()
	local copy = set:copyPart({3}, true)
	assert(short(copy) == "B 115" and copy.track == "t1" and short(set) == "L> 3 A 115 B 99 C 0", short(copy))
	assert(short(set:copyPart({2, 4}, true)) == "A 99 C 99", short(set:copyPart({2, 4}, true)))
	-- With a driver, the last one has none, for the lamps of the end of the train.
	assert(short(set:copyPart({1, 2}, true)) == "L> 3 A 0" and short(set:copyPart({1, 2}, false)) == "L 3 A 115")
	assert(set:copyPart({1, 2, 3, 4}, true):render() == set:render())
	set = trainset(node("L", 3, "headdriver"), node("U1", 131), node("U2", 0))
	assert(short(set:copyPart({3}, true)) == "U1 131 U2 3", short(set:copyPart({3}, true)))
end)

T.test("the couplings, the driver and the load are set", function()
	local set = train()
	set:setCouplings({2, 3, 4}, function() return 7 end)
	assert(short(set) == "L> 3 A 7 B 7 C 0", short(set))
	set:setDriver(1, "nobody")
	set.vehicles[4].coupling = "3"
	set:setDriver(1, "reardriver")
	assert(short(set) == "L< 3 A 7 B 7 C 0", short(set))
	Trainset.setLoad(set.vehicles[2], 30, "coal")
	assert(set:render():find("nobody 7 30 coal enddynamic", 1, true))
	Trainset.setLoad(set.vehicles[2], 0, "coal")
	assert(set:render():find("nobody 7 0 enddynamic", 1, true))
	Trainset.setParameters(set.vehicles[2], ".BP.WH12.")
	assert(set:render():find("nobody 7.BP.WH12 0 enddynamic", 1, true))
	Trainset.setParameters(set.vehicles[2], ".")
	assert(set:render():find("nobody 7 0 enddynamic", 1, true) and set.vehicles[2].parameters == nil)
	assert(Trainset.joinCouplings(243, 99) == 99 and Trainset.joinCouplings(0, 115) == 3)
end)

T.test("a name taken gets a number, regardless of the case", function()
	assert(Trainset.getFreeName("A", {b = true}) == "A" and Trainset.getFreeName("Ab", {ab = true, ab_2 = true}) == "Ab_3")
	-- A number is raised, one which may be of a real vehicle is left.
	assert(Trainset.getFreeName("Ab_2", {ab = true, ab_2 = true}) == "Ab_3" and Trainset.getFreeName("Ab_9", {ab_9 = true, ab_10 = true}) == "Ab_11")
	assert(Trainset.getFreeName("ET22_836", {et22_836 = true}) == "ET22_836_2" and Trainset.getFreeName("EP09_01", {ep09_01 = true}) == "EP09_01_2")
end)

T.test("no driver, several ones and vehicles not coupled are told", function()
	local function keys(set, needsDriver)
		local list = {}
		for i, problem in ipairs(set:check(needsDriver)) do
			list[i] = problem.key
		end
		return table.concat(list, ",")
	end
	assert(keys(train(), true) == "")
	local cars = trainset(node("A", 0), node("B", 3, nil, "5"), node("C", 3))
	assert(keys(cars, true) == "trainset.noDriver,trainset.notCoupled,trainset.notCoupled" and keys(cars, false) == "trainset.notCoupled,trainset.notCoupled")
	assert(keys(trainset(node("A", 3, "headdriver"), node("B", 0, "reardriver")), true) == "trainset.severalDrivers")
end)

T.finish()
