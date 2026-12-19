-- What gets written to Onyx. The adapter (see onyxsync_onyx.lua) is injected so
-- that these rules run against a fake one in the tests.
local logic = require("onyxsync_logic")

local M = {}

M.METADATA = "content://com.onyx.content.database.ContentProvider/Metadata"
M.STATS = "content://com.onyx.kreader.statistics.provider/OnyxStatisticsModel"
M.ACCOUNT = "content://com.onyx.account.database.ContentProvider.KSyncAccountContentProvider/OnyxAccountModel"

local TYPE_OPENED, TYPE_READ_TIME, TYPE_FINISH = 0, 1, 6
local MAX_PAGE_DURATION_MS = 600000
local CHUNK = 20
M.BATCH = 200

function M.findBook(adapter, path)
    local row = adapter.query(M.METADATA, { "uuid", "hashTag", "lastAccess" }, "nativeAbsolutePath = ?", { path })[1]
    if not row then return nil end
    return { path = path, uuid = row.uuid, hash = row.hashTag, last_access = tonumber(row.lastAccess) or 0 }
end

function M.accountId(adapter)
    -- No account is a normal situation: statistics are then stored without one
    local ok, rows = pcall(adapter.query, M.ACCOUNT, { "accountId" }, "loggedIn = ?", { "1" })
    return ok and rows[1] and rows[1].accountId or nil
end

-- Returns false when Onyx already knows a more recent reading of the book.
-- SPEC: OnyxsyncLite/Sync.R03
function M.writeProgress(adapter, book, state, last_access, only_if_newer)
    if only_if_newer and book.last_access >= last_access then return false end
    local rows = adapter.update(M.METADATA, {
        { "progress", "string", state.progress },
        { "readingStatus", "int", state.status },
        { "lastAccess", "long", last_access },
    }, "nativeAbsolutePath = ?", { book.path })
    if rows < 1 then error("Onyx did not update " .. book.path, 0) end
    return true
end

local function entry(book, title, account, kind, event_time)
    local values = {
        { "type", "int", kind },
        { "status", "int", 0 },
        { "eventTime", "long", event_time },
        { "docId", "string", book.uuid },
        { "path", "string", book.path },
    }
    local optional = { { "md5", book.hash }, { "title", title }, { "accountId", account } }
    for _, pair in ipairs(optional) do
        if pair[2] then table.insert(values, { pair[1], "string", pair[2] }) end
    end
    return values
end

-- "Opened" is recorded once a day and "finished" once per book
-- SPEC: OnyxsyncLite/Sync.R04
function M.writeEvent(adapter, book, state, title, account, event_time)
    if not book.uuid then return end
    local kind, selection, args
    if state.status == logic.FINISHED then
        kind, selection, args = TYPE_FINISH, "docId = ? AND type = ?", { book.uuid, tostring(TYPE_FINISH) }
    else
        kind = TYPE_OPENED
        local first, last = logic.dayBounds(event_time)
        selection = "docId = ? AND type = ? AND eventTime >= ? AND eventTime < ?"
        args = { book.uuid, tostring(kind), string.format("%.0f", first), string.format("%.0f", last) }
    end
    if adapter.query(M.STATS, { "eventTime" }, selection, args)[1] then return end
    local values = entry(book, title, account, kind, event_time)
    if title then table.insert(values, { "name", "string", title }) end
    adapter.insert(M.STATS, values)
end

-- Copies page reading times. rows: { start_time, page, duration, total_pages },
-- sorted by start_time. Any failure raises, so the caller keeps its watermark and
-- retries later instead of inserting duplicates.
-- SPEC: OnyxsyncLite/Sync.R05
function M.writeHistory(adapter, book, rows, title, account)
    if not book.uuid or not rows[1] then return 0 end
    local function ms(seconds) return string.format("%.0f", seconds * 1000) end
    local found = adapter.query(M.STATS, { "eventTime" },
        "docId = ? AND type = ? AND eventTime >= ? AND eventTime <= ?",
        { book.uuid, tostring(TYPE_READ_TIME), ms(rows[1].start_time), ms(rows[#rows].start_time) })
    local existing = {}
    for _, row in ipairs(found) do existing[tonumber(row.eventTime)] = true end

    local missing = {}
    for _, row in ipairs(rows) do
        local event_time = row.start_time * 1000
        if not existing[event_time] then
            existing[event_time] = true
            local values = entry(book, title, account, TYPE_READ_TIME, event_time)
            local total = row.total_pages or 0
            table.insert(values, { "durationTime", "long", math.min(row.duration * 1000, MAX_PAGE_DURATION_MS) })
            table.insert(values, { "currPage", "int", row.page })
            table.insert(values, { "lastPage", "int", total })
            table.insert(values, { "readingProgress", "float", total > 0 and row.page / total or 0 })
            table.insert(missing, values)
        end
    end

    for first = 1, #missing, CHUNK do
        local chunk = {}
        for i = first, math.min(first + CHUNK - 1, #missing) do table.insert(chunk, missing[i]) end
        local inserted = adapter.bulkInsert(M.STATS, chunk)
        if inserted ~= #chunk then
            error(string.format("Onyx inserted %d of %d statistics rows", inserted, #chunk), 0)
        end
    end
    return #missing
end

return M
