require "MewrenTrading/server_settings"
require "MewrenTrading/protocol"
require "MewrenTrading/server_runtime"
require "MewrenTrading/economy_service"
require "MewrenTrading/state_sync"
require "MewrenTrading/spawn_points"
require "MewrenTrading/world_map_buildings"

if YeseMarketServer.SafehouseLoaded then
    return
end
YeseMarketServer.SafehouseLoaded = true

local C = YeseMarketServer.Const
local P = (YeseMarket and YeseMarket.Protocol) or { Module = "YeseMarket", S2C = {} }
local S2C = P.S2C or {}

local function trim(value)
    return tostring(value or ""):match("^%s*(.-)%s*$")
end

local function refreshSandboxOptions()
    if YeseMarket and YeseMarket.ApplySandboxOptions then
        pcall(function()
            YeseMarket.ApplySandboxOptions()
        end)
    end
end

local function safehouseEnabled()
    refreshSandboxOptions()
    return C.SAFEHOUSE_PURCHASE_ENABLED == true
end

local function intValue(value)
    return YeseMarketServer.SafeInt(value, 0, -1000000, 1000000)
end

local function positiveSandboxInt(value, fallback)
    return math.max(1, math.floor(tonumber(value) or fallback or 1))
end

local function safeCall(fn)
    local ok, value = pcall(fn)
    if ok then
        return value
    end
    return nil
end

local function safehouseTilePrice()
    return positiveSandboxInt(C.SAFEHOUSE_TILE_PRICE, 1)
end

local function safehouseAreaPricing(w, h)
    local tilePrice = safehouseTilePrice()
    local area = math.max(0, intValue(w)) * math.max(0, intValue(h))
    return {
        tiles = area,
        tilePrice = tilePrice,
        cost = area * tilePrice,
    }
end

local function packetType(name)
    if not PacketTypes then
        return nil
    end
    if name == "SafehouseSync" and PacketTypes.PacketType and PacketTypes.PacketType.SafehouseSync then
        return PacketTypes.PacketType.SafehouseSync
    end
    if PacketTypes.PacketType and PacketTypes.PacketType[name] then
        return PacketTypes.PacketType[name]
    end
    return PacketTypes[name]
end

local function javaListToTable(list)
    local result = {}
    if not list or not list.size or not list.get then
        return result
    end
    local okSize, size = pcall(function()
        return list:size()
    end)
    size = math.max(0, math.floor(tonumber(okSize and size or nil) or 0))
    for i = 0, size - 1 do
        local okValue, value = pcall(function()
            return list:get(i)
        end)
        if okValue and value then
            table.insert(result, tostring(value))
        end
    end
    return result
end

local function safehouseSnapshot(safehouse)
    if not safehouse then
        return nil
    end
    return {
        id = safeCall(function() return safehouse:getId() end) or "",
        x = safeCall(function() return safehouse:getX() end) or 0,
        y = safeCall(function() return safehouse:getY() end) or 0,
        w = safeCall(function() return safehouse:getW() end) or 0,
        h = safeCall(function() return safehouse:getH() end) or 0,
        owner = safeCall(function() return safehouse:getOwner() end) or "",
        title = safeCall(function() return safehouse:getTitle() end) or "",
        hitPoints = safeCall(function() return safehouse:getHitPoints() end) or 0,
        players = javaListToTable(safeCall(function() return safehouse:getPlayers() end)),
        playersRespawn = javaListToTable(safeCall(function() return safehouse:getPlayersRespawn() end)),
    }
end

local function safehouseSyncPayload(safehouse, previousBounds)
    local payload = safehouseSnapshot(safehouse)
    if payload and previousBounds then
        payload.oldX = intValue(previousBounds.x)
        payload.oldY = intValue(previousBounds.y)
        payload.oldW = intValue(previousBounds.w)
        payload.oldH = intValue(previousBounds.h)
    end
    return payload
end

local function publicSafehouseSyncPayload(safehouse, previousBounds)
    local snapshot = safehouseSnapshot(safehouse)
    if not snapshot then
        return nil
    end
    local payload = {
        id = snapshot.id,
        x = snapshot.x,
        y = snapshot.y,
        w = snapshot.w,
        h = snapshot.h,
        owner = snapshot.owner,
        title = snapshot.title,
    }
    if previousBounds then
        payload.oldX = intValue(previousBounds.x)
        payload.oldY = intValue(previousBounds.y)
        payload.oldW = intValue(previousBounds.w)
        payload.oldH = intValue(previousBounds.h)
    end
    return payload
end

local function privateSafehouseSyncPayload(safehouse, previousBounds)
    local payload = safehouseSyncPayload(safehouse, previousBounds)
    if not payload then
        return nil
    end
    payload.private = true
    return payload
end

local function safehouseBounds(safehouse)
    local snapshot = safehouseSnapshot(safehouse)
    if not snapshot then
        return nil
    end
    return {
        x = intValue(snapshot.x),
        y = intValue(snapshot.y),
        w = intValue(snapshot.w),
        h = intValue(snapshot.h),
        id = snapshot.id,
        owner = snapshot.owner,
    }
end

local function sameSafehouse(a, b)
    if not a or not b then
        return false
    end
    if a == b then
        return true
    end
    local aId = safeCall(function() return a:getId() end)
    local bId = safeCall(function() return b:getId() end)
    if aId and bId and tostring(aId) ~= "" and tostring(aId) == tostring(bId) then
        return true
    end
    local ab = safehouseBounds(a)
    local bb = safehouseBounds(b)
    return ab and bb and ab.x == bb.x and ab.y == bb.y and ab.w == bb.w and ab.h == bb.h and tostring(ab.owner or "") == tostring(bb.owner or "")
end

local function rectanglesOverlap(ax, ay, aw, ah, bx, by, bw, bh)
    if aw <= 0 or ah <= 0 or bw <= 0 or bh <= 0 then
        return false
    end
    return ax <= bx + bw - 1 and ax + aw - 1 >= bx and ay <= by + bh - 1 and ay + ah - 1 >= by
end

local function overlappingOtherSafehouse(x, y, w, h, ownSafehouse)
    if not SafeHouse or not SafeHouse.getSafehouseList then
        return nil, true
    end
    local list = safeCall(function()
        return SafeHouse.getSafehouseList()
    end)
    if not list or not list.size or not list.get then
        return nil, true
    end
    local size = intValue(safeCall(function()
        return list:size()
    end))
    for i = 0, size - 1 do
        local safehouse = safeCall(function()
            return list:get(i)
        end)
        if safehouse and not sameSafehouse(safehouse, ownSafehouse) then
            local bounds = safehouseBounds(safehouse)
            if bounds and rectanglesOverlap(x, y, w, h, bounds.x, bounds.y, bounds.w, bounds.h) then
                return safehouse, false
            end
        end
    end
    return nil, false
end

local function playerInStringList(values, name)
    name = tostring(name or "")
    if name == "" or type(values) ~= "table" then
        return false
    end
    for _, value in ipairs(values) do
        if tostring(value or "") == name then
            return true
        end
    end
    return false
end

local function playerCanReceivePrivateSafehouse(player, snapshot)
    if not player or not snapshot then
        return false
    end
    if YeseMarketServer.IsAdmin and YeseMarketServer.IsAdmin(player) then
        return true
    end
    local username = YeseMarketServer.PlayerName(player)
    if tostring(snapshot.owner or "") == username then
        return true
    end
    return playerInStringList(snapshot.players, username) or playerInStringList(snapshot.playersRespawn, username)
end

local function sendMarketSafehouseSyncPayload(player, payload)
    if not sendServerCommand then
        return false
    end
    if not payload then
        return false
    end
    return pcall(function()
        if player then
            sendServerCommand(player, P.Module or "YeseMarket", S2C.SafehouseSync or "SafehouseSync", payload)
        else
            sendServerCommand(P.Module or "YeseMarket", S2C.SafehouseSync or "SafehouseSync", payload)
        end
    end) == true
end

local function forEachOnlinePlayer(callback)
    if not getOnlinePlayers or not callback then
        return false
    end
    local players = getOnlinePlayers()
    if not players or not players.size or not players.get then
        return false
    end
    for i = 0, players:size() - 1 do
        local onlinePlayer = players:get(i)
        if onlinePlayer then
            callback(onlinePlayer)
        end
    end
    return true
end

local function sendMarketSafehouseSync(safehouse, previousBounds)
    local snapshot = safehouseSnapshot(safehouse)
    if not snapshot then
        return false
    end
    local publicPayload = publicSafehouseSyncPayload(safehouse, previousBounds)
    local privatePayload = privateSafehouseSyncPayload(safehouse, previousBounds)
    if not publicPayload or not privatePayload then
        return false
    end

    local sent = false
    if forEachOnlinePlayer(function(onlinePlayer)
        local payload = publicPayload
        if playerCanReceivePrivateSafehouse(onlinePlayer, snapshot) then
            payload = privatePayload
        end
        if sendMarketSafehouseSyncPayload(onlinePlayer, payload) then
            sent = true
        end
    end) then
        return sent
    end
    return sendMarketSafehouseSyncPayload(nil, publicPayload)
end

local function sendSafehouseSync(safehouse, previousBounds)
    if previousBounds then
        return sendMarketSafehouseSync(safehouse, previousBounds)
    end

    local packet = packetType("SafehouseSync")
    local packetOk = false
    if packet and INetworkPacket and INetworkPacket.sendToAll then
        local ok = pcall(function()
            INetworkPacket.sendToAll(packet, safehouse)
        end)
        packetOk = ok == true
    end
    local marketOk = sendMarketSafehouseSync(safehouse)
    return packetOk or marketOk
end

local function removeSafehouse(safehouse)
    if safehouse and SafeHouse and SafeHouse.removeSafeHouse then
        pcall(function()
            SafeHouse.removeSafeHouse(safehouse)
        end)
    end
end

local function syncSafehouseChat(safehouse)
    if not ChatServer or not ChatServer.getInstance or not safehouse then
        return
    end
    pcall(function()
        local server = ChatServer.getInstance()
        server:createSafehouseChat(safehouse:getId())
        server:syncSafehouseChatMembers(safehouse:getId(), safehouse:getOwner(), safehouse:getPlayers())
    end)
end

function YeseMarketServer.EnforceSafehousePurchaseServerOptions()
    if not safehouseEnabled() then
        return
    end

    if ServerOptions and ServerOptions.instance and ServerOptions.instance.playerSafehouse then
        pcall(function()
            ServerOptions.instance.playerSafehouse:setValue(false)
        end)
    end

    if getServerOptions then
        pcall(function()
            local options = getServerOptions()
            if options and options.changeOption then
                options:changeOption("PlayerSafehouse", "false")
            elseif options and options.putOption then
                options:putOption("PlayerSafehouse", "false")
            end
        end)
    end
end

local function playerSafehouse(player)
    if not SafeHouse or not SafeHouse.hasSafehouse then
        return nil
    end
    local found = safeCall(function()
        return SafeHouse.hasSafehouse(player)
    end)
    if found then
        return found
    end
    local username = YeseMarketServer.PlayerName(player)
    found = safeCall(function()
        return SafeHouse.hasSafehouse(username)
    end)
    if found then
        return found
    end
    return nil
end

local function playerHasSafehouse(player)
    return playerSafehouse(player) ~= nil
end

local function playerOwnsSafehouse(player, safehouse)
    if not player or not safehouse then
        return false
    end
    local owns = safeCall(function()
        return safehouse:isOwner(player)
    end)
    if owns == true then
        return true
    end
    local username = YeseMarketServer.PlayerName(player)
    local owner = safeCall(function()
        return safehouse:getOwner()
    end)
    return tostring(owner or "") == tostring(username or "")
end

local function overlappingSafehouse(x, y, w, h)
    return overlappingOtherSafehouse(x, y, w, h, nil)
end

local function isPlayerNearArea(player, x, y, w, h)
    if not player or not player.getX or not player.getY then
        return false
    end
    local px = math.floor(tonumber(safeCall(function() return player:getX() end)) or 0)
    local py = math.floor(tonumber(safeCall(function() return player:getY() end)) or 0)
    return px >= x - 1 and px <= x + w and py >= y - 1 and py <= y + h
end

local function cleanTitle(player, title)
    title = trim(title)
    if title == "" then
        title = YeseMarketServer.PlayerName(player) .. " Safehouse"
    end
    if string.len(title) > 60 then
        title = string.sub(title, 1, 60)
    end
    return title
end

local function addSafehouse(x, y, w, h, owner)
    if not SafeHouse or not SafeHouse.addSafeHouse then
        return nil
    end
    return safeCall(function()
        return SafeHouse.addSafeHouse(x, y, w, h, owner)
    end)
end

local function boundsFullyContain(outer, inner)
    return outer ~= nil and inner ~= nil
        and outer.x <= inner.x
        and outer.y <= inner.y
        and outer.x + outer.w >= inner.x + inner.w
        and outer.y + outer.h >= inner.y + inner.h
end

local function playerBuildingDef(player)
    local square = safeCall(function()
        return player:getCurrentSquare()
    end)
    if square == nil then
        return nil
    end
    local def = safeCall(function()
        return getWorld():getMetaGrid():getBuildingAt(square:getX(), square:getY(), square:getZ())
    end)
    if def == nil then
        local building = safeCall(function()
            return square:getBuilding()
        end)
        def = building and safeCall(function()
            return building:getDef()
        end) or nil
    end
    return def
end

local function buildingIsPlayerBuilt(def)
    return def ~= nil and safeCall(function()
        return def:isUserDefined()
    end) == true
end

local function playerWorldMapBuildingCategory(player)
    if YeseMarket == nil or YeseMarket.WorldMapBuildingCategoryAt == nil then
        return nil, false, false
    end
    local worldX = tonumber(safeCall(function()
        return player:getX()
    end))
    local worldY = tonumber(safeCall(function()
        return player:getY()
    end))
    if worldX == nil or worldY == nil or worldX ~= worldX or worldY ~= worldY then
        return nil, false, false
    end
    worldX = math.floor(worldX) + 0.5
    worldY = math.floor(worldY) + 0.5
    local category, known = YeseMarket.WorldMapBuildingCategoryAt(worldX, worldY)
    local orangeBuilding = known == true and YeseMarket.IsOrangeWorldMapBuildingAt ~= nil
        and YeseMarket.IsOrangeWorldMapBuildingAt(worldX, worldY) == true
    return category, known, orangeBuilding
end

local function worldMapBuildingAllowed(category, known, orangeBuilding, allowUnmappedBuilding)
    if known ~= true then
        return false
    end
    if category == nil then
        return allowUnmappedBuilding == true
    end
    return orangeBuilding == true
end

local MIN_PLAYER_BUILT_OBJECTS = 8

local function countPlayerBuiltObjects(x, y, w, h, z, limit)
    -- 自建建筑（墙/门框/家具等）都是 IsoThumpable 对象；地图原生墙体是格子数据不是对象，
    -- 空地上 IsoThumpable 基本为零。外扩 1 格：边缘墙体可能挂在区域外相邻格上。
    local cell = safeCall(function()
        return getCell()
    end)
    if cell == nil or instanceof == nil then
        return 0
    end
    local count = 0
    for ix = x - 1, x + w do
        for iy = y - 1, y + h do
            local sq = safeCall(function()
                return cell:getGridSquare(ix, iy, z)
            end)
            if sq ~= nil then
                local objects = safeCall(function()
                    return sq:getObjects()
                end)
                if objects ~= nil and objects.size ~= nil and objects.get ~= nil then
                    local size = intValue(safeCall(function()
                        return objects:size()
                    end))
                    for i = 0, size - 1 do
                        local obj = safeCall(function()
                            return objects:get(i)
                        end)
                        local thumpable = obj ~= nil and safeCall(function()
                            return instanceof(obj, "IsoThumpable")
                        end)
                        if thumpable == true then
                            count = count + 1
                            if count >= limit then
                                return count
                            end
                        end
                    end
                end
            end
        end
    end
    return count
end

local function claimedAreaValid(player, x, y, w, h)
    -- 自定义圈地逐格校验：玩家在框内、格子已加载。允许室外与地图建筑格（2026-08-10 改）。
    if w <= 0 or h <= 0 then
        return false, "invalid"
    end
    local px = math.floor(tonumber(safeCall(function() return player:getX() end)) or 0)
    local py = math.floor(tonumber(safeCall(function() return player:getY() end)) or 0)
    if px < x or px >= x + w or py < y or py >= y + h then
        return false, "outside"
    end
    local z = intValue(safeCall(function()
        return player:getZ()
    end))
    local cell = safeCall(function()
        return getCell()
    end)
    if cell == nil then
        return false, "unloaded"
    end
    for ix = x, x + w - 1 do
        for iy = y, y + h - 1 do
            local sq = safeCall(function()
                return cell:getGridSquare(ix, iy, z)
            end)
            if sq == nil then
                return false, "unloaded"
            end
        end
    end
    return true, nil
end

local function expansionAreaLoaded(player, oldBounds, final)
    -- 扩建新增格逐格校验：只要求已加载（fail-closed）。允许室外与地图建筑格（2026-08-10 改）。
    local z = intValue(safeCall(function()
        return player:getZ()
    end))
    local cell = safeCall(function()
        return getCell()
    end)
    if cell == nil then
        return false
    end
    for ix = final.x, final.x + final.w - 1 do
        for iy = final.y, final.y + final.h - 1 do
            local inOld = ix >= oldBounds.x and ix < oldBounds.x + oldBounds.w
                and iy >= oldBounds.y and iy < oldBounds.y + oldBounds.h
            if not inOld then
                local sq = safeCall(function()
                    return cell:getGridSquare(ix, iy, z)
                end)
                if sq == nil then
                    return false
                end
            end
        end
    end
    return true
end

local function safehouseAllowsPlayer(safehouse, playerObj, username)
    if not safehouse then
        return false
    end
    if playerObj and safehouse.isOwner and safeCall(function()
        return safehouse:isOwner(playerObj)
    end) == true then
        return true
    end
    username = tostring(username or "")
    if username == "" then
        return false
    end
    if tostring(safeCall(function()
        return safehouse:getOwner()
    end) or "") == username then
        return true
    end
    if safehouse.hasPlayer and safeCall(function()
        return safehouse:hasPlayer(username)
    end) == true then
        return true
    end
    if safehouse.playerAllowed and safeCall(function()
        return safehouse:playerAllowed(username)
    end) == true then
        return true
    end
    return false
end

local function findUnauthorizedPlayerInArea(requester, safehouse, x, y, w, h, oldBounds)
    -- 圈人检查：区域（扩建时仅新增格）内有非房主/非成员的在线玩家则返回该玩家。
    -- 2D 判定不查 z（安全屋本身是 2D 的，查 z 会被"楼上圈地面"绕过）。
    local requesterName = YeseMarketServer.PlayerName(requester)
    local found = nil
    forEachOnlinePlayer(function(onlinePlayer)
        if found ~= nil then
            return
        end
        if onlinePlayer == requester then
            return
        end
        local username = YeseMarketServer.PlayerName(onlinePlayer)
        if username ~= "" and username == requesterName then
            return
        end
        local px = math.floor(tonumber(safeCall(function()
            return onlinePlayer:getX()
        end)) or 0)
        local py = math.floor(tonumber(safeCall(function()
            return onlinePlayer:getY()
        end)) or 0)
        if px < x or px >= x + w or py < y or py >= y + h then
            return
        end
        if oldBounds and px >= oldBounds.x and px < oldBounds.x + oldBounds.w
            and py >= oldBounds.y and py < oldBounds.y + oldBounds.h then
            return
        end
        if safehouseAllowsPlayer(safehouse, onlinePlayer, username) then
            return
        end
        found = onlinePlayer
    end)
    return found
end

local function resolveSafehousePurchaseCandidate(player, args)
    if not safehouseEnabled() then
        return nil, "SafehouseDisabled"
    end

    YeseMarketServer.EnforceSafehousePurchaseServerOptions()

    if not YeseMarketServer.IsPlayerObject(player) or not SafeHouse or not SafeHouse.addSafeHouse then
        return nil, "SafehouseUnavailable"
    end

    local def = playerBuildingDef(player)
    local x
    local y
    local w
    local h
    local allowUnmappedBuilding = false
    if def ~= nil then
        x = intValue(safeCall(function()
            return def:getX()
        end))
        y = intValue(safeCall(function()
            return def:getY()
        end))
        w = intValue(safeCall(function()
            return def:getW()
        end))
        h = intValue(safeCall(function()
            return def:getH()
        end))
        allowUnmappedBuilding = buildingIsPlayerBuilt(def)
    else
        -- 专用服务器不为玩家自建房生成 BuildingDef（clientProcessBuildings 仅客户端运行），
        -- 接受客户端上报的边界，但仍先按玩家当前格排除已分类的非橙色地图建筑。
        x = intValue(args.x)
        y = intValue(args.y)
        w = intValue(args.w)
        h = intValue(args.h)
        local areaOk, areaReason = claimedAreaValid(player, x, y, w, h)
        if not areaOk then
            if areaReason == "outside" then
                return nil, "SafehouseNotInsideArea"
            elseif areaReason == "unloaded" then
                return nil, "SafehouseAreaNotLoaded"
            end
            return nil, "SafehouseInvalidArea"
        end
        local intruder = findUnauthorizedPlayerInArea(player, nil, x, y, w, h, nil)
        if intruder then
            return nil, "SafehousePlayerInArea", { YeseMarketServer.PlayerName(intruder) }
        end
        -- 空地圈地拦截：区域内必须有足够自建建筑（2026-08-14 加）。
        local claimZ = intValue(safeCall(function()
            return player:getZ()
        end))
        if countPlayerBuiltObjects(x, y, w, h, claimZ, MIN_PLAYER_BUILT_OBJECTS) < MIN_PLAYER_BUILT_OBJECTS then
            return nil, "SafehouseNotPlayerBuilt", { tostring(MIN_PLAYER_BUILT_OBJECTS) }
        end
        allowUnmappedBuilding = true
    end
    if w <= 0 or h <= 0 then
        return nil, "SafehouseInvalidArea"
    end

    local minW = positiveSandboxInt(C.SAFEHOUSE_MIN_WIDTH, 3)
    local minH = positiveSandboxInt(C.SAFEHOUSE_MIN_HEIGHT, 3)
    if w < minW then
        return nil, "SafehouseTooNarrow", { tostring(minW) }
    end
    if h < minH then
        return nil, "SafehouseTooShort", { tostring(minH) }
    end

    if YeseMarket.BoundsContainSpawnPoint and YeseMarket.BoundsContainSpawnPoint(x, y, w, h) then
        return nil, "SafehouseSpawnBuilding"
    end

    local category, known, orangeBuilding = playerWorldMapBuildingCategory(player)
    if not worldMapBuildingAllowed(category, known, orangeBuilding, allowUnmappedBuilding) then
        return nil, "SafehouseNotResidential"
    end

    local maxW = positiveSandboxInt(C.SAFEHOUSE_MAX_WIDTH, 60)
    local maxH = positiveSandboxInt(C.SAFEHOUSE_MAX_HEIGHT, 60)
    if w > maxW then
        return nil, "SafehouseTooWide", { tostring(maxW) }
    end
    if h > maxH then
        return nil, "SafehouseTooTall", { tostring(maxH) }
    end

    if not isPlayerNearArea(player, x, y, w, h) then
        return nil, "SafehouseTooFar"
    end
    if playerHasSafehouse(player) then
        return nil, "SafehouseAlreadyOwned"
    end
    local buyOverlap, buyOverlapUnknown = overlappingSafehouse(x, y, w, h)
    if buyOverlapUnknown then
        return nil, "SafehouseUnavailable"
    end
    if buyOverlap then
        return nil, "SafehouseOverlap"
    end
    local area = w * h
    local pricing = safehouseAreaPricing(w, h)
    local cost = intValue(pricing and pricing.cost)
    if cost <= 0 then
        return nil, "SafehouseInvalidArea"
    end
    return {
        x = x,
        y = y,
        w = w,
        h = h,
        area = area,
        pricing = pricing,
        cost = cost,
    }
end

function YeseMarketServer.PreviewSafehousePurchase(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local requestId = tonumber(args.requestId)
    if requestId == nil or requestId ~= requestId or requestId == math.huge or requestId == -math.huge
            or requestId ~= math.floor(requestId) or requestId < 1 or requestId > 2147483647 then
        return
    end

    local candidate, errorKey, errorArgs = resolveSafehousePurchaseCandidate(player, args)
    YeseMarketServer.SendToPlayer(player, P.S2C.SafehousePurchasePreview, {
        requestId = requestId,
        ok = candidate ~= nil,
        errorKey = candidate == nil and errorKey or nil,
        errorArgs = candidate == nil and errorArgs or nil,
        x = candidate and candidate.x or nil,
        y = candidate and candidate.y or nil,
        w = candidate and candidate.w or nil,
        h = candidate and candidate.h or nil,
        cost = candidate and candidate.cost or nil,
    })
end

function YeseMarketServer.BuySafehouse(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local candidate, errorKey, errorArgs = resolveSafehousePurchaseCandidate(player, args)
    if candidate == nil then
        YeseMarketServer.Reply(player, errorKey or "SafehouseUnavailable", errorArgs)
        return
    end

    local x = candidate.x
    local y = candidate.y
    local w = candidate.w
    local h = candidate.h
    local area = candidate.area
    local pricing = candidate.pricing
    local cost = candidate.cost
    if not YeseMarketServer.Pay(player, cost) then
        YeseMarketServer.Reply(player, "NoMoney")
        return
    end

    local title = cleanTitle(player, args.title)
    local username = YeseMarketServer.PlayerName(player)
    local safehouse = addSafehouse(x, y, w, h, username)
    if not safehouse then
        YeseMarketServer.AddCoins(player, cost)
        YeseMarketServer.Reply(player, "SafehouseCreateFailed", nil, { player = true })
        return
    end

    pcall(function()
        safehouse:setTitle(title)
    end)

    if not sendSafehouseSync(safehouse) then
        removeSafehouse(safehouse)
        YeseMarketServer.AddCoins(player, cost)
        YeseMarketServer.Reply(player, "SafehouseCreateFailed", nil, { player = true })
        return
    end

    syncSafehouseChat(safehouse)

    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "out", "safehouse_buy", "YeseMarket.Safehouse", area, cost, {
            label = title,
            tilePrice = pricing.tilePrice,
        })
    end
    if YeseMarketServer.RecordMarketEvent then
        YeseMarketServer.RecordMarketEvent("safehouse", player, "YeseMarket.Safehouse", area, cost)
    end

    YeseMarketServer.Reply(player, "SafehouseBought", { tostring(area), tostring(cost) }, { player = true, stats = true })
    YeseMarketServer.BroadcastStatsState(player)
end

function YeseMarketServer.ExpandSafehouse(player, args)
    args = YeseMarketServer.CommandArgs(args)
    if not safehouseEnabled() then
        YeseMarketServer.Reply(player, "SafehouseDisabled")
        return
    end

    YeseMarketServer.EnforceSafehousePurchaseServerOptions()

    if not YeseMarketServer.IsPlayerObject(player) or not SafeHouse or not SafeHouse.addSafeHouse or not SafeHouse.removeSafeHouse then
        YeseMarketServer.Reply(player, "SafehouseUnavailable")
        return
    end

    local safehouse = playerSafehouse(player)
    if not safehouse then
        YeseMarketServer.Reply(player, "SafehouseNoOwned")
        return
    end
    if not playerOwnsSafehouse(player, safehouse) then
        YeseMarketServer.Reply(player, "SafehouseOwnerOnly")
        return
    end

    local oldBounds = safehouseBounds(safehouse)
    if not oldBounds or oldBounds.w <= 0 or oldBounds.h <= 0 then
        YeseMarketServer.Reply(player, "SafehouseInvalidArea")
        return
    end

    -- 客户端直接上报拖出的最终总区域：必须完全包含现有边界且面积严格更大。
    local final = {
        x = intValue(args.x),
        y = intValue(args.y),
        w = intValue(args.w),
        h = intValue(args.h),
    }
    if final.w <= 0 or final.h <= 0 then
        YeseMarketServer.Reply(player, "SafehouseInvalidArea")
        return
    end

    if not boundsFullyContain(final, oldBounds) then
        YeseMarketServer.Reply(player, "SafehouseExpandMustContain")
        return
    end
    local oldArea = oldBounds.w * oldBounds.h
    local finalArea = final.w * final.h
    local addedArea = finalArea - oldArea
    if addedArea <= 0 then
        YeseMarketServer.Reply(player, "SafehouseExpandMustContain")
        return
    end

    if YeseMarket.BoundsContainSpawnPoint and YeseMarket.BoundsContainSpawnPoint(final.x, final.y, final.w, final.h) then
        YeseMarketServer.Reply(player, "SafehouseSpawnBuilding")
        return
    end

    local maxW = positiveSandboxInt(C.SAFEHOUSE_MAX_WIDTH, 60)
    local maxH = positiveSandboxInt(C.SAFEHOUSE_MAX_HEIGHT, 60)
    if final.w > maxW then
        YeseMarketServer.Reply(player, "SafehouseTooWide", { tostring(maxW) })
        return
    end
    if final.h > maxH then
        YeseMarketServer.Reply(player, "SafehouseTooTall", { tostring(maxH) })
        return
    end

    if not isPlayerNearArea(player, final.x, final.y, final.w, final.h) then
        YeseMarketServer.Reply(player, "SafehouseTooFar")
        return
    end
    local expandOverlap, expandOverlapUnknown = overlappingOtherSafehouse(final.x, final.y, final.w, final.h, safehouse)
    if expandOverlapUnknown then
        YeseMarketServer.Reply(player, "SafehouseUnavailable")
        return
    end
    if expandOverlap then
        YeseMarketServer.Reply(player, "SafehouseOverlap")
        return
    end
    if not expansionAreaLoaded(player, oldBounds, final) then
        YeseMarketServer.Reply(player, "SafehouseAreaNotLoaded")
        return
    end
    local intruder = findUnauthorizedPlayerInArea(player, safehouse, final.x, final.y, final.w, final.h, oldBounds)
    if intruder then
        YeseMarketServer.Reply(player, "SafehousePlayerInArea", { YeseMarketServer.PlayerName(intruder) })
        return
    end

    local pricing = safehouseAreaPricing(addedArea, 1)
    local cost = intValue(pricing and pricing.cost)
    if cost <= 0 then
        YeseMarketServer.Reply(player, "SafehouseInvalidArea")
        return
    end
    if not YeseMarketServer.Pay(player, cost) then
        YeseMarketServer.Reply(player, "NoMoney")
        return
    end

    -- 原地 resize（参考 Better Safehouse mutateSafehouseInPlace）：保留安全屋身份/成员/标题，
    -- 失败回滚旧边界并退款。
    if not (safehouse.setX and safehouse.setY and safehouse.setW and safehouse.setH) then
        YeseMarketServer.AddCoins(player, cost)
        YeseMarketServer.Reply(player, "SafehouseExpandFailed", nil, { player = true })
        return
    end
    local oldOnlineId = safeCall(function()
        return safehouse:getOnlineID()
    end)
    local newOnlineId = safeCall(function()
        return SafeHouse.getOnlineID(final.x, final.y)
    end)
    local function revertBounds()
        pcall(function()
            safehouse:setX(oldBounds.x)
            safehouse:setY(oldBounds.y)
            safehouse:setW(oldBounds.w)
            safehouse:setH(oldBounds.h)
            if safehouse.setOnlineID and type(oldOnlineId) == "number" then
                safehouse:setOnlineID(oldOnlineId)
            end
        end)
    end
    local okMutation = pcall(function()
        safehouse:setX(final.x)
        safehouse:setY(final.y)
        safehouse:setW(final.w)
        safehouse:setH(final.h)
        if safehouse.setOnlineID and type(newOnlineId) == "number" then
            safehouse:setOnlineID(newOnlineId)
        end
    end)
    if not okMutation then
        revertBounds()
        YeseMarketServer.AddCoins(player, cost)
        YeseMarketServer.Reply(player, "SafehouseExpandFailed", nil, { player = true })
        return
    end

    if SafeHouse.updateSafehousePlayersConnected then
        pcall(function()
            SafeHouse.updateSafehousePlayersConnected()
        end)
    end

    if not sendSafehouseSync(safehouse, oldBounds) then
        revertBounds()
        YeseMarketServer.AddCoins(player, cost)
        YeseMarketServer.Reply(player, "SafehouseExpandFailed", nil, { player = true })
        return
    end

    syncSafehouseChat(safehouse)

    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "out", "safehouse_expand", "YeseMarket.Safehouse", addedArea, cost, {
            label = tostring(safeCall(function()
                return safehouse:getTitle()
            end) or ""),
            tilePrice = pricing.tilePrice,
        })
    end
    if YeseMarketServer.RecordMarketEvent then
        YeseMarketServer.RecordMarketEvent("safehouse_expand", player, "YeseMarket.Safehouse", addedArea, cost)
    end

    YeseMarketServer.Reply(player, "SafehouseExpanded", { tostring(addedArea), tostring(cost) }, { player = true, stats = true })
    YeseMarketServer.BroadcastStatsState(player)
end
