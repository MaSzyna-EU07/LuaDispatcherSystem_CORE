-- The vehicles of the simulator (CORE `VehicleCatalog.lua`): their definitions read, measured, and the places of the trainsets of them.
local T = dofile("lua/core/tests/helper.lua")
local Utils = require("lua.core.utils")
local Trainset = require("lua.core.Trainset")
local TimetableFile = require("lua.core.TimetableFile")
local VehicleCatalog = require("lua.core.VehicleCatalog")

---The files of the simulator, by their paths.
local files = {
	["sim/data/load_weights.txt"] = "{\n    cars: 1200\n\tpassengers: 80\n}\n",
	["sim/dynamic/pkp/loco/ep07.fiz"] = "// M=1\r\nParam. Category=train M=80000 Mred=12000 Vmax=125 PWR=2000\r\nLoad: MaxLoad=52 LoadQ=pieces LoadAccepted=pantstate\r\nDimensions: L=16 H=4.348 W=2.903\r\n",
	["sim/dynamic/pkp/wagon/Eaos.fiz"] = "include\ncfg/body.inc 20000 14 // the mass and the length\nend\nLoad: MaxLoad=58 LoadQ=tonns LoadAccepted=Coal,Sand",
	["sim/dynamic/pkp/wagon/cfg/body.inc"] = "Param. M=(p1) Vmax=100\ninclude cfg/size.inc (p2) end",
	["sim/dynamic/pkp/wagon/cfg/size.inc"] = "Dimensions: H=3 L=(p1)",
	["sim/dynamic/pkp/coach/b.fiz"] = "Param. M=40000 Vmax=160\nDimensions: L=24.5\nLoad: MaxLoad=80 LoadQ=pieces LoadAccepted=Passengers,Luggage",
	["sim/dynamic/pkp/coach/part.fiz"] = "ffList: Size=10",
}
local loadFile = Utils.loadFile
---@diagnostic disable-next-line: duplicate-set-field
Utils.loadFile = function(path) return files[path] end

---Returns the catalog of the vehicles of the simulator in the given folder.
local function newCatalog(simPath)
	local catalog = VehicleCatalog()
	catalog:init(simPath)
	return catalog
end

---Returns the text of a vehicle of the given folder and type.
local function node(name, folder, type, load, offset)
	return string.format("node -1 0 %s dynamic pkp\\%s skin %s %s nobody 3 %s enddynamic", name, folder, type, offset or "0", load or "0")
end

---Returns the text of a trainset on the given track at the given distance.
local function text(track, offset, ...)
	return "trainset x " .. track .. " " .. offset .. " 0 " .. table.concat({...}, " ") .. " endtrainset"
end

---Returns the trainset of the given text.
local function trainset(...)
	return assert(Trainset.parse(text(...)))
end

T.test("a definition is read with the files it includes, their parameters, and names in another case", function()
	local catalog = newCatalog("sim/")
	local vehicles = trainset("t", "0", node("L", "loco", "EP07"), node("A", "wagon", "Eaos"), node("X", "wagon", "None"), node("P", "coach", "part")).vehicles
	local loco, wagon = assert(catalog:getDefinition(vehicles[1])), assert(catalog:getDefinition(vehicles[2]))
	assert(catalog:isAvailable() and loco.length == 16 and loco.mass == 80000 and loco.maxSpeed == 125)
	assert(wagon.length == 14 and wagon.mass == 20000 and wagon.maxSpeed == 100 and table.concat(wagon.loads, ",") == "coal,sand" and wagon.loadUnit == "tonns")
	assert(catalog:getDefinition(vehicles[3]) == nil and catalog:getDefinition(vehicles[4]) == nil)
	-- Read once.
	files["sim/dynamic/pkp/wagon/None.fiz"] = files["sim/dynamic/pkp/coach/b.fiz"]
	assert(catalog:getDefinition(vehicles[3]) == nil)
	files["sim/dynamic/pkp/wagon/None.fiz"] = nil
	-- Without a simulator there, or before it is told where it is, there are none.
	assert(not newCatalog("elsewhere/"):isAvailable() and newCatalog("elsewhere/"):getDefinition(vehicles[1]) == nil)
	catalog = VehicleCatalog()
	assert(not catalog:isAvailable() and catalog:getDefinition(vehicles[1]) == nil and #catalog:measure(vehicles).unknown == 4)
	catalog:init("sim/")
	assert(catalog:isAvailable() and catalog:getDefinition(vehicles[1]))
end)

T.test("the vehicles are measured with their loads, without the ones not known", function()
	local catalog = newCatalog("sim/")
	local measure = catalog:measure(trainset("t", "0", node("L", "loco", "ep07", "1 pantstate"), node("A", "wagon", "Eaos", "30 coal"), node("B", "coach", "b", "50 passengers"),
		node("X", "wagon", "None")).vehicles)
	assert(measure.length == 54.5 and measure.mass == 80000 + 50000 + 44000 and measure.maxSpeed == 100, measure.mass)
	assert(#measure.unknown == 1 and measure.unknown[1] == "X")
	-- Not more than the vehicle takes, and nothing of what it does not.
	local loads = trainset("t", "0", node("A", "wagon", "Eaos", "90 coal"), node("B", "wagon", "Eaos", "30 passengers")).vehicles
	assert(catalog:getLoadMass(loads[1]) == 58000 and catalog:getLoadMass(loads[2]) == 0, catalog:getLoadMass(loads[1]))
end)

T.test("two vehicles are coupled by what their ends which meet have", function()
	local function definition(couplings, engine) return "Param. M=1\nDimensions: L=1\n" .. couplings .. (engine and "\nEngine: EngineType=" .. engine or "") end
	files["sim/dynamic/pkp/unit/a.fiz"] = definition("BuffCoupl1. CType=Screw AllowedFlag=39 ControlType=en57\nBuffCoupl2. AllowedFlag=-127", "ElectricSeriesMotor")
	files["sim/dynamic/pkp/unit/b.fiz"] = definition("BuffCoupl. AllowedFlag=-127")
	files["sim/dynamic/pkp/unit/c.fiz"] = definition("BuffCoupl. AllowedFlag=103 ControlType=en57", "DieselEngine")
	files["sim/dynamic/pkp/unit/d.fiz"] = definition("BuffCoupl. AllowedFlag=39", "DieselEngine")
	files["sim/dynamic/pkp/unit/e.fiz"] = definition("BuffCoupl. AllowedFlag=39", "ElectricInductionMotor")
	local catalog = VehicleCatalog()
	catalog:init("sim/")
	---Returns the coupling of vehicles of the given types, `'` after the ones turned.
	local function common(a, b)
		local set = trainset("t", "0", node("A", "unit", a:sub(1, 1), nil, a:find("'") and "-1"), node("B", "unit", b:sub(1, 1), nil, b:find("'") and "-1"))
		return catalog:getCommonCoupling(set.vehicles[1], set.vehicles[2])
	end
	assert(common("a", "b") == 255 and common("a'", "b") == 35 and common("b", "a'") == 255 and common("b", "a") == 35, tostring(common("a'", "b")))
	-- The control: of the same system, or with no system told, of engines of the same traction.
	assert(common("a'", "c") == 39 and common("c", "d") == 35 and common("d", "d") == 39 and common("d", "e") == 35)
	assert(catalog:getCommonCoupling(trainset("t", "0", node("A", "unit", "a")).vehicles[1], trainset("t", "0", node("X", "wagon", "None")).vehicles[1]) == nil)
	-- A unit turned meets by its other ends, and one turned alone loses what they do not have.
	local set = assert(Trainset.parse(text("t", "0", node("A", "unit", "a"), node("D", "unit", "d")), catalog))
	set.vehicles[1].coupling = "39"
	set.vehicles[2].coupling = "0"
	assert(set:turn({1}) and set.vehicles[1].coupling == "35", set.vehicles[1].coupling)
end)

T.test("the pictures and the textures of the vehicles are found as the simulator does", function()
	files["sim/dynamic/pkp/wagon/textures.txt"] = "!=B,Folder\r\n!Eaos=x,a-b\r\n*Eaos=?\r\nABC-1.mat=Eaos,Kind,Own//v2,abc\r\nabc-2=Eaos,Kind"
	local present = {["sim/dynamic/pkp/wagon/ABC-1,1.mat"] = true, ["sim/textures/shared.dds"] = true}
	local fileExists = Utils.fileExists
	---@diagnostic disable-next-line: duplicate-set-field
	Utils.fileExists = function(path) return present[path] == true end
	local catalog = VehicleCatalog()
	local vehicle = trainset("t", "0", node("A", "wagon", "Eaos")).vehicles[1]
	assert(table.concat(catalog:getPicturePaths(vehicle), ",") == "textures/mini/other.bmp" and catalog:hasTexture(vehicle) == nil, "not known without the simulator")
	catalog:init("sim/")
	local function paths(skin)
		vehicle.skin = skin
		return (table.concat(catalog:getPicturePaths(vehicle), ","):gsub("textures/mini/", ""):gsub("%.bmp", ""))
	end
	assert(paths("abc-1") == "Own,Kind,Folder,other" and paths("ABC-1.MAT") == "Own,Kind,Folder,other" and paths("abc-2") == "Kind,Folder,other" and paths("x") == "Folder,other", paths("abc-1"))
	local function has(skin)
		vehicle.skin = skin
		return catalog:hasTexture(vehicle)
	end
	assert(has("abc-1") and has("abc-1.mat") and has("shared") and has("none") and has("a|b") and has("make:a.lua?x=1") and has("abc-2") == false)
	Utils.fileExists = fileExists
end)

T.test("a trainset stands from its distance back, or on, if it is put turned, and another one is put behind it", function()
	local catalog = newCatalog("sim/")
	local set = trainset("t", "100", node("A", "wagon", "Eaos"), node("B", "coach", "b", nil, "-1"))
	local from, to = catalog:getExtent(set)
	assert(from == 61.5 and to == 100)
	local other = trainset("u", "0", node("C", "wagon", "Eaos"))
	assert(catalog:placeBehind(other, set) and other.track == "t" and other.offset == "51.5" and catalog:areOverlapping(set, other) == false, other.offset)
	other.offset = "61.6"
	assert(catalog:areOverlapping(set, other) and catalog:areOverlapping(other, set))
	other.track = "u"
	assert(catalog:areOverlapping(set, other) == false)
	set.reversed = true
	from, to = catalog:getExtent(set)
	assert(from == 100 and to == 138.5 and catalog:placeBehind(other, set) and other.offset == "148.5")
	-- Not known with a vehicle the simulator does not have.
	set = trainset("t", "100", node("X", "wagon", "None"))
	assert(catalog:getExtent(set) == nil and not catalog:placeBehind(other, set) and other.offset == "148.5" and catalog:areOverlapping(set, other) == nil)
end)

T.test("the trainsets overlapping others are told, also of two circulations, and only the ones in the same place without their lengths", function()
	local data = {circulations = {
		{id = "C1", start = {track = "T", trainset = text("t1", "100", node("A", "wagon", "Eaos"))}, timetables = {}},
		{id = "C2", start = {track = "T", trainset = text("T1", "110", node("B", "wagon", "Eaos"))}, timetables = {}},
	}, trainsets = {text("t1", "120", node("C", "wagon", "Eaos")), text("t1", "80", node("D", "wagon", "Eaos")), text("t1", "80", node("X", "wagon", "None"))}}
	local problems = {}
	TimetableFile.checkTrainsetPlaces(data, problems, newCatalog("sim/"))
	local texts = {}
	for i, problem in ipairs(problems) do
		texts[i] = require("lua.core.Message").toText(problem, "pl")
	end
	assert(table.concat(texts, "\n") == [[
Obieg C2: nachodzi na pojazdy w składzie obiegu C1, zmień jego tor albo odległość
Skład nr 1 z listy: nachodzi na pojazdy w składzie obiegu C2, zmień jego tor albo odległość
Skład nr 3 z listy: jego tor i odległość są już podane w składzie nr 2 z listy, zmień jedno z nich]], table.concat(texts, "\n"))
	problems = {}
	TimetableFile.checkTrainsetPlaces(data, problems)
	assert(#problems == 1)
end)

Utils.loadFile = loadFile
T.finish()
