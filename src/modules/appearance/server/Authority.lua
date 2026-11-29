-- WinterHome Appearance Design Center: pure, dependency-injected session,
-- quote, idempotency, and commit authority (Kahlua-safe: no global next()).
local A = {}

function A.new(deps)
    local self = {
        sessions = {},
        deps = deps,
    }

    local function pruneExpired()
        local now = deps.now()
        for k, s in pairs(self.sessions) do
            if now > s.expires and s.phase ~= "committing" then
                self.sessions[k] = nil
            end
        end
    end

    local function checkSession(player, args)
        if not player or (deps.isDead and deps.isDead(player)) then
            return nil, "player_dead"
        end
        if type(args) ~= "table" or type(args.session) ~= "string" or #args.session == 0 or #args.session > 80 then
            return nil, "invalid"
        end
        local key = deps.key(player)
        local s = self.sessions[key]
        if not s or s.id ~= args.session or s.player ~= player then
            return nil, "expired"
        end
        if deps.onlineID and s.onlineID ~= deps.onlineID(player) then
            return nil, "expired"
        end
        if deps.now() > s.expires then
            if s.phase ~= "committing" then
                self.sessions[key] = nil
            end
            return nil, "expired"
        end
        if not deps.authorize(player, args, s) then
            return nil, "unauthorized"
        end
        return s
    end

    function self:open(player, npcID, actionID)
        if not player or (deps.isDead and deps.isDead(player)) then
            return nil, "player_dead"
        end
        pruneExpired()
        local key = deps.key(player)
        local old = self.sessions[key]
        if old and old.phase == "committing" then
            return nil, "busy"
        end
        local base = deps.read(player)
        local ttl = deps.sessionTTLMs or 120000
        local s = {
            id = deps.uuid(),
            player = player,
            onlineID = deps.onlineID and deps.onlineID(player) or nil,
            npcID = npcID,
            actionID = actionID,
            base = base,
            expires = deps.now() + ttl,
            phase = "open",
        }
        self.sessions[key] = s
        return s
    end

    function self:quote(player, args)
        local s, why = checkSession(player, args)
        if not s then return nil, why end
        if s.phase == "committing" then return nil, "busy" end
        if s.phase == "done" then return nil, "already_processed" end

        s.quote = nil
        if not deps.equal(s.base, deps.read(player)) then
            return nil, "appearance_changed"
        end
        local prices = deps.prices()
        local q, err = deps.quote(s.base, args.delta, deps.catalog(player), prices)
        if not q then return nil, err end

        s.quote = {
            id = deps.uuid(),
            delta = deps.delta(s.base, q.target),
            total = q.total,
            target = q.target,
        }
        return {
            quote = s.quote.id,
            total = q.total,
            changes = q.changes,
            prices = prices,
            balance = deps.balance(player),
            target = q.target,
        }
    end

    function self:confirm(player, args)
        local s, why = checkSession(player, args)
        if not s then return nil, why end

        local confirmId = type(args.confirmId) == "string" and #args.confirmId > 0 and #args.confirmId <= 80 and args.confirmId or nil
        if s.phase == "done" then
            if (confirmId and confirmId == s.completedConfirmId)
                or (type(args.quote) == "string" and args.quote == s.completedQuote) then
                return s.result
            end
            return nil, "already_processed"
        end
        if s.phase == "committing" then
            return nil, "busy"
        end

        if not deps.equal(s.base, deps.read(player)) then
            return nil, "appearance_changed"
        end

        local rawDelta = nil
        local expectedQuote = nil
        if type(args.quote) == "string" and args.quote ~= "" then
            if not s.quote or args.quote ~= s.quote.id then
                return nil, "quote_expired"
            end
            expectedQuote = s.quote
            rawDelta = s.quote.delta
        elseif type(args.delta) == "table" then
            rawDelta = args.delta
        else
            return nil, "invalid"
        end

        local prices = deps.prices()
        local fresh, err = deps.quote(s.base, rawDelta, deps.catalog(player), prices)
        if not fresh then return nil, err end

        if expectedQuote and (fresh.total ~= expectedQuote.total or not deps.equal(fresh.target, expectedQuote.target)) then
            s.quote = nil
            return nil, "price_changed", { prices = prices, total = fresh.total }
        end

        if type(args.expectedTotal) == "number" and args.expectedTotal ~= fresh.total then
            return nil, "price_changed", { prices = prices, total = fresh.total }
        end

        local hasAnyChange = false
        for _ in pairs(fresh.changes) do
            hasAnyChange = true
            break
        end
        if not hasAnyChange then
            return nil, "no_changes"
        end

        local currentBalance = deps.balance(player)
        if currentBalance == nil then
            return nil, "economy_unavailable"
        end
        if currentBalance < fresh.total then
            return nil, "insufficient", { balance = currentBalance, total = fresh.total }
        end

        if not deps.commit then
            return nil, "service_error"
        end

        s.phase = "committing"
        local ok, result, commitErr = pcall(deps.commit, player, s.id, fresh)
        if not ok or not result then
            s.phase = "open"
            return nil, (ok and commitErr) or "apply_failed"
        end

        s.phase = "done"
        s.completedConfirmId = confirmId
        s.completedQuote = expectedQuote and expectedQuote.id or nil
        s.result = result
        return result
    end

    function self:cancel(player, args)
        if not player or type(args) ~= "table" then return end
        local key = deps.key(player)
        local s = self.sessions[key]
        if s and s.id == args.session and s.player == player and s.phase ~= "committing" then
            self.sessions[key] = nil
        end
    end

    return self
end

return A
