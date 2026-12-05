-- The tile of CORE (`Tile.lua`): what is saved in the project file and read back from it.
local T = dofile("lua/core/tests/helper.lua")
local TileGrid = require("lua.core.TileGrid")

T.test("an exit point leading to suburban tracks is saved as such, and the others without the parameter", function()
	local grid = TileGrid("G")
	grid.w, grid.h = 2, 1
	grid:fill()
	local tile = grid:assertGetTile(1, 1)
	tile:deserialize({id = "arrow3", trackID = "A", warpID = "W", warp = "X", warpTargetID = "E", warpSuburban = true})
	assert(tile.warpSuburban == true)
	local data = tile:serialize()
	assert(data and data.warpSuburban == true and data.warpID == "W", "saved")
	local other = grid:assertGetTile(2, 1)
	other:deserialize({id = "arrow3", trackID = "A", warpID = "W"})
	assert(other.warpSuburban == false and other:serialize().warpSuburban == nil, "not saved when not set")
end)

T.finish()
