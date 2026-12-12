local Class = require("lua.core.class")
local Tile = require("lua.core.Tile")
local Utils = require("lua.core.utils")

---A grid of tiles, which a schematic is made of: `Schematic` derives from it.
---The tiles are kept column by column (`tiles[x][y]`), both coordinates counted from 1. A side which derives from it provides
---`findSchematic()` and `getExitTile()`, through which the shared `Tile` code resolves the warps.
---@class TileGrid : Class
---@overload fun(shortcut: string?): TileGrid
local TileGrid = Class:derive("TileGrid")

---Creates a new grid of the default size, with no tiles yet (see `:fill()` and `:deserialize()`).
---@param shortcut string? The shortcut of the schematic.
function TileGrid:new(shortcut)
	self.name = ""
	self.shortcut = shortcut
	self.w, self.h = 25, 10
	---The length of the line drawn on this schematic in kilometers, if it is given, e.g. for a line schematic with fewer block sections drawn
	---than there are: the server measures the ways through the schematic by it instead of by the semaphores drawn.
	---@type number?
	self.length = nil
	---@type Tile[][]
	self.tiles = {}
end

---Fills this grid with empty tiles, replacing the ones it has.
function TileGrid:fill()
	self.tiles = {}
	for x = 1, self.w do
		self.tiles[x] = {}
		for y = 1, self.h do
			-- A tile takes the `Schematic` it is on, so that the code of each side reaches the fields of its own schematic through it
			-- (e.g. `tile.schematic.index` on the server). LuaLS does not take a `TileGrid` for a `Schematic`, which derives from it,
			-- hence the cast; it holds, as only `Schematic` creates its tiles. It only tells LuaLS the type and changes nothing when it runs.
			self.tiles[x][y] = Tile(self --[[@as Schematic]], x, y)
		end
	end
end

---Returns whether the given coordinates lie within this grid.
---@param x integer The X coordinate.
---@param y integer The Y coordinate.
---@return boolean
function TileGrid:isTileInBounds(x, y)
	return Utils.isPointInsideBox(x, y, 1, 1, self.w - 1, self.h - 1)
end

---Returns a tile from this grid based on coordinates, or `nil` if no tile lies at that location.
---@param x integer X coordinate of the tile.
---@param y integer Y coordinate of the tile.
---@return Tile?
function TileGrid:getTile(x, y)
	return self.tiles[x] and self.tiles[x][y]
end

---Returns a tile from this grid based on coordinates, or throws an error if no tile lies at that location.
---@param x integer X coordinate of the tile.
---@param y integer Y coordinate of the tile.
---@return Tile
function TileGrid:assertGetTile(x, y)
	-- Only the tile: `assert()` returns its message too, which would go on as another argument, e.g. `list:insert(grid:assertGetTile(x, y))`.
	local tile = assert(self:getTile(x, y), string.format("There is no tile at %s(%s, %s)", self.shortcut, x, y))
	return tile
end

---Calls the given function for each tile of this grid, column by column, from the left, each one from the top,
---with the coordinates of the tile in the grid, which its own `x` and `y` may not match for a moment, e.g. while the editor moves tiles.
---@param f fun(tile: Tile, x: integer, y: integer) The function.
function TileGrid:forEachTile(f)
	for x = 1, self.w do
		for y = 1, self.h do
			f(self.tiles[x][y], x, y)
		end
	end
end

---Returns the first tile of this grid, in the order of `:forEachTile()`, for which the given function returns `true`, or `nil` if there is none.
---@param predicate fun(tile: Tile): boolean The function.
---@return Tile?
function TileGrid:findTile(predicate)
	for x = 1, self.w do
		for y = 1, self.h do
			local tile = self.tiles[x][y]
			if predicate(tile) then
				return tile
			end
		end
	end
end

---Returns another schematic of the same project, or `nil` if there is none with that shortcut.
---The shared `Tile` code resolves warps through this function. Each side provides it.
---@param shortcut string The schematic shortcut.
---@return TileGrid?
function TileGrid:findSchematic(shortcut)
	error(string.format("%s does not provide findSchematic()", self.type))
end

---Returns the exit point tile with the given ID on this schematic, or `nil` if there is none.
---The shared `Tile` code resolves warps through this function. Each side provides it.
---@param exitID string The exit point ID.
---@return Tile?
function TileGrid:getExitTile(exitID)
	error(string.format("%s does not provide getExitTile()", self.type))
end

---Serializes this grid to be saved to a file: its name, shortcut, length if given, size and tiles, keyed by `"x,y"`.
---@return table
function TileGrid:serialize()
	local t = {
		name = self.name,
		shortcut = self.shortcut,
		length = self.length,
		w = self.w,
		h = self.h,
		tiles = {}
	}
	self:forEachTile(function(tile, x, y)
		t.tiles[tostring(x) .. "," .. tostring(y)] = tile:serialize()
	end)
	return t
end

---Restores this grid from the data saved to a file (see `:serialize()`): its name, length, size and tiles, replacing the ones it has.
---The shortcut is not read: it names the schematic, which the server keeps under it, so a side which can change it (the editor) reads it itself.
---@param t table The saved data.
function TileGrid:deserialize(t)
	self.name = t.name
	self.length = t.length
	self.w, self.h = t.w, t.h
	self.tiles = {}
	for x = 1, self.w do
		self.tiles[x] = {}
		for y = 1, self.h do
			-- See `:fill()` for the cast.
			local tile = Tile(self --[[@as Schematic]], x, y)
			tile:deserialize(t.tiles[tostring(x) .. "," .. tostring(y)])
			self.tiles[x][y] = tile
		end
	end
end

return TileGrid
