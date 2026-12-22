local Time = require("lua.core.Time")
local Speed = require("lua.core.Enums.Speed")
local PathMode = require("lua.core.Enums.PathMode")
local BlockadeDirection = require("lua.core.Enums.BlockadeDirection")
local NotificationColor = require("lua.core.Enums.NotificationColor")

---The protocols between the server and the client.
---
---The server writes what happens in the simulation to its log file (`.dsl`) in a binary protocol, and the client reads it.
---A log file starts with `Protocol.HEADER` and the four bytes of `Protocol.VERSION`. Then the messages follow, each one
---being an opcode (`Protocol.Op`) and its parameters (`Protocol.MESSAGES`). The messages do not carry their length, so both sides must agree on
---the parameters of each opcode exactly. Integers are big-endian. Object IDs take 2 bytes, and 0 means no object.
---Texts end with a `0x00` byte. Times take 3 bytes (see `Protocol.encodeTime()`).
---
---Since protocol 5.4, the log file also holds what the server has got from the simulator (the inputs), so that a session
---can be replayed outside the simulator: the events which have called the server (`SIM_EVENT`), what the server has asked
---the simulator (`SIM_VEHICLE_NAME`, `SIM_MEMCELL_VALUE`, `SIM_EVENT_EXISTS`, each written when the answer changes), the commands
---(`CLIENT_COMMAND`) and the random seed (`SET_RANDOM_SEED`). What the server has told the simulator (`DISPATCH_SIM_EVENT`, `SEND_VEHICLE_COMMAND`, `UPDATE_SIM_MEMCELL`,
---`SPAWN_TRAINSET`) is written too. An event created by the code of the scenery, not of the server, is marked as such (`fromScenery`),
---as is that code going on after it has started the server (`SCENERY_SCRIPT_RESUMED`): what happens there is not the work of the server.
---Since protocol 5.5, the end of handling each event is written too (`SIM_EVENT_END`): an event can be called while another one is handled,
---e.g. the events of the tracks when the server spawns a trainset, so the events nest.
---Since protocol 5.6, the project file is written each time the server loads it (`SIM_PROJECT_FILE`), as it can be changed and loaded again
---during a session, and it lives on after it.
---Since protocol 5.7, the callbacks the code of the scenery has set (see `setCallback` in `lua/main.lua`) are written as the code of the scenery
---(`SCENERY_CALLBACK` to `SCENERY_CALLBACK_END`), as they run while the server handles an event, and so are the files the server writes
---for the simulator to read, e.g. the timetables (`WRITE_SIM_FILE`).
---Since protocol 5.8, the signs a semaphore shows besides its image, W24 and W26, are written (`SET_SEMAPHORE_SIGNS`) when they change.
---Since protocol 5.9, the name of a vehicle in the scenery, e.g. `754_028-9'17`, is written when the simulator first gives it (`SIM_VEHICLE_SCENERY_NAME`),
---so that the client can show it instead of the ID of the vehicle. Only a simulator with `dynobj_getname` gives it.
---Since protocol 5.10, a timetable given to a vehicle as text, without a file, is written (`SEND_VEHICLE_TIMETABLE`): a simulator with
---`dynobj_settimetable` takes it so, in place of the file (`WRITE_SIM_FILE`) and the command `Timetable` (`SEND_VEHICLE_COMMAND`).
---Since protocol 5.11, a simulator which tells the couplers of the vehicles, their lengths and their kinds of drive gives the server
---the consists of the trains: the length and the kind of drive of each vehicle are written once (`SIM_VEHICLE_DATA`), what stands
---at each end of a vehicle and what the coupling joins when it changes (`SIM_VEHICLE_COUPLER`), and the vehicles of each train
---in their order, with its length, when they change (`SET_TRAIN_CONSIST`).
---Since protocol 5.12, the driver's cabs of each vehicle and the cab its driver sits in are written when they change (`SIM_VEHICLE_CABS`):
---the server changes the direction of a train only where a cab leads it, and the client shows them.
---Since protocol 5.13, the isolated circuit past each end of a vehicle is written when it changes (`SIM_VEHICLE_NEXT_ISOLATED`): it tells
---the direction of a train standing within one circuit.
---Since protocol 5.14, whether the track of a blockade is closed is written when it changes (`SET_BLOCKADE_CLOSED`): no train is let onto
---a closed line track, and the trains take the other track.
---Since protocol 5.15, the byte of `HIGHLIGHT_TILE` tells the kind of the highlight (see `Protocol.HighlightType`): the server shows
---what keeps a route asked for by hand from being set.
---Since protocol 5.16, the length of each isolated circuit, as the simulator gives it, is written once (`SIM_ISOLATED_LENGTH`): the server
---takes it for the length of a track whose usable length is not given in the editor, to tell whether a train fits on it.
---Since protocol 5.17, the trains admitted onto the closed track of a blockade, e.g. work trains, are written when they change
---(`SET_BLOCKADE_ADMITTED`).
---Since protocol 5.18, the trains waiting to go onto each blockade, and why, are written when they change (`SET_BLOCKADE_QUEUE`,
---see `Protocol.encodeLineQueue()`).
---Since protocol 5.19, what the dispatcher of each schematic does with each train, or why the train waits there, is written when it changes
---(`SET_TRAIN_STATUS`, see `TrainWaitReason`).
---Since protocol 5.20, a train can be parked during a long layover (`TrainWaitReason.PARKED`).
---Since protocol 5.21, the station track named by the status of a train is separated from the station by a tab, not by the Polish `, tor `
---(see `Protocol.encodeStationTrack()`), so that the client tells it in its own words.
---Since protocol 5.22, a train can wait for the cars which a shunting locomotive brings to it (`TrainWaitReason.SHUNTING`).
---Since protocol 5.23, the state of each shunting program, and what it waits for, is written when it changes (`SET_SHUNTING_PROGRAM`, see
---`ShuntingProgramState`, `ShuntingWaitReason`), with whether a new version of it waits for its task going on to finish, or it has been removed
---and stops then (see `Protocol.encodeShuntingFlags()`), and its tasks as the server does them, once it has been loaded (`SET_SHUNTING_TASKS`).
---Since protocol 5.24, the tracks the dispatcher holds without a route (see `TrackHold`) are written when they change (`SET_TRACK_HOLD`):
---who for (`TrackHoldHolder`, none once released) and why (`TrackHoldReason`).
---Since protocol 5.25, a shunting program can wait for a track held for another move (`ShuntingWaitReason.TRACK_HELD`), and a shunting holds
---also the track of its cars and its head track (`TrackHoldReason.SHUNTING_CARS`, `SHUNTING_HEAD`).
---Since protocol 5.26, the way past a semaphore showing the substitute signal is held instead of reserved (`TrackHoldReason.SUBSTITUTE`).
---Since protocol 5.27, the client can ask for the substitute signal lit by hand (the command `sz`, see `TileGrid:pathfindSubstitute()`).
---Since protocol 5.28, the tracks a locomotive running around its train goes to are held for it (`TrackHoldReason.RUN_AROUND`).
---Since protocol 5.29, a train can shunt with its own locomotive at its stop (`TrainWaitReason.TRAIN_SHUNTING`), and the client can skip
---that shunting (the command `mpx`).
---Since protocol 5.30, whether a vehicle stands is written when it changes (`SIM_VEHICLE_STANDING`): the server tells the drivers of the trains
---to change the cab or to uncouple the locomotive only once they stand, and gives them no mark `@` of a station in the timetables any longer.
---Since protocol 5.31, the textures the server puts on the models of the scenery, as a texture event does, are written (`SET_SIM_MODEL_TEXTURE`).
---
---The client sends text commands to the server, such as `s MMz_A 1 :MMz_X`: the command name and its parameters,
---separated by spaces. The tokens of the values which both sides need are in `Protocol.Command`.
---
---This module holds the constants and the encoding of the values, so that the server and the client cannot drift apart.
---Writing and reading the messages, by their parameters in `Protocol.MESSAGES`, and the commands stays with each of them.
local Protocol = {}

---The first four bytes of each log file.
Protocol.HEADER = {0x70, 0xA0, 0xE0, 0x07}

---The version of the protocol written by this code: major, minor, and two more bytes which are only shown.
---A reader can read the files of the same major version and of the same or older minor version (see `Protocol.canRead()`).
---Bump the minor version when the meaning of a message changes or a message is added.
Protocol.VERSION = {5, 31, 0, 0xFF}

---The opcodes of the messages.
---@enum ProtocolOp
Protocol.Op = {
	PRINT = 0x01,
	NOTIFY = 0x02,
	HIGHLIGHT_TILE = 0x03,
	SET_RANDOM_SEED = 0x04,
	SET_SIM_TIME = 0x05,
	SET_TRACK = 0x12,
	SET_SWITCH = 0x13,
	SET_SEMAPHORE = 0x14,
	SET_BLOCKADE = 0x15,
	SET_SEMAPHORE_SIGNS = 0x16,
	SET_BLOCKADE_CLOSED = 0x17,
	SET_BLOCKADE_ADMITTED = 0x18,
	SET_BLOCKADE_QUEUE = 0x19,
	SET_TRACK_RESERVATION = 0x21,
	INC_TRACK_VEHICLE = 0x24,
	DEC_TRACK_VEHICLE = 0x25,
	SET_TIMETABLE = 0x30,
	SET_TIMETABLE_STOP = 0x31,
	SET_TIMETABLE_STOP_PROGRESS = 0x32,
	SET_TIMETABLE_CURRENT_STOP = 0x33,
	SET_VEHICLE_TIMETABLE = 0x34,
	SET_TRAIN_CONSIST = 0x35,
	SET_TRAIN_STATUS = 0x36,
	SET_SHUNTING_PROGRAM = 0x37,
	SET_SHUNTING_TASKS = 0x38,
	SET_TRACK_HOLD = 0x39,
	SIM_EVENT = 0x40,
	SCENERY_SCRIPT_RESUMED = 0x41,
	CLIENT_COMMAND = 0x42,
	SIM_VEHICLE_NAME = 0x43,
	SIM_MEMCELL_VALUE = 0x44,
	SIM_EVENT_EXISTS = 0x45,
	SIM_EVENT_END = 0x46,
	SIM_PROJECT_FILE = 0x47,
	SCENERY_CALLBACK = 0x48,
	SCENERY_CALLBACK_END = 0x49,
	SIM_VEHICLE_SCENERY_NAME = 0x4A,
	SIM_VEHICLE_DATA = 0x4B,
	SIM_VEHICLE_COUPLER = 0x4C,
	SIM_VEHICLE_CABS = 0x4D,
	SIM_VEHICLE_NEXT_ISOLATED = 0x4E,
	SIM_ISOLATED_LENGTH = 0x4F,
	DISPATCH_SIM_EVENT = 0x50,
	SEND_VEHICLE_COMMAND = 0x51,
	UPDATE_SIM_MEMCELL = 0x52,
	SPAWN_TRAINSET = 0x53,
	WRITE_SIM_FILE = 0x54,
	SEND_VEHICLE_TIMETABLE = 0x55,
	SIM_VEHICLE_STANDING = 0x56,
	SET_SIM_MODEL_TEXTURE = 0x57,
	INIT_SCHEMATIC = 0xF0,
	INIT_TRACK = 0xF2,
	INIT_SWITCH = 0xF3,
	INIT_SEMAPHORE = 0xF4,
	INIT_BLOCKADE = 0xF5,
	INIT_VEHICLE = 0xF6,
	INIT_TIMETABLE = 0xF7,
	INIT_SIM_EVENT = 0xF8,
	NEXT_TICK = 0xFF,
}

---The type of a parameter of a message: `"id"` is the ID of an object (2 bytes, `Protocol.NO_ID` for none), `"byte"` a number from 0 to 255,
---`"time"` a time (3 bytes, see `Protocol.encodeTime()`), and `"text"` a text ended with a `0x00` byte.
---@alias ProtocolType "id"|"byte"|"time"|"text"

---The kind of the objects which have IDs in the log file. Each kind has its own IDs.
---@alias ProtocolKind "schematics"|"tracks"|"switches"|"semaphores"|"blockades"|"vehicles"|"timetables"|"events"

---A parameter of a message: its name, its type, and the kind of its object, if it is an ID.
---@alias ProtocolParam {name: string, type: ProtocolType, kind: ProtocolKind?}

---How many bytes a parameter of each type takes. A text has no size: it lasts until its `0x00` byte.
---@type table<ProtocolType, integer>
Protocol.SIZES = {id = 2, byte = 1, time = 3}

local Op = Protocol.Op

---The opcode which registers an object of each kind: its first parameter is the name of the object, which gets the next ID of its kind, from `1`.
---@type table<ProtocolKind, ProtocolOp>
Protocol.INIT_OPS = {
	schematics = Op.INIT_SCHEMATIC,
	tracks = Op.INIT_TRACK,
	switches = Op.INIT_SWITCH,
	semaphores = Op.INIT_SEMAPHORE,
	blockades = Op.INIT_BLOCKADE,
	vehicles = Op.INIT_VEHICLE,
	timetables = Op.INIT_TIMETABLE,
	events = Op.INIT_SIM_EVENT,
}

---The kind of the object which each `INIT_*` message registers, see `Protocol.INIT_OPS`.
---@type table<ProtocolOp, ProtocolKind>
Protocol.INIT_KINDS = {}
for kind, op in pairs(Protocol.INIT_OPS) do
	Protocol.INIT_KINDS[op] = kind
end

---@param name string The name.
---@param kind ProtocolKind The kind of the object.
---@return ProtocolParam
local function id(name, kind)
	return {name = name, type = "id", kind = kind}
end

---@param name string The name.
---@return ProtocolParam
local function byte(name)
	return {name = name, type = "byte"}
end

---@param name string The name.
---@return ProtocolParam
local function time(name)
	return {name = name, type = "time"}
end

---@param name string The name.
---@return ProtocolParam
local function text(name)
	return {name = name, type = "text"}
end

---The parameters of each message, in their order. The messages do not carry their length, so this is the only place which tells it:
---the server writes the messages by it, and the client and the tools read them by it.
---What the values mean is told where they are written, see `Communication` of the server, and by the `encode*` functions of this module.
---@type table<ProtocolOp, ProtocolParam[]>
Protocol.MESSAGES = {
	[Op.PRINT] = {text("message")},
	[Op.NOTIFY] = {byte("color"), text("message")},
	[Op.HIGHLIGHT_TILE] = {id("schematicID", "schematics"), byte("x"), byte("y"), byte("type")},
	[Op.SET_RANDOM_SEED] = {text("seed")},
	[Op.SET_SIM_TIME] = {time("time")},
	[Op.SET_TRACK] = {id("trackID", "tracks"), byte("state")},
	[Op.SET_SWITCH] = {id("switchID", "switches"), byte("state")},
	[Op.SET_SEMAPHORE] = {id("semaphoreID", "semaphores"), byte("speed"), byte("nextSpeed"), byte("state")},
	[Op.SET_BLOCKADE] = {id("blockadeID", "blockades"), byte("direction")},
	[Op.SET_SEMAPHORE_SIGNS] = {id("semaphoreID", "semaphores"), byte("signs")},
	[Op.SET_BLOCKADE_CLOSED] = {id("blockadeID", "blockades"), byte("closed")},
	[Op.SET_BLOCKADE_ADMITTED] = {id("blockadeID", "blockades"), text("trains")},
	[Op.SET_BLOCKADE_QUEUE] = {id("blockadeID", "blockades"), text("trains")},
	[Op.SET_TRACK_RESERVATION] = {id("trackID", "tracks"), id("semaphoreID", "semaphores")},
	[Op.INC_TRACK_VEHICLE] = {id("trackID", "tracks"), id("vehicleID", "vehicles")},
	[Op.DEC_TRACK_VEHICLE] = {id("trackID", "tracks"), id("vehicleID", "vehicles")},
	[Op.SET_TIMETABLE] = {id("timetableID", "timetables"), text("category"), text("name"), text("line"), byte("stopCount")},
	[Op.SET_TIMETABLE_STOP] = {id("timetableID", "timetables"), byte("index"), text("name"), text("track"), time("arrival"), time("departure"), byte("speed"), text("km"), byte("tracks")},
	[Op.SET_TIMETABLE_STOP_PROGRESS] = {id("timetableID", "timetables"), byte("index"), time("arrivalAct"), time("departureAct")},
	[Op.SET_TIMETABLE_CURRENT_STOP] = {id("timetableID", "timetables"), byte("index")},
	[Op.SET_VEHICLE_TIMETABLE] = {id("vehicleID", "vehicles"), id("timetableID", "timetables")},
	[Op.SET_TRAIN_CONSIST] = {id("timetableID", "timetables"), text("vehicles"), text("length")},
	[Op.SET_TRAIN_STATUS] = {id("timetableID", "timetables"), text("schematic"), byte("entered"), byte("reason"), text("by"), time("time"), time("since")},
	[Op.SET_SHUNTING_PROGRAM] = {text("id"), text("locomotive"), byte("state"), byte("index"), byte("count"), byte("reason"), byte("flags"), text("by"), time("time"), time("since")},
	[Op.SET_SHUNTING_TASKS] = {text("id"), text("json")},
	[Op.SET_TRACK_HOLD] = {id("trackID", "tracks"), byte("holder"), text("id"), byte("reason")},
	[Op.SIM_EVENT] = {id("eventID", "events"), id("vehicleID", "vehicles"), byte("fromScenery")},
	[Op.SCENERY_SCRIPT_RESUMED] = {},
	[Op.CLIENT_COMMAND] = {text("command")},
	[Op.SIM_VEHICLE_NAME] = {id("vehicleID", "vehicles"), text("name")},
	[Op.SIM_MEMCELL_VALUE] = {text("name"), text("str"), text("num1"), text("num2")},
	[Op.SIM_EVENT_EXISTS] = {text("name"), byte("exists")},
	[Op.SIM_EVENT_END] = {},
	[Op.SIM_PROJECT_FILE] = {text("path"), text("contents")},
	[Op.SCENERY_CALLBACK] = {text("name")},
	[Op.SCENERY_CALLBACK_END] = {},
	[Op.SIM_VEHICLE_SCENERY_NAME] = {id("vehicleID", "vehicles"), text("name")},
	[Op.SIM_VEHICLE_DATA] = {id("vehicleID", "vehicles"), text("length"), text("engineType")},
	[Op.SIM_VEHICLE_COUPLER] = {id("vehicleID", "vehicles"), byte("end"), id("otherID", "vehicles"), byte("otherEnd"), text("couplings")},
	[Op.SIM_VEHICLE_CABS] = {id("vehicleID", "vehicles"), byte("cabs"), byte("occupied")},
	[Op.SIM_VEHICLE_NEXT_ISOLATED] = {id("vehicleID", "vehicles"), byte("end"), text("name")},
	[Op.SIM_ISOLATED_LENGTH] = {text("name"), text("length")},
	[Op.DISPATCH_SIM_EVENT] = {id("eventID", "events"), id("vehicleID", "vehicles"), text("delay")},
	[Op.SEND_VEHICLE_COMMAND] = {id("vehicleID", "vehicles"), text("str"), text("num1"), text("num2")},
	[Op.UPDATE_SIM_MEMCELL] = {text("name"), text("str"), text("num1"), text("num2")},
	[Op.SPAWN_TRAINSET] = {text("trainset")},
	[Op.WRITE_SIM_FILE] = {text("path"), text("contents")},
	[Op.SEND_VEHICLE_TIMETABLE] = {id("vehicleID", "vehicles"), text("text"), text("speed"), text("shift")},
	[Op.SIM_VEHICLE_STANDING] = {id("vehicleID", "vehicles"), byte("standing")},
	[Op.SET_SIM_MODEL_TEXTURE] = {text("model"), byte("index"), text("texture")},
	[Op.INIT_SCHEMATIC] = {text("schematicN")},
	[Op.INIT_TRACK] = {text("trackN")},
	[Op.INIT_SWITCH] = {text("switchN")},
	[Op.INIT_SEMAPHORE] = {text("semaphoreN"), byte("type")},
	[Op.INIT_BLOCKADE] = {text("blockadeN")},
	[Op.INIT_VEHICLE] = {text("vehicleN")},
	[Op.INIT_TIMETABLE] = {text("timetableN")},
	[Op.INIT_SIM_EVENT] = {text("eventN")},
	[Op.NEXT_TICK] = {},
}

---The kinds of the highlights of the tiles (`HIGHLIGHT_TILE`): a short flash to see a tile, or a tile with what keeps a route from being set.
---@enum HighlightType
Protocol.HighlightType = {
	FLASH = 0,
	PROBLEM = 1,
}

---The byte of each semaphore image. Some images share a byte, as they look the same.
---@type table<string, integer>
Protocol.IMAGES = {
	uszk = 0x00, ciemny = 0x00,
	s1 = 0x01, s2 = 0x02, s3 = 0x03, s4 = 0x04, s5 = 0x05, s6 = 0x06, s7 = 0x07, s8 = 0x08, s9 = 0x09, s10 = 0x0A, s11 = 0x0B, s12 = 0x0C, s13 = 0x0D,
	os1 = 0x05, os2 = 0x02, os3 = 0x03, os4 = 0x04,
	s1a = 0x21, s10a = 0x2A, s11a = 0x2B, s12a = 0x2C, s13a = 0x2D,
	sr1 = 0x41, sr2 = 0x42, sr3 = 0x43,
	ms1 = 0x80, ms2 = 0x81,
	sz = 0xFF, sz1 = 0xFF,
}

---The image of each byte. Where images share a byte, this is the one they all look like.
---@type table<integer, string>
Protocol.IMAGE_NAMES = {
	[0x00] = "uszk",
	[0x01] = "s1", [0x02] = "s2", [0x03] = "s3", [0x04] = "s4", [0x05] = "s5", [0x06] = "s6", [0x07] = "s7",
	[0x08] = "s8", [0x09] = "s9", [0x0A] = "s10", [0x0B] = "s11", [0x0C] = "s12", [0x0D] = "s13",
	[0x21] = "s1a", [0x2A] = "s10a", [0x2B] = "s11a", [0x2C] = "s12a", [0x2D] = "s13a",
	[0x41] = "sr1", [0x42] = "sr2", [0x43] = "sr3",
	[0x80] = "ms1", [0x81] = "ms2",
	[0xFF] = "sz",
}

---The notification colors by their bytes.
---@type NotificationColor[]
Protocol.NOTIFICATION_COLORS = {
	NotificationColor.GREEN,
	NotificationColor.RED,
	NotificationColor.GRAY,
	NotificationColor.ORANGE,
}

---The number sent instead of a time when there is none.
Protocol.NO_TIME = 0xFFFFFF
---The two bytes of the ID of no object, e.g. of no timetable of a vehicle (`SET_VEHICLE_TIMETABLE`): the IDs of the objects start at `1`.
---Not to be changed.
Protocol.NO_ID = {0, 0}

local SPEED_DIM = 0xFD
local SPEED_VMAX = 0xFE
local SPEED_NONE = 0xFF

---Returns whether the given bit of the given byte is set.
---@param byte integer The byte.
---@param n integer The bit, from 1 (the lowest).
---@return boolean
local function getBit(byte, n)
	return math.floor(byte / 2 ^ (n - 1)) % 2 == 1
end

---Returns whether a reader of this version can read the files of the given version.
---Files of another major version or of a newer minor version may contain messages which this reader does not know,
---and as the messages do not carry their length, these cannot be skipped.
---@param version integer[] The version read from the file: major, minor, and the rest.
---@return boolean
function Protocol.canRead(version)
	return version[1] == Protocol.VERSION[1] and version[2] <= Protocol.VERSION[2]
end

---Returns whether the given version is older than the given major and minor version.
---@param version integer[] The version read from the file: major, minor, and the rest.
---@param major integer The major version.
---@param minor integer The minor version.
---@return boolean
function Protocol.isOlderThan(version, major, minor)
	return version[1] < major or (version[1] == major and version[2] < minor)
end

---Returns the given non-negative integer as the given number of bytes, the highest first.
---@param n integer The integer.
---@param count integer The number of bytes.
---@return integer[]
function Protocol.intToBytes(n, count)
	local bytes = {}
	for i = count, 1, -1 do
		bytes[i] = n % 256
		n = math.floor(n / 256)
	end
	return bytes
end

---Returns the number sent for the given time: the seconds since 00:00 of day 0, with the fractions dropped.
---Returns `Protocol.NO_TIME` for no time, and also for a time which does not fit (before day 0 or after about 194 days),
---in which case the second value is `true`.
---@param time Time? The time.
---@return integer, boolean?
function Protocol.encodeTime(time)
	if not time then
		return Protocol.NO_TIME
	end
	local n = math.floor(time:getInt())
	if n < 0 or n >= Protocol.NO_TIME then
		return Protocol.NO_TIME, true
	end
	return n
end

---Returns the time of the given number, or `nil` if it is `Protocol.NO_TIME`. See `Protocol.encodeTime()`.
---@param n integer The number.
---@return Time?
function Protocol.decodeTime(n)
	-- `Time` normalizes the seconds into days, hours, minutes and seconds.
	return n ~= Protocol.NO_TIME and Time({s = n}) or nil
end

---Returns the byte of a speed. Since protocol 5.3, the speed and the next speed of a semaphore are encoded the same way:
--- - `0x00` - stop, `0x05`-`0x08` - Ms1, Ms2, Sz, S1a, `10`-`250` - the speed in km/h,
--- - `0xFD` - dimmed (`Speed.DIM`), `0xFE` - Vmax (`math.huge`), `0xFF` - none.
---@param speed integer? The speed.
---@return integer
function Protocol.encodeSpeed(speed)
	if speed == nil then
		return SPEED_NONE
	elseif speed == math.huge then
		return SPEED_VMAX
	elseif speed == Speed.DIM then
		return SPEED_DIM
	end
	assert(speed >= 0 and speed <= 250, "Speed out of range: " .. tostring(speed))
	return speed
end

---Returns the speed of the given byte: `math.huge` for Vmax, `Speed.DIM` for a dimmed semaphore, or `nil` for none.
---See `Protocol.encodeSpeed()`. Before protocol 5.3, Vmax was `0x01` as the speed and `0xFF` as the next speed,
---and `0xFF` was also the dimmed speed. As the next speed, `0xFF` could also mean a dimmed semaphore or none,
---which cannot be told apart, so it is taken as Vmax.
---@param byte integer The byte.
---@param isNext boolean Whether this is the next speed.
---@param version integer[] The version of the file.
---@return integer?
function Protocol.decodeSpeed(byte, isNext, version)
	if Protocol.isOlderThan(version, 5, 3) then
		if byte == 0xFF then
			return isNext and math.huge or Speed.DIM
		elseif byte == 0x01 and not isNext then
			return math.huge
		end
		return byte
	end
	if byte == SPEED_NONE then
		return nil
	elseif byte == SPEED_VMAX then
		return math.huge
	elseif byte == SPEED_DIM then
		return Speed.DIM
	end
	return byte
end

---Returns the byte of the state of a track: bit 1 - occupied, bit 2 - reserved.
---@param occupied boolean Whether the track is occupied.
---@param reserved boolean Whether the track is reserved.
---@return integer
function Protocol.encodeTrackState(occupied, reserved)
	return (occupied and 1 or 0) + (reserved and 2 or 0)
end

---Returns whether the track is occupied and whether it is reserved, from the byte of its state. See `Protocol.encodeTrackState()`.
---@param byte integer The byte.
---@return boolean, boolean
function Protocol.decodeTrackState(byte)
	return getBit(byte, 1), getBit(byte, 2)
end

---Returns the byte of the state of a switch: bit 1 - the "+" position, bit 5 - forced ("rozprucie").
---Before protocol 5.2, bit 1 was set for the "-" position.
---@param state boolean `true` for "+", `false` for "-".
---@param forced boolean Whether the switch is forced.
---@return integer
function Protocol.encodeSwitchState(state, forced)
	return (state and 1 or 0) + (forced and 16 or 0)
end

---Returns the position of the switch (`true` for "+") and whether it is forced, from the byte of its state.
---See `Protocol.encodeSwitchState()`.
---@param byte integer The byte.
---@param version integer[] The version of the file.
---@return boolean, boolean
function Protocol.decodeSwitchState(byte, version)
	local state = getBit(byte, 1)
	if Protocol.isOlderThan(version, 5, 2) then
		state = not state
	end
	return state, getBit(byte, 5)
end

---A vehicle of the consist of a train (see `SET_TRAIN_CONSIST`): its ID in the log file, and whether it is turned the other way,
---i.e. its rear end faces the start of the consist.
---@alias ConsistVehicle {id: integer, reversed: boolean}

---Returns the text of the vehicles of a consist, in their order: their IDs separated by commas, with `-` before a vehicle turned
---the other way, e.g. `"3,-5,7"`. An empty consist is an empty text.
---@param vehicles ConsistVehicle[] The vehicles.
---@return string
function Protocol.encodeConsist(vehicles)
	local parts = {}
	for i, vehicle in ipairs(vehicles) do
		table.insert(parts, (vehicle.reversed and "-" or "") .. vehicle.id)
	end
	return table.concat(parts, ",")
end

---Returns the vehicles of a consist from its text (see `Protocol.encodeConsist()`). What is not a number is left out.
---@param text string The text.
---@return ConsistVehicle[]
function Protocol.decodeConsist(text)
	local vehicles = {}
	for part in text:gmatch("[^,]+") do
		local number = tonumber(part)
		if number then
			table.insert(vehicles, {id = math.abs(number), reversed = part:sub(1, 1) == "-"})
		end
	end
	return vehicles
end

---A train waiting to go onto a blockade (see `SET_BLOCKADE_QUEUE`): its timetable ID, the way it goes (see `BlockadeDirection`), whether
---it could go if it was let in, since when it waits, why it has not been let in, if it is known, and the train or the station
---that reason names (see `LineWaitReason`).
---@alias LineQueueEntry {timetableID: string, direction: BlockadeDirection, ready: boolean, since: Time?, reason: LineWaitReason?, by: string?}

---Returns the text of the trains waiting to go onto a blockade, in the order they go: one entry for each, separated by `;`,
---each of the fields separated by `,`: the timetable ID, the direction, `1` if it is ready or `0`, the time it waits since
---(see `Protocol.encodeTime()`), the reason (empty if it is not known), and the train or station named (empty if none),
---e.g. `"TME1,1,0,35400,6,Warszawa Rembertów"`. The commas and semicolons in the names are left out. No train is an empty text.
---@param entries LineQueueEntry[] The trains.
---@return string
function Protocol.encodeLineQueue(entries)
	local parts = {}
	for i, entry in ipairs(entries) do
		local fields = {entry.timetableID, tostring(entry.direction), entry.ready and "1" or "0", tostring(Protocol.encodeTime(entry.since)),
			entry.reason and tostring(entry.reason) or "", entry.by or ""}
		for j, field in ipairs(fields) do
			fields[j] = field:gsub("[,;]", "")
		end
		table.insert(parts, table.concat(fields, ","))
	end
	return table.concat(parts, ";")
end

---Returns the trains waiting to go onto a blockade from their text (see `Protocol.encodeLineQueue()`). An entry without a timetable ID
---or a direction is left out.
---@param text string The text.
---@return LineQueueEntry[]
function Protocol.decodeLineQueue(text)
	local entries = {}
	for part in text:gmatch("[^;]+") do
		local fields = {}
		for field in (part .. ","):gmatch("([^,]*),") do
			table.insert(fields, field)
		end
		local direction = tonumber(fields[2])
		if fields[1] and fields[1] ~= "" and direction then
			local since = tonumber(fields[4])
			table.insert(entries, {
				timetableID = fields[1],
				direction = direction,
				ready = fields[3] == "1",
				since = since and Protocol.decodeTime(since) or nil,
				reason = tonumber(fields[5]),
				by = fields[6] ~= "" and fields[6] or nil,
			})
		end
	end
	return entries
end

---Returns the text of a station track, as the texts of the messages give it, e.g. the place named by the status of a train
---(`SET_TRAIN_STATUS`): the name of the station and the track, separated by a tab, e.g. `"Warszawa Rembertów\t4"`, or only the name
---of the station without a track. How it is shown is up to the client.
---@param station string The name of the station.
---@param track string? The station track.
---@return string
function Protocol.encodeStationTrack(station, track)
	return track and station .. "\t" .. track or station
end

---Returns the name of the station and the station track of the given text, see `Protocol.encodeStationTrack()`, or `nil` if the text
---names no station track, e.g. the name of a schematic. Before protocol 5.21 they were separated by the Polish `, tor `.
---@param text string The text.
---@param version integer[]? The version of the log file the text is read from, the current one if not given.
---@return string?, string?
function Protocol.decodeStationTrack(text, version)
	if version and Protocol.isOlderThan(version, 5, 21) then
		local station, track = text:match("^(.+), tor (%S+)$")
		return station, track
	end
	local station, track = text:match("^([^\t]+)\t([^\t]+)$")
	return station, track
end

---Returns the byte of a flag: `1` if it is set, `0` otherwise.
---@param flag boolean? The flag.
---@return integer
function Protocol.encodeFlag(flag)
	return flag and 1 or 0
end

---Returns the flag of the given byte, see `Protocol.encodeFlag()`.
---@param byte integer The byte.
---@return boolean
function Protocol.decodeFlag(byte)
	return byte == 1
end

---Returns the byte of a value of the given enum, e.g. a `BlockadeDirection` or a `SemaphoreType`: the value itself.
---Raises an error if it is not a value of that enum, as the client would read something else.
---@param enum table<string, integer> The enum.
---@param value integer The value.
---@return integer
function Protocol.encodeEnum(enum, value)
	for name, v in pairs(enum) do
		if v == value then
			return value
		end
	end
	error(string.format("%s is not a value of the enum", tostring(value)))
end

---Returns the value of the given enum of the given byte, or `nil` if it has no such value, see `Protocol.encodeEnum()`.
---@param enum table<string, integer> The enum.
---@param byte integer The byte.
---@return integer?
function Protocol.decodeEnum(enum, byte)
	for name, v in pairs(enum) do
		if v == byte then
			return byte
		end
	end
	return nil
end

---Returns the byte of a value of an enum which may be missing, e.g. the reason of a train status (`SET_TRAIN_STATUS`), where none
---means that the status is gone: the value itself, or `0xFF` for none.
---@param value integer? The value, from 0 to 254.
---@return integer
function Protocol.encodeOptionalEnum(value)
	return value or 0xFF
end

---Returns the value of an enum from its byte, or `nil` for none, see `Protocol.encodeOptionalEnum()`.
---@param byte integer The byte.
---@return integer?
function Protocol.decodeOptionalEnum(byte)
	return byte ~= 0xFF and byte or nil
end

---Returns the byte of the flags of a shunting program (`SET_SHUNTING_PROGRAM`): bit 1 - a new version of it, loaded again from the file, waits
---for its task going on to finish, bit 2 - it has been removed from the file, and stops once that task has finished.
---@param pending boolean? Whether a new version waits.
---@param removing boolean? Whether it has been removed.
---@return integer
function Protocol.encodeShuntingFlags(pending, removing)
	return (pending and 1 or 0) + (removing and 2 or 0)
end

---Returns whether a new version of a shunting program waits, and whether it has been removed, from the byte of its flags, see
---`Protocol.encodeShuntingFlags()`.
---@param byte integer The byte.
---@return boolean, boolean
function Protocol.decodeShuntingFlags(byte)
	return byte % 2 == 1, math.floor(byte / 2) % 2 == 1
end

---Returns the byte of the signs a semaphore shows besides its image: bit 1 - W24, bits 2 and 3 - W26, `1` for the suburban tracks (`p`)
---and `2` for the long-distance ones (`d`), `0` when it is off.
---@param w24 boolean Whether the semaphore shows W24.
---@param w26 boolean? The tracks W26 shows: `true` for the suburban ones, `false` for the long-distance ones, `nil` when it is off.
---@return integer
function Protocol.encodeSemaphoreSigns(w24, w26)
	local w26Bits = w26 == nil and 0 or (w26 and 1 or 2)
	return (w24 and 1 or 0) + w26Bits * 2
end

---Returns whether a semaphore shows W24, and the tracks its W26 shows, from the byte of its signs. See `Protocol.encodeSemaphoreSigns()`.
---@param byte integer The byte.
---@return boolean, boolean?
function Protocol.decodeSemaphoreSigns(byte)
	local w26Bits = math.floor(byte / 2) % 4
	local w26 = nil
	if w26Bits == 1 then
		w26 = true
	elseif w26Bits == 2 then
		w26 = false
	end
	return getBit(byte, 1), w26
end

---Returns the byte of a small number which may be absent, such as the speed or the number of tracks of a timetable stop:
---`0` if it is absent, and at most `255`.
---@param n integer? The number.
---@return integer
function Protocol.encodeOptionalByte(n)
	return n and math.min(n, 255) or 0
end

---Returns the number of the given byte, or `nil` if it is `0`. See `Protocol.encodeOptionalByte()`.
---@param byte integer The byte.
---@return integer?
function Protocol.decodeOptionalByte(byte)
	return byte ~= 0 and byte or nil
end

---Returns the text sent for a text which may be absent: an empty text if it is absent.
---@param text string? The text.
---@return string
function Protocol.encodeOptionalText(text)
	return text or ""
end

---Returns the given text, or `nil` if it is empty. See `Protocol.encodeOptionalText()`.
---@param text string The text.
---@return string?
function Protocol.decodeOptionalText(text)
	return text ~= "" and text or nil
end

---Returns the text sent for a number which may be absent, e.g. a value of a memory cell: all its digits, so that it is read back
---exactly, or an empty text if it is absent.
---@param n number? The number.
---@return string
function Protocol.encodeOptionalNumber(n)
	return n and string.format("%.17g", n) or ""
end

---Returns the number of the given text, or `nil` if it is empty. See `Protocol.encodeOptionalNumber()`.
---@param text string The text.
---@return number?
function Protocol.decodeOptionalNumber(text)
	return text ~= "" and tonumber(text) or nil
end

---Returns the byte of the given notification color, see `Protocol.NOTIFICATION_COLORS`.
---@param color NotificationColor The color.
---@return integer
function Protocol.encodeNotificationColor(color)
	for i, c in ipairs(Protocol.NOTIFICATION_COLORS) do
		if c == color then
			return i
		end
	end
	error("Unknown notification color")
end

---Returns the notification color of the given byte, or `nil` if there is no such color.
---@param byte integer The byte.
---@return NotificationColor?
function Protocol.decodeNotificationColor(byte)
	return Protocol.NOTIFICATION_COLORS[byte]
end

--######################################################--
---------------- T E X T   C O M M A N D S ---------------
--######################################################--

---The tokens of the values in the commands sent by the client. Each `encode*` function returns the token of a value,
---and each `decode*` function returns the value of a token, or `nil` if the token is not valid.
Protocol.Command = {}

local PATH_MODES = {t = PathMode.TRAIN, s = PathMode.SHUNT}
local PATH_MODE_TOKENS = {[PathMode.TRAIN] = "t", [PathMode.SHUNT] = "s"}
local BLOCKADE_DIRECTIONS = {p = BlockadeDirection.FORWARD, n = BlockadeDirection.BACKWARD, x = BlockadeDirection.OFF}
local BLOCKADE_DIRECTION_TOKENS = {[BlockadeDirection.FORWARD] = "p", [BlockadeDirection.BACKWARD] = "n", [BlockadeDirection.OFF] = "x"}

---Returns the token of a speed: the speed in km/h, or `1` for Vmax (`math.huge`).
---@param speed number The speed.
---@return string
function Protocol.Command.encodeSpeed(speed)
	return speed == math.huge and "1" or tostring(speed)
end

---Returns the speed of the given token. See `Protocol.Command.encodeSpeed()`.
---@param token string The token.
---@return number?
function Protocol.Command.decodeSpeed(token)
	local speed = tonumber(token)
	return speed == 1 and math.huge or speed
end

---Returns the token of what the next semaphore displays: its speed (see `Protocol.Command.encodeSpeed()`),
---or the ID of the next semaphore, prefixed with `:` so that a numeric ID, like `:442`, is not taken for a speed.
---@param next number|string The next speed, or the ID of the next semaphore.
---@return string
function Protocol.Command.encodeNext(next)
	if type(next) == "string" then
		return ":" .. next
	end
	return Protocol.Command.encodeSpeed(next)
end

---Returns the next speed, or the ID of the next semaphore, of the given token. See `Protocol.Command.encodeNext()`.
---A token which is not a number is taken for a semaphore ID even without the `:` prefix.
---@param token string The token.
---@return number|string
function Protocol.Command.decodeNext(token)
	local speed = Protocol.Command.decodeSpeed(token)
	if speed then
		return speed
	end
	return token:sub(1, 1) == ":" and token:sub(2) or token
end

---Returns the token of a switch position: `+` or `-`.
---@param state boolean `true` for "+", `false` for "-".
---@return string
function Protocol.Command.encodeSwitchState(state)
	return state and "+" or "-"
end

---Returns the switch position of the given token (`true` for "+"). See `Protocol.Command.encodeSwitchState()`.
---@param token string The token.
---@return boolean?
function Protocol.Command.decodeSwitchState(token)
	if token == "+" then
		return true
	elseif token == "-" then
		return false
	end
end

---Returns the token of a path mode: `t` for a train route, `s` for a shunting route.
---@param mode PathMode The path mode.
---@return string
function Protocol.Command.encodePathMode(mode)
	return PATH_MODE_TOKENS[mode]
end

---Returns the path mode of the given token. See `Protocol.Command.encodePathMode()`.
---@param token string The token.
---@return PathMode?
function Protocol.Command.decodePathMode(token)
	return PATH_MODES[token]
end

---Returns the token of a blockade direction: `p` - forward, `n` - backward, `x` - off.
---@param direction BlockadeDirection? The direction. No direction means off.
---@return string
function Protocol.Command.encodeBlockadeDirection(direction)
	return BLOCKADE_DIRECTION_TOKENS[direction] or "x"
end

---Returns the blockade direction of the given token. See `Protocol.Command.encodeBlockadeDirection()`.
---@param token string The token.
---@return BlockadeDirection?
function Protocol.Command.decodeBlockadeDirection(token)
	return BLOCKADE_DIRECTIONS[token]
end

return Protocol
