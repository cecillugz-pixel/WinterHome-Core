-- WinterHome Survivor Handbook V3.2 configuration loader & validator.
-- Removes MML_CasinoContent injection and supports V3.2 15-chapter, 60-task structure.
if isClient and isClient() then return {} end

local Core = require "MewrenActivity/Mainline/MML_Core"
local F = require "MewrenActivity/Tasks/MAT_Config"
local J = require "MewrenActivity/Tasks/MAT_JSON"

MML_Config = MML_Config or {}
local C = MML_Config

C.base = "MewrenActivityCenter/tasks/mainline/"
C.bundledBase = "media/WinterHomeDefaults/MewrenActivityCenter/tasks/mainline/"

local function check(cond, id, msg)
    if not cond then
        error(string.format("[HandbookConfig] %s: %s", tostring(id or "root"), tostring(msg)))
    end
end

local function readJson(relPath)
    local raw = F.read(C.base .. relPath, false, true)
    if not raw then
        raw = F.read(C.bundledBase .. relPath, true, true)
    end
    if not raw then return nil, "missing file: " .. relPath end
    local ok, decoded = pcall(J.decode, raw)
    if not ok or type(decoded) ~= "table" then
        return nil, "invalid json: " .. relPath
    end
    return decoded
end

local function validateReward(r, taskId, idx)
    local tag = taskId .. ".rewards[" .. idx .. "]"
    check(type(r) == "table", tag, "must be table")
    check(Core.hasText(r.key, 64), tag, "missing key")
    local maxAmt = r.currency and 100000 or 1000
    check(Core.isInt(r.amount, 1, maxAmt), tag, "amount must be integer in [1, " .. maxAmt .. "]")
    local kindCount = (r.item and 1 or 0) + (r.currency and 1 or 0) + (r.provider and 1 or 0)
    check(kindCount == 1, tag, "must specify exactly one of item, currency, provider")
    if r.item then
        check(Core.hasText(r.item, 128) and r.item:find(".", 1, true) ~= nil, tag, "invalid FullType item")
    elseif r.currency then
        check(r.currency == "YeseMarket", tag, "unsupported currency")
    elseif r.provider then
        check(Core.hasText(r.provider, 64), tag, "invalid provider")
    end
end

local function validateObjective(obj, taskId)
    local tag = taskId .. ".objective"
    check(type(obj) == "table", tag, "must be table")
    check(Core.isInt(obj.target, 1, 100000), tag, "invalid target")
    local t = obj.type
    if t == "MAINLINE_START" or t == "KILL_ZOMBIE" or t == "KILL_ZOMBIE_FIREARM" then
        return
    elseif t == "TURN_IN_ITEM" then
        check(Core.hasText(obj.itemCategory, 64), tag, "missing itemCategory")
        check(obj.consume == true, tag, "turn-in must consume item")
    elseif t == "STATE" then
        check(Core.CONDITIONS[obj.condition] == true, tag, "unsupported state condition: " .. tostring(obj.condition))
        if obj.condition == "IN_AREA" then
            check(type(obj.area) == "table" and type(obj.area.x1) == "number" and type(obj.area.x2) == "number"
                and type(obj.area.y1) == "number" and type(obj.area.y2) == "number", tag, "IN_AREA requires bbox")
        end
    elseif t == "EVENT" then
        check(type(obj.events) == "table" and #obj.events >= 1, tag, "EVENT requires events list")
        for _, ev in ipairs(obj.events) do
            check(Core.EVENTS[ev] == true, tag, "unsupported event: " .. tostring(ev))
        end
    else
        error("[HandbookConfig] " .. tag .. ": unsupported objective type " .. tostring(t))
    end
end

function C.validate(root, chapters, tasks)
    check(type(root) == "table", "config.json", "must be table")
    check(root.schemaVersion == Core.SCHEMA_VERSION, "config.json", "schemaVersion must be 2")
    check(Core.hasText(root.releaseId, 64), "config.json", "missing releaseId")
    check(type(root.chapters) == "table" and #root.chapters >= 1, "config.json", "chapters required")

    local cfg = {
        schemaVersion = root.schemaVersion,
        releaseId = root.releaseId,
        revision = root.revision or 1,
        enabled = root.enabled ~= false,
        title = root.title or "IGUI_MewrenHUD_Tasks",
        chapterOrder = {},
        chapters = {},
        tasks = {},
        byDesignId = {},
        eventIndex = {},
    }

    local seenChapters = {}
    local seenTasks = {}

    for idx, chId in ipairs(root.chapters) do
        check(Core.hasText(chId, 32) and not seenChapters[chId], chId, "invalid or duplicate chapter id")
        seenChapters[chId] = true
        local ch = chapters[chId]
        check(type(ch) == "table", chId, "missing chapter definition")
        check(ch.id == chId, chId, "chapter id mismatch")
        check(Core.hasText(ch.title, 128), chId, "missing chapter title")
        check(type(ch.tasks) == "table" and #ch.tasks >= 1, chId, "chapter must have tasks")
        check(type(ch.available) == "boolean", chId, "chapter available must be boolean")

        local chCopy = Core.copy(ch)
        chCopy.index = idx
        cfg.chapterOrder[idx] = chId
        cfg.chapters[chId] = chCopy

        for tIdx, taskId in ipairs(ch.tasks) do
            check(Core.hasText(taskId, 64) and not seenTasks[taskId], taskId, "invalid or duplicate task id")
            seenTasks[taskId] = true
            local t = tasks[taskId]
            check(type(t) == "table", taskId, "missing task definition")
            check(t.id == taskId and t.chapterId == chId, taskId, "task id or chapterId mismatch")
            check(Core.hasText(t.title, 128), taskId, "missing title")
            check(Core.hasText(t.conditionText, 256), taskId, "missing conditionText")
            if chCopy.available then
                check(Core.hasText(t.guideText, 512), taskId, "missing guideText")
            else
                check(t.guideText == nil or (type(t.guideText) == "string" and #t.guideText <= 512), taskId, "invalid guideText")
            end
            validateObjective(t.objective, taskId)
            check(type(t.rewards) == "table" and #t.rewards >= 1, taskId, "rewards required")
            for rIdx, r in ipairs(t.rewards) do
                validateReward(r, taskId, rIdx)
            end

            local tCopy = Core.copy(t)
            tCopy.chapterIndex = idx
            tCopy.taskIndex = tIdx
            tCopy.available = chCopy.available and (t.available ~= false)
            cfg.tasks[taskId] = tCopy
            if tCopy.designId then
                cfg.byDesignId[tCopy.designId] = tCopy
            end

            if tCopy.available and type(tCopy.objective.events) == "table" then
                for _, ev in ipairs(tCopy.objective.events) do
                    cfg.eventIndex[ev] = cfg.eventIndex[ev] or {}
                    cfg.eventIndex[ev][#cfg.eventIndex[ev] + 1] = taskId
                end
            end
        end
    end

    return cfg
end

function C.load()
    local root, err = readJson("config.json")
    if not root then return nil, err end
    local chapters = {}
    for _, chId in ipairs(root.chapters or {}) do
        local ch, cerr = readJson("chapters/" .. chId .. ".chapter.json")
        if not ch then return nil, cerr end
        chapters[chId] = ch
    end
    local tasks = {}
    for _, ch in pairs(chapters) do
        for _, taskId in ipairs(ch.tasks or {}) do
            local t, terr = readJson("definitions/" .. taskId .. ".main.json")
            if not t then return nil, terr end
            tasks[taskId] = t
        end
    end
    local ok, result = pcall(C.validate, root, chapters, tasks)
    if not ok then return nil, result end
    return result
end

-- P0-4 compatibility: QuestBridge.lua uses MML_Config.read(path, limit) / MML_Config.write(path, text, limit).
function C.read(path)
    return F.read(path, false, true)
end
function C.write(path, text)
    return F.write(path, text)
end

return C
