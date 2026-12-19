-- Run from the plugin folder: luajit tests/test.lua (or: pandoc lua tests/test.lua)
package.path = "./?.lua;" .. package.path
local logic = require("onyxsync_logic")
local engine = require("onyxsync_engine")

local count = 0
local function eq(actual, expected, what)
    count = count + 1
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", what, tostring(expected), tostring(actual)), 2)
    end
end

local function value(values, key)
    for _, item in ipairs(values) do
        if item[1] == key then return item[3] end
    end
end

local function fake(options)
    local self = { inserted = {}, updates = {} }
    function self.query(url, _, selection, args)
        if options.fail_query and url == engine.STATS then error("dead provider", 0) end
        return options.query and options.query(url, selection, args) or {}
    end
    function self.update(_, values) table.insert(self.updates, values); return options.rows or 1 end
    function self.insert(_, values) table.insert(self.inserted, values) end
    function self.bulkInsert(_, list)
        for _, values in ipairs(list) do table.insert(self.inserted, values) end
        return options.bulk_result or #list
    end
    return self
end

-- R01
eq(logic.currentState(3, 10).status, logic.READING, "reading")
eq(logic.currentState(10, 10).status, logic.FINISHED, "last page")
eq(logic.currentState(3, 10, "complete").status, logic.FINISHED, "marked complete")
eq(logic.currentState(3, 10, "abandoned").progress, "3/10", "on hold keeps progress")
-- R02
eq(logic.sidecarState("abandoned", 0.5, 200).progress, "100/200", "on hold")
eq(logic.sidecarState("abandoned", 0.5, 200).status, logic.READING, "on hold status")
eq(logic.sidecarState(nil, 0.25, nil).progress, "25/100", "unknown page count")
eq(logic.sidecarState("complete", nil, nil).progress, "1/1", "complete")
eq(logic.sidecarState("reading", nil, 200), nil, "no evidence")
eq(logic.sidecarState(nil, 0, 200), nil, "never read")

-- Modified UTF-8
local emoji = "a \240\159\147\150 é"
eq(logic.toModifiedUtf8(emoji), "a \237\160\189\237\179\150 é", "surrogates")
eq(logic.fromModifiedUtf8(logic.toModifiedUtf8(emoji)), emoji, "round trip")
eq(logic.toModifiedUtf8("é € ok"), "é € ok", "BMP unchanged")

local book = { path = "/b.epub", uuid = "u1", hash = "h", last_access = 5000 }
local state = { status = logic.READING, progress = "1/2" }

-- R03
local adapter = fake{}
eq(engine.writeProgress(adapter, book, state, 4000, true), false, "older than Onyx")
eq(#adapter.updates, 0, "nothing written")
eq(engine.writeProgress(adapter, book, state, 6000, true), true, "newer")
eq(value(adapter.updates[1], "progress"), "1/2", "progress written")
eq(pcall(engine.writeProgress, fake{ rows = 0 }, book, state, 6000), false, "no row updated")

-- R04
adapter = fake{}
engine.writeEvent(adapter, book, state, "T", nil, 1700000000000)
eq(value(adapter.inserted[1], "type"), 0, "opened event")
eq(value(adapter.inserted[1], "accountId"), nil, "no account")
adapter = fake{ query = function() return { { eventTime = "1" } } end }
engine.writeEvent(adapter, book, { status = logic.FINISHED }, "T", "acc", 1700000000000)
eq(#adapter.inserted, 0, "finished only once")

-- R05
local rows = {}
for i = 1, 45 do rows[i] = { start_time = 1000 + i, page = i, duration = 30, total_pages = 90 } end
rows[45].duration = 4000
adapter = fake{ query = function() return { { eventTime = "1001000" } } end }
eq(engine.writeHistory(adapter, book, rows, "T", "acc"), 44, "existing row skipped")
eq(#adapter.inserted, 44, "all chunks inserted")
eq(value(adapter.inserted[1], "eventTime"), 1002000, "event time in ms")
eq(value(adapter.inserted[1], "readingProgress"), 2 / 90, "ratio")
eq(value(adapter.inserted[44], "durationTime"), 600000, "duration capped")
adapter = fake{ fail_query = true }
eq(pcall(engine.writeHistory, adapter, book, rows), false, "query failure raises")
eq(#adapter.inserted, 0, "no duplicate risk")
eq(pcall(engine.writeHistory, fake{ bulk_result = 0 }, book, rows), false, "partial insert raises")

local first, last = logic.dayBounds(1700000000000)
eq(first <= 1700000000000 and last > 1700000000000, true, "day bounds")

-- R08
local i18n = require("onyxsync_i18n")
eq(i18n.translator("fr")("Book synced."), "Livre synchronisé.", "french")
eq(i18n.translator("fr_CA")("Book synced."), "Livre synchronisé.", "regional variant")
eq(i18n.translator("de")("Book synced."), "Book synced.", "unknown language")
eq(i18n.translator(nil)("Book synced."), "Book synced.", "no language set")

local function specifiers(text)
    local found = {}
    for specifier in text:gmatch("%%%a") do found[#found + 1] = specifier end
    return table.concat(found)
end

local used = {}
for _, path in ipairs({ "main.lua", "_meta.lua" }) do
    for line in io.lines(path) do
        for literal in line:gmatch('_%(("[^"]*")%)') do used[#used + 1] = literal end
    end
end
eq(#used >= 14, true, "strings found")
for _, literal in ipairs(used) do
    local text = (loadstring or load)("return " .. literal)()
    local french = i18n.translations.fr[text]
    eq(french ~= nil, true, "french translation of " .. literal)
    eq(specifiers(french), specifiers(text), "format of " .. literal)
end

print(count .. " checks passed")
