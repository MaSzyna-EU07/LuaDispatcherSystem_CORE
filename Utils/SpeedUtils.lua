local Speed = require("lua.core.Enums.Speed")
local Utils = require("lua.core.utils")

---Helpers for the speeds of the signals, see `Speed`, and the images the semaphores show for them.
local SpeedUtils = {}

---Returns whether the given speed is the code of a signal (see `Speed`), e.g. a stop, Ms2 or Sz, rather than a real speed: the real ones
---are at least 10 km/h.
---@param speed number The speed.
---@return boolean
function SpeedUtils.isSignalCode(speed)
	return speed < 10
end

---Returns the value matching the highest number key of table `t` below or equal to the specified value `n`.
---@param t table The table to be searched.
---@param n number The key value threshold.
---@return any?
function SpeedUtils.getPastValue(t, n)
	local key = -math.huge
	for k, v in pairs(t) do
		if type(k) == "number" and k <= n and k > key then
			key = k
		end
	end
	return t[key]
end

---Returns the value matching the lowest number key of table `t` above or equal to the specified value `n`.
---@param t table The table to be searched.
---@param n number The key value threshold.
---@return any?
function SpeedUtils.getFutureValue(t, n)
	local key = math.huge
	for k, v in pairs(t) do
		if type(k) == "number" and k >= n and k < key then
			key = k
		end
	end
	return t[key]
end

---@type table<integer, string|table<integer, string|string[]>>
local signalImages = {
	[-1] = {[0]={"uszk","ciemny"}},
	[0] = "s1",
	[40] = {[-1]="s10",[0]="s13",[40]="s12",[100]="s11",[math.huge]="s10"},
	[60] = {[-1]="s10a",[0]="s13a",[40]="s12a",[100]="s11a",[math.huge]="s10a"},
	[100] = {[-1]="s6",[0]="s9",[40]="s8",[100]="s7",[math.huge]="s6"},
	[math.huge] = {[-1]={"s2","os2"},[0]={"s5","os1"},[40]={"s4","os4"},[100]={"s3","os3"},[math.huge]={"s2","os2"}},
	[5] = "ms1",
	[6] = "ms2",
	[7] = {[0]={"sz1","sz"}},
	[8] = "s1a"
}

---@type table<integer, string|table<integer, string|string[]>>
local shapeSignalImages = {
	[-1] = "sr1",
	[0] = "sr1",
	[40] = "sr3",
	[math.huge] = "sr2",
	[5] = "ms1",
	[6] = "ms2",
	[7] = "sz1",
	[8] = "s1a"
}

---Returns the image or a list of possible images on the semaphore for the specified conditions.
---@param speed integer The speed on this semaphore.
---@param nextSpeed integer? The speed on the next semaphore. Can only be omitted in specific cases.
---@param shape boolean? If `true`, the image will be evaluated for a shape signal.
---@return string|string[]
function SpeedUtils.getSignalImage(speed, nextSpeed, shape)
	local first = SpeedUtils.getPastValue(shape and shapeSignalImages or signalImages, speed)
	if type(first) == "string" then return first end
	return (nextSpeed and not SpeedUtils.isSignalCode(nextSpeed)) and SpeedUtils.getPastValue(first, nextSpeed) or (first[nextSpeed] or first[0])
end

---The lists of `SpeedUtils.getProceedImages()`, made once, keyed by `"shunting"`, `"light"` and `"shape"`.
---@type table<string, string[]>
local proceedImages = {}

---Returns the names of the images which let a train or a shunting move go past a semaphore of the given kind (see `SpeedUtils.getSignalImage()`),
---in alphabetical order: a shunting signal (Tm) shows only Ms2, a light or a shape semaphore any of its images but the stop signals and
---the dimmed one, Ms2 and Sz included. The events of the scenery for a semaphore are named after them, e.g. `wwo_tm21_ms2`: a semaphore without
---any of them cannot let a train go, e.g. as its ID is wrong. The same list is returned each time: it must not be changed.
---@param shunting boolean Whether the semaphore is a shunting signal (`SemaphoreType.TM`).
---@param shape boolean? Whether it is a shape semaphore.
---@return string[]
function SpeedUtils.getProceedImages(shunting, shape)
	local kind = shunting and "shunting" or shape and "shape" or "light"
	if proceedImages[kind] then
		return proceedImages[kind]
	end
	local names = {}
	local function collect(value)
		if type(value) == "string" then
			names[value] = true
		else
			for k, v in pairs(value) do
				collect(v)
			end
		end
	end
	if shunting then
		names.ms2 = true
	else
		for speed, value in pairs(shape and shapeSignalImages or signalImages) do
			-- Not the stop signals, nor the dimmed semaphore.
			if speed ~= Speed.DIM and speed ~= Speed.STOP and speed ~= Speed.MS1 and speed ~= Speed.S1A then
				collect(value)
			end
		end
	end
	local list = {}
	for name, _ in pairs(names) do
		table.insert(list, name)
	end
	table.sort(list)
	proceedImages[kind] = list
	return list
end

local signalImagesRepeater = {[0]="sp1",[math.huge]="sp2",[40]="sp4",[100]="sp3"}

---Returns the image on a repeater of the semaphore for the given speed on the semaphore.
---@param speed integer? The speed on the semaphore.
---@return string
function SpeedUtils.getRepeaterImage(speed)
	return (speed and not SpeedUtils.isSignalCode(speed)) and SpeedUtils.getPastValue(signalImagesRepeater, speed) or signalImagesRepeater[0]
end

---Returns the next highest speed threshold lower than the specified one.
---If there is no lower speed threshold than the stop(ish) speed, returns `0`.
---@param speed integer The speed to be lowered.
---@return integer
function SpeedUtils.stepDown(speed)
	local speeds = Utils.tableGetSortedKeys(signalImages)
	for i = #speeds, 1, -1 do
		if speeds[i] < speed then
			return SpeedUtils.isSignalCode(speeds[i]) and 0 or speeds[i]
		end
	end
	return 0
end

return SpeedUtils
