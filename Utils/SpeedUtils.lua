---Helpers for the speeds of the signals, see `Speed`.
local SpeedUtils = {}

---Returns whether the given speed is the code of a signal (see `Speed`), e.g. a stop, Ms2 or Sz, rather than a real speed: the real ones
---are at least 10 km/h.
---@param speed number The speed.
---@return boolean
function SpeedUtils.isSignalCode(speed)
	return speed < 10
end

return SpeedUtils
