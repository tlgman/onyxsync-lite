-- Pure rules: no KOReader or Android dependency, so they can be tested anywhere.
local M = {}

M.READING = 1
M.FINISHED = 2

local function format(page, total)
    return string.format("%d/%d", page, total)
end

-- SPEC: OnyxsyncLite/Sync.R01
function M.currentState(page, total, summary_status)
    local finished = summary_status == "complete" or page >= total
    return { status = finished and M.FINISHED or M.READING, progress = format(page, total) }
end

-- State of a book that is not open, from its sidecar. nil means "nothing to tell
-- Onyx": the plugin never resets a book to unread.
-- SPEC: OnyxsyncLite/Sync.R02
function M.sidecarState(summary_status, percent, pages)
    pages = pages and pages > 0 and pages or nil
    if summary_status == "complete" then
        return { status = M.FINISHED, progress = pages and format(pages, pages) or "1/1" }
    end
    if not percent or percent <= 0 then return nil end
    local total = pages or 100
    local page = math.min(total, math.floor(percent * total + 0.5))
    return { status = M.READING, progress = format(page, total) }
end

function M.dayBounds(timestamp_ms)
    local date = os.date("*t", math.floor(timestamp_ms / 1000))
    date.hour, date.min, date.sec, date.isdst = 0, 0, 0, nil
    local first = os.time(date)
    date.day = date.day + 1
    return first * 1000, os.time(date) * 1000
end

-- Java expects "modified UTF-8": characters outside the BMP (emojis) must be sent
-- as two surrogates of three bytes each, otherwise the VM aborts the process.
function M.toModifiedUtf8(value)
    return (value:gsub("[\240-\244][\128-\191][\128-\191][\128-\191]", function(char)
        local b1, b2, b3, b4 = char:byte(1, 4)
        local code = (b1 % 8) * 262144 + (b2 % 64) * 4096 + (b3 % 64) * 64 + (b4 % 64) - 65536
        local function surrogate(unit)
            return string.char(224 + math.floor(unit / 4096), 128 + math.floor(unit / 64) % 64, 128 + unit % 64)
        end
        return surrogate(55296 + math.floor(code / 1024)) .. surrogate(56320 + code % 1024)
    end))
end

function M.fromModifiedUtf8(value)
    return (value:gsub("\237([\160-\175])([\128-\191])\237([\176-\191])([\128-\191])", function(h1, h2, l1, l2)
        local high = (h1:byte() - 160) * 64 + h2:byte() - 128
        local low = (l1:byte() - 176) * 64 + l2:byte() - 128
        local code = 65536 + high * 1024 + low
        return string.char(240 + math.floor(code / 262144), 128 + math.floor(code / 4096) % 64,
            128 + math.floor(code / 64) % 64, 128 + code % 64)
    end))
end

return M
