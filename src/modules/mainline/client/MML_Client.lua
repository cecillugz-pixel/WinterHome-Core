-- WinterHome Survivor Handbook V3.2 client view (Rev 3.3).
-- Adapts directly to the real MAC_TaskJournal.Base and MML_JournalStyle interfaces.
-- Zero polling loops; zero hardcoded player-facing Chinese strings (pure getText keys);
-- supports all 15 chapters, current-chapter auto-focus, Chapter 8 parallel mode,
-- unopened Ch 11-15 notice, separated legacy recheck vs claim actions,
-- progress delta sync, and HUD red-dot updates via MAC_TaskNotifications.
if isServer and isServer() then return {} end

local T = require "MewrenActivity/MAC_Transport"
local Core = require "MewrenActivity/Mainline/MML_Core"
local Notifications = require "MewrenActivity/MAC_TaskNotifications"
local Style = require "MewrenActivity/Mainline/MML_JournalStyle"
local Journal = require "MewrenActivity/MAC_TaskJournal"
local caption, lines, button, section, rule = Journal.caption, Journal.lines, Journal.button, Journal.section, Journal.rule
local colors = Style.colors

MML_Client = MML_Client or {}
local C = MML_Client
if C.loaded then return C end
C.loaded = true

local data, view, requestedAt, actedAt = nil, nil, -10000, -10000
C.state = nil
C.view = nil

local function nowMs()
    if getTimestampMs then return getTimestampMs() end
    return os.time() * 1000
end

local function tr(key)
    if getText then
        return getText(key)
    end
    return key
end

local function resolveRewards(rewards)
    if type(rewards) ~= "table" then return {} end
    local out = {}
    for i, r in ipairs(rewards) do
        if type(r) == "table" and type(r.label) == "string" and r.label:match("^IGUI_") then
            local cp = {}
            for k, v in pairs(r) do cp[k] = v end
            cp.label = tr(r.label)
            out[i] = cp
        else
            out[i] = r
        end
    end
    return out
end

local function formatServerMessage(code)
    if type(code) ~= "string" or code == "" then return nil, nil end
    -- Ordinary progress updates are NOT errors; never show a red banner for them.
    if code == "progress_updated" then return nil, nil end
    if code == "missing_items" then
        return tr("IGUI_MewrenTasks_NoItems"), colors.Danger
    elseif code == "review_required" then
        return tr("IGUI_MewrenTasks_ReviewRequired"), colors.Danger
    elseif code == "max_claimed" then
        return tr("IGUI_MewrenMainline_MaxClaimed"), colors.Danger
    elseif code == "inventory_full" or code == "wallet_full" or code == "balance_full" or code == "not_enough_space" then
        return tr("IGUI_MewrenTasks_WalletFull"), colors.Danger
    elseif code == "modstorage_unavailable" then
        return tr("IGUI_MewrenMainline_StorageUnavailable"), colors.Danger
    elseif code == "corrupt_save" then
        return tr("IGUI_MewrenMainline_SaveCorrupt"), colors.Danger
    elseif code == "storage_io_error" or code == "storage_error" or code:match("^storage_error:") or code == "archive_write_failed" then
        return tr("IGUI_MewrenTasks_StorageError"), colors.Danger
    elseif code == "identity_unavailable" then
        return tr("IGUI_MewrenMainline_Text006"), colors.Danger
    elseif code == "config_unavailable" then
        return tr("IGUI_MewrenMainline_Text010"), colors.Danger
    elseif code == "busy" then
        return tr("IGUI_MewrenTasks_Busy"), colors.Action
    elseif code == "not_completed" then
        return tr("IGUI_MewrenTasks_GoalIncomplete"), colors.Danger
    elseif code == "submitted" then
        return tr("IGUI_MewrenTasks_Submitted"), colors.Success
    elseif code == "claimed" or code == "legacy_claimed" then
        return tr("IGUI_MewrenMainline_ClaimedOk"), colors.Success
    elseif code == "legacy_rechecked_settled" then
        return tr("IGUI_MewrenMainline_LegacyRecheckedSettled"), colors.Success
    elseif code == "legacy_rechecked_ready" then
        return tr("IGUI_MewrenMainline_LegacyRecheckedReady"), colors.Success
    elseif code == "confirmed" then
        return tr("IGUI_MewrenMainline_ConfirmedOk"), colors.Success
    elseif code == "reward_resolved" or code == "submission_resolved" then
        return tr("IGUI_MewrenMainline_ResolvedOk"), colors.Success
    elseif code == "chapter_unopened" then
        return tr("IGUI_MewrenMainline_Unopened"), colors.Danger
    elseif code == "already_completed" then
        return tr("IGUI_MewrenTasks_GoalReady"), colors.Success
    elseif code == "already_claimed" then
        return tr("IGUI_MewrenTasks_AlreadyClaimed"), colors.Action
    else
        -- Never expose raw internal error codes or file paths to players
        return tr("IGUI_MewrenMainline_Text036"), colors.Danger
    end
end

local function send(kind, args)
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    if not player then return end
    return T.send(player, Core.MODULE, kind, args or {})
end

local function computeClaimableCount(st)
    if type(st) ~= "table" then return 0 end
    local count = 0
    if type(st.pendingLegacy) == "table" then
        for _, leg in ipairs(st.pendingLegacy) do
            if leg.status ~= "review" then count = count + 1 end
        end
    end
    if type(st.chapters) == "table" then
        for _, ch in ipairs(st.chapters) do
            if ch.available and type(ch.tasks) == "table" then
                for _, t in ipairs(ch.tasks) do
                    if t.claimable then count = count + 1 end
                end
            end
        end
    end
    return count
end

local function syncNotifications(st)
    if type(st) ~= "table" then return end
    local count = type(st.claimableCount) == "number" and st.claimableCount or computeClaimableCount(st)
    Notifications.update("main", {
        claimableCount = count,
        configured = st.configured ~= false,
        enabled = st.enabled ~= false,
        error = st.error,
    })
end

Notifications.register("main", function() send("attention") end)

function C.hasClaimableRewards()
    return Notifications.hasRewards("main")
end

function C.request(force)
    local now = nowMs()
    if not force and now >= requestedAt and (now - requestedAt) < 500 then return end
    requestedAt = now
    send("status")
end

local function findChapterById(st, chId)
    for idx, ch in ipairs(st and st.chapters or {}) do
        if ch.id == chId then return ch, idx end
    end
    return nil, nil
end

local function findTaskById(st, taskId)
    for idx, ch in ipairs(st and st.chapters or {}) do
        for _, t in ipairs(ch.tasks or {}) do
            if t.id == taskId then return t, ch, idx end
        end
    end
    return nil, nil, nil
end

local function findLegacyById(st, legacyId)
    for _, leg in ipairs(st and st.pendingLegacy or {}) do
        if leg.legacyId == legacyId then return leg end
    end
    return nil
end

local function bestTaskInChapter(ch)
    if not ch or type(ch.tasks) ~= "table" or #ch.tasks == 0 then return nil end
    for _, t in ipairs(ch.tasks) do
        if t.claimable then return t.id end
    end
    for _, t in ipairs(ch.tasks) do
        if t.status == "active" then return t.id end
    end
    return ch.tasks[1].id
end

local function preferredSelection(st)
    if type(st) ~= "table" or type(st.chapters) ~= "table" or #st.chapters == 0 then return nil end
    local curIdx = tonumber(st.currentChapterIdx) or 1
    local curCh = st.chapters[curIdx]
    if curCh then
        if curCh.available then
            local tid = bestTaskInChapter(curCh)
            if tid then return "task:" .. tid end
        else
            return "chapter:" .. curCh.id
        end
    end
    for _, ch in ipairs(st.chapters) do
        if ch.available then
            for _, t in ipairs(ch.tasks or {}) do
                if t.claimable then return "task:" .. t.id end
            end
        end
    end
    for _, leg in ipairs(st.pendingLegacy or {}) do
        if leg.status ~= "review" then return "legacy:" .. leg.legacyId end
    end
    local first = st.chapters[1]
    if first and first.tasks and first.tasks[1] then
        return "task:" .. first.tasks[1].id
    end
    return first and ("chapter:" .. first.id) or nil
end

MML_View = Journal.Base:derive("MML_View")
local V = MML_View

function V:new(owner)
    local o = Journal.Base.new(self, owner)
    o.expanded = {}
    o.autoFocus = true
    return o
end

function V:isChapterExpanded(ch, idx)
    if not ch then return false end
    if self.expanded[ch.id] ~= nil then return self.expanded[ch.id] end
    local curIdx = data and tonumber(data.currentChapterIdx) or 1
    return idx == curIdx
end

function V:action(url)
    if type(url) ~= "string" then return end
    local selectKey = url:match("^mainline://select/(.+)$")
    if selectKey then
        self.selected = selectKey
        self.feedbackText = nil
        self.feedbackColor = nil
        if self.document then self.document.offset = 0 end
        if self.reward then self.reward.offset = 0 end
        self.autoFocus = false
        self:rebuild()
        return
    end
    local expandId = url:match("^mainline://expand/(.+)$")
    if expandId then
        local ch, idx = findChapterById(data, expandId)
        if not ch then return end
        local nextState = not self:isChapterExpanded(ch, idx)
        self.expanded[ch.id] = nextState
        if nextState then
            if ch.available then
                local tid = bestTaskInChapter(ch)
                if tid then self.selected = "task:" .. tid end
            else
                self.selected = "chapter:" .. ch.id
            end
            if self.document then self.document.offset = 0 end
            if self.reward then self.reward.offset = 0 end
        end
        self.autoFocus = false
        self:rebuild()
        return
    end
    local action, targetId = url:match("^mainline://([%w_]+)/(.+)$")
    if not data or (action ~= "claim" and action ~= "claim_legacy" and action ~= "recheck_legacy" and action ~= "submit" and action ~= "confirm") then
        return
    end
    local now = nowMs()
    if now >= actedAt and (now - actedAt) < 600 then return end
    actedAt = now
    if action == "claim_legacy" or action == "recheck_legacy" then
        send(action, { legacyId = targetId })
    else
        send(action, { taskId = targetId })
    end
end

local function taskStatusLabel(status, available)
    if not available or status == "unopened" then return tr("IGUI_MewrenMainline_Unopened") end
    if status == "claimed" then return tr("IGUI_MewrenJournal_Completed") end
    if status == "completed" then return tr("IGUI_MewrenMainline_Text061") end
    if status == "active" then return tr("IGUI_MewrenTasks_StatusInProgress") end
    if status == "migrated_skipped" then return tr("IGUI_MewrenMainline_MigratedSkipped") end
    return tr("IGUI_MewrenJournal_Locked")
end

local function taskNavIcon(t, available)
    if not available or t.status == "unopened" then return "Journal_Lock" end
    if t.status == "claimed" or t.status == "migrated_skipped" then return "Journal_Done" end
    if t.status == "completed" or t.status == "active" then return "Journal_Current" end
    return "Journal_Idle"
end

function V:drawChapterNav(pane, ch, idx, y)
    local expanded = self:isChapterExpanded(ch, idx)
    local total = #(ch.tasks or {})
    local doneCount = 0
    local hasNotice = false
    for _, t in ipairs(ch.tasks or {}) do
        if t.status == "claimed" or t.status == "migrated_skipped" then doneCount = doneCount + 1 end
        if ch.available and t.claimable then hasNotice = true end
    end
    local countText = ch.available and (tostring(doneCount) .. "/" .. tostring(total))
        or tr("IGUI_MewrenMainline_UnopenedShort")
    local isLocked = (not ch.available) or ch.status == "locked"
    local isActive = ch.available and ch.status == "active"
    local isDone = ch.available and ch.status == "completed"

    y = self:navRow(pane, {
        y = y,
        chapter = true,
        active = isActive,
        locked = isLocked,
        done = isDone,
        title = ch.title or ch.id,
        count = countText,
        expanded = expanded,
        notice = hasNotice,
        url = "mainline://expand/" .. ch.id,
    })

    if expanded then
        if not ch.available then
            y = self:navRow(pane, {
                y = y,
                title = tr("IGUI_MewrenMainline_Unopened"),
                icon = "Journal_Lock",
                locked = true,
                selected = (self.selected == "chapter:" .. ch.id),
                url = "mainline://select/chapter:" .. ch.id,
            })
        end
        for _, t in ipairs(ch.tasks or {}) do
            local tDone = (t.status == "claimed" or t.status == "migrated_skipped")
            local tLocked = (not ch.available) or t.status == "locked"
            y = self:navRow(pane, {
                y = y,
                title = string.format("[%s] %s", tostring(t.designId or t.id), tostring(t.title or t.id)),
                done = tDone,
                locked = tLocked,
                icon = taskNavIcon(t, ch.available),
                selected = (self.selected == "task:" .. t.id),
                notice = ch.available and t.claimable == true,
                url = "mainline://select/task:" .. t.id,
            })
        end
    end
    return y + self:px(6)
end

function V:drawTaskDetail(pane, task, ch, dy)
    if not ch.available then
        dy = lines(pane, ch.dependencyNote or tr("IGUI_MewrenMainline_Unopened"),
            self:px(4), dy, 16, colors.Danger, math.floor(pane.contentWidth * 0.90))
        dy = dy + self:px(8)
    end
    if task.guideText and task.guideText ~= "" then
        dy = lines(pane, task.guideText, self:px(4), dy, 16, colors.Text, math.floor(pane.contentWidth * 0.85))
    end
    local progressLabel = taskStatusLabel(task.status, ch.available)
    dy = section(pane, dy + self:px(8), tr("IGUI_MewrenMainline_Text018"), progressLabel)
    local submitUrl = (ch.available and task.canSubmit) and ("mainline://submit/" .. task.id) or nil
    dy = self:drawGoal(pane, {
        label = task.conditionText or task.title or "",
        current = tonumber(task.progress) or 0,
        target = tonumber(task.target) or 1,
    }, dy, submitUrl)
    if ch.available and task.canConfirm then
        button(pane, "mainline://confirm/" .. task.id, self:px(9), dy + self:px(4),
            self:px(140), self:px(32), tr("IGUI_MewrenMainline_Confirm"), false, false)
        dy = dy + self:px(44)
    end

    self:drawRewards(resolveRewards(task.rewards))
    local label, url, disabled
    if not ch.available then
        label = tr("IGUI_MewrenMainline_Unopened")
        disabled = true
    elseif task.claimable then
        label = tr("IGUI_MewrenMainline_Text061")
        url = "mainline://claim/" .. task.id
        disabled = false
    elseif task.status == "claimed" then
        label = tr("IGUI_MewrenMainline_Text021")
        disabled = true
    elseif task.status == "migrated_skipped" then
        label = tr("IGUI_MewrenMainline_MigratedSkipped")
        disabled = true
    elseif task.status == "locked" then
        label = tr("IGUI_MewrenJournal_Locked")
        disabled = true
    else
        label = tr("IGUI_MewrenJournal_NotClaimable")
        disabled = true
    end
    self:drawPrimary(label, url, disabled)
    return dy
end

function V:drawLegacyDetail(pane, leg, dy)
    local isReview = (leg.status == "review")
    local hint = isReview
        and tr("IGUI_MewrenMainline_LegacyReviewHint")
        or tr("IGUI_MewrenMainline_LegacyHint")
    dy = lines(pane, hint, self:px(4), dy, 16, isReview and colors.Danger or colors.Text, math.floor(pane.contentWidth * 0.85))
    self:drawRewards(resolveRewards(leg.rewards))
    local label = isReview and tr("IGUI_MewrenMainline_Recheck") or tr("IGUI_MewrenMainline_Text061")
    local url = (isReview and "mainline://recheck_legacy/" or "mainline://claim_legacy/") .. leg.legacyId
    self:drawPrimary(label, url, false)
    return dy
end

function V:drawChapterOverview(pane, ch, dy)
    local note = ch.dependencyNote or tr("IGUI_MewrenMainline_Unopened")
    dy = lines(pane, note, self:px(4), dy, 16, colors.Danger, math.floor(pane.contentWidth * 0.88))
    dy = section(pane, dy + self:px(10), tr("IGUI_MewrenMainline_ChapterPreview"), tr("IGUI_MewrenMainline_Unopened"))
    for _, t in ipairs(ch.tasks or {}) do
        dy = lines(pane, string.format("[%s] %s", tostring(t.designId or t.id), tostring(t.title or t.id)),
            self:px(12), dy, 15, colors.TextMuted, math.floor(pane.contentWidth * 0.88))
        dy = dy + self:px(4)
    end
    return dy
end

function V:rebuild()
    if not self.list then return end
    local l, p = self.list, self.document
    self.footerVisible = false
    for _, pane in ipairs({ l, self.heading, p, self.reward, self.controls }) do
        if pane then
            if pane.clearRichText then pane:clearRichText() end
            pane.draws = {}
            pane.hits = {}
        end
    end

    local ly, dy = 0, 0
    if not data or type(data.chapters) ~= "table" or #data.chapters == 0 then
        caption(l, tr("IGUI_MewrenMainline_Text047"), self:px(12), self:px(14), 16, colors.TextMuted, l.contentWidth - self:px(20))
        ly = self:px(48)
        self:drawHeader(tr("IGUI_MewrenHUD_Tasks"), "", false)
        local bodyText, bodyColor = tr("IGUI_MewrenMainline_Text047"), colors.TextMuted
        if data and data.error then
            local msg, col = formatServerMessage(tostring(data.error))
            bodyText = msg or tr("IGUI_MewrenMainline_Text036")
            bodyColor = col or colors.Danger
        end
        dy = lines(p, bodyText, self:px(4), dy + self:px(8), 16, bodyColor, p.contentWidth - self:px(16))
    else
        if not self.selected then
            self.selected = preferredSelection(data)
        end

        -- Legacy unclaimed rewards group (only rendered when present)
        if type(data.pendingLegacy) == "table" and #data.pendingLegacy > 0 then
            caption(l, tr("IGUI_MewrenMainline_LegacyPending"), self:px(8), ly + self:px(5), 16, colors.Action, l.contentWidth - self:px(16))
            ly = ly + self:px(30)
            for _, leg in ipairs(data.pendingLegacy) do
                local isReview = (leg.status == "review")
                ly = self:navRow(l, {
                    y = ly,
                    title = leg.title or leg.legacyId,
                    icon = isReview and "Journal_Lock" or "Journal_Current",
                    selected = (self.selected == "legacy:" .. leg.legacyId),
                    notice = not isReview,
                    url = "mainline://select/legacy:" .. leg.legacyId,
                })
            end
            ly = ly + self:px(10)
            rule(l, ly, l.contentWidth)
            ly = ly + self:px(10)
        end

        -- All 15 chapters navigation
        for idx, ch in ipairs(data.chapters) do
            ly = self:drawChapterNav(l, ch, idx, ly)
        end

        -- Right document pane
        if self.feedbackText and self.feedbackText ~= "" then
            dy = lines(p, self.feedbackText, self:px(4), dy, 16, self.feedbackColor or colors.Action, math.floor(p.contentWidth * 0.90))
            dy = dy + self:px(6)
            rule(p, dy, p.contentWidth - self:px(12))
            dy = dy + self:px(10)
        end
        local legacyId = self.selected and self.selected:match("^legacy:(.+)$")
        local taskId = self.selected and self.selected:match("^task:(.+)$")
        local chapterId = self.selected and self.selected:match("^chapter:(.+)$")

        local leg = legacyId and findLegacyById(data, legacyId) or nil
        if leg then
            self:drawHeader(leg.title or leg.legacyId, tr("IGUI_MewrenMainline_LegacyPending"), true)
            dy = self:drawLegacyDetail(p, leg, dy)
        else
            local task, ch = taskId and findTaskById(data, taskId) or nil, nil
            if task then
                task, ch = findTaskById(data, taskId)
                local chLabel = ch.title or ch.id
                if not ch.available then
                    chLabel = chLabel .. tr("IGUI_MewrenJournal_Separator") .. tr("IGUI_MewrenMainline_Unopened")
                elseif ch.parallelMode == "chapter_parallel" then
                    chLabel = chLabel .. tr("IGUI_MewrenJournal_Separator") .. tr("IGUI_MewrenMainline_ChapterParallel")
                end
                self:drawHeader(string.format("[%s] %s", tostring(task.designId or task.id), tostring(task.title or task.id)), chLabel, true)
                dy = self:drawTaskDetail(p, task, ch, dy)
            else
                local overviewCh = chapterId and findChapterById(data, chapterId) or data.chapters[tonumber(data.currentChapterIdx) or 1] or data.chapters[1]
                if overviewCh then
                    self:drawHeader(overviewCh.title or overviewCh.id,
                        overviewCh.available and tr("IGUI_MewrenHUD_Tasks") or tr("IGUI_MewrenMainline_Unopened"),
                        false)
                    dy = self:drawChapterOverview(p, overviewCh, dy)
                end
            end
        end
    end

    l.contentHeight = ly + self:px(12)
    p.contentHeight = dy + self:px(16)
    self.reward:setVisible(self.footerVisible)
    self.controls:setVisible(self.footerVisible)
    for _, pane in ipairs({ l, p, self.reward, self.controls }) do
        pane.offset = math.min(pane.offset, pane:limit())
        pane:positionRichText()
    end
    if self.autoFocus then
        l.offset = 0
        l:positionRichText()
        self.autoFocus = false
    end
end

function C.attach(owner)
    local v = V:new(owner)
    v:initialise()
    v:instantiate()
    v:createChildren()
    v:setWantMouseEvents(true)
    if data and type(data.chapters) == "table" and #data.chapters > 0 then
        v.selected = preferredSelection(data)
        v:rebuild()
    end
    owner:addChild(v)
    owner.mainlineView = v
    view = v
    C.view = v
    v:setVisible(true)
    return v
end

function C.detach(owner)
    local v = (owner and owner.mainlineView) or view
    if v then
        if v.stopDrag then v:stopDrag() end
        for _, pane in ipairs({ v.list, v.heading, v.document, v.reward, v.controls }) do
            if pane and pane.clearRichText then pane:clearRichText() end
        end
        if view == v then
            view = nil
            C.view = nil
        end
    end
    if owner then owner.mainlineView = nil end
end

local function applyProgressDelta(args)
    if type(data) ~= "table" or type(data.chapters) ~= "table" or type(args.taskId) ~= "string" then
        return false
    end
    for _, ch in ipairs(data.chapters) do
        for _, t in ipairs(ch.tasks or {}) do
            if t.id == args.taskId then
                if type(args.progress) == "number" then t.progress = args.progress end
                if type(args.target) == "number" then t.target = args.target end
                if args.completed == true then
                    t.status = "completed"
                    t.claimable = true
                    t.canSubmit = false
                    t.canConfirm = false
                end
                data.claimableCount = computeClaimableCount(data)
                return true
            end
        end
    end
    return false
end

local function receive(module, command, args)
    if module ~= Core.MODULE or type(args) ~= "table" then return end
    if command == "attention" then
        syncNotifications(args)
        return
    end
    if command == "progress" then
        if applyProgressDelta(args) then
            syncNotifications(data)
            if view then view:rebuild() end
        end
        return
    end
    if command ~= "status" then return end

    local old = data
    data = args
    C.state = args
    syncNotifications(args)

    if view then
        if type(args.message) == "string" and args.message ~= "" then
            view.feedbackText, view.feedbackColor = formatServerMessage(args.message)
        end
        local prevIdx = old and tonumber(old.currentChapterIdx) or nil
        local nextIdx = tonumber(args.currentChapterIdx) or 1
        if prevIdx and nextIdx ~= prevIdx then
            local prevCh = old.chapters and old.chapters[prevIdx]
            local nextCh = args.chapters and args.chapters[nextIdx]
            if prevCh then view.expanded[prevCh.id] = false end
            if nextCh then view.expanded[nextCh.id] = true end
            view.selected = preferredSelection(args)
            view.autoFocus = true
        end

        if not view.selected then
            view.selected = preferredSelection(args)
            view.autoFocus = true
        else
            local selTaskId = view.selected:match("^task:(.+)$")
            local selLegacyId = view.selected:match("^legacy:(.+)$")
            if selLegacyId and not findLegacyById(args, selLegacyId) then
                view.selected = preferredSelection(args)
                view.autoFocus = true
            elseif selTaskId and old then
                local before = findTaskById(old, selTaskId)
                local after = findTaskById(args, selTaskId)
                if before and after and after.status == "claimed" and before.status ~= "claimed" then
                    view.selected = preferredSelection(args)
                    view.autoFocus = true
                end
            end
        end
        view:rebuild()
    end
end

T.registerClient(Core.MODULE, receive)
if Events and Events.OnServerCommand then
    Events.OnServerCommand.Add(receive)
end

local function reset()
    data = nil
    C.state = nil
    view = nil
    C.view = nil
    requestedAt = -10000
    actedAt = -10000
end

if Events and Events.OnDisconnect then Events.OnDisconnect.Add(reset) end
if Events and Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(reset) end
if Events and Events.OnCreatePlayer then
    Events.OnCreatePlayer.Add(function(index)
        if index == 0 then reset() end
    end)
end

return C
