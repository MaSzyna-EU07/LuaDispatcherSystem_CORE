-- Shared setup for the tests of CORE, which run in both repositories (see `Testing/Runner.lua`), from the repository root.
-- Only the globals the shared code needs are set, as each side would set them (see "What the host has to provide" in README.md).
package.path = "./?.lua;" .. package.path

_Utils = require("lua.core.utils")
_Time = require("lua.core.Utils.TimeUtils")
_Dir = require("lua.core.Utils.DirUtils")
_Log = {write = function() end, writeError = function() end}
_TileDB = require("lua.core.TileDatabase")()
-- A fixed seed, so that the tests give the same results each time.
_Random = require("lua.core.Random")(1)

return require("lua.core.Testing.Test")
