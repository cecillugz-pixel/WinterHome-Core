-- WinterHome r27: translated from MinidoracatSafehouseFor42/Permissions.lua 0.12.3.
-- The action wrappers, target mapping, and multi-tile footprint retain the upstream logic.
-- Only the property/identity backend and the per-member bitmask are adapted to r26.
if isClient() then return end
local H = require 'MewrenSafehouse/ServerCore'
local P = H.Permissions or {}
H.Permissions = P
if P.ready then return P end
P.ready = true
local BIT = { BUILD='memberBuild', USE='memberUse', MOVE='memberMove', FARM='memberFarm' }
P.BIT = BIT
P.outbox = P.outbox or {}
-- Cheap OnTick guard: PZ/Kahlua does not export the standard Lua next() global.
P.hasPending = false
function P.log(s) print('[MewrenSafehouse] '..tostring(s)) end
function P.finite(v) return type(v)=='number' and v==v and v~=math.huge and v~=-math.huge end
function P.squareOf(o)
    if o == nil then return nil end
    if instanceof(o,'IsoGridSquare') then return o end
    if instanceof(o,'IsoObject') then return o:getSquare() end
    return nil
end
function P.squareAt(x,y,z)
    if not (P.finite(x) and P.finite(y) and P.finite(z)) then return nil end
    local cell=getCell()
    return cell and cell:getGridSquare(x,y,z) or nil
end
local function plantSquare(self)
    local plant = self.plant
    if type(plant) ~= "table" then return nil end
    return P.squareAt(plant.x, plant.y, plant.z)
end

-- 液體面板：source／target 的擁有者（ISFluidTransferAction.lua:119-120 → ISFluidContainer:getOwner :78-85）是世界物件才算
local function fluidSquare(self)
    return P.squareOf(self.sourceOwner) or P.squareOf(self.targetOwner)
end

-- { 類別名, 位元, 取目標 }：欄位出處是各類別 :new 裡的那一行
P.WRAPS = {
    { "ISToggleLightAction", BIT.USE, function(a) return P.squareOf(a.object) end },        -- ISToggleLightAction.lua:45
    -- 裝上、取下燈泡與電池、改裝燈具（complete 才改燈，ISLightActions.lua:25-34）
    { "ISLightActions", BIT.USE, function(a) return P.squareOf(a.lightswitch) end },          -- ISLightActions.lua:110
    { "ISToggleStoveAction", BIT.USE, function(a) return P.squareOf(a.object) end },        -- ISToggleStoveAction.lua:37
    { "ISRadioAction", BIT.USE, function(a) return P.squareOf(a.device) end },              -- ISRadioAction.lua:197
    { "ISPlugGenerator", BIT.USE, function(a) return P.squareOf(a.generator) end },         -- ISPlugGenerator.lua:53
    { "ISActivateGenerator", BIT.USE, function(a) return P.squareOf(a.generator) end },     -- ISActivateGenerator.lua:62
    -- 加油、修理與搬走發電機（2026-10-14 寫 perm3-mp 時發現沒包；三個都在 complete 才改發電機）
    { "ISAddFuel", BIT.USE, function(a) return P.squareOf(a.generator) end },              -- ISAddFuel.lua:74
    { "ISFixGenerator", BIT.USE, function(a) return P.squareOf(a.generator) end },         -- ISFixGenerator.lua:89
    { "ISTakeGenerator", BIT.MOVE, function(a) return P.squareOf(a.generator) end },       -- ISTakeGenerator.lua:66
    { "ISFluidTransferAction", BIT.USE, fluidSquare },
    { "ISMoveablesAction", BIT.MOVE, function(a) return P.squareOf(a.square) end },         -- ISMoveablesAction.lua:274
    { "ISDestroyStuffAction", BIT.BUILD, function(a) return P.squareOf(a.item) end },       -- ISDestroyStuffAction.lua:362
    { "ISDismantleAction", BIT.BUILD, function(a) return P.squareOf(a.thumpable) end },     -- ISDismantleAction.lua:107
    { "ISBarricadeAction", BIT.BUILD, function(a) return P.squareOf(a.item) end },          -- ISBarricadeAction.lua:193
    { "ISUnbarricadeAction", BIT.BUILD, function(a) return P.squareOf(a.item) end },        -- ISUnbarricadeAction.lua:167
    { "ISPlowAction", BIT.FARM, function(a) return P.squareOf(a.gridSquare) end },          -- ISPlowAction.lua:152
    { "ISSeedActionNew", BIT.FARM, plantSquare },
    { "ISHarvestPlantAction", BIT.FARM, plantSquare },
    { "ISCurePlantAction", BIT.FARM, plantSquare },
    { "ISWaterPlantAction", BIT.FARM, function(a) return P.squareOf(a.sq) end },            -- ISWaterPlantAction.lua:143
}


-- Only actual native houses registered by r26 are controlled; no foreign claim registry.
function P.claimAt(x,y)
    for _,h in pairs(H.byId) do
        local bx,by,bw,bh=h:getX(),h:getY(),h:getW(),h:getH()
        if bx<=x and x<bx+bw and by<=y and y<by+bh then return h end
    end
    return nil
end
function P.deniesAt(player,x,y,bit,label,preview)
    if player==nil or not P.finite(x) or not P.finite(y) then return false end
    local house=P.claimAt(x,y)
    if not house then return false end
    if H.IsAdmin and H.IsAdmin(player) then return false end
    local name=H.Actor(player)
    if not name or not H.IsMember(house,name) or house:getOwner()==name then return false end
    local policy=H.Meta(house)
    -- Missing keys in old saves default to permissive, preserving all r26 members.
    if policy[bit]~=false then return false end
    if not preview then
        P.outbox[player]={field=bit}
        P.hasPending=true
        local scheduled = false
        local okRt, rt = pcall(require, 'Core/WH_Runtime')
        if okRt and type(rt) == 'table' and type(rt.wakeTask) == 'function' then
            scheduled = (rt.wakeTask('safehouse_perm_flush', 0, function()
                P.flush()
                if not P.hasPending then return false end
            end) == true)
        end
        if not scheduled then
            P.flush()
        end
    end
    return true
end
function P.denies(player,sq,bit,label)
    if player==nil or sq==nil then return false end
    return P.deniesAt(player,sq:getX(),sq:getY(),bit,label)
end
local POS_FNS = { "getSquare2Pos", "getSquare3Pos", "getSquare4Pos", "getSquareTopPos" }

-- 建造物件 create(x, y, z, north) 會寫入的每一格的 x, y（扁平 x1, y1, x2, y2…；第一組是錨點）。claim 是平面範圍，
-- 樓層不必列。認不得的類別只有錨點。item 是伺服器重建的建造物件（BuildAction.java:121-162），
-- 呼叫物件方法的每一段都 pcall：丟錯就略過那段，錨點照查。ponytail: 照方法名認類別，子類別改寫 create 的範圍算不到；遇到再加。
function P.buildCells(item, x, y, z, north)
    local cells = { x, y }
    if type(item) ~= "table" then return cells end
    local function add(cx, cy)
        if P.finite(cx) and P.finite(cy) then
            cells[#cells + 1] = math.floor(cx)
            cells[#cells + 1] = math.floor(cy)
        end
    end
    -- entity：照 face 逐格（ISBuildIsoEntity:create :579-592；isValid :458-474 同一個判斷）。其他 MOD 的 getFace 不一定是
    -- FaceScript：Knox Buildworks 只回 getFaceName（KBWBuildingObject.lua:693-696），0.12.0 在這裡丟錯，連屋主都蓋不了。
    -- 先看方法在不在：pcall 接住的錯照樣在伺服器 log 印堆疊（KahluaThread.java:953-963）
    if type(item.getFace) == "function" then
        pcall(function()
            local face = item:getFace()
            if face == nil or type(face.getzLayers) ~= "function" then return end
            for zz = 0, face:getzLayers() - 1 do
                for xx = 0, face:getWidth() - 1 do
                    for yy = 0, face:getHeight() - 1 do
                        local info = face:getTileInfo(xx, yy, zz)
                        if info and (info:getSpriteName() or info:isBlocking()) then add(x + xx, y + yy) end
                    end
                end
            end
        end)
    end
    -- Knox Buildworks：create 照 getFootprint() 的 dx／dy 放有 sprite 的格、補建有 sprite 或 blocks 的格
    -- （KBWBuildingObject.lua:715-723, 1413-1416）。footprint 照 nSprite 選面（:685-688）：伺服器用 new 從 direction
    -- 重建（:470-486），但牆類的 create 先照 north 改 nSprite（:1313-1316）。direction 與 north 是封包裡兩個欄位，
    -- 改過的客戶端可以送不一致的，所以牆類照 create 的規則算、算完還原
    if type(item.getFootprint) == "function" then
        local saved = item.nSprite
        if item.isWallLike == true then item.nSprite = north and 2 or 1 end
        pcall(function()
            for _, t in ipairs(item:getFootprint() or {}) do
                if type(t) == "table" and (t.sprite or t.blocks) then add(x + (t.dx or 0), y + (t.dy or 0)) end
            end
        end)
        item.nSprite = saved
    end
    local pos = { getX = function() return x end, getY = function() return y end, getZ = function() return z end }
    for _, name in ipairs(POS_FNS) do
        if type(item[name]) == "function" then
            local ok, cx, cy = pcall(item[name], item, pos, north)
            if ok then add(cx, cy) end
        end
    end
    -- 兔籠：IsoHutch 照 def.extraSprites 的 xoffset／yoffset 建其餘各格（IsoHutch.java:87-115）
    local def = item.def
    if type(def) == "table" and type(def.extraSprites) == "table" then
        for _, s in pairs(def.extraSprites) do
            if type(s) == "table" and P.finite(s.xoffset) and P.finite(s.yoffset) then add(x + s.xoffset, y + s.yoffset) end
        end
    end
    -- 原版坡道游標：一直線 20 格（ISBuildRampCursor.lua:5-36；north20／south20 同一段，west20／east20 同一段）
    if type(item.addRampObject) == "function" then
        local w = item.which
        for i = 1, 19 do
            if w == "north20" or w == "south20" then add(x, y - i) elseif w == "west20" or w == "east20" then add(x - i, y) end
        end
    end
    return cells
end


function P.flush()
    if not P.hasPending then return end
    local pending=P.outbox;P.outbox={};P.hasPending=false
    for player,args in pairs(pending) do
        if player then pcall(H.SendToPlayer,player,'Message',{key='SafehousePermissionDenied'}) end
    end
end
local function wrapComplete(name, bit, pick)
    local cls = _G[name]
    if type(cls) ~= "table" or type(cls.complete) ~= "function" then
        P.log("permissions: " .. name .. ".complete missing, not wrapped")
        return
    end
    local orig = cls.complete
    cls.complete = function(self)
        if P.denies(self.character, pick(self), bit, name) then return false end
        return orig(self)
    end
end

-- 取水：serverStart 擋下就不呼叫原函式（不排 takeFluid），updateUse 變 no-op，complete 回 false
local function wrapTakeWater()
    local W = ISTakeWaterAction
    if type(W) ~= "table" or type(W.serverStart) ~= "function" or type(W.updateUse) ~= "function"
        or type(W.complete) ~= "function" then
        P.log("permissions: ISTakeWaterAction missing, not wrapped")
        return
    end
    local oStart, oUse, oComplete = W.serverStart, W.updateUse, W.complete
    local function target(self) return P.squareOf(self.waterObject) end   -- ISTakeWaterAction.lua:178
    W.serverStart = function(self)
        if P.denies(self.character, target(self), BIT.USE, "ISTakeWaterAction") then
            self.whSafehouseDenied = true
            return
        end
        return oStart(self)
    end
    W.updateUse = function(self, delta)
        if self.whSafehouseDenied then return end
        return oUse(self, delta)
    end
    W.complete = function(self)
        if self.whSafehouseDenied or P.denies(self.character, target(self), BIT.USE, "ISTakeWaterAction") then return false end
        return oComplete(self)
    end
end

-- 全域 Actions.build（ActionManager.lua:26-32）：任一格拒絕就不呼叫原函式；客戶端照樣顯示完成，靠 denied 推送說明。
-- 只看座標，不需要格子存在（P.deniesAt）。
local function wrapBuild()
    if type(Actions) ~= "table" or type(Actions.build) ~= "function" then
        P.log("permissions: Actions.build missing, not wrapped")
        return
    end
    local orig = Actions.build
    Actions.build = function(character, args)
        if type(args) == "table" and character ~= nil
            and P.finite(args.x) and P.finite(args.y) and P.finite(args.z) then
            local cells = P.buildCells(args.item, math.floor(args.x), math.floor(args.y), math.floor(args.z), args.north == true)
            for i = 1, #cells, 2 do
                if P.deniesAt(character, cells[i], cells[i + 1], BIT.BUILD, "Actions.build") then return end
            end
        end
        return orig(character, args)
    end
end

-- SFarmingSystemCommands（farmingCommands.lua:13-141）：SFarmingSystem:OnClientCommand 每次以欄位查表（SFarmingSystem.lua:84, 577），
-- 換欄位就生效。player 為 nil 是伺服器自己呼叫（SFarmingSystem.lua:640 destroyPlant），P.denies 照原版放行。
local function wrapFarmingCommands()
    local cmds = SFarmingSystemCommands
    if type(cmds) ~= "table" then
        P.log("permissions: SFarmingSystemCommands missing, not wrapped")
        return
    end
    local names = {}
    for name, fn in pairs(cmds) do
        if type(fn) == "function" then names[#names + 1] = name end
    end
    for _, name in ipairs(names) do
        local orig = cmds[name]
        local label = "farm:" .. tostring(name)
        cmds[name] = function(player, args)
            if type(args) == "table" and P.denies(player, P.squareAt(args.x, args.y, args.z), BIT.FARM, label) then
                return
            end
            return orig(player, args)
        end
    end
end

-- 爐子／微波爐面板 OK（ISOvenUI.lua:166-170、ISMicrowaveUI.lua:133-137）：原版處理器先跑（LuaManager.java:1192-1193），
-- 拒絕時把同格的 IsoStove 翻回去；原版寫入的定時與溫度不還原（§6.6）。IsoGridSquare:getObjects（IsoGridSquare.java:9245）、
-- IsoStove:Toggle（iso/objects/IsoStove.java:195；原版用例 ClientCommands.lua:1104）。
function P.onClientCommand(module, command, player, args)
    if module ~= "stove" or command ~= "setOvenParamsAndToggle" or type(args) ~= "table" then return end
    local sq = P.squareAt(args.x, args.y, args.z)
    if not P.denies(player, sq, BIT.USE, "stove:setOvenParamsAndToggle") then return end
    local objects = sq:getObjects()
    for i = 0, objects:size() - 1 do
        local o = objects:get(i)
        if instanceof(o, "IsoStove") then o:Toggle() end
    end
end


function P.install()
    if P.installed then return end
    P.installed=true
    for _,w in ipairs(P.WRAPS) do wrapComplete(w[1],w[2],w[3]) end
    wrapTakeWater()
    wrapBuild()
    wrapFarmingCommands()
end
Events.OnServerStarted.Add(P.install)
-- M3-R1: Zero-idle dynamic wake via Core/WH_Runtime.wakeTask when P.outbox is queued.
Events.OnClientCommand.Add(P.onClientCommand)
return P
