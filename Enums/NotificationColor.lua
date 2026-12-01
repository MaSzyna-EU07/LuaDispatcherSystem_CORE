---The colors of the notifications shown in the client, as RGB. The server sends them by their bytes, see `Protocol.encodeNotificationColor()`.
---@enum NotificationColor
local NotificationColor = {
	GREEN = {0.15, 0.6, 0.05},
	RED = {0.9, 0.1, 0},
	GRAY = {0.4, 0.4, 0.4},
	ORANGE = {0.9, 0.5, 0}
}
return NotificationColor
