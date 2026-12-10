-- The messages for the user (CORE `Message.lua`, with the texts in `locale`): each one in English and in Polish with the same places,
-- the values put in them, and the messages put in other messages rendered in the same language.
local T = dofile("lua/core/tests/helper.lua")
local Message = require("lua.core.Message")

---Returns the names of the places of the given text, sorted and joined, e.g. `"station,train"`.
local function places(text)
	local names = {}
	for name in text:gmatch("{(%w+)}") do
		names[name] = true
	end
	local list = {}
	for name, _ in pairs(names) do
		table.insert(list, name)
	end
	table.sort(list)
	return table.concat(list, ",")
end

T.test("each message has a text in English and in Polish, in the files of the languages, with the same places", function()
	local en, pl = Message.getTexts("en"), Message.getTexts("pl")
	assert(next(en) and next(pl), "the files of the languages are read")
	for key, text in pairs(en) do
		assert(type(text) == "string" and type(pl[key]) == "string", "no Polish text: " .. key)
		assert(places(text) == places(pl[key]), key .. ": " .. places(text) .. " ~= " .. places(pl[key]))
		assert(text ~= pl[key], "not translated: " .. key)
	end
	for key, text in pairs(pl) do
		assert(en[key], "no English text: " .. key)
	end
	assert(next(Message.getTexts("xx")) == nil, "no file of the language")
end)

T.test("the values are put in their places, and a message in a message is rendered in the same language", function()
	local message = Message("route.notSet", {from = "S_W", to = "T1", reason = Message("itinerary.occupiedBy", {track = "TW1", train = "IC1"})})
	assert(message:render("en") == "Route from S_W to T1 not set: track TW1 is occupied by IC1", message:render("en"))
	assert(message:render("pl") == "Nie ustawiono przebiegu z S_W do T1: tor TW1 jest zajęty przez IC1", message:render("pl"))
	assert(tostring(message) == message:render("en"), "in English for the log")
	assert(string.format("%s", message) == message:render("en") and "a " .. message == "a " .. message:render("en"))
end)

T.test("a list is joined in the language of its message, a text from elsewhere stays as it is, and a place without a value stays too", function()
	local list = Message.list({Message("track.trainWithoutTimetable"), "ROJ2"})
	local message = Message("track.manyDrivers", {count = 2, track = "T1", trains = list})
	assert(message:render("pl"):find("(pociąg bez rozkładu, ROJ2)", 1, true), message:render("pl"))
	assert(Message.toText("from the simulator", "pl") == "from the simulator")
	assert(Message("return.goesBack", {train = "R1"}):render("en") == "Train R1 goes back as {number} at {time}")
	assert(not pcall(function() return Message("no.such.message") end), "an unknown key")
end)

T.finish()
