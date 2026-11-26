require "MewrenSafehouse/Shared"
local YeseMarket = MewrenSafehouse.ClientAPI

require "MewrenSafehouse/SpawnPoints"


if YeseMarket.SafehouseClientServiceLoaded then
    return
end
YeseMarket.SafehouseClientServiceLoaded = true

local C = MewrenSafehouse.Config
local P = MewrenSafehouse.Protocol
local C2S = P.C2S or {}
local MAX_REQUEST_ID = 2147483647
local nextPurchasePreviewRequestId = 0
local purchasePreviewState = nil

local function intValue(value)
    return math.floor(tonumber(value) or 0)
end

local function positiveInt(value, fallback)
    return math.max(1, math.floor(tonumber(value) or fallback or 1))
end

local function refreshSandboxOptions()
    if YeseMarket.ServerSandboxConfigReceived then
        return
    end
    if YeseMarket.ApplySandboxOptions then
        pcall(function() YeseMarket.ApplySandboxOptions() end)
    end
end

local function safeCall(callback)
    local ok, value = pcall(callback)
    if ok then
        return value
    end
    return nil
end

local function exactInt(value, minimum, maximum)
    local result = tonumber(value)
    if result == nil or result ~= result or result == math.huge or result == -math.huge
            or result ~= math.floor(result) then
        return nil
    end
    if minimum ~= nil and result < minimum then return nil end
    if maximum ~= nil and result > maximum then return nil end
    return result
end

local function previewBounds(raw)
    if type(raw) ~= "table" then return nil end
    local x = exactInt(raw.x, -1000000, 1000000)
    local y = exactInt(raw.y, -1000000, 1000000)
    local w = exactInt(raw.w, 1, 1000000)
    local h = exactInt(raw.h, 1, 1000000)
    if x == nil or y == nil or w == nil or h == nil then return nil end
    return { x = x, y = y, w = w, h = h }
end

function YeseMarket.RequestSafehousePurchasePreview(bounds)
    local normalized = previewBounds(bounds)
    if normalized == nil or C2S.PreviewSafehousePurchase == nil
            or YeseMarket.SendMarketCommand == nil then
        return nil
    end

    nextPurchasePreviewRequestId = nextPurchasePreviewRequestId + 1
    if nextPurchasePreviewRequestId > MAX_REQUEST_ID then
        nextPurchasePreviewRequestId = 1
    end
    local requestId = nextPurchasePreviewRequestId
    purchasePreviewState = {
        requestId = requestId,
        status = "pending",
        bounds = normalized,
    }
    local sent = YeseMarket.SendMarketCommand(C2S.PreviewSafehousePurchase, {
        requestId = requestId,
        x = normalized.x,
        y = normalized.y,
        w = normalized.w,
        h = normalized.h,
    }) == true
    if not sent then
        purchasePreviewState = nil
        return nil
    end
    return requestId
end

function YeseMarket.ApplySafehousePurchasePreview(args)
    if purchasePreviewState == nil or purchasePreviewState.status ~= "pending"
            or type(args) ~= "table" then
        return false
    end
    local requestId = exactInt(args.requestId, 1, MAX_REQUEST_ID)
    if requestId == nil or requestId ~= purchasePreviewState.requestId then
        return false
    end

    if args.ok == true then
        local normalized = previewBounds(args)
        local cost = exactInt(args.cost, 1, MAX_REQUEST_ID)
        if normalized == nil or cost == nil then return false end
        purchasePreviewState = {
            requestId = requestId,
            status = "ready",
            ok = true,
            bounds = normalized,
            cost = cost,
        }
        return true
    end
    if args.ok ~= false then return false end
    local errorKey = tostring(args.errorKey or ""):match("^%s*(.-)%s*$") or ""
    if errorKey == "" then return false end
    purchasePreviewState = {
        requestId = requestId,
        status = "ready",
        ok = false,
        errorKey = errorKey,
        errorArgs = type(args.errorArgs) == "table" and args.errorArgs or nil,
    }
    return true
end

function YeseMarket.SafehousePurchasePreview(requestId)
    requestId = exactInt(requestId, 1, MAX_REQUEST_ID)
    if requestId == nil or purchasePreviewState == nil
            or purchasePreviewState.requestId ~= requestId then
        return nil
    end
    return purchasePreviewState
end

function YeseMarket.ClearSafehousePurchasePreview(requestId)
    requestId = exactInt(requestId, 1, MAX_REQUEST_ID)
    if requestId == nil or purchasePreviewState == nil
            or purchasePreviewState.requestId ~= requestId then
        return false
    end
    purchasePreviewState = nil
    return true
end

local function playerUsername(player)
    if not player or not player.getUsername then
        return ""
    end
    return tostring(safeCall(function() return player:getUsername() end) or "")
end

local function boundsFromSafehouse(safehouse)
    if not safehouse then
        return nil
    end
    local bounds = {
        x = intValue(safeCall(function() return safehouse:getX() end)),
        y = intValue(safeCall(function() return safehouse:getY() end)),
        w = intValue(safeCall(function() return safehouse:getW() end)),
        h = intValue(safeCall(function() return safehouse:getH() end)),
        owner = tostring(safeCall(function() return safehouse:getOwner() end) or ""),
        title = tostring(safeCall(function() return safehouse:getTitle() end) or ""),
    }
    if bounds.w <= 0 or bounds.h <= 0 then
        return nil
    end
    return bounds
end

local function sameBounds(left, right)
    return left and right and left.x == right.x and left.y == right.y and left.w == right.w and left.h == right.h
end

local function findSafehouseByBounds(x, y, w, h)
    if not SafeHouse then
        return nil
    end
    if SafeHouse.getSafeHouse then
        local direct = safeCall(function() return SafeHouse.getSafeHouse(x, y, w, h) end)
        if direct then
            return direct
        end
    end
    if not SafeHouse.getSafehouseList then
        return nil
    end
    local list = safeCall(function() return SafeHouse.getSafehouseList() end)
    if not list or not list.size or not list.get then
        return nil
    end
    local size = intValue(safeCall(function() return list:size() end))
    for index = 0, size - 1 do
        local candidate = safeCall(function() return list:get(index) end)
        local bounds = boundsFromSafehouse(candidate)
        if bounds and bounds.x == x and bounds.y == y and bounds.w == w and bounds.h == h then
            return candidate
        end
    end
    return nil
end

local function replaceJavaStringList(javaList, values)
    if not javaList then
        return
    end
    if javaList.clear then
        pcall(function() javaList:clear() end)
    end
    if type(values) ~= "table" or not javaList.add then
        return
    end
    for _, value in ipairs(values) do
        local text = tostring(value or "")
        if text ~= "" then
            pcall(function() javaList:add(text) end)
        end
    end
end

function YeseMarket.SafehousePurchaseEnabled()
    refreshSandboxOptions()
    return C.SAFEHOUSE_PURCHASE_ENABLED == true
end

function YeseMarket.SafehouseTilePrice()
    refreshSandboxOptions()
    return positiveInt(C.SAFEHOUSE_TILE_PRICE, 4)
end

function YeseMarket.SafehouseAreaPricing(bounds)
    local tilePrice = YeseMarket.SafehouseTilePrice()
    local width = bounds and math.max(0, intValue(bounds.w)) or 0
    local height = bounds and math.max(0, intValue(bounds.h)) or 0
    local tiles = width * height
    return { tiles = tiles, tilePrice = tilePrice, cost = tiles * tilePrice }
end

function YeseMarket.PlayerSafehouse(player)
    player = player or getSpecificPlayer(0)
    if not player or not SafeHouse or not SafeHouse.getSafehouseList then return nil end
    local name = playerUsername(player)
    if name=='' then return nil end
    local data=MewrenSafehouseClient and MewrenSafehouseClient.data
    local id=data and data.primary
    if id and id~='' then
        local row
        for _,candidate in ipairs(data.houses or {}) do
            if tostring(candidate.id)==tostring(id) then row=candidate;break end
        end
        if row then
            local x,y,w,h=tonumber(row.x),tonumber(row.y),tonumber(row.w),tonumber(row.h)
            if x and y and w and h and w>0 and h>0 then
                local primary=findSafehouseByBounds(x,y,w,h)
                if primary and tostring(safeCall(function()return primary:getOwner()end) or '')==name then
                    return primary
                end
            end
        end
    end
    local list=safeCall(function()return SafeHouse.getSafehouseList()end)
    if not list or not list.size or not list.get then return nil end
    local only,count=nil,0
    for i=0,list:size()-1 do
        local h=safeCall(function()return list:get(i)end)
        if h and tostring(safeCall(function()return h:getOwner()end) or '')==name then
            only=h;count=count+1
        end
    end
    if count==1 then return only end
end

function YeseMarket.SafehouseBounds(safehouse)
    return boundsFromSafehouse(safehouse)
end

function YeseMarket.SafehouseIsOwner(player, safehouse)
    player = player or (getSpecificPlayer and getSpecificPlayer(0)) or nil
    safehouse = safehouse or YeseMarket.PlayerSafehouse(player)
    if not player or not safehouse then
        return false
    end
    if safehouse.isOwner and safeCall(function() return safehouse:isOwner(player) end) == true then
        return true
    end
    return tostring(safeCall(function() return safehouse:getOwner() end) or "") == playerUsername(player)
end

function YeseMarket.ApplySafehouseSync(args)
    if not SafeHouse or not SafeHouse.addSafeHouse then
        return false
    end
    args = type(args) == "table" and args or {}
    local x = intValue(args.x)
    local y = intValue(args.y)
    local w = intValue(args.w)
    local h = intValue(args.h)
    if w <= 0 or h <= 0 then
        return false
    end

    local oldBounds = {
        x = intValue(args.oldX),
        y = intValue(args.oldY),
        w = intValue(args.oldW),
        h = intValue(args.oldH),
    }
    local safehouse
    local list=SafeHouse.getSafehouseList()
    for i=0,list:size()-1 do
        local candidate=list:get(i)
        if tostring(candidate:getId())==tostring(args.id) then safehouse=candidate;break end
    end
    if not safehouse and oldBounds then
        safehouse=findSafehouseByBounds(oldBounds.x,oldBounds.y,oldBounds.w,oldBounds.h)
    end
    safehouse=safehouse or findSafehouseByBounds(x,y,w,h)
    if not safehouse then
        -- Native sync is the sole creator; metadata packets never fabricate native ids.
        return false
    end
    safehouse:setX(x);safehouse:setY(y);safehouse:setW(w);safehouse:setH(h)
    safehouse:setOnlineID(SafeHouse.getOnlineID(x,y))
    if not safehouse then
        return false
    end

    if safehouse.setTitle then
        pcall(function() safehouse:setTitle(tostring(args.title or "")) end)
    end
    if args.owner ~= nil and safehouse.setOwner then
        pcall(function() safehouse:setOwner(tostring(args.owner)) end)
    end
    if args.players ~= nil and safehouse.getPlayers then
        replaceJavaStringList(safeCall(function() return safehouse:getPlayers() end), args.players)
    end
    if args.hitPoints ~= nil and safehouse.setHitPoints then
        pcall(function() safehouse:setHitPoints(intValue(args.hitPoints)) end)
    end
    if args.playersRespawn ~= nil and safehouse.getPlayersRespawn then
        replaceJavaStringList(safeCall(function() return safehouse:getPlayersRespawn() end), args.playersRespawn)
    end
    if triggerEvent then
        pcall(function() triggerEvent("OnSafehousesChanged") end)
    end
    return true
end

local function currentBuildingDef(player)
    local square = player ~= nil and safeCall(function() return player:getCurrentSquare() end) or nil
    if square == nil then
        return nil
    end
    local def = safeCall(function()
        return getWorld():getMetaGrid():getBuildingAt(square:getX(), square:getY(), square:getZ())
    end)
    if def == nil then
        local building = safeCall(function() return square:getBuilding() end) or nil
        def = building ~= nil and safeCall(function() return building:getDef() end) or nil
    end
    return def
end

function YeseMarket.PlayerBuildingPurchase(player)
    player = player or (getSpecificPlayer and getSpecificPlayer(0)) or nil
    if player == nil then
        return nil, "SafehouseNotInsideBuilding"
    end
    local def = currentBuildingDef(player)
    if def == nil or safeCall(function() return def:isUserDefined() end)==true then
        return nil, "SafehouseNotInsideBuilding"
    end
    local bounds = {
        x = intValue(safeCall(function() return def:getX() end)),
        y = intValue(safeCall(function() return def:getY() end)),
        w = intValue(safeCall(function() return def:getW() end)),
        h = intValue(safeCall(function() return def:getH() end)),
    }
    if bounds.w <= 0 or bounds.h <= 0 then
        return nil, "SafehouseInvalidArea"
    end
    if MewrenSafehouse.BoundsContainSpawnPoint
            and MewrenSafehouse.BoundsContainSpawnPoint(bounds.x, bounds.y, bounds.w, bounds.h) then
        return bounds, "SafehouseSpawnBuilding"
    end
    return bounds, nil
end

function YeseMarket.BoundsOverlapKnownSafehouse(bounds, ignoreBounds)
    if bounds == nil or SafeHouse == nil or SafeHouse.getSafehouseList == nil then
        return false
    end
    local list = safeCall(function() return SafeHouse.getSafehouseList() end)
    if list == nil or list.size == nil or list.get == nil then
        return false
    end
    local size = intValue(safeCall(function() return list:size() end))
    for index = 0, size - 1 do
        local candidate = safeCall(function() return list:get(index) end)
        local other = candidate ~= nil and boundsFromSafehouse(candidate) or nil
        if other ~= nil and not (ignoreBounds ~= nil and sameBounds(other, ignoreBounds)) then
            local overlap = other.x <= bounds.x + bounds.w - 1 and bounds.x <= other.x + other.w - 1
                and other.y <= bounds.y + bounds.h - 1 and bounds.y <= other.y + other.h - 1
            if overlap then
                return true
            end
        end
    end
    return false
end
