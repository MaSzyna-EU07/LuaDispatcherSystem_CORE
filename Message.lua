local Class = require("lua.core.class")
local utils = require("lua.core.utils")

---A message for the user, from the texts of the messages in each language (see `Message.getTexts()`): its key, and the values of its places, e.g. `{train = "ROJ1"}`. A value may be
---another message, e.g. a reason, or a list of values (see `Message.list()`), which are rendered in the same language. The server writes
---the messages to its log in English (`tostring()`), and tells the client them in Polish (see `Communication:notify()`).
---@class Message : Class
---@overload fun(key: string, values: table<string, any>?): Message
local Message = Class:derive("Message")

---The key of a list of values, see `Message.list()`.
local LIST = "_list"

---Where the texts of the messages in each language are: a file of JSON for each language, with the texts by the keys of the messages,
---with `{name}` for the value of the place `name`, e.g. `lua/core/locale/pl.json`. The path is the same for the server, which runs
---in the main directory of the simulator, where `lua` is copied, and for the client and the tests, which run in their repositories.
local LOCALE_PATH = "lua/core/locale/%s.json"

---The texts of the messages read so far, by the language, see `Message.getTexts()`.
---@type table<string, table<string, string>>
local texts = {}

---Returns the texts of the messages in the given language, by their keys, read from its file once (see `LOCALE_PATH`), or no texts
---if there is no file of that language.
---@param language string The language, e.g. `"pl"`.
---@return table<string, string>
function Message.getTexts(language)
	if not texts[language] then
		local path = string.format(LOCALE_PATH, language)
		-- Read directly, not with `utils.loadFile()`, which the tests and the replays of the sessions put the files of the session in place of:
		-- the texts are a part of the code.
		local file = io.open(path, "r")
		local text = file and file:read("*a")
		if file then
			file:close()
		end
		texts[language] = text and utils.decodeJson(text, path) or {}
	end
	return texts[language]
end

---Creates a message.
---@param key string The key of the message, see `Message.getTexts()`: one the English texts have.
---@param values table<string, any>? The values of its places.
function Message:new(key, values)
	assert(key == LIST or Message.getTexts("en")[key], "Unknown message: " .. tostring(key))
	self.key = key
	self.values = values or {}
end

---Returns a list of the given values, each rendered in the language of the message it is in, joined by the given separator.
---@param items any[] The values.
---@param separator string? The separator, `", "` by default.
---@return Message
function Message.list(items, separator)
	return Message(LIST, {items = items, separator = separator or ", "})
end

---Returns the text of the given value in the given language: a message rendered (see `Message:render()`), or anything else as it is,
---e.g. a reason given by the simulator, which is the same in each language.
---@param value any The value.
---@param language "en"|"pl" The language.
---@return string
function Message.toText(value, language)
	if getmetatable(value) == Message then
		return value:render(language)
	end
	return tostring(value)
end

---Returns the text of this message in the given language, with the values in its places, or in English if that language has no text
---of it. A place without a value stays as it is.
---@param language "en"|"pl" The language.
---@return string
function Message:render(language)
	if self.key == LIST then
		local texts = {}
		for i, item in ipairs(self.values.items) do
			texts[i] = Message.toText(item, language)
		end
		return table.concat(texts, self.values.separator)
	end
	local template = Message.getTexts(language)[self.key] or Message.getTexts("en")[self.key]
	local text = template:gsub("{(%w+)}", function(name)
		local value = self.values[name]
		if value == nil then
			return "{" .. name .. "}"
		end
		return Message.toText(value, language)
	end)
	return text
end

---Returns the text of this message in English, e.g. for the log.
---@return string
function Message:__tostring()
	return self:render("en")
end

---Joins a message with a text, in English, as `tostring()` does.
---@param a any
---@param b any
---@return string
function Message.__concat(a, b)
	return tostring(a) .. tostring(b)
end

return Message
