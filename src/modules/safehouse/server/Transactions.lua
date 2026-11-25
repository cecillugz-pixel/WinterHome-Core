require "MewrenTrading/server_settings"
require "MewrenTrading/protocol"
require "MewrenTrading/server_runtime"
require "MewrenTrading/economy_service"
require "MewrenTrading/state_sync"
require "MewrenSafehouse/SpawnPoints"

require "MewrenSafehouse/ServerCore"
local T = require "MewrenActivity/MAC_Transport"
local H = MewrenSafehouseServer
local Market = YeseMarketServer
if rawget(H,'SafehouseLoaded') then
    return
end
H.SafehouseLoaded = true

local C = MewrenSafehouse.Config
local P = MewrenSafehouse.Protocol
local S2C = P.S2C or {}

local function trim(value)
    return tostring(value or ""):match("^%s*(.-)%s*$")
end

local function refreshSandboxOptions()
    if YeseMarket and MewrenSafehouse.ApplyConfig then
        pcall(function()
            MewrenSafehouse.ApplyConfig()
        end)
    end
end

local function safehouseEnabled()
    refreshSandboxOptions()
    return C.SAFEHOUSE_PURCHASE_ENABLED == true
end

local function intValue(value)
    return H.SafeInt(value, 0, -1000000, 1000000)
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
    return positiveSandboxInt(C.SAFEHOUSE_TILE_PRICE, 4)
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
        id = safeCall(function() return H.Id(safehouse) end) or "",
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
    if H.IsAdmin and H.IsAdmin(player) then
        return true
    end
    local username = H.PlayerName(player)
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
            sendServerCommand(player, P.Module, S2C.SafehouseSync or "SafehouseSync", payload)
        else
            sendServerCommand(P.Module, S2C.SafehouseSync or "SafehouseSync", payload)
        end
    end) == true
end

local function forEachOnlinePlayer(callback)
    if not callback then
        return false
    end
    local players = T.players()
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
    -- Local client and service share the native object; there are no peers to
    -- synchronize. The normal MarkPurchased/HouseChanged snapshot updates UI.
    if T.isLocal() then return safehouse ~= nil end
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
    if packetOk then return true end
    return sendMarketSafehouseSync(safehouse)
end

local function removeSafehouse(safehouse)
    if safehouse and SafeHouse and SafeHouse.removeSafeHouse then
        pcall(function()
            SafeHouse.removeSafeHouse(safehouse)
        end)
    end
end

local function syncSafehouseChat(safehouse)
    if T.isLocal() then return end
    if not ChatServer or not ChatServer.getInstance or not safehouse then
        return
    end
    pcall(function()
        local server = ChatServer.getInstance()
        if not MewrenSafehouse.engine() or SafeHouse.whChatId(safehouse:getId())<0 then server:createSafehouseChat(safehouse:getId()) end
        server:syncSafehouseChatMembers(safehouse:getId(), safehouse:getOwner(), safehouse:getPlayers())
    end)
end

local function playerSafehouse(player)
    return H.OwnedHouse(player)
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
    local username = H.PlayerName(player)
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
        title = H.PlayerName(player) .. " Safehouse"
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

-- Exact deny-list: unknown labels and user-built buildings are allowed.
local forbiddenRooms = {
    armystorage = true,
    armysurplus = true,
    armytent = true,
    oldarmy = true,
    policearchive = true,
    policegarage = true,
    policegunstorage = true,
    policelibrary = true,
    policelocker = true,
    policeoffice = true,
    policeoutfitstorage = true,
    policestorage = true,
    policeswat = true,
    swatlocker = true,
    evidenceroom = true,
    interrogationroom = true,
    prisoncells = true,
    prisonerbelongings = true,
    prisonlaundry = true,
    prisonlocker = true,
    prisonstorage = true,
    firegarage = true,
    firestorage = true,
    security = true,
    ww_sherrif = true,
    garage_ranger = true,
    rangerhall = true,
    rangerlocker = true,
    rangeroffice = true,
    rangerstorage = true,
    medical = true,
    oldmedical = true,
    medicaloffice = true,
    medicalstorage = true,
    hospitalhallway = true,
    hospitalroom = true,
    hospitalstorage = true,
    pharmacy = true,
    pharmacystorage = true,
    dentist = true,
    dentiststorage = true,
    laboratory = true,
    morgue = true,
    coroneroffice = true,
    waitingroom = true,
    druglab = true,
    gunstore = true,
    gunstorestorage = true,
    knifestore = true,
    toolstore = true,
    toolstorestorage = true,
    ww_toolstore = true,
    gigamart = true,
    gigamartkitchen = true,
    grocery = true,
    grocerystorage = true,
    conveniencestore = true,
    cornerstore = true,
    cornerstorecounter = true,
    cornerstorestorage = true,
    generalstore = true,
    generalstorestorage = true,
    ww_generalstore = true,
    departmentstore = true,
    departmentstorage = true,
    metalshop = true,
    masonrystore = true,
    paintershop = true,
    gardenstore = true,
    outdoorsupply = true,
    outdoorsupply_storage = true,
    camping = true,
    campingstorage = true,
    sportstore = true,
    sportstorage = true,
    golfstore = true,
    baseballstore = true,
    baseballstorage = true,
    baseballgiftstorage = true,
    clothingstore = true,
    clothingstorage = true,
    leatherclothesstore = true,
    shoestore = true,
    tailoringstore = true,
    weddingstoredress = true,
    weddingstoresuit = true,
    weddingstorestorage = true,
    bagstore = true,
    walletshop = true,
    jewelrystore = true,
    jewelrystorage = true,
    glassesstore = true,
    electronicstore = true,
    electronicsstorage = true,
    camerastore = true,
    cdstore = true,
    musicstore = true,
    movierental = true,
    bookstore = true,
    comicstore = true,
    comicstorage = true,
    artstore = true,
    furniturestore = true,
    housewarestore = true,
    kitchenwares = true,
    toystore = true,
    toystorestorage = true,
    giftstore = true,
    giftstorage = true,
    florist = true,
    petstore = true,
    candystore = true,
    candystorage = true,
    tobaccostore = true,
    tobaccostorage = true,
    liquorstore = true,
    pawnshop = true,
    pawnshopcooking = true,
    pawnshopoffice = true,
    pawnshopstorage = true,
    aesthetic = true,
    aestheticstorage = true,
    ww_aesthetic = true,
    spa = true,
    carsupply = true,
    carsupplysport = true,
    fossoil = true,
    gas2go = true,
    gasstore = true,
    gasstorage = true,
    barbecuestore = true,
    plazastore1 = true,
    zippeestore = true,
    zippeestorage = true,
    bandmerch = true,
    factory = true,
    factorystorage = true,
    warehouse = true,
    derelict_steelfactory = true,
    metalfabrication = true,
    metalfabricationstorage = true,
    metalshipping = true,
    batteryfactory = true,
    batterystorage = true,
    batfactory = true,
    batstorage = true,
    knifefactory = true,
    knifeshipping = true,
    cabinetfactory = true,
    cabinetshipping = true,
    radiofactory = true,
    radioshipping = true,
    radiostorage = true,
    wirefactory = true,
    mapfactory = true,
    mannequinfactory = true,
    mannequinpainting = true,
    dogfoodfactory = true,
    dogfoodshipping = true,
    dogfoodstorage = true,
    golffactory = true,
    golfshipping = true,
    jerkyfactory = true,
    jerkyshipping = true,
    jerkycoldroom = true,
    jerkysmoker = true,
    loggingfactory = true,
    loggingwarehouse = true,
    loggingtruck = true,
    railroadrepair = true,
    railroadstorage = true,
    newspaperprint_herald = true,
    newspapershipping_herald = true,
    newspaperstorage_herald = true,
    brewery = true,
    brewerystorage = true,
    whiskeybottling = true,
    fryshipping = true,
    potatostorage = true,
    producestorage = true,
    mechanic = true,
    controlroom = true,
    construction = true,
    storageunit = true,
    restaurantdining = true,
    restaurantkitchen = true,
    restaurantkitchen_fancy = true,
    burgerdining = true,
    burgerkitchen = true,
    chinesekitchen = true,
    chineserestaurant = true,
    italiankitchen = true,
    italianrestaurant = true,
    mexicankitchen = true,
    sushidining = true,
    sushikitchen = true,
    seafoodkitchen = true,
    catfish_dining = true,
    catfish_kitchen = true,
    pizzakitchen = true,
    pizzawhirled = true,
    pizzawhirledcounter = true,
    cafe = true,
    cafekitchen = true,
    cafeteria = true,
    cafeteriakitchen = true,
    bakery = true,
    bakerykitchen = true,
    butcher = true,
    donut_dining = true,
    donut_kitchen = true,
    donut_kitchenstorage = true,
    icecream = true,
    icecreamkitchen = true,
    fishchipskitchen = true,
    deepfry_kitchen = true,
    hotdogstand = true,
    juicestand = true,
    jayschicken_dining = true,
    jayschicken_kitchen = true,
    dining_crepe = true,
    kitchen_crepe = true,
    westerndining = true,
    westernkitchen = true,
    dinerbackroom = true,
    dinercounter = true,
    dinerkitchen = true,
    spiffo_dining = true,
    spiffoservice = true,
    spiffoskitchen = true,
    spiffosstorage = true,
    bar = true,
    barcountertwiggy = true,
    barkitchen = true,
    barstorage = true,
    ww_bar = true,
    beergarden = true,
    cybercafe = true,
    bowlingalley = true,
    lasertag = true,
    dartgame = true,
    duckshootgame = true,
    hoopgame = true,
    ringtossgame = true,
    throwgame = true,
    stripclub = true,
    stripclubvip = true,
    theatre = true,
    theatrekitchen = true,
    theatrestorage = true,
    arenakitchen = true,
    arenakitchenstorage = true,
    backstage = true,
    viplounge = true,
    office = true,
    officestorage = true,
    cardealershipoffice = true,
    captainoffice = true,
    detectiveoffice = true,
    mayorwestpointoffice = true,
    jackiejayeoffice = true,
    nolansoffice = true,
    church = true,
    officechurch = true,
    classroom = true,
    classroom_anthro = true,
    classroom_medieval = true,
    classroom_pioneer = true,
    classroom_pottery = true,
    elementaryschool = true,
    elementaryclassroom = true,
    secondaryclassroom = true,
    secondaryhall = true,
    schoollab = true,
    schoolstorage = true,
    schoolgymstorage = true,
    library = true,
    universitylibrary = true,
    universitystorage = true,
    musicschool = true,
    daycare = true,
    post = true,
    poststorage = true,
    lostandfound = true,
    motelroom = true,
    motelroomoccupied = true,
}
local function addedRects(final,old)
    if not old or not rectanglesOverlap(final.x,final.y,final.w,final.h,old.x,old.y,old.w,old.h) then return {final} end
    local a,b=math.max(final.x,old.x),math.max(final.y,old.y)
    local c,d=math.min(final.x+final.w,old.x+old.w),math.min(final.y+final.h,old.y+old.h)
    local out={}
    local function add(x,y,w,h) if w>0 and h>0 then out[#out+1]={x=x,y=y,w=w,h=h} end end
    add(final.x,final.y,final.w,b-final.y)
    add(final.x,d,final.w,final.y+final.h-d)
    add(final.x,b,a-final.x,d-b)
    add(c,b,final.x+final.w-c,d-b)
    return out
end
local function overlappingAcquired(final,old,house)
    for _,r in ipairs(addedRects(final,old)) do
        local hit,unknown=overlappingOtherSafehouse(r.x,r.y,r.w,r.h,house)
        if unknown then return nil,true end
        if hit then return hit,false end
    end
    return nil,false
end
local function landSizeError(b)
    local minW,minH=positiveSandboxInt(C.SAFEHOUSE_MIN_WIDTH,3),positiveSandboxInt(C.SAFEHOUSE_MIN_HEIGHT,3)
    local maxW,maxH=positiveSandboxInt(C.SAFEHOUSE_MAX_WIDTH,100),positiveSandboxInt(C.SAFEHOUSE_MAX_HEIGHT,100)
    if b.w<minW then return "SafehouseTooNarrow",{tostring(minW)} end
    if b.h<minH then return "SafehouseTooShort",{tostring(minH)} end
    if b.w>maxW then return "SafehouseTooWide",{tostring(maxW)} end
    if b.h>maxH then return "SafehouseTooTall",{tostring(maxH)} end
end
local function playerInside(player,b)
    local px,py=math.floor(player:getX()),math.floor(player:getY())
    return px>=b.x and px<b.x+b.w and py>=b.y and py<b.y+b.h
end
-- B42.22 meta cells are 256 tiles. Avoid the global range-query width/height bug.
local function validateLand(final,old)
    local ok,key,params=pcall(function()
        local grid=getWorld():getMetaGrid()
        if not grid or not grid:isValidSquare(final.x,final.y)
            or not grid:isValidSquare(final.x+final.w-1,final.y+final.h-1) then return "SafehouseInvalidArea" end
        local buildings=ArrayList.new()
        local checked={}
        for _,r in ipairs(addedRects(final,old)) do
            if MewrenSafehouse.BoundsContainSpawnPoint and MewrenSafehouse.BoundsContainSpawnPoint(r.x,r.y,r.w,r.h) then
                return "SafehouseSpawnBuilding"
            end
            for cx=math.floor(r.x/256),math.floor((r.x+r.w-1)/256) do
                for cy=math.floor(r.y/256),math.floor((r.y+r.h-1)/256) do
                    local cell=grid:getCellData(cx,cy)
                    if cell then
                        local x,y=math.max(r.x,cx*256),math.max(r.y,cy*256)
                        local w,h=math.min(r.x+r.w,(cx+1)*256)-x,math.min(r.y+r.h,(cy+1)*256)-y
                        cell:getBuildingsIntersecting(x,y,w,h,true,buildings)
                    end
                end
            end
        end
        for i=0,buildings:size()-1 do
            local building=buildings:get(i)
            if building and not checked[building] then
                checked[building]=true
                if not building:isUserDefined() then
                    local rooms=building:getRooms()
                    if rooms then
                        for j=0,rooms:size()-1 do
                            local room=rooms:get(j)
                            local name=room and room:getName()
                            if name and forbiddenRooms[tostring(name):lower()] then return "SafehouseForbiddenRoom",{tostring(name)} end
                        end
                    end
                end
            end
        end
    end)
    if not ok then
        print("[MewrenSafehouse] land metadata query failed: "..tostring(key))
        return "SafehouseUnavailable"
    end
    return key,params
end
H.AddedLandRects=addedRects
H.ValidateLand=validateLand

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
    local requesterName = H.PlayerName(requester)
    local found = nil
    forEachOnlinePlayer(function(onlinePlayer)
        if found ~= nil then
            return
        end
        if onlinePlayer == requester then
            return
        end
        local username = H.PlayerName(onlinePlayer)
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

    if not H.IsPlayerObject(player) or not SafeHouse or not SafeHouse.addSafeHouse then
        return nil, "SafehouseUnavailable"
    end

    -- Honor the requested bounds regardless of client/server BuildingDef differences.
    local x,y,w,h=intValue(args.x),intValue(args.y),intValue(args.w),intValue(args.h)
    local final={x=x,y=y,w=w,h=h}
    local key,params=landSizeError(final)
    if key then return nil,key,params end
    if not playerInside(player,final) then return nil,"SafehouseNotInsideArea" end
    if playerHasSafehouse(player) then return nil,"SafehouseAlreadyOwned" end
    key,params=validateLand(final,nil)
    if key then return nil,key,params end
    local intruder=findUnauthorizedPlayerInArea(player,nil,x,y,w,h,nil)
    if intruder then return nil,"SafehousePlayerInArea",{H.PlayerName(intruder)} end
    if not isPlayerNearArea(player, x, y, w, h) then
        return nil, "SafehouseTooFar"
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

function H.PreviewSafehousePurchase(player, args)
    args = H.CommandArgs(args)
    local requestId = tonumber(args.requestId)
    if requestId == nil or requestId ~= requestId or requestId == math.huge or requestId == -math.huge
            or requestId ~= math.floor(requestId) or requestId < 1 or requestId > 2147483647 then
        return
    end

    local candidate, errorKey, errorArgs = resolveSafehousePurchaseCandidate(player, args)
    H.SendToPlayer(player, P.S2C.SafehousePurchasePreview, {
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

function H.BuySafehouse(player, args)
    args = H.CommandArgs(args)
    local candidate, errorKey, errorArgs = resolveSafehousePurchaseCandidate(player, args)
    if candidate == nil then
        H.Reply(player, errorKey or "SafehouseUnavailable", errorArgs)
        return
    end

    local x = candidate.x
    local y = candidate.y
    local w = candidate.w
    local h = candidate.h
    local area = candidate.area
    local pricing = candidate.pricing
    local cost = candidate.cost
    if not H.Pay(player, cost) then
        H.Reply(player, "NoMoney")
        return
    end

    local title = cleanTitle(player, args.title)
    local username = H.PlayerName(player)
    local safehouse = addSafehouse(x, y, w, h, username)
    if not safehouse then
        H.AddCoins(player, cost)
        H.Reply(player, "SafehouseCreateFailed", nil, { player = true })
        return
    end

    pcall(function()
        safehouse:setTitle(title)
    end)

    if not sendSafehouseSync(safehouse) then
        removeSafehouse(safehouse)
        H.AddCoins(player, cost)
        H.Reply(player, "SafehouseCreateFailed", nil, { player = true })
        return
    end

    syncSafehouseChat(safehouse)

    if H.RecordPlayerFlow then
        H.RecordPlayerFlow(player, "out", "safehouse_buy", "YeseMarket.Safehouse", area, cost, {
            label = title,
            tilePrice = pricing.tilePrice,
        })
    end
    if H.RecordMarketEvent then
        H.RecordMarketEvent("safehouse", player, "YeseMarket.Safehouse", area, cost)
    end

    H.MarkPurchased(player, safehouse)
    if H.Audit then
        H.Audit.safehouse("CREATE", {
            houseId = H.Id(safehouse),
            house = safehouse,
            actor = username,
            source = "shop_purchase",
            cost = cost,
            addedArea = area,
        })
    end
    H.Reply(player, "SafehouseBought", { tostring(area), tostring(cost) }, { player = true, stats = true })
    H.BroadcastStatsState(player)
end

local function resizeInPlace(h,old,final)
    if not (h.setX and h.setY and h.setW and h.setH) then return false end
    H.Id(h);H.Meta(h)
    local oldOnlineId=safeCall(function() return h:getOnlineID() end)
    local function setBounds(b,onlineId)
        h:setX(b.x);h:setY(b.y);h:setW(b.w);h:setH(b.h)
        if h.setOnlineID and type(onlineId)=="number" then h:setOnlineID(onlineId) end
        if SafeHouse.updateSafehousePlayersConnected then SafeHouse.updateSafehousePlayersConnected() end
    end
    local ok,err=pcall(function()
        setBounds(final,SafeHouse.getOnlineID(final.x,final.y))
        H.Index(h);H.Save()
        if not sendSafehouseSync(h,old) then error("SyncFailed") end
        syncSafehouseChat(h);H.Push(h)
    end)
    if ok then return true end
    local restored,why=pcall(function()
        setBounds(old,oldOnlineId);H.Index(h);H.Save()
        sendSafehouseSync(h,final);syncSafehouseChat(h);H.Push(h)
    end)
    if not restored then print("[MewrenSafehouse][CRITICAL] resize rollback: "..tostring(why)) end
    print("[MewrenSafehouse] resize failed: "..tostring(err))
    return false
end

function H.ExpandSafehouse(player, args)
    args = H.CommandArgs(args)
    if not safehouseEnabled() then
        H.Reply(player, "SafehouseDisabled")
        return
    end

    if not H.IsPlayerObject(player) or not SafeHouse or not SafeHouse.addSafeHouse or not SafeHouse.removeSafeHouse then
        H.Reply(player, "SafehouseUnavailable")
        return
    end

    local safehouse = playerSafehouse(player)
    if not safehouse then
        H.Reply(player, "SafehouseNoOwned")
        return
    end
    if not playerOwnsSafehouse(player, safehouse) then
        H.Reply(player, "SafehouseOwnerOnly")
        return
    end

    local oldBounds = safehouseBounds(safehouse)
    if not oldBounds or oldBounds.w <= 0 or oldBounds.h <= 0 then
        H.Reply(player, "SafehouseInvalidArea")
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
        H.Reply(player, "SafehouseInvalidArea")
        return
    end

    if not boundsFullyContain(final, oldBounds) then
        H.Reply(player, "SafehouseExpandMustContain")
        return
    end
    local oldArea = oldBounds.w * oldBounds.h
    local finalArea = final.w * final.h
    local addedArea = finalArea - oldArea
    if addedArea <= 0 then
        H.Reply(player, "SafehouseExpandMustContain")
        return
    end

    local key,params=landSizeError(final)
    if not key then key,params=validateLand(final,oldBounds) end
    if key then H.Reply(player,key,params);return end

    if not isPlayerNearArea(player, final.x, final.y, final.w, final.h) then
        H.Reply(player, "SafehouseTooFar")
        return
    end
    local expandOverlap, expandOverlapUnknown = overlappingAcquired(final,oldBounds,safehouse)
    if expandOverlapUnknown then
        H.Reply(player, "SafehouseUnavailable")
        return
    end
    if expandOverlap then
        H.Reply(player, "SafehouseOverlap")
        return
    end
    local intruder = findUnauthorizedPlayerInArea(player, safehouse, final.x, final.y, final.w, final.h, oldBounds)
    if intruder then
        H.Reply(player, "SafehousePlayerInArea", { H.PlayerName(intruder) })
        return
    end

    local pricing = safehouseAreaPricing(addedArea, 1)
    local cost = intValue(pricing and pricing.cost)
    if cost <= 0 then
        H.Reply(player, "SafehouseInvalidArea")
        return
    end
    if not H.Pay(player, cost) then
        H.Reply(player, "NoMoney")
        return
    end

    if not resizeInPlace(safehouse,oldBounds,final) then
        H.AddCoins(player,cost)
        H.Reply(player,"SafehouseExpandFailed",nil,{player=true})
        return
    end
    if H.Audit then
        H.Audit.safehouse("EXPAND", {
            houseId = H.Id(safehouse),
            house = safehouse,
            actor = H.PlayerName(player),
            source = "mod_ui",
            oldBounds = oldBounds,
            newBounds = final,
            addedArea = addedArea,
            cost = cost,
        })
    end

    if H.RecordPlayerFlow then
        H.RecordPlayerFlow(player, "out", "safehouse_expand", "YeseMarket.Safehouse", addedArea, cost, {
            label = tostring(safeCall(function()
                return safehouse:getTitle()
            end) or ""),
            tilePrice = pricing.tilePrice,
        })
    end
    if H.RecordMarketEvent then
        H.RecordMarketEvent("safehouse_expand", player, "YeseMarket.Safehouse", addedArea, cost)
    end

    H.Reply(player, "SafehouseExpanded", { tostring(addedArea), tostring(cost) }, { player = true, stats = true })
    H.BroadcastStatsState(player)
end

function H.ShrinkSafehouse(player,args)
    args=H.CommandArgs(args)
    if not safehouseEnabled() then H.Reply(player,"SafehouseDisabled");return end
    local h=playerSafehouse(player)
    if not h then H.Reply(player,"SafehouseNoOwned");return end
    if not playerOwnsSafehouse(player,h) then H.Reply(player,"SafehouseOwnerOnly");return end
    local old=safehouseBounds(h)
    local final={x=intValue(args.x),y=intValue(args.y),w=intValue(args.w),h=intValue(args.h)}
    local key,params=landSizeError(final)
    if key then H.Reply(player,key,params);return end
    if not old or not boundsFullyContain(old,final) or final.w*final.h>=old.w*old.h then
        H.Reply(player,"SafehouseShrinkMustBeInside");return
    end
    if not isPlayerNearArea(player,old.x,old.y,old.w,old.h) then H.Reply(player,"SafehouseTooFar");return end
    if not resizeInPlace(h,old,final) then H.Reply(player,"SafehouseShrinkFailed");return end
    local released=old.w*old.h-final.w*final.h
    if H.Audit then H.Audit.safehouse("SHRINK",{houseId=H.Id(h),house=h,actor=H.PlayerName(player),source="mod_ui",oldBounds=old,newBounds=final,releasedArea=released,cost=0}) end
    H.Reply(player,"SafehouseShrunk",{tostring(released)},{player=true})
end

-- r28: permanent land-for-land relocation, with the source's staged native
-- replacement and WinterHome market-area accounting. No 30-minute/5-attempt cap.
-- Preserve real owners and existing ledger, property ID, permissions and UI.

local function nativeExists(house)
    local list = SafeHouse and SafeHouse.getSafehouseList and safeCall(function() return SafeHouse.getSafehouseList() end)
    if not list then return nil end
    local n=safeCall(function() return list:size() end)
    if type(n)~='number' then return nil end
    for i=0,n-1 do
        if list:get(i)==house then return true end
    end
    return false
end

local function nativeRemoveChecked(house)
    if not house then return false end
    local ok=pcall(function() SafeHouse.removeSafeHouse(house) end)
    if not ok then return false end
    return nativeExists(house)==false
end

local function nativeClone(snapshot, bounds)
    local new=addSafehouse(bounds.x,bounds.y,bounds.w,bounds.h,snapshot.owner)
    if not new then return nil end
    local ok=pcall(function()
        new:setTitle(snapshot.title)
        for _,name in ipairs(snapshot.players or {}) do
            if name~=snapshot.owner then new:addPlayer(name) end
        end
        for _,name in ipairs(snapshot.playersRespawn or {}) do
            new:setRespawnInSafehouse(true,name)
        end
        if new.setLastVisited and snapshot.lastVisited then new:setLastVisited(snapshot.lastVisited) end
        if new.setHitPoints and snapshot.hitPoints then new:setHitPoints(snapshot.hitPoints) end
        if new.setDatetimeCreated and snapshot.created then new:setDatetimeCreated(snapshot.created) end
    end)
    if not ok then
        if not nativeRemoveChecked(new) then
            print('[MewrenSafehouse][CRITICAL] new native setup and cleanup both failed; check region '..bounds.x..','..bounds.y)
            return nil,true
        end
        return nil,false
    end
    return new
end

function H.RedrawSafehouse(player,args)
    args=H.CommandArgs(args)
    if not safehouseEnabled() then H.Reply(player,'SafehouseDisabled');return end
    if not H.IsPlayerObject(player) or not SafeHouse or not SafeHouse.removeSafeHouse or not SafeHouse.addSafeHouse or not SafeHouse.getSafehouseList then
        H.Reply(player,'SafehouseUnavailable');return
    end
    local old=playerSafehouse(player)
    if not old then H.Reply(player,'SafehouseNoOwned');return end
    if not playerOwnsSafehouse(player,old) then H.Reply(player,'SafehouseOwnerOnly');return end
    local id=H.Id(old)
    -- Legacy original-owner houses are also eligible; this is not a timed redraw.
    local meta=H.Meta(old)
    local oldBounds=safehouseBounds(old)
    if not oldBounds then H.Reply(player,'SafehouseInvalidArea');return end
    local final={x=intValue(args.x),y=intValue(args.y),w=intValue(args.w),h=intValue(args.h)}
    if not final.x or not final.y or not final.w or not final.h or final.w<=0 or final.h<=0 then
        H.Reply(player,'SafehouseInvalidArea');return
    end
    if final.x==oldBounds.x and final.y==oldBounds.y and final.w==oldBounds.w and final.h==oldBounds.h then
        H.Reply(player,'SafehouseInvalidArea');return
    end
    local key,params=landSizeError(final)
    if not key then key,params=validateLand(final,oldBounds) end
    if key then H.Reply(player,key,params);return end
    if not playerInside(player,final) then H.Reply(player,"SafehouseNotInsideArea");return end
    if not isPlayerNearArea(player,final.x,final.y,final.w,final.h) then
        H.Reply(player,'SafehouseTooFar');return
    end
    local overlap,unknown=overlappingAcquired(final,oldBounds,old)
    if unknown then H.Reply(player,'SafehouseUnavailable');return end
    if overlap then H.Reply(player,'SafehouseOverlap');return end
    local intruder=findUnauthorizedPlayerInArea(player,old,final.x,final.y,final.w,final.h,oldBounds)
    if intruder then H.Reply(player,'SafehousePlayerInArea',{H.PlayerName(intruder)});return end
    -- Use the *current* tile rate for both new land and old land credit.
    -- A smaller plot has zero charge, never a negative payout.
    local oldArea=oldBounds.w*oldBounds.h
    local newArea=final.w*final.h
    local extraTiles=math.max(0,newArea-oldArea)
    local tilePrice=safehouseTilePrice()
    local cost=extraTiles*tilePrice
    if Market.MAX_COMMAND_NUMBER and cost>Market.MAX_COMMAND_NUMBER then
        H.Reply(player,'SafehouseInvalidArea');return
    end
    local _,payerKey=H.Actor(player)
    local balanceBefore=nil
    if cost>0 then
        if not payerKey or not Market.PlayerData then H.Reply(player,'SafehouseUnavailable');return end
        local account=Market.PlayerData(player)
        balanceBefore=account and tonumber(account.coins)
        if not balanceBefore or balanceBefore<cost then H.Reply(player,'NoMoney');return end
    end
    local snapshot=safehouseSnapshot(old)
    if not snapshot then H.Reply(player,'SafehouseRedrawFailed');return end
    snapshot.lastVisited=safeCall(function() return old:getLastVisited() end)
    snapshot.created=safeCall(function() return old:getDatetimeCreated() end)
    -- Journal first, debit only after the replacement has been built.  On a
    -- crash the saved wallet baseline differentiates paid from unpaid intent.
    local d=H.DB()
    d.redrawJournal=d.redrawJournal or {}
    if d.redrawJournal[id] then H.Reply(player,'SafehouseRedrawFailed');return end
    local intent={old=oldBounds,final=final,snapshot=snapshot,
        cost=cost,payerKey=payerKey,walletBefore=balanceBefore,billingState='reserved'}
    d.redrawJournal[id]=intent
    local intentOk,intentErr=pcall(H.Save)
    if not intentOk then
        d.redrawJournal[id]=nil
        print('[MewrenSafehouse] failed to persist relocation intent: '..tostring(intentErr))
        H.Reply(player,'SafehouseRedrawFailed');return
    end
    local function clearIntent()
        d.redrawJournal[id]=nil
        H.Save()
    end
    local function refundPaid()
        if cost==0 then return true end
        -- Work directly with the market wallet, keyed by its existing account
        -- identity.  If it already matches the baseline, no duplicate refund.
        return H.RestoreRelocationCredit(intent)
    end
    local replacement,cleanupFailed=nativeClone(snapshot,final)
    if not replacement then
        if not cleanupFailed then
            local cleaned=pcall(clearIntent)
            if not cleaned then print('[MewrenSafehouse][CRITICAL] failed to clear aborted redraw intent '..id) end
        end -- Keep intent for startup duplicate cleanup if native setup cleanup failed.
        H.Reply(player,'SafehouseRedrawFailed');return
    end
    -- Charge before releasing the original house; failure cannot take the old plot.
    if cost>0 then
        intent.billingState='charging'
        local marked=pcall(H.Save)
        if not marked then
            if nativeRemoveChecked(replacement) then pcall(clearIntent) end
            H.Reply(player,'SafehouseRedrawFailed');return
        end
        local paidOk,paid=pcall(H.Pay,player,cost)
        if not paidOk or not paid then
            -- A payment failure may be raised after a debit; reconcile against
            -- the saved balance before discarding the transaction intent.
            if nativeRemoveChecked(replacement) and refundPaid() then pcall(clearIntent) end
            H.Reply(player,paidOk and 'NoMoney' or 'SafehouseRedrawFailed');return
        end
        intent.billingState='paid'
        if not pcall(H.Save) then
            if nativeRemoveChecked(replacement) and refundPaid() then pcall(clearIntent) end
            H.Reply(player,'SafehouseRedrawFailed');return
        end
    end
    -- Follow source order: create a fully formed native, then release old native.
    local oldReleased=nativeRemoveChecked(old)
    if not oldReleased then
        if nativeRemoveChecked(replacement) then
            if refundPaid() then pcall(clearIntent)
            else print('[MewrenSafehouse][CRITICAL] relocation refund pending; id='..id) end
        else
            print('[MewrenSafehouse][CRITICAL] relocation cleanup failed while old remains, id='..id)
            -- Retain intent for startup duplicate cleanup and refund.
        end
        H.Reply(player,'SafehouseRedrawFailed');return
    end

    -- Rebind the old stable WinterHome ID to the replacement, not the foreign marker scheme.
    H.ids[replacement]=id
    local committed=false
    local ok,err=pcall(function()
        H.Index(replacement)
        H.Meta(replacement)
        H.Save()
        if not sendSafehouseSync(replacement,oldBounds) then error('SyncFailed') end
        if SafeHouse.updateSafehousePlayersConnected then SafeHouse.updateSafehousePlayersConnected() end
        syncSafehouseChat(replacement)
        H.ApplyPolicy(replacement)
        H.Push(replacement)
        clearIntent()
        committed=true
    end)
    if not ok or not committed then
        print('[MewrenSafehouse] redraw failed after old native release: '..tostring(err)..' id='..id)
        -- Rebuild the old native BEFORE removing the replacement. Never leave the player homeless.
        local restored=nativeClone(snapshot,oldBounds)
        if restored then
            H.ids[restored]=id
            H.Index(restored)
            local removedNew=nativeRemoveChecked(replacement)
            if not removedNew then print('[MewrenSafehouse][CRITICAL] relocation rollback left duplicate new house; id='..id) end
            if removedNew and refundPaid() then pcall(clearIntent) end
            pcall(function() sendSafehouseSync(restored,final) end)
            pcall(function() syncSafehouseChat(restored);H.ApplyPolicy(restored);H.Push(restored) end)
        else
            -- Keep a replacement house if the native engine cannot recreate the old one.
            H.ids[replacement]=id
            H.Index(replacement)
            -- Since the new house remains the player's property, keep the
            -- supplemental payment and finish the journal as committed.
            pcall(clearIntent)
            pcall(function() sendSafehouseSync(replacement,oldBounds);H.ApplyPolicy(replacement);H.Push(replacement) end)
            print('[MewrenSafehouse][CRITICAL] original native could not be restored; replacement retained for house '..id)
        end
        H.Reply(player,'SafehouseRedrawFailed');return
    end
    H.RemoveChat(old)
    if H.Audit then
        H.Audit.safehouse("RELOCATE", {
            houseId = id,
            house = replacement,
            actor = H.PlayerName(player),
            source = "mod_ui",
            oldBounds = oldBounds,
            newBounds = final,
            extraTiles = extraTiles,
            cost = cost,
        })
    end
    if cost>0 then
        -- Economy audit failures cannot retroactively undo a committed move.
        local audited,reason=pcall(function()
            if H.RecordPlayerFlow then H.RecordPlayerFlow(player,'out','safehouse_relocate','YeseMarket.Safehouse',extraTiles,cost,{tilePrice=tilePrice}) end
            if H.RecordMarketEvent then H.RecordMarketEvent('safehouse_relocate',player,'YeseMarket.Safehouse',extraTiles,cost) end
            if H.BroadcastStatsState then H.BroadcastStatsState(player) end
        end)
        if not audited then print('[MewrenSafehouse] relocation economy audit error: '..tostring(reason)) end
    end
    H.Reply(player,'SafehouseRedrawn',{tostring(cost)},{player=true,stats=true})
end

H.SyncHouse = sendSafehouseSync
H.SyncChat = syncSafehouseChat
H.SnapshotNative = safehouseSnapshot
