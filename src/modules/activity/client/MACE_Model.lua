-- Old activity/campaign state models, independent of the notice-board UI.
require "MewrenActivity/Events/MACE_Core"
local UI=require "MewrenActivity/Events/MACE_Layout"
MACE_Model=MACE_Model or {}
local M=MACE_Model
if M.loaded then return M end
M.loaded=true
local activities,campaigns,uiText={},{},{}
local pending={}
local receivedStatus=false
local serverHealth="pending"
local configError
local uiRows
local function addUI(row) if uiRows then uiRows[#uiRows+1]=row end end
local function t(key,...) return getText("UI_NoticeBoardActivities_"..key,...) end
local function safeMarkdown(s)
    -- The text is sent by the trusted server config, but prevent it becoming
    -- a new link, image or native rich-text tag in the player's notice.
    if type(s) ~= "string" then return "" end
    s = string.gsub(s, "[<>%[%]%(%)!`*_]", "")
    s = string.gsub(s, "[\r\n]", " ")
    return s
end

local function resolveLabel(value)
    if type(value)=="table" then value=value.CN or value.EN or "" end
    if type(value)~="string" then return "" end
    return (value:gsub("[%a][%w_]*",function(key)
        if key:match("^IGUI_") or key:match("^UI_") then return getText(key) end
        return key
    end))
end

local function textFor(key, fallback)
    local custom = uiText[key]
    if type(custom) == "string" then
        return safeMarkdown(resolveLabel(custom))
    end
    return t(fallback)
end

local function groupText(group, key, fallback)
    local values = uiText[group]
    if type(values) == "table"
        and type(values[key]) == "string" then
        return safeMarkdown(resolveLabel(values[key]))
    end
    return t(fallback)
end

local function displayText(a, key, fallback)
    local overrides = a.displayText
    if type(overrides) == "table"
        and type(overrides[key]) == "string" then
        return safeMarkdown(resolveLabel(overrides[key]))
    end
    return textFor(key, fallback)
end

local function activityLabel(value)
    return safeMarkdown(resolveLabel(value))
end

-- A plain newline is a CommonMark soft break and the notice parser merges it.
-- Use the same two-space hard break as ordinary activity progress rows, for
-- every generated text and action row (including the last one).
local function displayRows(rows)
    local result=UI.compact(uiRows or {})
    uiRows=nil
    return result
end

-- Both activity types use these exact row builders for spacing and wording.
local function progressRow(label, current, target, options)
    options = options or {}
    addUI({kind="progress", label=label, current=current, target=target,
        countValue=tostring(current) .. textFor("progressSeparator", "ProgressSeparator") .. tostring(target),
        value=textFor("progressLabel", "ProgressLabel") .. tostring(current)
            .. textFor("progressSeparator", "ProgressSeparator") .. tostring(target),
        done=current >= target, role=options.role, goalKey=options.goalKey,
        goalLabel=options.goalLabel, headers=options.headers})
    return "<RGB:1,1,1> " .. label
        .. textFor("progressLabelSeparator", "ProgressLabelSeparator")
        .. textFor("progressLabel", "ProgressLabel")
        .. tostring(current) .. textFor("progressSeparator", "ProgressSeparator")
        .. tostring(target)
end

local function rewardRow(definition, code, url, pendingKey, options)
    local reward = activityLabel(definition.rewardLabel)
    local result, visible, action
    if code == "ready" then
        if pending[pendingKey] then
            visible = displayText(definition, "processing", "Processing")
            result = "<RGB:1,1,1> " .. visible
        else
            visible = displayText(definition, "claimPrefix", "ClaimPrefix") .. reward
            action = url
            result = "[" .. visible .. "](" .. url .. ")"
        end
    elseif code == "claimed" then
        local claimed = displayText(definition, "claimed", "ClaimedSuffix")
        local mark = textFor("claimedMark", "ClaimedMark")
        local separator = textFor("statusSeparator", "StatusSeparator")
        visible = (mark ~= "" and mark .. " " or "") .. reward
            .. (claimed ~= "" and separator .. claimed or "")
        result = "<RGB:1,1,1> " .. visible
    elseif code == "incomplete" then
        visible = options and options.incomplete
            or displayText(definition, "incomplete", "IncompleteSuffix")
        result = "<RGB:1,1,1> " .. visible
    else
        local status = groupText("status", code, "Status_" .. code)
        local mark = textFor("lockedMark", "LockedMark")
        local separator = textFor("statusSeparator", "StatusSeparator")
        visible = (mark ~= "" and mark .. " " or "") .. reward
            .. (status ~= "" and separator .. status or "")
        result = "<RGB:1,1,1> " .. visible
    end
    if options and options.heading then
        if code == "incomplete" then
            visible = reward .. textFor("statusSeparator", "StatusSeparator") .. visible
        end
        visible = options.heading .. visible
        result = action and ("[" .. visible .. "](" .. action .. ")")
            or ("<RGB:1,1,1> " .. visible)
    end
    addUI({kind="reward",code=code,text=visible,url=action,rewardLabel=reward,
        rewardPreview=definition.rewardPreview,collectible=true,
        processing=code=="ready" and pending[pendingKey] or false,
        rewardsPending=definition.rewardsPending==true,
        reason=options and options.incomplete,
        actionText=definition.displayText and resolveLabel(definition.displayText.claimPrefix)})
    return result
end

local function invalidConfig()
    return serverHealth=="config_error" or serverHealth=="stale"
end
local function missingEvent(id)
    local rows={{kind="reward",code="incomplete",text=receivedStatus and
        (invalidConfig() and t("ConfigError") or t("Unknown").." ("..id..")") or t("Loading")}}
    if invalidConfig() and type(configError)=="string" and configError~="" then
        rows[#rows+1]={kind="reward",code="server_error",text=(configError:gsub("[<>\r\n]", " "))}
    end
    return rows
end

local function renderActivity(id)
    local a = activities[id]
    if not a or invalidConfig() then return missingEvent(id) end
    uiRows = {}
    local rows = { "" }
    if type(a.exchanges)=="table" then
        for _,option in ipairs(a.exchanges) do
            if type(option)=="table" and type(option.id)=="string" then
                local title=activityLabel(option.label)
                for _,condition in ipairs(option.conditions or {}) do
                    if type(condition.current)=="number" and type(condition.target)=="number"
                        and condition.target>0 then
                        rows[#rows+1]=progressRow(title,condition.current,condition.target)
                        uiRows[#uiRows].value=t("ExchangeCount")..tostring(condition.current)
                            ..textFor("progressSeparator","ProgressSeparator")..tostring(condition.target)
                    end
                end
                -- Never manufacture a section heading from a configured exchange.
                -- Only the administrator's TXT ### headings may create sections.
                -- Missing progress data is handled as a non-heading status line.
                local url="exchange://"..id.."/"..option.id
                local code=option.code
                local action,text
                if code=="ready" then
                    if pending[url] then text=t("ExchangeProcessing")
                    else text=t("ExchangeButton");action=url end
                elseif code=="incomplete" then text=t("ExchangeMissing")
                elseif code=="claimed" then text=t("ExchangeComplete")
                else text=groupText("status",code,"Status_"..tostring(code)) end
                addUI({kind="reward",code=code,text=text,url=action})
            end
        end
        return displayRows(rows)
    end
    if type(a.conditions) == "table" then
        for _, condition in ipairs(a.conditions) do
            if type(condition) == "table" and type(condition.type) == "string"
                and type(condition.current) == "number" and type(condition.target) == "number"
                and condition.target > 0 then
                rows[#rows + 1] = progressRow(activityLabel(condition.label),
                    condition.current, condition.target)
            end
        end
    end
    rows[#rows + 1] = rewardRow(a, a.code, "activity://" .. id, id)
    rows[#rows + 1] = ""
    return displayRows(rows)
end

local function openingTime(stage, campaign)
    if type(stage.unlockAt) ~= "number" then return nil end
    local offset = stage.utcOffsetMinutes or campaign.utcOffsetMinutes or 0
    local date = MACE_Core.utcDate(stage.unlockAt + offset * 60)
    local zone = offset == 480 and t("Campaign_Beijing")
        or string.format("UTC%s%02d:%02d", offset < 0 and "-" or "+",
            math.floor(math.abs(offset) / 60), math.abs(offset) % 60)
    return string.format("%04d-%02d-%02d %02d:%02d (%s)",
        date.year, date.month, date.day, date.hour, date.min, zone)
end

-- Unopened chapters show only one heading with their scheduled opening time.
-- Open chapters use the ordinary activity layout.
-- Server/personal counters remain separate goals; actions retain server URLs.
local function renderCampaign(id)
    local c = campaigns[id]
    if not c or invalidConfig() then return missingEvent(id) end
    uiRows = {}
    local rows = { "" }
    local eventCode = c.code or (not c.open and "disabled" or "active")
    for index, stage in ipairs(c.stages) do
        local visible = stage.status == "active" or stage.status == "waiting"
            or stage.status == "finished" or (stage.status == "closed"
                and (stage.id == c.currentStage or (not c.currentStage and index == 1)))
        if visible then
            local unopened = stage.status == "waiting"
                or (stage.status == "closed" and eventCode == "not_started")
            local status = stage.status == "closed"
                and groupText("status", eventCode, "Status_" .. eventCode)
                or t(c.mode == "PERSONAL" and stage.status == "finished"
                    and "Campaign_PersonalFinished" or "Campaign_" .. stage.status)
            if unopened and #c.stages>1 then
                status = groupText("status", "not_started", "Status_not_started")
                local opensAt = openingTime(stage, c)
                if opensAt then
                    status = status .. textFor("statusSeparator", "StatusSeparator")
                        .. t("Campaign_OpensAt", opensAt)
                end
            end
            -- GLOBAL milestones do not close the current contribution/reward
            -- window. Only the authoritative closed window compacts history.
            local compactHistory = c.mode == "GLOBAL" and stage.status == "finished"
                and stage.rewardOpen == false and stage.contributionOpen ~= true
            if compactHistory then
                status = t(stage.claimed and "UI_HistoryClaimed"
                    or stage.personalComplete and "UI_HistoryUnclaimed" or "UI_HistoryIncomplete")
            end
            local heading = #c.stages==1 and activityLabel(stage.label)
                or t("Journal_Stage",stage.index or index)..t("Campaign_TitleSeparator")..activityLabel(stage.label)
            addUI({kind="heading",label=heading,status=status,
                muted=unopened or compactHistory,singleStage=#c.stages==1,stageCode=stage.status})
            rows[#rows + 1] = "<RGB:1,1,1> "
                .. heading
                .. textFor("statusSeparator", "StatusSeparator") .. status
            if (not unopened or #c.stages==1) and not compactHistory then
                for _, goal in ipairs(stage.goals or {}) do
                    local label = activityLabel(goal.labelPrefixKey)..activityLabel(goal.label)
                    local goalKey = id .. "/" .. stage.id .. "/" .. goal.id
                    local options = {goalKey=goalKey,goalLabel=label,
                        headers={t("UI_Condition"),t("Campaign_Mine"),t("Campaign_Global")}}
                    if c.mode == "GLOBAL" then
                        options.role = "global"
                        rows[#rows + 1] = progressRow(t("Campaign_Global")
                            .. textFor("statusSeparator", "StatusSeparator") .. label,
                            goal.global, goal.globalTarget, options)
                        label = t("Campaign_Mine")
                            .. textFor("statusSeparator", "StatusSeparator") .. label
                    end
                    options.role = "personal"
                    rows[#rows + 1] = progressRow(label, goal.personal, goal.personalTarget, options)
                    if goal.canSubmit then
                        addUI({kind="submit",text=t("Campaign_Submit"),goalKey=goalKey,
                            url="campaign://submit/" .. id .. "/" .. stage.id .. "/" .. goal.id})
                        rows[#rows + 1] = "[" .. t("Campaign_Submit")
                            .. "](campaign://submit/" .. id .. "/" .. stage.id .. "/" .. goal.id .. ")"
                    end
                end
                -- Advancement still closes old-stage rewards as defined by the server.
                if stage.rewardLabel and (stage.rewardOpen ~= false
                    or stage.status == "closed") then
                    local code = stage.claimed and "claimed" or stage.canClaim and "ready"
                        or eventCode ~= "active" and eventCode
                        or "incomplete"
                    local url = "campaign://claim/" .. id .. "/" .. stage.id
                    rows[#rows + 1] = rewardRow(stage, code, url, url,
                        {heading=t("Campaign_StageReward"), incomplete=t("Campaign_StageIncomplete")})
                end
            end
        end
    end
    if c.finalRewardLabel then
        local url = "campaign://claim/" .. id .. "/final"
        local code = c.finalClaimed and "claimed" or c.finalReady and "ready"
            or eventCode~="active" and eventCode or "incomplete"
        local reason = c.rewardsPending and t("Campaign_RewardPending") or t(c.mode == "PERSONAL" and "Campaign_FinalPersonalUnmet" or "Campaign_FinalGlobalUnmet")
        if c.finalBlocked and not c.rewardsPending then
            reason = t(c.finalBlockReason == "claim_stage" and "Campaign_FinalClaimStage"
                or c.finalBlockReason == "expired_stage" and "Campaign_FinalExpired"
                or "Campaign_FinalPersonalTask")
        end
        rows[#rows + 1] = rewardRow({rewardLabel=c.finalRewardLabel,rewardPreview=c.rewardPreview,rewardsPending=c.rewardsPending}, code, url, url,
            {heading=t("Campaign_FinalReward"), incomplete=reason})
    end
    rows[#rows + 1] = ""
    return displayRows(rows)
end


M.pending=pending
function M.update(args)
    activities={};campaigns={}
    for _,row in ipairs(args.list or {}) do activities[row.id]=row end
    for _,row in ipairs(args.campaigns or {}) do campaigns[row.id]=row end
    uiText=args.uiText or {};receivedStatus=true;serverHealth=args.health or "ok"
    configError=args.configError
end
function M.rows(kind,id)
    return kind=="campaign" and renderCampaign(id) or renderActivity(id)
end
function M.label(value) return activityLabel(value) end
function M.code(kind,id)
    local row=kind=="campaign" and campaigns[id] or activities[id]
    return row and row.code or "unknown"
end
function M.reset()
    activities={};campaigns={};uiText={};receivedStatus=false;serverHealth="pending";configError=nil
    for key in pairs(pending) do pending[key]=nil end
end
return M
