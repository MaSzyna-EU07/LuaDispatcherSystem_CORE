-- The grid of tiles of CORE (`TileGrid.lua`), which the schematics of the server and of the client derive from.
local T = dofile("lua/core/tests/helper.lua")
local TileGrid = require("lua.core.TileGrid")

T.test("a filled grid has an empty tile at each place, which knows its place, and none outside", function()
	local grid = TileGrid("G")
	grid.w, grid.h = 3, 2
	grid:fill()
	for x = 1, 3 do
		for y = 1, 2 do
			local tile = grid:getTile(x, y)
			assert(tile and tile.x == x and tile.y == y and tile.schematic == grid)
		end
	end
	assert(grid:getTile(0, 1) == nil and grid:getTile(4, 1) == nil and grid:getTile(1, 3) == nil)
	assert(grid:isTileInBounds(1, 1) and grid:isTileInBounds(3, 2) and not grid:isTileInBounds(0, 1) and not grid:isTileInBounds(4, 2) and not grid:isTileInBounds(1, 3))
	assert(select("#", grid:assertGetTile(1, 1)) == 1, "only the tile is returned")
	local ok, err = pcall(grid.assertGetTile, grid, 4, 1)
	assert(not ok and tostring(err):find("There is no tile at G(4, 1)", 1, true), tostring(err))
end)

T.test("the tiles are gone through column by column, each one from the top, and the first one matching is found", function()
	local grid = TileGrid("G")
	grid.w, grid.h = 2, 2
	grid:fill()
	local order = {}
	grid:forEachTile(function(tile, x, y)
		assert(tile == grid.tiles[x][y])
		table.insert(order, x .. "," .. y)
	end)
	assert(table.concat(order, " ") == "1,1 1,2 2,1 2,2", table.concat(order, " "))
	grid.tiles[2][1].trackID, grid.tiles[2][2].trackID = "A", "A"
	assert(grid:findTile(function(tile) return tile.trackID == "A" end) == grid.tiles[2][1])
	assert(grid:findTile(function(tile) return tile.trackID == "B" end) == nil)
end)

T.test("a grid is saved and restored with its tiles, and restoring does not change its shortcut", function()
	local grid = TileGrid("G")
	grid.name, grid.w, grid.h = "Grid", 2, 1
	grid:fill()
	grid.tiles[2][1].id, grid.tiles[2][1].trackID = "track-", "A"
	local data = grid:serialize()
	assert(data.name == "Grid" and data.shortcut == "G" and data.w == 2 and data.h == 1 and data.tiles["2,1"].trackID == "A")
	local restored = TileGrid("H")
	restored:deserialize(data)
	assert(restored.shortcut == "H" and restored.name == "Grid" and restored.w == 2 and restored.h == 1)
	local tile = restored:getTile(2, 1)
	assert(tile and tile.id == "track-" and tile.trackID == "A" and tile.schematic == restored and tile.x == 2)
end)

T.test("the length of the line drawn on a grid is saved and restored only if it is given", function()
	local grid = TileGrid("G")
	grid.w, grid.h = 1, 1
	grid:fill()
	assert(grid:serialize().length == nil, "no length")
	grid.length = 4.5
	local restored = TileGrid("G")
	restored:deserialize(grid:serialize())
	assert(restored.length == 4.5)
	restored:deserialize({w = 1, h = 1, tiles = {}})
	assert(restored.length == nil, "a length from before is not kept")
end)

T.test("the warps need a side which provides findSchematic() and getExitTile()", function()
	local grid = TileGrid("G")
	assert(not pcall(grid.findSchematic, grid, "X") and not pcall(grid.getExitTile, grid, "E"))
	local Side = TileGrid:derive("Side")
	function Side:findSchematic(shortcut) return shortcut == "G" and self or nil end
	local side = Side("G")
	assert(side:findSchematic("G") == side and side:findSchematic("X") == nil)
end)

T.finish()
