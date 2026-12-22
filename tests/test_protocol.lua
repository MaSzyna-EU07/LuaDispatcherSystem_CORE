-- The shared protocol (CORE `Protocol.lua`): each value of the log file and of the commands read back the same as it was written,
-- and the old versions of the log file still read.
local T = dofile("lua/core/tests/helper.lua")
local Time = require("lua.core.Time")
local Speed = require("lua.core.Enums.Speed")
local PathMode = require("lua.core.Enums.PathMode")
local BlockadeDirection = require("lua.core.Enums.BlockadeDirection")
local NotificationColor = require("lua.core.Enums.NotificationColor")
local SemaphoreType = require("lua.core.Enums.SemaphoreType")
local Protocol = require("lua.core.Protocol")
local Tile = require("lua.core.Tile")

local V51, V52, V53 = {5, 1, 0, 0xFF}, {5, 2, 0, 0xFF}, {5, 3, 0, 0xFF}

T.test("versions: the same major version up to the current minor one can be read", function()
	assert(Protocol.canRead(Protocol.VERSION) and Protocol.canRead(V51) and Protocol.canRead({5, 0, 0, 0xFF}))
	assert(not Protocol.canRead({5, Protocol.VERSION[2] + 1, 0, 0xFF}) and not Protocol.canRead({6, 0, 0, 0xFF}) and not Protocol.canRead({4, 9, 0, 0xFF}))
	assert(Protocol.isOlderThan(V51, 5, 2) and not Protocol.isOlderThan(V52, 5, 2) and Protocol.isOlderThan({4, 9}, 5, 0))
end)

T.test("integers are written the highest byte first", function()
	local b = Protocol.intToBytes(0x0102, 2)
	assert(b[1] == 0x01 and b[2] == 0x02 and #b == 2)
	b = Protocol.intToBytes(0x0193A8, 3)
	assert(b[1] == 0x01 and b[2] == 0x93 and b[3] == 0xA8)
end)

T.test("times", function()
	for _, t in ipairs({Time.hm(10, 30), Time.dhms(1, 0, 0, 0), Time.hms(0, 0, 0)}) do
		assert(Protocol.decodeTime(Protocol.encodeTime(t)) == t, tostring(t))
	end
	assert(Protocol.encodeTime(Time.hms(0, 0, 5.9)) == 5, "fractions are dropped")
	assert(Protocol.encodeTime(nil) == Protocol.NO_TIME and Protocol.decodeTime(Protocol.NO_TIME) == nil)
	local n, outOfRange = Protocol.encodeTime(Time.dhms(-1, 0, 0, 0))
	assert(n == Protocol.NO_TIME and outOfRange)
end)

T.test("speeds", function()
	for _, speed in ipairs({0, Speed.MS1, Speed.MS2, 40, 250, math.huge, Speed.DIM}) do
		for _, isNext in ipairs({false, true}) do
			assert(Protocol.decodeSpeed(Protocol.encodeSpeed(speed), isNext, V53) == speed, tostring(speed))
		end
	end
	assert(Protocol.encodeSpeed(math.huge) == 0xFE and Protocol.encodeSpeed(Speed.DIM) == 0xFD and Protocol.encodeSpeed(nil) == 0xFF)
	assert(Protocol.decodeSpeed(0xFF, true, V53) == nil, "none")
	assert(not pcall(Protocol.encodeSpeed, 300), "out of range")
	-- Before 5.3: Vmax was 0x01 as the speed and 0xFF as the next speed, and 0xFF was also the dimmed speed.
	assert(Protocol.decodeSpeed(0x01, false, V52) == math.huge and Protocol.decodeSpeed(0xFF, true, V52) == math.huge)
	assert(Protocol.decodeSpeed(0xFF, false, V52) == Speed.DIM and Protocol.decodeSpeed(40, false, V52) == 40)
end)

T.test("track and switch states", function()
	for _, occupied in ipairs({false, true}) do
		for _, reserved in ipairs({false, true}) do
			local o, r = Protocol.decodeTrackState(Protocol.encodeTrackState(occupied, reserved))
			assert(o == occupied and r == reserved)
			-- The same two flags for a switch: its position and whether it is forced.
			local state, forced = Protocol.decodeSwitchState(Protocol.encodeSwitchState(occupied, reserved), V53)
			assert(state == occupied and forced == reserved)
		end
	end
	local state, forced = Protocol.decodeSwitchState(Protocol.encodeSwitchState(true, true), V51)
	assert(state == false and forced == true, "before 5.2 the bit was set for the \"-\" position")
end)

T.test("every image is read back as one which looks the same", function()
	for name, byte in pairs(Protocol.IMAGES) do
		local readName = assert(Protocol.IMAGE_NAMES[byte], name)
		assert(Protocol.IMAGES[readName] == byte, name)
	end
	for byte, name in pairs(Protocol.IMAGE_NAMES) do
		assert(Protocol.IMAGES[name] == byte, name)
	end
end)

T.test("optional values", function()
	assert(Protocol.decodeOptionalByte(Protocol.encodeOptionalByte(nil)) == nil and Protocol.decodeOptionalByte(Protocol.encodeOptionalByte(100)) == 100)
	assert(Protocol.encodeOptionalByte(300) == 255)
	assert(Protocol.decodeOptionalText(Protocol.encodeOptionalText(nil)) == nil and Protocol.decodeOptionalText(Protocol.encodeOptionalText("1")) == "1")
end)

T.test("the signs of a semaphore are encoded in one byte and decoded back", function()
	-- W26: off, the suburban tracks, the long-distance ones.
	local w26Values = {{value = nil}, {value = true}, {value = false}}
	for _, w24 in ipairs({false, true}) do
		for _, w26 in ipairs(w26Values) do
			local byte = Protocol.encodeSemaphoreSigns(w24, w26.value)
			local decoded24, decoded26 = Protocol.decodeSemaphoreSigns(byte)
			assert(decoded24 == w24 and decoded26 == w26.value, string.format("%s %s: %s", tostring(w24), tostring(w26.value), byte))
		end
	end
	assert(Protocol.encodeSemaphoreSigns(false, nil) == 0 and Protocol.encodeSemaphoreSigns(true, nil) == 1)
	assert(Protocol.encodeSemaphoreSigns(false, true) == 2 and Protocol.encodeSemaphoreSigns(false, false) == 4)
end)

T.test("the opcodes are all different", function()
	local seen = {}
	for name, op in pairs(Protocol.Op) do
		assert(not seen[op], name .. " and " .. tostring(seen[op]))
		seen[op] = name
	end
end)

T.test("notification colors", function()
	for name, color in pairs(NotificationColor) do
		assert(Protocol.decodeNotificationColor(Protocol.encodeNotificationColor(color)) == color, name)
	end
	assert(Protocol.encodeNotificationColor(NotificationColor.GREEN) == 1 and Protocol.decodeNotificationColor(9) == nil)
end)

T.test("command tokens", function()
	local C = Protocol.Command
	for _, speed in ipairs({0, 40, math.huge}) do
		assert(C.decodeSpeed(C.encodeSpeed(speed)) == speed and C.decodeNext(C.encodeNext(speed)) == speed, tostring(speed))
	end
	assert(C.encodeSpeed(math.huge) == "1" and C.decodeSpeed("x") == nil)
	for _, id in ipairs({"MMz_A", "442"}) do
		assert(C.decodeNext(C.encodeNext(id)) == id, id)
	end
	assert(C.encodeNext("442") == ":442" and C.decodeNext("442") == 442 and C.decodeNext("MMz_A") == "MMz_A", "the prefix is needed only for numeric IDs")
	for _, state in ipairs({true, false}) do
		assert(C.decodeSwitchState(C.encodeSwitchState(state)) == state)
	end
	for _, mode in pairs(PathMode) do
		assert(C.decodePathMode(C.encodePathMode(mode)) == mode)
	end
	for _, direction in pairs(BlockadeDirection) do
		assert(C.decodeBlockadeDirection(C.encodeBlockadeDirection(direction)) == direction)
	end
	assert(C.encodeBlockadeDirection(nil) == "x" and C.decodeSwitchState("?") == nil and C.decodePathMode("?") == nil and C.decodeBlockadeDirection("?") == nil)
end)

T.test("the commands of a tile are built with the tokens", function()
	local sent = {}
	_Com = {sendCommand = function(_, command) table.insert(sent, command) end}
	local tile = Tile({}, 1, 1)
	tile.semaphoreID, tile.switchID, tile.blockadeID = "A", "Z", "B"
	tile:sendSemaphoreState(math.huge, "442")
	tile:sendSemaphoreState(40, math.huge, "w24")
	tile:sendSemaphoreStop()
	tile:sendSwitchState(true, "ab")
	tile:sendBlockadeDirection(BlockadeDirection.BACKWARD)
	local expected = {"s A 1 :442", "s A 40 1 w24", "s A 0", "j Zab +", "b B n"}
	for i, command in ipairs(expected) do
		assert(sent[i] == command, tostring(sent[i]) .. " ~= " .. command)
	end
end)

T.test("the vehicles of a consist are encoded in their order, with the ones turned the other way marked", function()
	local vehicles = {{id = 3, reversed = false}, {id = 5, reversed = true}, {id = 7, reversed = false}}
	assert(Protocol.encodeConsist(vehicles) == "3,-5,7")
	local decoded = Protocol.decodeConsist("3,-5,7")
	assert(#decoded == 3 and decoded[2].id == 5 and decoded[2].reversed and not decoded[1].reversed)
	assert(Protocol.encodeConsist({}) == "" and #Protocol.decodeConsist("") == 0)
end)

T.test("the trains waiting to go onto a blockade are read back in their order, with what is not known left empty", function()
	local LineWaitReason = require("lua.core.Enums.LineWaitReason")
	local entries = {
		{timetableID = "ROJ1", direction = BlockadeDirection.FORWARD, ready = true, since = Time.hm(9, 50), reason = LineWaitReason.TURN, by = "IC2"},
		{timetableID = "TME3", direction = BlockadeDirection.BACKWARD, ready = false, since = Time.hm(9, 40), reason = LineWaitReason.NO_ROOM_AHEAD, by = "Station, East; 2"},
		{timetableID = "R5", direction = BlockadeDirection.FORWARD, ready = true},
	}
	local text = Protocol.encodeLineQueue(entries)
	assert(text == "ROJ1,0,1,35400,0,IC2;TME3,1,0,34800,6,Station East 2;R5,0,1," .. Protocol.NO_TIME .. ",,", text)
	local decoded = Protocol.decodeLineQueue(text)
	assert(#decoded == 3 and decoded[1].timetableID == "ROJ1" and decoded[1].ready and decoded[1].since == Time.hm(9, 50) and decoded[1].by == "IC2")
	assert(decoded[2].direction == BlockadeDirection.BACKWARD and not decoded[2].ready and decoded[2].reason == LineWaitReason.NO_ROOM_AHEAD)
	assert(decoded[3].since == nil and decoded[3].reason == nil and decoded[3].by == nil)
	assert(Protocol.encodeLineQueue({}) == "" and #Protocol.decodeLineQueue("") == 0)
end)

T.test("an enum value which may be missing, as the reason of a train status, is read back, and none stays none", function()
	local TrainWaitReason = require("lua.core.Enums.TrainWaitReason")
	for name, value in pairs(TrainWaitReason) do
		assert(Protocol.decodeOptionalEnum(Protocol.encodeOptionalEnum(value)) == value, name)
	end
	assert(Protocol.encodeOptionalEnum(nil) == 0xFF and Protocol.decodeOptionalEnum(0xFF) == nil)
end)

T.test("flags and enum values are read back, an unknown enum byte is none, and no object has the ID 0", function()
	assert(Protocol.encodeFlag(true) == 1 and Protocol.encodeFlag(false) == 0 and Protocol.encodeFlag(nil) == 0)
	assert(Protocol.decodeFlag(1) == true and Protocol.decodeFlag(0) == false)
	for i, enum in ipairs({BlockadeDirection, SemaphoreType}) do
		for name, value in pairs(enum) do
			assert(Protocol.decodeEnum(enum, Protocol.encodeEnum(enum, value)) == value, name)
		end
	end
	assert(Protocol.decodeEnum(BlockadeDirection, 7) == nil)
	assert(not pcall(Protocol.encodeEnum, SemaphoreType, 7), "not a value of the enum")
	assert(Protocol.NO_ID[1] == 0 and Protocol.NO_ID[2] == 0)
end)

T.test("a station track is written after a tab, with no word for a track, and read back, while another name is no station track", function()
	assert(Protocol.encodeStationTrack("Warszawa Rembertów", "4") == "Warszawa Rembertów\t4")
	assert(Protocol.encodeStationTrack("Sulejówek", nil) == "Sulejówek")
	local station, track = Protocol.decodeStationTrack("Warszawa Rembertów\t4")
	assert(station == "Warszawa Rembertów" and track == "4")
	assert(Protocol.decodeStationTrack("Rem-Sul") == nil and Protocol.decodeStationTrack("Sulejówek") == nil)
	assert(Protocol.decodeStationTrack("Warszawa Rembertów, tor 4") == nil, "the old form, in a file of this version")
end)

T.test("before protocol 5.21, a station track was written with the Polish word for a track", function()
	local station, track = Protocol.decodeStationTrack("Warszawa Rembertów, tor 4", {5, 20, 0, 0xFF})
	assert(station == "Warszawa Rembertów" and track == "4")
	assert(Protocol.decodeStationTrack("Warszawa Rembertów\t4", {5, 20, 0, 0xFF}) == nil)
end)

T.test("each message has its parameters, with names of their own and types which can be read, and each kind of objects its opcode", function()
	for name, op in pairs(Protocol.Op) do
		local params = assert(Protocol.MESSAGES[op], name .. " has no parameters")
		local names = {}
		for i, param in ipairs(params) do
			assert(not names[param.name], name .. " has two parameters named " .. param.name)
			names[param.name] = true
			assert(param.type == "text" or Protocol.SIZES[param.type], name .. ": unknown type " .. tostring(param.type))
			assert((param.type == "id") == (Protocol.INIT_OPS[param.kind] ~= nil), name .. ": wrong kind " .. tostring(param.kind))
		end
		assert((name:sub(1, 5) == "INIT_") == (Protocol.INIT_KINDS[op] ~= nil), name .. " registers no object")
	end
	for kind, op in pairs(Protocol.INIT_OPS) do
		assert(Protocol.INIT_KINDS[op] == kind and Protocol.MESSAGES[op][1].type == "text", kind)
	end
end)

T.finish()
