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

-- UTC periods. Do not use server-local timezone or the player's clock.
function C.period(mode, now)
    if mode == "DAILY" then return math.floor(now / 86400) end
    if mode == "WEEKLY" then return math.floor((now + 3 * 86400) / (7 * 86400)) end
    return 0
end

function C.effectInHours(event,now)
    if not event.dailyHours then return true end
    local minute=((now+(event.utcOffsetMinutes or 480)*60)%86400)/60
    return minute>=event.dailyHours.startMinute and minute<event.dailyHours.endMinute
end

function C.claimKey(event, player, account, now)
    local mode = event.claim.mode
    -- Historical ONCE_CHARACTER definitions now share the Steam-account quota.
    -- Character identity is only used by progress sampling, never reward limits.
    if mode == "ONCE_CHARACTER" then return "account:" .. account end
    if mode == "MONTHLY" then
        local d = os.date("!*t", now)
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
