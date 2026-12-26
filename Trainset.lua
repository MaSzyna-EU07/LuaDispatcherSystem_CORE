local Class = require("lua.core.class")
local Message = require("lua.core.Message")
local Utils = require("lua.core.utils")

---A trainset, as the scenery and the scenario starter of the simulator write it: `trainset <name> <track> <offset> <velocity> [reversed]`,
---then its vehicles from the front, each `node <range> <range> <name> dynamic <folder> <skin> <type> <offset> <driver> <coupling>[.<parameters>]
---<load> [<type of the load>] [...] enddynamic`, and `endtrainset`. It is read from a text (see `Trainset.parse()`), changed, and written again
---(see `:render()`); the words this class does not know are kept.
---
---The coupling of a vehicle joins it to the next one, so it is not a feature of the vehicle: when the vehicles are moved, turned or removed,
---the ones which stay next to each other keep their coupling, and the ones which meet get all they can be coupled by, if the vehicles
---of the simulator are known (see `:getAllowedCoupling()`), or else what both of them have (see `Trainset.joinCouplings()`).
---The last vehicle of a trainset with a driver has the coupling 0: the simulator puts the lamps of the end of the train on it by that.
---
---The vehicles coupled permanently, e.g. of a multiple unit, make a unit (see `:getUnits()`): they are moved, turned and removed together.
---@class Trainset : Class
---@overload fun(): Trainset
local Trainset = Class:derive("Trainset")

---A vehicle of a trainset, the numbers kept as they are written. Its `offset` is `"-1"` if it is turned (see `Trainset.isTurned()`), and
---otherwise the gap to the vehicle before it in meters; its `coupling` joins it to the next one; `parameters` are the ones after the dot
---of its coupling, e.g. `"WH25"`, of its brakes and wheels; and `rest` has the words after its load.
---@alias TrainsetVehicle {ranges: string[], name: string, folder: string, skin: string, type: string, offset: string, driver: string, coupling: string, parameters: string?, load: string, loadType: string?, rest: string[]}

---What a coupling joins, by its bits, as the simulator counts them, in their order.
Trainset.COUPLING_BITS = {1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024}
---The bit of a permanent coupling, which is not uncoupled during shunting.
Trainset.PERMANENT = 128
---The least coupling of two vehicles: the coupler and the brake pipe.
Trainset.BASIC_COUPLING = 3
---The drivers: in the cab at the front end of the vehicle, and at its rear end, as the vehicle is built, not as it is turned.
Trainset.DRIVERS = {headdriver = true, reardriver = true}
---The load which is not one: its amount tells which pantographs are raised, 1 for the front one and 2 for the rear one, added up.
Trainset.PANTOGRAPHS = "pantstate"
---The simulator does not couple a vehicle to the next one if its gap is longer than this, in meters.
local MAX_GAP = 0.5

---Creates an empty trainset.
function Trainset:new()
	self.name = "none"
	self.track = "none"
	self.offset = "0"
	self.velocity = "0"
	self.reversed = false
	---The words between the header and the end which are not of a vehicle, e.g. `assignment ... endassignment`.
	---@type string[]
	self.extras = {}
	---The vehicles, from the front.
	---@type TrainsetVehicle[]
	self.vehicles = {}
	---The vehicles of the simulator, if they are known.
	---@type VehicleCatalog?
	self.catalog = nil
end

---Returns the words of the given text. A word in quotation marks may have spaces.
---@param text string The text.
---@return string[]
local function readWords(text)
	local words = {}
	local position = 1
	while true do
		local first = text:find("%S", position)
		if not first then
			return words
		end
		local last
		if text:sub(first, first) == '"' then
			last = text:find('"', first + 1, true)
		end
		last = last or select(2, text:find("^%S+", first))
		table.insert(words, text:sub(first, last))
		position = last + 1
	end
end

---Returns the vehicle of the given words, from the one after `node` to the one before `enddynamic`, or `nil` if they are not of a vehicle.
---@param words string[] The words.
---@return TrainsetVehicle?
local function readVehicle(words)
	if #words < 11 or words[4] ~= "dynamic" then
		return nil
	end
	local coupling, parameters = words[10]:match("^([^%.]*)%.(.*)$")
	local vehicle = {
		ranges = {words[1], words[2]}, name = words[3], folder = words[5], skin = words[6], type = words[7], offset = words[8], driver = words[9],
		coupling = coupling or words[10], parameters = parameters, load = words[11], loadType = nil, rest = {},
	}
	if not tonumber(vehicle.coupling) or not tonumber(vehicle.offset) then
		return nil
	end
	local index = 12
	-- The type of the load is given only with a load.
	if (tonumber(vehicle.load) or 0) ~= 0 and words[index] then
		vehicle.loadType = words[index]
		index = index + 1
	end
	for i = index, #words do
		table.insert(vehicle.rest, words[i])
	end
	return vehicle
end

---Returns the trainset of the given text, or `nil` if it is not one, or more than one: it must start with the whole header, and end
---with `endtrainset`.
---@param text any The text.
---@param catalog VehicleCatalog? The vehicles of the simulator, for what they can be coupled by and loaded with.
---@return Trainset?
function Trainset.parse(text, catalog)
	if type(text) ~= "string" then
		return nil
	end
	local words = readWords(text)
	if words[1] ~= "trainset" or words[#words] ~= "endtrainset" or #words < 6 then
		return nil
	end
	for i = 2, 5 do
		if words[i] == "node" then
			return nil
		end
	end
	local trainset = Trainset()
	trainset.catalog = catalog
	trainset.name, trainset.track, trainset.offset, trainset.velocity = words[2], words[3], words[4], words[5]
	local index = 6
	while index < #words do
		local word = words[index]
		local last = index
		local vehicle = nil
		if word == "node" then
			while last < #words and words[last] ~= "enddynamic" do
				last = last + 1
			end
			local own = {}
			for i = index + 1, last - 1 do
				table.insert(own, words[i])
			end
			vehicle = last < #words and readVehicle(own) or nil
		end
		if vehicle then
			table.insert(trainset.vehicles, vehicle)
			index = last + 1
		elseif word == "reversed" and #trainset.vehicles == 0 then
			trainset.reversed = true
			index = index + 1
		elseif word == "trainset" or word == "endtrainset" then
			-- More than one trainset.
			return nil
		else
			table.insert(trainset.extras, word)
			index = index + 1
		end
	end
	return trainset
end

---Returns the text of the given vehicle, from `node` to `enddynamic`.
---@param vehicle TrainsetVehicle The vehicle.
---@return string
function Trainset.renderVehicle(vehicle)
	local words = {"node", vehicle.ranges[1], vehicle.ranges[2], vehicle.name, "dynamic", vehicle.folder, vehicle.skin, vehicle.type, vehicle.offset,
		vehicle.driver, vehicle.coupling .. (vehicle.parameters and "." .. vehicle.parameters or ""), vehicle.load}
	if vehicle.loadType then
		table.insert(words, vehicle.loadType)
	end
	for i, word in ipairs(vehicle.rest) do
		table.insert(words, word)
	end
	table.insert(words, "enddynamic")
	return table.concat(words, " ")
end

---Returns the text of this trainset, in one line, or with each vehicle in a line of its own.
---@param inLines boolean? Whether each vehicle is in a line of its own.
---@return string
function Trainset:render(inLines)
	local header = {"trainset", self.name, self.track, self.offset, self.velocity}
	if self.reversed then
		table.insert(header, "reversed")
	end
	for i, word in ipairs(self.extras) do
		table.insert(header, word)
	end
	local lines = {table.concat(header, " ")}
	for i, vehicle in ipairs(self.vehicles) do
		table.insert(lines, Trainset.renderVehicle(vehicle))
	end
	table.insert(lines, "endtrainset")
	return table.concat(lines, inLines and "\n" or " ")
end

---Returns where this trainset is put, its track and its distance from the end of it, as a text which is the same for the same place.
---@return string
function Trainset:getPlaceKey()
	return self.track:lower() .. " " .. tostring(tonumber(self.offset) or self.offset)
end

---Returns whether this trainset has vehicles which could not be read, so that it should not be changed by its vehicles.
---@return boolean
function Trainset:hasUnknownVehicles()
	for i, word in ipairs(self.extras) do
		if word == "node" then
			return true
		end
	end
	return false
end

---Returns the names of the vehicles of the given text of a trainset, in its order. They are found also when the rest of the text is not valid.
---@param text any The text.
---@return string[]
function Trainset.getNames(text)
	local names = {}
	if type(text) == "string" then
		for name in text:gmatch("node%s+%S+%s+%S+%s+(%S+)%s+dynamic") do
			table.insert(names, name)
		end
	end
	return names
end

---Returns whether the given coupling joins what the given bit stands for.
---@param coupling integer The coupling.
---@param bit integer The bit, see `Trainset.COUPLING_BITS`.
---@return boolean
function Trainset.hasBit(coupling, bit)
	return math.floor(coupling / bit) % 2 == 1
end

---Returns the bits of the coupling of the given number, as the simulator reads it: a negative one stands for a permanent one.
---@param coupling number The number.
---@return integer
function Trainset.normalizeCoupling(coupling)
	if coupling < 0 then
		coupling = -coupling
		return Trainset.hasBit(coupling, Trainset.PERMANENT) and coupling or coupling + Trainset.PERMANENT
	end
	return math.floor(coupling)
end

---Returns the coupling of the given vehicle to the next one, with the bits of what it joins: 0 for none.
---@param vehicle TrainsetVehicle The vehicle.
---@return integer
function Trainset.getCoupling(vehicle)
	return Trainset.normalizeCoupling(tonumber(vehicle.coupling) or 0)
end

---Returns what both of the given couplings join.
---@param a integer One coupling.
---@param b integer The other one.
---@return integer
function Trainset.intersectCouplings(a, b)
	local coupling = 0
	for i, bit in ipairs(Trainset.COUPLING_BITS) do
		if Trainset.hasBit(a, bit) and Trainset.hasBit(b, bit) then
			coupling = coupling + bit
		end
	end
	return coupling
end

---Returns the given coupling without what the vehicle of the given place and the next one cannot be coupled by. A permanent coupling
---joins nothing more, so it is always allowed.
---@param index integer The place.
---@param coupling integer The coupling.
---@return integer
function Trainset:limitCoupling(index, coupling)
	local allowed = self:getAllowedCoupling(index)
	if not allowed then
		return coupling
	end
	return Trainset.intersectCouplings(coupling, Trainset.hasBit(allowed, Trainset.PERMANENT) and allowed or allowed + Trainset.PERMANENT)
end

---Returns all the vehicle of the given place and the next one can be coupled by (see `VehicleCatalog:getCommonCoupling()`), or `nil`
---if it is not known, or there is no next one.
---@param index integer The place.
---@return integer?
function Trainset:getAllowedCoupling(index)
	local vehicle, after = self.vehicles[index], self.vehicles[index + 1]
	return self.catalog and vehicle and after and self.catalog:getCommonCoupling(vehicle, after) or nil
end

---Returns the coupling for two vehicles which meet, of the given couplings each of them has been joined by: what both of them have, but not
---permanently, and at least the coupler and the brake pipe. One which has not been joined to any (0) has only these.
---@param a integer The coupling of the first one.
---@param b integer The coupling of the second one.
---@return integer
function Trainset.joinCouplings(a, b)
	local coupling = 0
	for i, bit in ipairs(Trainset.COUPLING_BITS) do
		local both = Trainset.hasBit(a, bit) and Trainset.hasBit(b, bit) and bit ~= Trainset.PERMANENT
		if both or Trainset.hasBit(Trainset.BASIC_COUPLING, bit) then
			coupling = coupling + bit
		end
	end
	return coupling
end

---Returns whether the simulator couples the vehicle of the given place to the next one.
---@param index integer The place.
---@return boolean
function Trainset:isCoupled(index)
	local vehicle = self.vehicles[index]
	if not vehicle or not self.vehicles[index + 1] then
		return false
	end
	local gap = tonumber(vehicle.offset) or 0
	return Trainset.getCoupling(vehicle) ~= 0 and (gap == -1 or math.abs(gap) <= MAX_GAP)
end

---Sets the coupling of each vehicle of the given places to the next one. The last vehicle has none to be coupled to, and is left as it is.
---@param indices integer[] The places.
---@param change fun(coupling: integer, index: integer): integer Returns the new coupling for the one there is, of the vehicle of the given place.
function Trainset:setCouplings(indices, change)
	for i, index in ipairs(indices) do
		local vehicle = self.vehicles[index]
		if vehicle and self.vehicles[index + 1] then
			vehicle.coupling = tostring(change(Trainset.getCoupling(vehicle), index))
		end
	end
	self:fixLastCoupling()
end

---Makes the coupling of the last vehicle 0 if there is a driver, see the description of the class. Without one, e.g. of cars waiting
---for their locomotive, it is left as it is.
function Trainset:fixLastCoupling()
	local last = self.vehicles[#self.vehicles]
	if last and #self:getDriven() > 0 then
		last.coupling = "0"
	end
end

---Returns whether the given vehicle is turned, with its front end to the rear of the trainset.
---@param vehicle TrainsetVehicle The vehicle.
---@return boolean
function Trainset.isTurned(vehicle)
	return tonumber(vehicle.offset) == -1
end

---Returns the places of the vehicles with a driver.
---@return integer[]
function Trainset:getDriven()
	local driven = {}
	for i, vehicle in ipairs(self.vehicles) do
		if Trainset.DRIVERS[vehicle.driver] then
			table.insert(driven, i)
		end
	end
	return driven
end

---Returns the units of this trainset: the first and the last place of each run of vehicles coupled permanently, a vehicle not coupled so being
---a unit of its own.
---@return {first: integer, last: integer}[]
function Trainset:getUnits()
	local units = {}
	local first = 1
	for i, vehicle in ipairs(self.vehicles) do
		if not self:isCoupled(i) or not Trainset.hasBit(Trainset.getCoupling(vehicle), Trainset.PERMANENT) then
			table.insert(units, {first = first, last = i})
			first = i + 1
		end
	end
	return units
end

---Returns the given places with the other ones of their units, in their order.
---@param indices integer[] The places.
---@return integer[]
function Trainset:extendToUnits(indices)
	local chosen = {}
	for i, index in ipairs(indices) do
		chosen[index] = true
	end
	local extended = {}
	for i, unit in ipairs(self:getUnits()) do
		local any = false
		for j = unit.first, unit.last do
			any = any or chosen[j] == true
		end
		for j = unit.first, any and unit.last or unit.first - 1 do
			table.insert(extended, j)
		end
	end
	return extended
end

---Returns the places of the given vehicles in this trainset, in its order.
---@param vehicles TrainsetVehicle[] The vehicles.
---@return integer[]
function Trainset:getPlaces(vehicles)
	local wanted = {}
	for i, vehicle in ipairs(vehicles) do
		wanted[vehicle] = true
	end
	local places = {}
	for i, vehicle in ipairs(self.vehicles) do
		if wanted[vehicle] then
			table.insert(places, i)
		end
	end
	return places
end

---Returns what the vehicle of the given place is joined to its neighbors by, on both sides together: the bits of both couplings, 0 for none.
---@param index integer The place.
---@return integer
function Trainset:getJoined(index)
	local before = self.vehicles[index - 1]
	local own, previous = Trainset.getCoupling(self.vehicles[index]), before and Trainset.getCoupling(before) or 0
	local all = 0
	for i, bit in ipairs(Trainset.COUPLING_BITS) do
		if Trainset.hasBit(own, bit) or Trainset.hasBit(previous, bit) then
			all = all + bit
		end
	end
	return all
end

---Puts the given vehicles in this trainset, in the given order, instead of the ones it has: of its own, or of the other given trainset. The ones
---which have been next to each other keep their coupling, and the ones which meet get a new one, see `:getAllowedCoupling()`
---and `Trainset.joinCouplings()`.
---@param vehicles TrainsetVehicle[] The vehicles.
---@param other Trainset? The other trainset.
function Trainset:arrange(vehicles, other)
	-- What each vehicle has been joined by, on both sides, and the next one with the coupling to it as it was written.
	local joined, nexts, couplings = {}, {}, {}
	for i, trainset in ipairs({self, other}) do
		for j, vehicle in ipairs(trainset.vehicles) do
			joined[vehicle], nexts[vehicle], couplings[vehicle] = trainset:getJoined(j), trainset.vehicles[j + 1], vehicle.coupling
		end
	end
	local last = self.vehicles[#self.vehicles]
	local lastCoupling = last and last.coupling or "0"
	for i, vehicle in ipairs(vehicles) do
		local after = vehicles[i + 1]
		if not after then
			vehicle.coupling = lastCoupling
		elseif nexts[vehicle] == after then
			vehicle.coupling = couplings[vehicle]
		elseif nexts[after] == vehicle then
			vehicle.coupling = couplings[after]
		else
			local allowed = self.catalog and self.catalog:getCommonCoupling(vehicle, after)
			vehicle.coupling = tostring(allowed or Trainset.joinCouplings(joined[vehicle], joined[after]))
		end
	end
	self.vehicles = vehicles
	self:fixLastCoupling()
end

---Moves the vehicles of the given places, with their units, by one unit towards the front or the rear. The ones which are there already stay.
---Returns whether any has moved.
---@param indices integer[] The places.
---@param step -1|1 -1 towards the front, 1 towards the rear.
---@return boolean
function Trainset:move(indices, step)
	local chosen = {}
	for i, index in ipairs(indices) do
		chosen[index] = true
	end
	local units = {}
	for i, unit in ipairs(self:getUnits()) do
		local entry = {vehicles = {}, chosen = false}
		for j = unit.first, unit.last do
			table.insert(entry.vehicles, self.vehicles[j])
			entry.chosen = entry.chosen or chosen[j] == true
		end
		units[i] = entry
	end
	local moved = false
	-- From the end they go to, so that each one goes past one which stays.
	for i = step < 0 and 2 or #units - 1, step < 0 and #units or 1, -step do
		if units[i].chosen and not units[i + step].chosen then
			units[i], units[i + step] = units[i + step], units[i]
			moved = true
		end
	end
	if moved then
		local vehicles = {}
		for i, unit in ipairs(units) do
			for j, vehicle in ipairs(unit.vehicles) do
				table.insert(vehicles, vehicle)
			end
		end
		self:arrange(vehicles)
	end
	return moved
end

---Removes the vehicles of the given places, with their units, and returns them, or `nil` if none would be left: a trainset has a vehicle at least.
---@param indices integer[] The places.
---@return TrainsetVehicle[]?
function Trainset:removeVehicles(indices)
	local gone = {}
	for i, index in ipairs(self:extendToUnits(indices)) do
		gone[index] = true
	end
	local kept, removed = {}, {}
	for i, vehicle in ipairs(self.vehicles) do
		table.insert(gone[i] and removed or kept, vehicle)
	end
	if #kept == 0 then
		return nil
	end
	if #removed > 0 then
		self:arrange(kept)
	end
	return removed
end

---Returns a new trainset of copies of the vehicles of the given places, with their units, in their order, with the header of this one. The ones
---next to each other there are coupled as if the ones between them had been removed. The last one keeps what it has been joined by, so that it is
---coupled so when the copy is put in a trainset (see `:insert()`), unless there is a driver, see `:fixLastCoupling()`.
---@param indices integer[] The places.
---@param withDrivers boolean Whether the drivers are copied too.
---@return Trainset
function Trainset:copyPart(indices, withDrivers)
	local copy = assert(Trainset.parse(self:render(), self.catalog))
	local places = self:extendToUnits(indices)
	if not withDrivers then
		for i, place in ipairs(copy:getDriven()) do
			copy.vehicles[place].driver = "nobody"
		end
	end
	if #places < #self.vehicles then
		local vehicles = {}
		for i, place in ipairs(places) do
			vehicles[i] = copy.vehicles[place]
		end
		copy.extras = {}
		copy:arrange(vehicles)
	end
	if #places > 0 and #copy:getDriven() == 0 then
		local joined = self:getJoined(places[#places])
		copy.vehicles[#places].coupling = tostring(Trainset.hasBit(joined, Trainset.PERMANENT) and joined - Trainset.PERMANENT or joined)
	end
	return copy
end

---Puts the vehicles of the given trainset after the given place of this one, or after the unit of the vehicle there; 0 for the front.
---If this trainset has a driver, the ones of the vehicles put in are left out, as there would be more of them. Returns the places of the vehicles
---put in, and the names of the ones whose driver has been left out. Their names are not checked, see `Trainset.getFreeName()`.
---@param other Trainset The other trainset, which must not be used after that.
---@param index integer The place.
---@return integer[], string[]
function Trainset:insert(other, index)
	for i, unit in ipairs(self:getUnits()) do
		if index >= unit.first and index < unit.last then
			index = unit.last
		end
	end
	local withoutDriver = {}
	if #self:getDriven() > 0 then
		for i, place in ipairs(other:getDriven()) do
			local vehicle = other.vehicles[place]
			vehicle.driver = "nobody"
			table.insert(withoutDriver, vehicle.name)
		end
	end
	local vehicles, places = {}, {}
	for i = 1, index do
		table.insert(vehicles, self.vehicles[i])
	end
	for i, vehicle in ipairs(other.vehicles) do
		table.insert(vehicles, vehicle)
		places[i] = #vehicles
	end
	for i = index + 1, #self.vehicles do
		table.insert(vehicles, self.vehicles[i])
	end
	self:arrange(vehicles, other)
	return places, withoutDriver
end

---Returns whether the vehicles of the given places can be turned: a vehicle standing apart from the one before it cannot, as its gap is written
---in the place of its direction.
---@param indices integer[] The places.
---@return boolean
function Trainset:canTurn(indices)
	for i, index in ipairs(indices) do
		local offset = tonumber(self.vehicles[index].offset)
		if offset ~= 0 and offset ~= -1 then
			return false
		end
	end
	return true
end

---Turns the vehicles of the places from `first` to `last`, which are whole units, as one: they are put in the opposite order, each one turned.
---A driver goes with the unit, but still looks the same way: in the other cab of a locomotive, or at the same end of a multiple unit, where another
---vehicle of it has come.
---@param first integer The first place.
---@param last integer The last one.
function Trainset:turnRange(first, last)
	-- Where the drivers will be, and whether each one looks to the front of the train.
	local looksAhead = {}
	for i, unit in ipairs(self:getUnits()) do
		for j = math.max(unit.first, first), math.min(unit.last, last) do
			local vehicle = self.vehicles[j]
			if Trainset.DRIVERS[vehicle.driver] then
				looksAhead[first + last - unit.last + j - unit.first] = (vehicle.driver == "headdriver") ~= Trainset.isTurned(vehicle)
				vehicle.driver = "nobody"
			end
		end
	end
	local vehicles = {}
	for i, vehicle in ipairs(self.vehicles) do
		vehicles[i] = i >= first and i <= last and self.vehicles[first + last - i] or vehicle
	end
	-- Turned before they are coupled, as other ends of them meet.
	for i = first, last do
		vehicles[i].offset = Trainset.isTurned(vehicles[i]) and "0" or "-1"
		if looksAhead[i] ~= nil then
			vehicles[i].driver = looksAhead[i] ~= Trainset.isTurned(vehicles[i]) and "headdriver" or "reardriver"
		end
	end
	self:arrange(vehicles)
	-- The ones which have stayed next to each other: the other ends may not have all of their coupling.
	self:setCouplings({first - 1, last}, function(coupling, index) return self:limitCoupling(index, coupling) end)
end

---Turns the vehicles of the given places where they stand, each unit as one, see `:turnRange()`. Returns whether it could be done, see `:canTurn()`.
---@param indices integer[] The places.
---@return boolean
function Trainset:turn(indices)
	local places = self:extendToUnits(indices)
	if not self:canTurn(places) then
		return false
	end
	local chosen = {}
	for i, place in ipairs(places) do
		chosen[place] = true
	end
	for i, unit in ipairs(self:getUnits()) do
		if chosen[unit.first] then
			self:turnRange(unit.first, unit.last)
		end
	end
	self:fixLastCoupling()
	return true
end

---Turns the part of the train from the first to the last of the given places, with their units, or the whole one for less than two: in the
---opposite order, each vehicle turned, see `:turnRange()`. Returns the places turned, or `nil` if it could not be done, see `:canTurn()`.
---@param indices integer[] The places, in their order.
---@return integer[]?
function Trainset:turnPart(indices)
	local ends = #indices > 1 and self:extendToUnits({indices[1], indices[#indices]}) or {1, #self.vehicles}
	local places = {}
	for i = ends[1], ends[#ends] do
		table.insert(places, i)
	end
	if not self:canTurn(places) then
		return nil
	end
	self:turnRange(ends[1], ends[#ends])
	self:fixLastCoupling()
	return places
end

---Sets the driver of the vehicle of the given place: in the cab at its front end, or at its rear end, as it is built, or none.
---@param index integer The place.
---@param driver "headdriver"|"reardriver"|"nobody" The driver.
function Trainset:setDriver(index, driver)
	self.vehicles[index].driver = driver
	self:fixLastCoupling()
end

---Sets the load of the given vehicle: none if there is nothing of it.
---@param vehicle TrainsetVehicle The vehicle.
---@param amount integer How much of it.
---@param loadType string Its type, e.g. `"coal"`.
function Trainset.setLoad(vehicle, amount, loadType)
	vehicle.load = tostring(amount)
	vehicle.loadType = amount ~= 0 and loadType or nil
end

---Sets the additional settings of the given vehicle, the ones after the dot of its coupling, e.g. `"BP.WH12"`: of its brakes, wheels and load.
---The dots around them are left out, as they are written with them.
---@param vehicle TrainsetVehicle The vehicle.
---@param parameters string The settings, or an empty text for none.
function Trainset.setParameters(vehicle, parameters)
	parameters = parameters:gsub("^%.+", ""):gsub("%.+$", "")
	vehicle.parameters = parameters ~= "" and parameters or nil
end

---Returns the given name of a vehicle if it is free, or else the first free one with a number after it, e.g. `"SM42-550_2"`
---(see `utils.getFreeName()`). The case of the letters does not matter, as in the simulator.
---@param name string The name.
---@param taken table<string, any> The names taken, in lower case, as the keys of a table.
---@return string
function Trainset.getFreeName(name, taken)
	return Utils.getFreeName(name, taken, true)
end

---Returns what is wrong with this trainset itself: no driver, if it needs one, or several of them, and vehicles which are not coupled; and,
---if the vehicles of the simulator are known, couplings the vehicles cannot have, loads they do not take, and textures
---which are not there.
---@param needsDriver boolean Whether it needs a driver, e.g. the one of a circulation which is not only of cars.
---@return Message[]
function Trainset:check(needsDriver)
	local problems = {}
	local driven = self:getDriven()
	if #driven == 0 and needsDriver then
		table.insert(problems, Message("trainset.noDriver"))
	elseif #driven > 1 then
		local names = {}
		for i, index in ipairs(driven) do
			names[i] = self.vehicles[index].name
		end
		table.insert(problems, Message("trainset.severalDrivers", {vehicles = table.concat(names, ", ")}))
	end
	for i = 1, #self.vehicles - 1 do
		if not self:isCoupled(i) then
			table.insert(problems, Message("trainset.notCoupled", {vehicle = self.vehicles[i].name, other = self.vehicles[i + 1].name}))
		else
			local coupling = Trainset.getCoupling(self.vehicles[i])
			if self:limitCoupling(i, coupling) ~= coupling then
				table.insert(problems, Message("trainset.couplingNotAllowed", {vehicle = self.vehicles[i].name, other = self.vehicles[i + 1].name, coupling = coupling,
					allowed = self:getAllowedCoupling(i)}))
			end
		end
	end
	self:checkLoads(problems)
	self:checkTextures(problems)
	return problems
end

---Adds to the given list the vehicles whose textures the simulator does not have, if its vehicles are known.
---@param problems Message[] The list.
function Trainset:checkTextures(problems)
	local names = {}
	for i, vehicle in ipairs(self.vehicles) do
		if self.catalog and self.catalog:hasTexture(vehicle) == false then
			table.insert(names, vehicle.name)
		end
	end
	if #names > 0 then
		table.insert(problems, Message("trainset.noTexture", {vehicles = table.concat(names, ", ")}))
	end
end

---Adds to the given list the loads the vehicles do not take, which the simulator leaves out, and the ones they have too much of, which it
---cuts, if its vehicles are known.
---@param problems Message[] The list.
function Trainset:checkLoads(problems)
	-- The loads not taken, in the order of the vehicles, with the names of these.
	local loads, notTaken, tooMuch = {}, {}, {}
	for i, vehicle in ipairs(self.vehicles) do
		local load = self.catalog and vehicle.loadType
		if self.catalog and load and self.catalog:takesLoad(vehicle, load) == false then
			if not notTaken[load] then
				notTaken[load] = {}
				table.insert(loads, load)
			end
			table.insert(notTaken[load], vehicle.name)
		elseif self.catalog and load and load:lower() ~= Trainset.PANTOGRAPHS and (tonumber(vehicle.load) or 0) > (self.catalog:getMaxLoad(vehicle) or math.huge) then
			table.insert(tooMuch, vehicle.name)
		end
	end
	for i, load in ipairs(loads) do
		table.insert(problems, Message("trainset.loadNotTaken", {load = load, vehicles = table.concat(notTaken[load], ", ")}))
	end
	if #tooMuch > 0 then
		table.insert(problems, Message("trainset.loadTooBig", {vehicles = table.concat(tooMuch, ", ")}))
	end
end

return Trainset
