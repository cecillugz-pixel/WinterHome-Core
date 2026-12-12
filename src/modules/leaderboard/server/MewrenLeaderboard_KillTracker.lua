-- Authoritative kill ownership follows NoticeBoardActivities v0.7.0-beta9:
-- remember the native hit's player, then count once at OnZombieDead.
-- No client-reported numbers and no arbitrary kills-per-minute rejection.
local M = {}
local OWNER_KEY = "MewrenLeaderboardKillOwner"
local LIFE_KEY = "MewrenLeaderboardKillLife"
local COUNTED_KEY = "MewrenLeaderboardKillCounted"

local function kindOf(object, className)
    if not object or type(instanceof) ~= "function" then return false end
    return instanceof(object, className) == true
end

function M.new(context)
    local tracker = { sessions = {} }
    local call, number = context.safeCall, context.cleanNumber

    local function identity(p)
        local descriptor = call(p, "getDescriptor")
        local id = call(descriptor, "getID")
        return tonumber(id) and tonumber(id) > 0 and tostring(id) or ""
    end

    local function nativeKills(p)
        local raw = tonumber(call(p, "getZombieKills"))
        if not raw or raw ~= raw or raw < 0 or raw == math.huge then return nil end
        return math.floor(raw)
    end

    function tracker:observe(p, allowDead)
        local name = call(p, "getUsername")
        if not context.nameOk(name) then return nil end
        local e = context.entry(name)
        local state = e.killState
        if state and number(e.totalKills) > number(state.total) then
            state.total = number(e.totalKills)
            context.changed()
        end
        -- A dead player object can stay in the online list until respawning.
        -- It must not re-seed the character that has just been finalized.
        if call(p, "isDead") == true and not allowDead then return state end
        local raw = nativeKills(p)
        local hours = number(call(p, "getHoursSurvived"))
        local character = identity(p)
        local session = self.sessions[name]
        local eligible = context.eligible(p, e)

        if not state then
            local previous = math.floor(number(e.currentKills))
            local current = raw or previous
            local total = math.max(number(e.totalKills), previous)
            -- Upgrade old ledgers without discarding their lifetime totals.
            -- Only a monotonic same-life snapshot can recover an old delta.
            if eligible then
                if current >= previous and hours >= number(e.currentHours) then
                    total = total + (current - previous)
                end
                total = math.max(total, current)
            else
                current = previous
            end
            state = { current = current, total = total, character = character,
                hours = hours, life = 1, dead = false }
            e.killState = state
            context.changed()
        elseif not session or session.player ~= p or state.dead then
            if state.dead and call(p, "isDead") == true then return state end
            -- During one continuous session descriptor IDs may change. Only
            -- a finalized death, or a new object with a changed descriptor
            -- AND lower survival time, is treated as a different character.
            local newLife = state.dead or (character ~= "" and state.character ~= ""
                and character ~= state.character and hours < number(state.hours))
            if newLife then
                state.current = eligible and (raw or 0) or 0
                if eligible then state.total = number(state.total) + state.current end
                state.life = math.floor(number(state.life)) + 1
                state.dead = false
                state.hours = hours
            elseif eligible and raw and raw > number(state.current) then
                -- Reconnect/restart recovery only. Once an online session is
                -- established, native totals never add to death-event totals.
                state.total = number(state.total) + raw - number(state.current)
                state.current = raw
            end
            state.character = character
            context.changed()
        end
        state.hours = math.max(number(state.hours), hours)
        self.sessions[name] = { player = p }
        return state, name
    end

    function tracker:sampleOnline(eachOnline)
        local seen = {}
        eachOnline(function(p)
            local _, name = self:observe(p)
            if name then seen[name] = true end
        end)
        for name in pairs(self.sessions) do
            if not seen[name] then self.sessions[name] = nil end
        end
    end

    function tracker:onZombieCreate(zombie)
        if not kindOf(zombie, "IsoZombie") then return end
        if zombie.hasModData and not zombie:hasModData() then return end
        local data = call(zombie, "getModData")
        if not data then return end
        -- A pooled zombie is a new life. Keep player totals and other modules'
        -- markers intact; reset only this tracker's per-zombie state.
        data[OWNER_KEY], data[LIFE_KEY], data[COUNTED_KEY] = nil, nil, nil
    end

    function tracker:onHitZombie(zombie, attacker)
        if not kindOf(zombie, "IsoZombie") or not kindOf(attacker, "IsoPlayer") then return end
        local data = call(zombie, "getModData")
        if not data or data[COUNTED_KEY] then return end
        local state, name = self:observe(attacker)
        if state and name and not state.dead then
            data[OWNER_KEY], data[LIFE_KEY] = name, state.life
        end
    end

    function tracker:onWeaponHitCharacter(attacker, target)
        -- Also covers boss mods whose damage is applied at this native event.
        self:onHitZombie(target, attacker)
    end

    function tracker:onZombieDead(zombie)
        if not kindOf(zombie, "IsoZombie") then return end
        if zombie.hasModData and not zombie:hasModData() then return end
        local data = call(zombie, "getModData")
        if not data or data[COUNTED_KEY] then return end
        local name, life = data[OWNER_KEY], data[LIFE_KEY]
        data[OWNER_KEY], data[LIFE_KEY] = nil, nil
        if not context.nameOk(name) then return end
        local p = context.onlinePlayer(name)
        if not p then return end
        local state = self:observe(p)
        if not state or state.dead or state.life ~= life then return end
        -- The marker is on this corpse, not a recycled online zombie ID.
        -- It is independent of the activity mod's own deduplication marker.
        data[COUNTED_KEY] = true
        local e = context.entry(name)
        if not context.eligible(p, e) then return end
        state.current = number(state.current) + 1
        state.total = number(state.total) + 1
        if context.onKill then context.onKill(p) end
        context.changed()
    end

    function tracker:finishLife(p)
        local state = self:observe(p, true)
        if not state or state.dead then return state, false end
        state.current, state.hours, state.dead = 0, 0, true
        context.changed()
        return state, true
    end

    return tracker
end

return M
