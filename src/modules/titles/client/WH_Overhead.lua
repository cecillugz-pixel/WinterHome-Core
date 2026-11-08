-- Native nameplate test, Build 42.21.0.
-- No custom SpriteRenderer / UI draw phases. The game owns the transform,
-- visibility and font scaling. This module only manages a reversible prefix.
-- Note: a native prefix shares one line with the username/admin/faction tag.
if isServer() and not isClient() then return end

local Honor = require 'WinterHome/WH_HonorClient'
local COLORS = {
    [1] = {r=1.00,g=0.84,b=0.42}, -- gold
    [2] = {r=0.90,g=0.73,b=1.00}, -- lilac
    [3] = {r=0.72,g=0.86,b=1.00}, -- ice blue
}
local states = setmetatable({}, {__mode='k'})
local lastScan = -10000
local INTERVAL_MS = 800
local MAX_PACKET_AGE_MS = 7500

local function safeGet(fn)
    local ok, value = pcall(fn)
    if ok then return value end
    return nil
end

local function repaint(player)
    if player.updateUsername then
        local ok, err = pcall(player.updateUsername, player)
        if not ok then print('[WinterHomeTitle] native updateUsername: '..tostring(err)) end
    end
end

local function colorCopy(value)
    if not value then return nil end
    local r, g, b = value:getR(), value:getG(), value:getB()
    local a = value.getA and value:getA() or 1
    if ColorInfo and ColorInfo.new then return ColorInfo.new(r,g,b,a) end
end

local function putColor(player, r, g, b)
    if not player.setTagColor or not ColorInfo or not ColorInfo.new then return false end
    local ok, err = pcall(player.setTagColor, player, ColorInfo.new(r,g,b,1))
    if not ok then print('[WinterHomeTitle] native setTagColor: '..tostring(err)) end
    return ok
end

local function titleFor(id, packet, serverTime)
    if not packet or not packet.entries then return nil end
    local entry = packet.entries[tostring(id)]
    local title = entry and entry.lines and entry.lines[1]
    if not title or type(title.expiresAt)~='number' or title.expiresAt<=serverTime then return nil end
    local name = title.name or (title.labelKey and getText(title.labelKey))
    if type(name)~='string' or name=='' then return nil end
    name = name:gsub('[%c]', ' ')
    if #name>100 then return nil end
    local rank = tonumber(title.rank)
    if not rank and type(title.labelKey)=='string' then
        rank = tonumber(title.labelKey:match('(%d+)$'))
    end
    if not rank or not COLORS[rank] then return nil end
    return name, rank
end

local function restore(player, state)
    if not state then return end
    -- If a different mod/admin has changed the prefix, never overwrite it.
    local current = safeGet(function() return player:getTagPrefix() end)
    if current == state.applied and player.setTagPrefix then
        pcall(player.setTagPrefix, player, state.base)
        if state.changedColor and state.baseColor and player.setTagColor then
            pcall(player.setTagColor, player, state.baseColor)
        end
        if state.changedShow and player.setShowTag and state.baseShow~=nil then
            pcall(player.setShowTag, player, state.baseShow)
        end
        repaint(player)
    end
    states[player] = nil
end

local function apply(player, label, rank)
    if not (player.getTagPrefix and player.setTagPrefix and player.isShowTag and player.setShowTag) then
        return
    end
    local st = states[player]
    local current = safeGet(function() return player:getTagPrefix() end)
    if type(current)~='string' then current = '' end
    if not st then
        st = {
            base = current,
            baseShow = safeGet(function() return player:isShowTag() end),
            baseColor = colorCopy(safeGet(function() return player:getTagColor() end)),
            changedShow = false,
            changedColor = false,
        }
        states[player] = st
    elseif current ~= st.applied then
        -- Engine or another mod updated the underlying role label.
        -- Rebase to that value; never discard an external admin/faction prefix.
        st.base = current
        if st.base~='' and st.changedColor and st.baseColor and player.setTagColor then
            pcall(player.setTagColor, player, st.baseColor)
            st.changedColor=false
        end
    end

    local prefix = '['..label..']'
    local desired = prefix .. (st.base~='' and ' '..st.base or '')
    if current~=desired then
        local ok, err = pcall(player.setTagPrefix, player, desired)
        if not ok then
            print('[WinterHomeTitle] native setTagPrefix: '..tostring(err))
            states[player] = nil
            return
        end
    end
    if safeGet(function() return player:isShowTag() end)~=true then
        local ok=pcall(player.setShowTag, player, true)
        if ok then st.changedShow = true end
    end
    -- Native TagPrefix has one color for the entire line. Do not recolor
    -- any existing admin/faction tag (or privileged player's native label).
    local access = safeGet(function() return player:getAccessLevel() end)
    local isStaff = type(access)=='string' and
        access:lower()~='none' and access:lower()~='user' and access~=''
    if st.base=='' and not isStaff and not st.changedColor then
        local c=COLORS[rank]
        st.changedColor=putColor(player,c.r,c.g,c.b)
        st.lastColorRank=rank
    elseif st.changedColor and st.lastColorRank~=rank then
        local c=COLORS[rank]
        putColor(player,c.r,c.g,c.b)
        st.lastColorRank=rank
    end
    if st.applied~=desired then
        st.applied=desired
        repaint(player)
    end
end

local function scan()
    local time=getTimestampMs()
    if time-lastScan<INTERVAL_MS and time>=lastScan then return end
    lastScan=time
    local packet=Honor.displays
    local active=type(packet)=='table' and type(packet.entries)=='table'
        and Honor.displaysAt and time-Honor.displaysAt<=MAX_PACKET_AGE_MS
    local serverTime=active and ((packet.serverTime or 0)
        +math.max(0,(time-Honor.displaysAt)/1000)) or 0
    local visited={}
    local function visit(player)
        if not player or visited[player] or not player.getOnlineID then return end
        visited[player]=true
        local label, rank
        if active and not player:isDead() then
            label,rank=titleFor(player:getOnlineID(),packet,serverTime)
        end
        if label then apply(player,label,rank)
        else restore(player,states[player]) end
    end
    local online=getOnlinePlayers and getOnlinePlayers()
    if online then
        for i=0,online:size()-1 do visit(online:get(i)) end
    end
    visit(getSpecificPlayer(0))
    for player, st in pairs(states) do
        if not visited[player] then restore(player,st) end
    end
end

local function reset()
    for player,st in pairs(states) do restore(player,st) end
    states=setmetatable({}, {__mode='k'})
    lastScan=-10000
end

Events.OnTick.Add(scan)
if Events.OnDisconnect then Events.OnDisconnect.Add(reset) end
if Events.OnGameStart then Events.OnGameStart.Add(reset) end
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function(index)
    if index==0 then reset() end
end) end
