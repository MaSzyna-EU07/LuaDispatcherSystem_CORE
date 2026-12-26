local Class = require("lua.core.class")
local Utils = require("lua.core.utils")
local Trainset = require("lua.core.Trainset")

---What the simulator knows about the vehicles which may be put in a trainset (see `Trainset`): it reads the definitions of the vehicles, the files
---`dynamic/<folder>/<type>.fiz` in the folder of the simulator (see `:init()`), each when it is needed for the first time.
---
---A definition is a text with lines of values, e.g. `Dimensions: L=15.915 H=4.348`, and may have others in it: `include <file> [<parameters>] end`,
---where the parameters take the place of `(p1)`, `(p2)`... in the file.
---@class VehicleCatalog : Class
---@overload fun(): VehicleCatalog
local VehicleCatalog = Class:derive("VehicleCatalog")

---What an end of a vehicle can be coupled by: the bits of a coupling (see `Trainset.COUPLING_BITS`), and the system of its multiple-unit control,
---which only works with the same one, empty if it is not given.
---@alias VehicleEnd {coupling: integer, control: string}

---A definition of a vehicle: its length in meters, its mass without a load in kilograms, its greatest speed in km/h, if it is given, the loads
---it takes, in lower case, with the greatest amount and its unit, e.g. `"tonns"` or `"pieces"`, its ends, as it is built, and whether its engine
---is electric or diesel, if it has one.
---@alias VehicleDefinition {length: number, mass: number, maxSpeed: number?, maxLoad: number, loadUnit: string, loads: string[], front: VehicleEnd, rear: VehicleEnd, traction: "electric"|"diesel"|nil}

---The length and the mass with the loads of several vehicles, in meters and kilograms, the lowest of their greatest speeds, and the names of the
---vehicles without a definition, which are left out of them.
---@alias VehicleMeasure {length: number, mass: number, maxSpeed: number?, unknown: string[]}

---How far behind another trainset one is put, in meters: more than the 8 meters by which the simulator may move a trainset put at the start of a track.
VehicleCatalog.GAP = 10
---The mass of a unit of a load which is not told, in kilograms, as in the simulator. The one of a tonne too.
local DEFAULT_WEIGHT = 1000
---The bit of the multiple-unit control in a coupling.
local CONTROL = 4
---The tractions of the engines, by their types. The other ones have none.
---@type table<string, "electric"|"diesel">
local TRACTIONS = {ElectricSeriesMotor = "electric", ElectricInductionMotor = "electric", DieselEngine = "diesel", DieselElectric = "diesel"}
---How deep the files included may include others.
local MAX_DEPTH = 8

---Creates a catalog without any vehicles, until it is told where the simulator is, see `:init()`.
function VehicleCatalog:new()
	---The path to the main directory of the simulator, with a trailing slash, once it is known.
	---@type string?
	self.simPath = nil
	---The definitions read, by their folders and types, `false` for the ones which are not there.
	---@type table<string, VehicleDefinition|false>
	self.definitions = {}
	---The masses of the units of the loads, in kilograms, or `nil` if the simulator has not been found.
	---@type table<string, number>?
	self.weights = nil
end

---Makes the catalog read the vehicles of the simulator in the given folder.
---@param simPath string The path to the main directory of the simulator, with a trailing slash.
function VehicleCatalog:init(simPath)
	self.simPath = simPath
	self.definitions = {}
	self.weights = nil
	local text = self:readFile("data/load_weights.txt")
	if text then
		self.weights = {}
		for load, weight in text:gmatch("([^%s{}:]+):%s*([%d%.]+)") do
			self.weights[load:lower()] = tonumber(weight)
		end
	end
end

---Returns whether the simulator has been found. Without it no vehicle has a definition.
---@return boolean
function VehicleCatalog:isAvailable()
	return self.weights ~= nil
end

---Returns the contents of the given file of the simulator, or `nil` if there is none. Its name may be written in another case than the one of
---the file, which is in lower case then, as the simulator reads it.
---@param path string The path in the folder of the simulator.
---@return string?
function VehicleCatalog:readFile(path)
	if not self.simPath then
		return nil
	end
	path = path:gsub("\\", "/")
	return Utils.loadFile(self.simPath .. path) or Utils.loadFile(self.simPath .. path:lower())
end

---Returns the text of the given file of a definition, with the files it includes in their places, and without comments. A file which is not there
---is left out.
---@param folder string The folder of the vehicle.
---@param name string The file in that folder.
---@param parameters table<string, string> The parameters given to the file, by their numbers, e.g. `"1"`.
---@param depth integer How many files include this one.
---@return string?
function VehicleCatalog:readDefinitionText(folder, name, parameters, depth)
	local text = self:readFile("dynamic/" .. folder .. "/" .. name)
	if not text then
		return nil
	end
	text = text:gsub("//[^\n]*", ""):gsub("%(p(%d+)%)", parameters)
	local parts = {}
	local position = 1
	while true do
		local first, last, words = text:find("%f[%w]include%s+(.-)%s+end%f[^%w]", position)
		if not first then
			break
		end
		local included = Utils.strSplit(words:gsub("%s+", " "), " ")
		local given = {}
		for i = 2, #included do
			given[tostring(i - 1)] = included[i]
		end
		table.insert(parts, text:sub(position, first - 1))
		table.insert(parts, depth < MAX_DEPTH and self:readDefinitionText(folder, included[1], given, depth + 1) or "")
		position = last + 1
	end
	table.insert(parts, text:sub(position))
	return table.concat(parts, "\n")
end

---Returns the value of the given key in the given line of a definition, e.g. `"15.915"` for `L` in `Dimensions: L=15.915 H=4.348`, or `nil`.
---@param line string The line.
---@param key string The key, whose case matters.
---@return string?
function VehicleCatalog.getValue(line, key)
	local first, last = (" " .. line:gsub("%s", " ")):find(" " .. key .. "=", 1, true)
	return last and line:match("^%s*(%S+)", last) or nil
end

---Returns the number of the given key in the given line of a definition, or `nil`.
---@param line string The line.
---@param key string The key.
---@return number?
function VehicleCatalog.getNumber(line, key)
	return tonumber((VehicleCatalog.getValue(line, key) or ""):match("^%-?[%d%.]+"))
end

---Returns what an end of a vehicle can be coupled by, of the given line of a definition.
---@param line string The line.
---@return VehicleEnd
function VehicleCatalog.readEnd(line)
	local coupling = VehicleCatalog.getNumber(line, "AllowedFlag") or Trainset.BASIC_COUPLING
	return {coupling = Trainset.normalizeCoupling(coupling), control = VehicleCatalog.getValue(line, "ControlType") or ""}
end

---Returns the definition of the given text of its file, or `nil` if it has no length or no mass.
---@param text string The text.
---@return VehicleDefinition?
function VehicleCatalog.parseDefinition(text)
	local length, mass, maxSpeed = nil, nil, nil
	local maxLoad, loadUnit, loads = 0, "", {}
	---@type VehicleEnd, VehicleEnd
	local front, rear = {coupling = Trainset.BASIC_COUPLING, control = ""}, {coupling = Trainset.BASIC_COUPLING, control = ""}
	local traction = nil
	for line in text:gmatch("[^\r\n]+") do
		line = Utils.strTrim(line)
		if line:find("^Param%.") then
			mass, maxSpeed = VehicleCatalog.getNumber(line, "M"), VehicleCatalog.getNumber(line, "Vmax")
		elseif line:find("^Dimensions:") then
			length = VehicleCatalog.getNumber(line, "L")
		elseif line:find("^Load:") then
			maxLoad, loadUnit = VehicleCatalog.getNumber(line, "MaxLoad") or 0, (VehicleCatalog.getValue(line, "LoadQ") or ""):lower()
			for load in (VehicleCatalog.getValue(line, "LoadAccepted") or ""):lower():gmatch("[^,]+") do
				table.insert(loads, load)
			end
		elseif line:find("^BuffCoupl%.") then
			front, rear = VehicleCatalog.readEnd(line), VehicleCatalog.readEnd(line)
		elseif line:find("^BuffCoupl1%.") then
			front = VehicleCatalog.readEnd(line)
		elseif line:find("^BuffCoupl2%.") then
			rear = VehicleCatalog.readEnd(line)
		elseif line:find("^Engine:") then
			traction = TRACTIONS[VehicleCatalog.getValue(line, "EngineType") or ""]
		end
	end
	if not length or not mass then
		return nil
	end
	return {length = length, mass = mass, maxSpeed = maxSpeed, maxLoad = maxLoad, loadUnit = loadUnit, loads = loads, front = front, rear = rear, traction = traction}
end

---Returns the definition of the given vehicle, or `nil` if the simulator does not have it.
---@param vehicle TrainsetVehicle The vehicle.
---@return VehicleDefinition?
function VehicleCatalog:getDefinition(vehicle)
	local key = (vehicle.folder .. "/" .. vehicle.type):lower()
	if self.definitions[key] == nil then
		local text = self:isAvailable() and self:readDefinitionText(vehicle.folder, vehicle.type .. ".fiz", {}, 0)
		self.definitions[key] = text and VehicleCatalog.parseDefinition(text) or false
	end
	return self.definitions[key] or nil
end

---Returns what the given vehicle and the next one can be coupled by, as the simulator lets them be: the bits both of the ends which meet have,
---the control only between the same systems, and not between an electric and a diesel engine. `nil` if one of the vehicles is not known.
---@param vehicle TrainsetVehicle The vehicle.
---@param after TrainsetVehicle The next one.
---@return integer?
function VehicleCatalog:getCommonCoupling(vehicle, after)
	local definition, other = self:getDefinition(vehicle), self:getDefinition(after)
	if not definition or not other then
		return nil
	end
	local rear = Trainset.isTurned(vehicle) and definition.front or definition.rear
	local front = Trainset.isTurned(after) and other.rear or other.front
	local coupling = Trainset.intersectCouplings(rear.coupling, front.coupling)
	local sameTraction = not definition.traction or not other.traction or definition.traction == other.traction
	if Trainset.hasBit(coupling, CONTROL) and (rear.control ~= front.control or rear.control == "" and not sameTraction) then
		coupling = coupling - CONTROL
	end
	return coupling
end

---Returns whether the given vehicle takes the given load, or `nil` if the vehicle is not known.
---@param vehicle TrainsetVehicle The vehicle.
---@param load string The load, in any case.
---@return boolean?
function VehicleCatalog:takesLoad(vehicle, load)
	local definition = self:getDefinition(vehicle)
	if not definition then
		return nil
	end
	return Utils.isValueInTable(definition.loads, load:lower())
end

---Returns how much load the given vehicle takes, in the units of its definition, or as its additional settings tell (`L` and a number),
---or `nil` if the vehicle is not known. The load `Trainset.PANTOGRAPHS` has no limit.
---@param vehicle TrainsetVehicle The vehicle.
---@return number?
function VehicleCatalog:getMaxLoad(vehicle)
	local definition = self:getDefinition(vehicle)
	local setting = ("." .. (vehicle.parameters or "")):match("%.L(%d+)")
	return definition and (tonumber(setting) or definition.maxLoad) or nil
end

---Returns the loads all of the given vehicles take, in the order of the first one, leaving out the vehicles which are not known.
---@param vehicles TrainsetVehicle[] The vehicles.
---@return string[]
function VehicleCatalog:getCommonLoads(vehicles)
	local first = nil
	for i, vehicle in ipairs(vehicles) do
		first = first or self:getDefinition(vehicle)
	end
	local common = {}
	if first then
		for i, load in ipairs(first.loads) do
			local taken = true
			for j, vehicle in ipairs(vehicles) do
				taken = taken and self:takesLoad(vehicle, load) ~= false
			end
			if taken then
				table.insert(common, load)
			end
		end
	end
	return common
end

---Returns the mass of the load of the given vehicle, in kilograms: 0 for one it does not take, which the simulator leaves out, and not more than
---of the greatest one. The load `Trainset.PANTOGRAPHS` is not one, as it tells which pantographs are raised.
---@param vehicle TrainsetVehicle The vehicle.
---@return number
function VehicleCatalog:getLoadMass(vehicle)
	local definition = self:getDefinition(vehicle)
	local load = vehicle.loadType and vehicle.loadType:lower()
	if not definition or not load or load == Trainset.PANTOGRAPHS or not self:takesLoad(vehicle, load) then
		return 0
	end
	local weight = definition.loadUnit ~= "tonns" and assert(self.weights)[load] or DEFAULT_WEIGHT
	return Utils.clamp(tonumber(vehicle.load) or 0, 0, assert(self:getMaxLoad(vehicle))) * weight
end

---Returns the length, the mass and the greatest speed of the given vehicles together, see `VehicleMeasure`.
---@param vehicles TrainsetVehicle[] The vehicles.
---@return VehicleMeasure
function VehicleCatalog:measure(vehicles)
	local measure = {length = 0, mass = 0, maxSpeed = nil, unknown = {}}
	for i, vehicle in ipairs(vehicles) do
		local definition = self:getDefinition(vehicle)
		if definition then
			measure.length = measure.length + definition.length
			measure.mass = measure.mass + definition.mass + self:getLoadMass(vehicle)
			-- A speed of 0 is not given.
			if (definition.maxSpeed or 0) > 0 then
				measure.maxSpeed = math.min(measure.maxSpeed or math.huge, definition.maxSpeed)
			end
		else
			table.insert(measure.unknown, vehicle.name)
		end
	end
	return measure
end

---Returns the part of its track the given trainset stands on, in meters from the end of the track its distance is counted from: the first vehicle
---is there, and the next ones stand towards that end, or away from it in a trainset put turned (`reversed`). It may reach beyond the track.
---Returns `nil` if it is not known, as of a vehicle without a definition.
---@param trainset Trainset The trainset.
---@return number? from
---@return number? to
function VehicleCatalog:getExtent(trainset)
	local position = tonumber(trainset.offset)
	if not position or #trainset.vehicles == 0 then
		return nil
	end
	local direction = trainset.reversed and 1 or -1
	local from, to = math.huge, -math.huge
	for i, vehicle in ipairs(trainset.vehicles) do
		local definition = self:getDefinition(vehicle)
		if not definition then
			return nil
		end
		-- The gap moves only its vehicle, not the next ones.
		local gap = tonumber(vehicle.offset) or 0
		local front = position + direction * (gap == -1 and 0 or gap)
		local rear = front + direction * definition.length
		from, to = math.min(from, front, rear), math.max(to, front, rear)
		position = position + direction * definition.length
	end
	return from, to
end

---Puts the given trainset behind the other one, `GAP` meters after its last vehicle, on its track. Returns `false` if it is not known where that is.
---@param trainset Trainset The trainset.
---@param other Trainset The other one, turned the same way.
---@return boolean
function VehicleCatalog:placeBehind(trainset, other)
	local from, to = self:getExtent(other)
	if not from or not to then
		return false
	end
	trainset.track = other.track
	trainset.offset = string.format("%.1f", other.reversed and to + VehicleCatalog.GAP or from - VehicleCatalog.GAP)
	return true
end

---Returns whether the given trainsets stand on the same part of the same track, or `nil` if it is not known. The tracks next to it, which they may
---reach, are not known here.
---@param a Trainset One trainset.
---@param b Trainset The other one.
---@return boolean?
function VehicleCatalog:areOverlapping(a, b)
	if a.track:lower() ~= b.track:lower() then
		return false
	end
	local aFrom, aTo = self:getExtent(a)
	local bFrom, bTo = self:getExtent(b)
	if not aFrom or not aTo or not bFrom or not bTo then
		return nil
	end
	return aFrom < bTo and bFrom < aTo
end

return VehicleCatalog
