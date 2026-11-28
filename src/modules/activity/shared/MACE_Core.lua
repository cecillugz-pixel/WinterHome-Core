MACE_Core = MACE_Core or {}
local C = MACE_Core
C.MODULE = "MewrenActivityEvents"
C.DATA_KEY = "NoticeBoardActivities_v1"
C.MAX_EVENTS = 64
C.MAX_REWARDS = 8
C.MAX_ITEMS = 100

function C.validId(id)
    return type(id) == "string" and #id > 0 and #id <= 48
        and string.match(id, "^[%w_%-]+$") ~= nil
end

function C.integer(n, min, max)
    return type(n) == "number" and n == math.floor(n) and n >= min and n <= max
end

-- Pure Lua Gregorian civil date from Unix seconds (no os.date / host timezone dependency).
function C.utcDate(timestamp)
    local sec = math.floor(tonumber(timestamp) or 0)
    local days = math.floor(sec / 86400)
    local rem = sec - days * 86400
    local hour = math.floor(rem / 3600)
    local min = math.floor((rem % 3600) / 60)
    local second = rem % 60
    -- Howard Hinnant's civil-from-days algorithm (exact for all proleptic Gregorian dates).
    local z = days + 719468
    local era = math.floor((z >= 0 and z or z - 146096) / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local y = yoe + era * 400
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = mp + (mp < 10 and 3 or -9)
    if m <= 2 then y = y + 1 end
    return { year = y, month = m, day = d, hour = hour, min = min, sec = second }
end

function C.formatLocalTime(timestamp, offsetMinutes)
    local d = C.utcDate((tonumber(timestamp) or 0) + (offsetMinutes or 480) * 60)
    return string.format("%04d-%02d-%02d %02d:%02d", d.year, d.month, d.day, d.hour, d.min)
end

-- UTC periods. Do not use server-local timezone or the player's clock.
function C.period(mode, now)
    if mode == "DAILY" then return math.floor(now / 86400) end
    if mode == "WEEKLY" then return math.floor((now + 3 * 86400) / (7 * 86400)) end
    return 0
end

-- Supports both same-day (startMinute < endMinute) and cross-midnight (startMinute > endMinute) windows.
function C.effectInHours(event, now)
    local h = event.dailyHours
    if not h then return true end
    local minute = ((now + (event.utcOffsetMinutes or 480) * 60) % 86400) / 60
    if h.startMinute < h.endMinute then
        return minute >= h.startMinute and minute < h.endMinute
    end
    return minute >= h.startMinute or minute < h.endMinute
end

-- Compute public display projection for an effect with dailyHours, strictly clamped to [e.startAt, e.endAt].
function C.effectDailyWindow(e, now)
    local h = e.dailyHours
    local offset = (e.utcOffsetMinutes or 480) * 60
    local day = math.floor((now + offset) / 86400) * 86400 - offset
    local durMin = h.endMinute > h.startMinute and (h.endMinute - h.startMinute) or (1440 - h.startMinute + h.endMinute)
    local schedule = { type = "DAILY", hour = math.floor(h.startMinute / 60), minute = h.startMinute % 60,
        durationSeconds = durMin * 60, utcOffsetMinutes = e.utcOffsetMinutes }
    local out = { code = e.code, startAt = e.startAt, endAt = e.endAt, schedule = schedule }
    if e.code ~= "active" and e.code ~= "outside_hours" then
        return out
    end
    local startAt = day + h.startMinute * 60
    local endAt = startAt + durMin * 60
    if h.startMinute > h.endMinute and now < day + h.endMinute * 60 then
        startAt = startAt - 86400; endAt = day + h.endMinute * 60
    end
    local clampedStart = e.startAt and math.max(e.startAt, startAt) or startAt
    local clampedEnd = e.endAt and math.min(e.endAt, endAt) or endAt
    if clampedStart < clampedEnd then
        out.startAt = clampedStart
        out.endAt = clampedEnd
    else
        -- Today's daily window does not overlap the overall effect validity range; keep real overall bounds.
        out.startAt = e.startAt
        out.endAt = e.endAt
    end
    local nextStart = now < startAt and startAt or (startAt + 86400)
    if e.startAt and nextStart < e.startAt then nextStart = e.startAt end
    local hasNext = not e.endAt or nextStart < e.endAt
    out.nextAt = hasNext and nextStart or nil
    if e.code == "active" then
        out.code = "active"
    elseif hasNext then
        out.code = "outside_hours"
    else
        out.code = "ended"
    end
    return out
end

function C.claimKey(event, player, account, now)
    local mode = event.claim.mode
    -- Historical ONCE_CHARACTER definitions now share the Steam-account quota.
    -- Character identity is only used by progress sampling, never reward limits.
    if mode == "ONCE_CHARACTER" then return "account:" .. account end
    if mode == "MONTHLY" then
        local d = C.utcDate(now)
        return "account:" .. account .. ":MONTHLY:" .. d.year .. ":" .. d.month
    end
    if mode == "DAILY" or mode == "WEEKLY" then
        local periodTime = now
        if mode == "DAILY" and event.claim.utcOffsetMinutes then
            periodTime = periodTime + event.claim.utcOffsetMinutes * 60
        end
        return "account:" .. account .. ":" .. mode .. ":" .. tostring(C.period(mode, periodTime))
    end
    return "account:" .. account
end

function C.limitState(event, record, now)
    local count = record and record.count or 0
    local mode = event.claim.mode
    if mode == "DAILY" and count >= (event.claim.maxPerDay or 1) then return "claimed" end
    if mode ~= "DAILY" and mode ~= "REPEATABLE" and count > 0 then return "claimed" end
    if mode == "REPEATABLE" then
        local max = event.claim.maxTotal
        if max and count >= max then return "claimed" end
        local last = record and record.last or 0
        if last > 0 and now < last + (event.claim.cooldownSeconds or 0) then
            return "cooldown"
        end
    end
    return nil
end

return C
