local DataStorage = require("datastorage")
local Device = require("device")
local DocSettings = require("docsettings")
local InfoMessage = require("ui/widget/infomessage")
local LuaSettings = require("luasettings")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")

local logic = require("onyxsync_logic")
local engine = require("onyxsync_engine")
local onyx = require("onyxsync_onyx")

local DATA_DIR = DataStorage:getDataDir() .. "/onyxsync-lite"
local LOG_PATH = DATA_DIR .. "/errors.log"
local STATS_DB = DataStorage:getSettingsDir() .. "/statistics.sqlite3"
local AUTO_SETTING = "onyxsync_lite_auto"
local PAGES_BETWEEN_SYNCS = 5
local MAX_LOG_SIZE = 100 * 1024

local scanning = false

-- SPEC: OnyxsyncLite/Sync.R07
local function logFailure(context, err)
    logger.warn("OnyxSyncLite:", context, tostring(err))
    lfs.mkdir(DATA_DIR)
    if (lfs.attributes(LOG_PATH, "size") or 0) > MAX_LOG_SIZE then
        os.rename(LOG_PATH, LOG_PATH .. ".old")
    end
    local file = io.open(LOG_PATH, "a")
    if file then
        file:write(os.date("%Y-%m-%d %H:%M:%S "), context, ": ", tostring(err), "\n")
        file:close()
    end
end

local state_file

-- Start time of the last statistics row copied for each book
local function watermarks()
    if not state_file then
        lfs.mkdir(DATA_DIR)
        state_file = LuaSettings:open(DATA_DIR .. "/state.lua")
    end
    return state_file
end

local function readStatistics(md5, after)
    if not md5 or not lfs.attributes(STATS_DB) then return {} end
    local SQ3 = require("lua-ljsqlite3/init")
    local conn = SQ3.open(STATS_DB, "ro")
    local rows = {}
    local ok, err = pcall(function()
        local stmt = conn:prepare([[
            SELECT start_time, page, duration, total_pages FROM page_stat_data
            WHERE id_book IN (SELECT id FROM book WHERE md5 = ?) AND start_time > ?
            ORDER BY start_time LIMIT ?]])
        stmt:bind(md5, after, engine.BATCH)
        local row = stmt:step()
        while row do
            table.insert(rows, {
                start_time = tonumber(row[1]), page = tonumber(row[2]),
                duration = tonumber(row[3]), total_pages = tonumber(row[4]),
            })
            row = stmt:step()
        end
        stmt:close()
    end)
    conn:close()
    if not ok then error(err, 0) end
    return rows
end

-- Copies one batch of page times; returns the count and whether more remain
local function copyHistory(book, md5, title, account)
    if not book.uuid then return 0, false end
    local mark = watermarks():readSetting(md5 or "")
    -- A new Onyx id means the library entry was recreated: start over
    local after = mark and mark.doc == book.uuid and mark.last or 0
    local rows = readStatistics(md5, after)
    if not rows[1] then return 0, false end
    local count = engine.writeHistory(onyx, book, rows, title, account)
    watermarks():saveSetting(md5, { doc = book.uuid, last = rows[#rows].start_time })
    watermarks():flush()
    return count, #rows == engine.BATCH
end

local OnyxSyncLite = WidgetContainer:extend{
    name = "onyxsync_lite",
    is_doc_only = false,
}

function OnyxSyncLite:init()
    if not Device:isAndroid() then return end
    self.last_page = 0
    self.sync_task = function() self:sync() end
    self.ui.menu:registerToMainMenu(self)
end

-- Everything is captured while the document is open, so that the sync can also
-- run after it has been closed.
function OnyxSyncLite:snapshot()
    local ui = self.ui
    if not ui or not ui.document then return end
    local page = self.view and self.view.state.page or ui.document:getCurrentPage()
    local flow = ui.document:getPageFlow(page)
    local path = ui.document.file
    local summary = ui.doc_settings:readSetting("summary")
    return {
        path = path,
        md5 = ui.doc_settings:readSetting("partial_md5_checksum") or util.partialMD5(path),
        title = ui.doc_props and ui.doc_props.display_title,
        -- Pages outside the main flow (footnotes...) do not move the progress
        state = flow == 0 and logic.currentState(ui.document:getPageNumberInFlow(page),
            ui.document:getTotalPagesInFlow(flow), summary and summary.status) or nil,
        time = os.time() * 1000,
    }
end

-- The statistics plugin keeps page times in memory: ask it to write them
function OnyxSyncLite:flushStatistics()
    local statistics = self.ui and self.ui.statistics
    if statistics and statistics.insertDB then
        local ok, err = pcall(statistics.insertDB, statistics)
        if not ok then logFailure("statistics flush", err) end
    end
end

-- Returns "ok", "missing" (not in the Onyx library) or "error"
function OnyxSyncLite:push(snapshot)
    local result = "ok"
    local ok, err = pcall(function()
        local book = engine.findBook(onyx, snapshot.path)
        if not book then
            result = "missing"
            return
        end
        local account = engine.accountId(onyx)
        if snapshot.state then
            engine.writeProgress(onyx, book, snapshot.state, snapshot.time)
            engine.writeEvent(onyx, book, snapshot.state, snapshot.title, account, snapshot.time)
        end
        local _, more = copyHistory(book, snapshot.md5, snapshot.title, account)
        if more then
            UIManager:scheduleIn(1, function() self:push(snapshot) end)
        end
        onyx.refreshWidget()
    end)
    if not ok then
        logFailure(snapshot.path, err)
        return "error"
    end
    return result
end

function OnyxSyncLite:sync()
    local snapshot = self:snapshot()
    if not snapshot then return end
    self.last_page = self.view and self.view.state.page or 0
    self:flushStatistics()
    return self:push(snapshot)
end

local function autoSync()
    return G_reader_settings:nilOrTrue(AUTO_SETTING)
end

-- SPEC: OnyxsyncLite/Sync.R06
function OnyxSyncLite:onPageUpdate(page)
    if not self.sync_task or not page or not autoSync() then return end
    if math.abs(page - self.last_page) >= PAGES_BETWEEN_SYNCS then
        UIManager:unschedule(self.sync_task)
        UIManager:scheduleIn(3, self.sync_task)
    end
end

function OnyxSyncLite:syncNow()
    if not self.sync_task or not autoSync() then return end
    UIManager:unschedule(self.sync_task)
    self:sync()
end

function OnyxSyncLite:onSuspend()
    self:syncNow()
end

function OnyxSyncLite:onEndOfBook()
    self:syncNow()
end

function OnyxSyncLite:onCloseDocument()
    if not self.sync_task then return end
    UIManager:unschedule(self.sync_task)
    if not autoSync() then return end
    local snapshot = self:snapshot()
    if not snapshot then return end
    -- The statistics plugin saves the last page in its own handler: run after it
    UIManager:nextTick(function() self:push(snapshot) end)
end

local function listBooks(dir, books)
    local DocumentRegistry = require("document/documentregistry")
    for name in lfs.dir(dir) do
        if name:sub(1, 1) ~= "." and not name:match("%.sdr$") then
            local path = dir .. "/" .. name
            local mode = lfs.attributes(path, "mode")
            if mode == "directory" then
                pcall(listBooks, path, books)
            elseif mode == "file" and DocumentRegistry:hasProvider(path) then
                table.insert(books, path)
            end
        end
    end
    return books
end

-- A book that is not open: only what its sidecar proves, and never over a more
-- recent reading known by Onyx
local function pushClosedBook(path, account)
    if not DocSettings:hasSidecarFile(path) then return "skipped" end
    local settings = DocSettings:open(path)
    local summary = settings:readSetting("summary")
    local state = logic.sidecarState(summary and summary.status,
        settings:readSetting("percent_finished"), settings:readSetting("doc_pages"))
    if not state then return "skipped" end
    local book = engine.findBook(onyx, path)
    if not book then return "missing" end

    local props = settings:readSetting("doc_props")
    local title = props and props.title or path:match("([^/]+)%.[^.]+$")
    local md5 = settings:readSetting("partial_md5_checksum") or util.partialMD5(path)
    local sidecar = DocSettings:findSidecarFile(path)
    local read_at = (sidecar and lfs.attributes(sidecar, "modification") or os.time()) * 1000

    local updated = engine.writeProgress(onyx, book, state, read_at, true)
    if updated then
        engine.writeEvent(onyx, book, state, title, account, read_at)
    end
    local more = true
    while more do
        local _
        _, more = copyHistory(book, md5, title, account)
    end
    return updated and "updated" or "current"
end

function OnyxSyncLite:syncFolder(dir)
    if scanning then return end
    local books = listBooks(dir, {})
    local counts = { updated = 0, current = 0, missing = 0, skipped = 0, error = 0 }
    local account, index, popup = nil, 0, nil
    scanning = true

    local function show(text, timeout)
        if popup then UIManager:close(popup) end
        popup = InfoMessage:new{ text = text, timeout = timeout }
        UIManager:show(popup)
    end

    local function step()
        index = index + 1
        local path = books[index]
        if not path then
            scanning = false
            logger.info("OnyxSyncLite: folder sync", #books, "books, updated", counts.updated, "current", counts.current,
                "skipped", counts.skipped, "missing", counts.missing, "errors", counts.error)
            local ok, err = pcall(onyx.refreshWidget)
            if not ok then logFailure("widget", err) end
            show(string.format(_("Synchro terminée : %d livres\n\nMis à jour : %d\nDéjà à jour : %d\nJamais ouverts : %d\nAbsents d'Onyx : %d\nErreurs : %d"),
                #books, counts.updated, counts.current, counts.skipped, counts.missing, counts.error))
            return
        end
        if index % 10 == 1 then
            show(string.format(_("Synchro Onyx : %d / %d"), index, #books))
        end
        local ok, result = pcall(pushClosedBook, path, account)
        if not ok then
            logFailure(path, result)
            result = "error"
        end
        counts[result] = counts[result] + 1
        UIManager:scheduleIn(0.05, step)
    end

    local ok, id = pcall(engine.accountId, onyx)
    account = ok and id or nil
    step()
end

local function showLog()
    local file = io.open(LOG_PATH, "r")
    local text = file and file:read("*a") or ""
    if file then file:close() end
    if text == "" then
        UIManager:show(InfoMessage:new{ text = _("Aucune erreur enregistrée.") })
        return
    end
    local TextViewer = require("ui/widget/textviewer")
    UIManager:show(TextViewer:new{ title = _("Journal Synchro Onyx"), text = text:sub(-6000) })
end

function OnyxSyncLite:addToMainMenu(menu_items)
    local items = {
        {
            text = _("Synchronisation automatique"),
            checked_func = autoSync,
            callback = function() G_reader_settings:flipNilOrTrue(AUTO_SETTING) end,
        },
    }
    local messages = {
        ok = _("Livre synchronisé."),
        missing = _("Ce livre n'est pas dans la bibliothèque Onyx."),
        error = _("Échec : voir le journal."),
    }
    local function syncBook()
        local result = self:sync()
        if result then UIManager:show(InfoMessage:new{ text = messages[result], timeout = 3 }) end
    end

    if self.ui.document then
        table.insert(items, { text = _("Synchroniser ce livre"), callback = syncBook })
        table.insert(items, {
            text = _("Recopier tout l'historique de ce livre"),
            callback = function()
                local snapshot = self:snapshot()
                if not snapshot then return end
                watermarks():delSetting(snapshot.md5)
                syncBook()
            end,
        })
    else
        table.insert(items, {
            text = _("Synchroniser ce dossier et ses sous-dossiers"),
            callback = function()
                local chooser = self.ui.file_chooser
                if chooser then self:syncFolder(chooser.path) end
            end,
        })
    end
    table.insert(items, { text = _("Voir le journal des erreurs"), keep_menu_open = true, callback = showLog })

    menu_items.onyxsync_lite = {
        text = _("Synchro Onyx") .. " " .. (self.version or ""),
        sorting_hint = "tools",
        sub_item_table = items,
    }
end

return OnyxSyncLite
