---Brings project data saved by older versions of the client up to date.
---Used by the client when loading a project and by the server when loading an exported one.
local ProjectMigration = {}

---The project format version written by the client.
ProjectMigration.VERSION = 6

---Updates the project data in place. Must be called once per loaded data, as the changes are not idempotent.
---
---Version 6: switch states are named like the switch events in the simulator, so `"+"` is the straight position instead of the diverging one.
---The speed limits of both positions are swapped, so that each one stays assigned to the same physical position.
---
---Projects older than version 5 store their stations in a list. They keep their version number, as the client tells them apart by it.
---@param t table The project data, as saved by `Project:serialize()`.
function ProjectMigration.migrate(t)
    local version = t.version or 0
    if version < 6 then
        for _, station in pairs(t.stations) do
            for _, tile in pairs(station.tiles or {}) do
                -- Only switch tiles use these speeds, so the others can be swapped as well.
                tile.maxSpeedPlus, tile.maxSpeedMinus = tile.maxSpeedMinus, tile.maxSpeedPlus
            end
        end
        if version == 5 then
            t.version = 6
        end
    end
end

return ProjectMigration
