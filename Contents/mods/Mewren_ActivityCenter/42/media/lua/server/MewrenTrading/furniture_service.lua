require "MewrenTrading/server_settings"
require "MewrenTrading/server_runtime"
require "MewrenTrading/market_rotation"
require "MewrenTrading/state_sync"
require "MewrenTrading/furniture_catalog"

if YeseMarketServer.FurnitureLoaded then
    return
end
YeseMarketServer.FurnitureLoaded = true

local C = YeseMarketServer.Const
local F = YeseMarket.FurnitureCatalog

local MAX_FURNITURE_BUY_COUNT = 10
local BATCH_FURNITURE_CATALOG_LIMIT = 50

local function furnitureSaleEnabled(player)
    if C.FURNITURE_SALE_ENABLED ~= false then
        return true
    end
    if player ~= nil then
        YeseMarketServer.Reply(player, "FurnitureSaleDisabled")
    end
    return false
end

local function validCatalogPrice(value)
    local price = tonumber(value)
    local maximum = C.MAX_ADMIN_MARKET_PRICE or 999999
    if price == nil or price ~= math.floor(price) or price < 1 or price > maximum then
        return nil
    end
    return price
end

function YeseMarketServer.FurnitureCatalogData()
    local data = YeseMarketServer.DataBucket(C.FURNITURE_CATALOG_KEY)
    data.items = type(data.items) == "table" and data.items or {}
    data.catalogVersion = math.max(0, math.floor(tonumber(data.catalogVersion) or 0))
    -- Retired custom bed: remove saved catalog entries only on the authority.
    if isClient == nil or not isClient() then
        local changed = data.tangDoubleBedSeeded ~= nil
        data.tangDoubleBedSeeded = nil
        local removed = false
        for index = 0, 15 do
            local fullType = "Moveables.yesemarket_tang_bed_01_" .. tostring(index)
            if data.items[fullType] ~= nil then
                data.items[fullType] = nil
                removed = true
                changed = true
            end
        end
        if removed then
            data.catalogVersion = data.catalogVersion + 1
        end
        if changed then
            YeseMarketServer.Transmit(C.FURNITURE_CATALOG_KEY)
        end
    end
    return data
end

-- 读取单条已配置记录（规范化）；未配置或字段非法返回 nil。
function YeseMarketServer.FurnitureCatalogRecord(fullType)
    fullType = YeseMarketServer.SafeTrimmedString(fullType, 128)
    if fullType == "" then
        return nil
    end
    local raw = YeseMarketServer.FurnitureCatalogData().items[fullType]
    if type(raw) ~= "table" then
        return nil
    end
    local price = validCatalogPrice(raw.price)
    if price == nil or type(raw.enabled) ~= "boolean" then
        return nil
    end
    if not F.IsFurnitureId(fullType) then
        return nil
    end
    return { fullType = fullType, price = price, enabled = raw.enabled }
end

-- 全员可见的目录行：包含 disabled 记录（管理页要显示已配置但下架的条目），
-- 玩家页自行过滤 enabled。行内只有 fullType/price/enabled，无私密字段。
function YeseMarketServer.FurnitureMarketRows()
    local rows = {}
    local data = YeseMarketServer.FurnitureCatalogData()
    for fullType in pairs(data.items) do
        local record = YeseMarketServer.FurnitureCatalogRecord(fullType)
        if record and record.enabled then rows[#rows + 1] = record end
    end
    return YeseMarketServer.DailyMarketRows(rows, data, "furniture", C.DAILY_FURNITURE_ITEM_COUNT,
        C.FURNITURE_CATALOG_KEY, "fullType")
end

function YeseMarketServer.FurniturePublicRows()
    local rows = {}
    if not furnitureSaleEnabled(nil) then
        return rows
    end
    local _, selected = YeseMarketServer.FurnitureMarketRows()
    local items = YeseMarketServer.FurnitureCatalogData().items
    for fullType, _ in pairs(items) do
        local record = YeseMarketServer.FurnitureCatalogRecord(fullType)
        if record ~= nil then
            record.marketVisible = selected[fullType] == true
            table.insert(rows, record)
        end
    end
    YeseMarketServer.SortRowsByTextKey(rows, function(row)
        return row and row.fullType or ""
    end)
    return rows
end

local function requireFurnitureAdmin(player)
    if YeseMarketServer.CanEditAdminPrices(player) then
        return true
    end
    YeseMarketServer.Reply(player, "AdminOnly")
    YeseMarketServer.StateSentInCommand = true
    return false
end

local function publishFurnitureShared(player)
    local built, payload = pcall(YeseMarketServer.BuildSharedState)
    if not built or type(payload) ~= "table" then
        return false
    end
    YeseMarketServer.SendSharedState(player, payload)
    YeseMarketServer.BroadcastSharedState(player, payload)
    return true
end

function YeseMarketServer.SaveFurnitureCatalogEntry(player, args)
    if not furnitureSaleEnabled(player) then
        return
    end
    if not requireFurnitureAdmin(player) then
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    local fullType = YeseMarketServer.SafeTrimmedString(args.fullType, 128)
    if type(args.enabled) ~= "boolean" then
        YeseMarketServer.Reply(player, "FurnitureCatalogInvalidEntry")
        return
    end
    -- 多格家具归一到锚点 id：点任意格子上架都是同一条目（一件家具一条记录）
    local canonicalId = F.CanonicalCatalogId(fullType)
    local record, errorKey = F.NormalizeRecord(canonicalId, { price = args.price, enabled = args.enabled })
    if record == nil and canonicalId ~= fullType then
        -- 锚点 sprite 本身不可搬等异常 grid：退回原始格子 id，发货仍会整组展开
        record, errorKey = F.NormalizeRecord(fullType, { price = args.price, enabled = args.enabled })
        canonicalId = fullType
    end
    if record == nil then
        YeseMarketServer.Reply(player, errorKey or "FurnitureCatalogInvalidEntry")
        return
    end
    local data = YeseMarketServer.FurnitureCatalogData()
    if canonicalId ~= fullType and data.items[fullType] ~= nil then
        -- 清掉归一前的格子 id 旧记录，避免同一件家具两条目
        data.items[fullType] = nil
    end
    data.items[record.fullType] = record
    data.catalogVersion = data.catalogVersion + 1
    YeseMarketServer.Transmit(C.FURNITURE_CATALOG_KEY)
    publishFurnitureShared(player)
end

-- 删除条目：从目录彻底移除（区别于下架 enabled=false）
function YeseMarketServer.RemoveFurnitureCatalogEntry(player, args)
    if not furnitureSaleEnabled(player) then
        return
    end
    if not requireFurnitureAdmin(player) then
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    local fullType = YeseMarketServer.SafeTrimmedString(args.fullType, 128)
    local data = YeseMarketServer.FurnitureCatalogData()
    if fullType == "" or data.items[fullType] == nil then
        YeseMarketServer.Reply(player, "FurnitureCatalogInvalidEntry")
        return
    end
    data.items[fullType] = nil
    data.catalogVersion = data.catalogVersion + 1
    YeseMarketServer.Transmit(C.FURNITURE_CATALOG_KEY)
    YeseMarketServer.Reply(player, "FurnitureCatalogRemoved")
    publishFurnitureShared(player)
end

-- 批量家具目录：权限一次检查，逐行复用单条校验（家具物品判定 + 价格范围），
-- enabled/price 未下发时沿用现状；有变更才升 catalogVersion + Transmit + 广播，
-- 最后回一条汇总 Message（客户端经 BatchResultObservers 静默消费）。
function YeseMarketServer.BatchSaveFurnitureCatalogEntries(player, args)
    if not furnitureSaleEnabled(player) then
        return
    end
    if not requireFurnitureAdmin(player) then
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    local entries = type(args.entries) == "table" and args.entries or {}
    local data = YeseMarketServer.FurnitureCatalogData()
    local saved = 0
    local failed = 0
    local changed = false
    local processed = 0
    for _, entry in ipairs(entries) do
        if processed >= BATCH_FURNITURE_CATALOG_LIMIT then
            -- 单命令上限 50 条，超出部分直接截断
            break
        end
        processed = processed + 1
        local ok = false
        if type(entry) == "table" then
            local fullType = YeseMarketServer.SafeTrimmedString(entry.fullType, 128)
            local current = YeseMarketServer.FurnitureCatalogRecord(fullType)
            if entry.remove == true then
                -- 删除：从目录移除，优先于改价/上下架
                if fullType ~= "" and current ~= nil then
                    data.items[fullType] = nil
                    changed = true
                    ok = true
                end
            else
                local isFurniture = F.IsFurnitureId(fullType)
                if fullType ~= "" and isFurniture
                        and (entry.enabled == nil or type(entry.enabled) == "boolean") then
                    local price = current and current.price or nil
                    if entry.price ~= nil then
                        price = validCatalogPrice(entry.price)
                    end
                    -- enabled 默认沿用现状（新记录默认下架），显式下发时以补丁为准
                    local enabled = current ~= nil and current.enabled == true or false
                    if entry.enabled ~= nil then
                        enabled = entry.enabled == true
                    end
                    if price ~= nil then
                        local record = { fullType = fullType, price = price, enabled = enabled }
                        local same = current ~= nil
                                and current.price == record.price
                                and current.enabled == record.enabled
                        if not same then
                            data.items[fullType] = record
                            changed = true
                        end
                        ok = true
                    end
                end
            end
        end
        if ok then
            saved = saved + 1
        else
            failed = failed + 1
        end
    end

    if changed then
        data.catalogVersion = data.catalogVersion + 1
        YeseMarketServer.Transmit(C.FURNITURE_CATALOG_KEY)
        publishFurnitureShared(player)
    end
    YeseMarketServer.Reply(player, "FurnitureCatalogBatchResult", { tostring(saved), tostring(failed) }, { player = true })
end

-- 发货：sprite 类 id（Moveables.<sprite>）没有脚本物品，
-- AddItem(fullType) 的 FindItem 路径会失败（ItemContainer.java:506-515），
-- 必须 instanceItem 走 InventoryItemFactory 的 Moveables 前缀特判生成对象再入包，
-- 与原版搬运拾取产物一致。多格家具整组发货（一件 2×2 的床 = 4 个物品）；
-- 组内某件失败时回收本组已发物品，保证整组原子性。
-- 返回本次交付的物品数组，失败返回 nil。
local function addFurnitureItems(player, fullType)
    if F.IsSpriteCatalogId(fullType) then
        local spriteNames = F.DeliverySpriteNames(fullType)
        if spriteNames == nil then
            return nil
        end
        local delivered = {}
        for _, spriteName in ipairs(spriteNames) do
            local ok, item = pcall(function()
                local created = instanceItem(F.SPRITE_PREFIX .. spriteName)
                if created == nil then
                    return nil
                end
                return player:getInventory():AddItem(created)
            end)
            if not ok or item == nil then
                for _, partial in ipairs(delivered) do
                    YeseMarketServer.RemoveInventoryItem(player, partial)
                end
                return nil
            end
            YeseMarketServer.SyncInventoryAdd(player, item)
            table.insert(delivered, item)
        end
        YeseMarketServer.MarkInventoryDirty(player)
        return delivered
    end
    local item = YeseMarketServer.AddInventoryItem(player, fullType)
    if item == nil then
        return nil
    end
    return { item }
end

-- 购买：目录记录/enabled/价格/总价全部服务端重算，客户端只传 fullType + count。
-- 发货失败逐件回滚并全额退款。
function YeseMarketServer.BuyFurniture(player, args)
    if not furnitureSaleEnabled(player) then
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    local fullType = YeseMarketServer.SafeTrimmedString(args.fullType, 128)
    local record = YeseMarketServer.FurnitureCatalogRecord(fullType)
    if not record or record.enabled ~= true then
        YeseMarketServer.Reply(player, "NeedSelect")
        return
    end

    local _, selected = YeseMarketServer.FurnitureMarketRows()
    if selected[fullType] ~= true then YeseMarketServer.Reply(player, "NeedSelect"); return end
    local count = YeseMarketServer.SafeInt(args.count, 1, 1, MAX_FURNITURE_BUY_COUNT)
    local total = record.price * count
    if not YeseMarketServer.Pay(player, total) then
        YeseMarketServer.Reply(player, "NoMoney")
        return
    end

    local addedUnits = {}
    local delivered = 0
    for _ = 1, count do
        local items = addFurnitureItems(player, fullType)
        if items == nil then
            break
        end
        table.insert(addedUnits, items)
        delivered = delivered + 1
    end

    if delivered < count then
        -- 逐件检查移除结果：移除失败的件玩家手里还留着，按失败件数扣减退款并打日志，
        -- 否则移除失败仍全额退款等于白送家具
        local failedUnits = 0
        for _, unitItems in ipairs(addedUnits) do
            local unitRemoved = true
            for _, item in ipairs(unitItems) do
                if not YeseMarketServer.RemoveInventoryItem(player, item) then
                    unitRemoved = false
                end
            end
            if not unitRemoved then
                failedUnits = failedUnits + 1
            end
        end
        local refund = math.max(0, total - record.price * failedUnits)
        if failedUnits > 0 then
            print(string.format("[YeseMarket][Furniture] rollback incomplete fullType=%s failedUnits=%s refund=%s/%s", tostring(fullType), tostring(failedUnits), tostring(refund), tostring(total)))
        end
        if refund > 0 then
            YeseMarketServer.AddCoins(player, refund)
        end
        YeseMarketServer.Reply(player, "DeliveryFailed")
        return
    end

    YeseMarketServer.RecordMarketEvent("furniture", player, fullType, count, total)
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "out", "furniture", fullType, count, total)
    end
    YeseMarketServer.Reply(player, "FurnitureBought", { tostring(count) }, { player = true, stats = true })
    YeseMarketServer.BroadcastStatsState(player)
end

-- ===== 目录导入导出 =====
-- TSV 文件（Zomboid/Lua/YeseMarket_FurnitureCatalog.txt；专用服在服务端 cachedir/Lua）。
-- 内容纯 ASCII：fullType \t price \t enabled(0/1)。导入默认合并（upsert），
-- args.mode == "replace" 时整表替换。

local FURNITURE_CATALOG_FILE = "YeseMarket_FurnitureCatalog.txt"
local FURNITURE_CATALOG_HEADER = "# YeseMarket Furniture Catalog v1"
local FURNITURE_IMPORT_MAX_LINES = 10000

function YeseMarketServer.ExportFurnitureCatalog(player, args)
    if not furnitureSaleEnabled(player) then
        return
    end
    if not requireFurnitureAdmin(player) then
        return
    end
    if not getFileWriter then
        YeseMarketServer.Reply(player, "FurnitureCatalogExportFailed", { FURNITURE_CATALOG_FILE }, { player = true })
        return
    end
    local ids = {}
    local _, selected = YeseMarketServer.FurnitureMarketRows()
    local items = YeseMarketServer.FurnitureCatalogData().items
    for fullType, _ in pairs(items) do
        table.insert(ids, fullType)
    end
    YeseMarketServer.SortRowsByTextKey(ids, function(fullType)
        return fullType
    end)
    local ok, err = pcall(function()
        local writer = getFileWriter(FURNITURE_CATALOG_FILE, true, false)
        writer:write(FURNITURE_CATALOG_HEADER .. "\r\n")
        for _, fullType in ipairs(ids) do
            local record = items[fullType]
            local price = math.floor(tonumber(record and record.price) or 0)
            local enabled = record and record.enabled == true and "1" or "0"
            writer:write(tostring(fullType) .. "\t" .. tostring(price) .. "\t" .. enabled .. "\r\n")
        end
        writer:close()
    end)
    if not ok then
        print("[YeseMarket][Furniture] export failed: " .. tostring(err))
        YeseMarketServer.Reply(player, "FurnitureCatalogExportFailed", { FURNITURE_CATALOG_FILE }, { player = true })
        return
    end
    YeseMarketServer.Reply(player, "FurnitureCatalogExported", { FURNITURE_CATALOG_FILE, tostring(#ids) }, { player = true })
end

function YeseMarketServer.ImportFurnitureCatalog(player, args)
    if not furnitureSaleEnabled(player) then
        return
    end
    if not requireFurnitureAdmin(player) then
        return
    end
    if not getFileReader then
        YeseMarketServer.Reply(player, "FurnitureCatalogImportFileMissing", { FURNITURE_CATALOG_FILE }, { player = true })
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    local mode = YeseMarketServer.SafeTrimmedString(args.mode, 16) == "replace" and "replace" or "merge"

    local okRead, lines = pcall(function()
        local reader = getFileReader(FURNITURE_CATALOG_FILE, false)
        if reader == nil then
            return nil
        end
        local result = {}
        local line = reader:readLine()
        while line ~= nil and #result < FURNITURE_IMPORT_MAX_LINES do
            table.insert(result, tostring(line))
            line = reader:readLine()
        end
        pcall(function() reader:close() end)
        return result
    end)
    if not okRead or lines == nil then
        YeseMarketServer.Reply(player, "FurnitureCatalogImportFileMissing", { FURNITURE_CATALOG_FILE }, { player = true })
        return
    end

    local data = YeseMarketServer.FurnitureCatalogData()
    local existing = data.items
    local parsed = {}
    local added = 0
    local skipped = 0
    local invalid = 0
    for _, line in ipairs(lines) do
        local trimmed = tostring(line):match("^%s*(.-)%s*$")
        if trimmed ~= "" and string.sub(trimmed, 1, 1) ~= "#" and string.sub(trimmed, 1, 2) ~= "//" then
            local fullType, priceText, enabledText = string.match(trimmed, "^([^\t]+)\t([^\t]+)\t([^\t])")
            -- 多格家具归一锚点（与右键上架同规则）
            local canonicalId = fullType ~= nil and F.CanonicalCatalogId(fullType) or nil
            local price = validCatalogPrice(priceText)
            if canonicalId ~= nil and price ~= nil and F.IsFurnitureId(canonicalId) then
                local enabled = enabledText == "1"
                parsed[canonicalId] = { fullType = canonicalId, price = price, enabled = enabled }
                local current = existing[canonicalId]
                if current ~= nil
                        and math.floor(tonumber(current.price) or 0) == price
                        and (current.enabled == true) == enabled then
                    skipped = skipped + 1
                else
                    added = added + 1
                end
            else
                invalid = invalid + 1
            end
        end
    end

    local hasParsed = false
    for _ in pairs(parsed) do
        hasParsed = true
        break
    end
    if hasParsed ~= true then
        YeseMarketServer.Reply(player, "FurnitureCatalogImportNoValidRows", nil, { player = true })
        return
    end

    if mode == "replace" then
        data.items = parsed
    else
        for canonicalId, record in pairs(parsed) do
            existing[canonicalId] = record
        end
    end

    data.catalogVersion = data.catalogVersion + 1
    YeseMarketServer.Transmit(C.FURNITURE_CATALOG_KEY)
    YeseMarketServer.Reply(player, "FurnitureCatalogImportResult",
        { tostring(added), tostring(skipped), tostring(invalid) }, { player = true })
    publishFurnitureShared(player)
end
