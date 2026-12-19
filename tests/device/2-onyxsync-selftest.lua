-- On-device check of the installed plugin, run once when onyxsync-lite/selftest exists.
-- Copy this file to koreader/patches/, create the trigger file, restart KOReader, then read
-- onyxsync-lite/selftest.log. It inserts statistics rows dated 1970 that must be deleted
-- afterwards, with the book id printed on the "done" line:
--   adb shell 'content delete --uri content://com.onyx.kreader.statistics.provider/OnyxStatisticsModel
--     --where "docId=\'<id>\' AND eventTime<=100000"'
local DataStorage = require("datastorage")
local UIManager = require("ui/uimanager")

local DIR = DataStorage:getDataDir() .. "/onyxsync-lite"
local TRIGGER = DIR .. "/selftest"
local trigger = io.open(TRIGGER, "r")
if not trigger then return end
trigger:close()

local function log(...)
    local file = io.open(DIR .. "/selftest.log", "a")
    if not file then return end
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    file:write(table.concat(parts, " "), "\n")
    file:close()
end

local function run()
    local plugin_path = DataStorage:getDataDir() .. "/plugins/onyxsync-lite.koplugin/?.lua;"
    local previous = package.path
    package.path = plugin_path .. previous
    local engine, onyx = require("onyxsync_engine"), require("onyxsync_onyx")
    package.path = previous

    local ReaderUI = require("apps/reader/readerui")
    local ui = ReaderUI.instance
    assert(ui and ui.document, "open a book before running the self-test")
    local plugin = ui["onyxsync-lite"] or ui.onyxsync_lite
    assert(plugin, "plugin not loaded")
    log("plugin version", plugin.version)

    local book = assert(engine.findBook(onyx, ui.document.file), "book not in the Onyx library")
    log("book", book.path, "account", engine.accountId(onyx) and "yes" or "none")

    local selection, args = "docId = ? AND eventTime <= ?", { book.uuid, "100000" }
    local function probeRows() return onyx.query(engine.STATS, { "title", "currPage", "path" }, selection, args) end
    assert(#probeRows() == 0, "1970 rows already there")
    local rows = {}
    for i = 1, 45 do rows[i] = { start_time = i, page = i, duration = 1, total_pages = 45 } end
    local title = "Self-test \240\159\147\150 é"
    log("inserted", engine.writeHistory(onyx, book, rows, title))
    local found = probeRows()
    log("read back", #found, "title intact", found[1] and found[1].title == title)
    log("second run inserts", engine.writeHistory(onyx, book, rows, title))

    log("sync current book:", plugin:sync())
    plugin:syncFolder((ui.document.file:match("^(.*)/")))
    log("done", book.uuid)
end

UIManager:scheduleIn(8, function()
    os.remove(TRIGGER)
    local function attempt()
        local ok, err = pcall(run)
        if not ok then log("FAIL", err) end
    end
    local ReaderUI = require("apps/reader/readerui")
    if ReaderUI.instance then return attempt() end
    ReaderUI:showReader(G_reader_settings:readSetting("lastfile"))
    UIManager:scheduleIn(8, attempt)
end)
