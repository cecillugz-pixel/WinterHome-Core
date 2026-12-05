require "MewrenLeaderboard_Shared"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
require "ISUI/ISContextMenu"
require "ISUI/ISModalDialog"

local Theme = require "MewrenLeaderboard/MewrenLeaderboard_UITheme"
local LB = MewrenLeaderboard
LB.UI = LB.UI or {}

local Window = ISPanel:derive("MewrenLeaderboardWindow")
local TAB_PAGE_SIZE = 8

local function text(key, fallback)
    return LB.SafeText(key, fallback)
end

local function fmtNumber(n)
    n = math.floor((tonumber(n) or 0) + 0.5)
    local s = tostring(n)
    local sign, body = s:match("^([%-]?)(%d+)$")
    if not body then return s end
    local out = body
    while true do
        local changed
        out, changed = out:gsub("^(%d+)(%d%d%d)", "%1,%2")
        if changed == 0 then break end
    end
    return (sign or "") .. out
end

local function formatValue(kind, value)
    value = tonumber(value) or 0
    if kind == "hours" then
        -- Show complete hours only, in either language (no minute portion).
        local totalHours = math.floor(math.max(0, value))
        local days = math.floor(totalHours / 24)
        local hours = totalHours % 24
        local dayUnit = text("IGUI_MewrenLeaderboard_Unit_Day", getText("IGUI_MewrenLeaderboard_Unit_Day"))
        local hourUnit = text("IGUI_MewrenLeaderboard_Unit_Hour", getText("IGUI_MewrenLeaderboard_Unit_Hour"))
        if days > 0 then return string.format("%d%s %d%s", days, dayUnit, hours, hourUnit) end
        return string.format("%d%s", hours, hourUnit)
    end
    if kind == "kilograms" then return string.format("%.2f kg",value/1000) end
    if kind == "centimeters" then
        -- Lua format/pattern syntax must never pass through B42 Translator.
        local amount = string.format("%.2f", value):gsub("%.00$", "")
        return amount .. text("IGUI_WinterHome0844_275404a140b6", " cm")
    end
    return fmtNumber(value)
end

local function selfUsername()
    local p = getPlayer and getPlayer() or nil
    if p and p.getUsername then
        local ok, name = pcall(function() return p:getUsername() end)
        if ok then return tostring(name or "") end
    end
    return ""
end

function Window:new(x, y, w, h)
    local o = ISPanel.new(self, x, y, w, h)
    o.title = text("IGUI_MewrenLeaderboard_Title", getText("IGUI_MewrenLeaderboard_Title"))
    o.background = false
    o.border = false
    o.moveWithMouse = false
    o.snapshot = nil
    -- Server-filtered metrics are authoritative. Do not display local builtin
    -- tabs while the initial snapshot is in flight: disabled tabs used to flash.
    o.metricDefs = {}
    o.metricMap = {}
    o.mode = "total"
    o.activeKey = nil
    o.fishingKey = nil
    o.tabButtons = {}
    o.tabOffset = 1
    o.loading = true
    return o
end

function Window:createChildren()
    if self.childrenCreated then return end
    self.childrenCreated = true
    ISPanel.createChildren(self)

    -- Widen the leaderboard's own title bar, without touching other modules.
    -- Leave the close control on its own child hitbox, outside body controls.
    local bar = Theme.TitleBar
    self.closeButton = ISButton:new(self.width - bar.closeRight - bar.closeSize,
        bar.closeY, bar.closeSize, bar.closeSize, "", self, Window.close)
    self.closeButton:initialise()
    self.closeButton:instantiate()
    self:addChild(self.closeButton)
    Theme.StyleClose(self.closeButton)

    -- Vertical navigation occupies its own left column. Only the ranking
    -- rows scroll; the navigation, personal row and quiet footer remain fixed.
    self.sidebarX = 12
    self.sidebarW = 164
    self.sidebarTop = bar.contentTop
    self.sidebarBottom = self.height - 35
    self.tabH = 40
    self.tabGap = 6
    self.mainX = self.sidebarX + self.sidebarW + 16
    self.mainW = self.width - self.mainX - 12
    self.sidebarTop=self.sidebarTop+34
    self.baseHeaderY = bar.contentTop+34
    self.headerY = self.baseHeaderY
    self.headerH = 32
    self.selfRowH = 34
    self.footerY = self.height - 24
    self.selfRowY = self.footerY - self.selfRowH - 12

    self.modeButtons={}
    for i,mode in ipairs({'total','weekly'}) do
        local button=ISButton:new(self.width/2-104+(i-1)*104,bar.contentTop,104,28,getText('IGUI_WH_'..mode),self,Window.onMode)
        button.internal=mode;button:initialise();button:instantiate();self:addChild(button);Theme.StyleTab(button)
        self.modeButtons[mode]=button
    end
    self.claimButton=ISButton:new(self.sidebarX,self.selfRowY-18,self.sidebarW,40,getText('IGUI_WH_claimLastWeek'),self,Window.onClaimAll)
    self.claimButton:initialise();self.claimButton:instantiate();self:addChild(self.claimButton);Theme.StyleTab(self.claimButton)
    self.claimButton.tooltip=getText('IGUI_WH_claimAllHint')
    local navH = 26
    self.prevTabButton = ISButton:new(self.sidebarX, self.sidebarTop,
        self.sidebarW, navH, getText("IGUI_WinterHome0844_671fd067cc0e"), self, Window.onPrevTabs)
    self.prevTabButton:initialise()
    self.prevTabButton:instantiate()
    self:addChild(self.prevTabButton)
    Theme.StyleTab(self.prevTabButton)

    self.nextTabButton = ISButton:new(self.sidebarX, self.sidebarBottom - navH,
        self.sidebarW, navH, getText("IGUI_WinterHome0844_2e522d1f0da2"), self, Window.onNextTabs)
    self.nextTabButton:initialise()
    self.nextTabButton:instantiate()
    self:addChild(self.nextTabButton)
    Theme.StyleTab(self.nextTabButton)

    for i = 1, TAB_PAGE_SIZE do
        local btn = ISButton:new(self.sidebarX,
            self.sidebarTop + navH + self.tabGap + (i - 1) * (self.tabH + self.tabGap),
            self.sidebarW, self.tabH, "", self, Window.onTab)
        btn:initialise()
        btn:instantiate()
        self:addChild(btn)
        self.tabButtons[i] = btn
        Theme.StyleTab(btn)
    end

    self.list = ISScrollingListBox:new(self.mainX, self.headerY + self.headerH,
        self.mainW, self.selfRowY - (self.headerY + self.headerH) - 8)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = 34
    self.list.doDrawItem = Window.drawRow
    local normalMouseUp = self.list.onMouseUp
    self.list.onMouseUp = function(list, x, y)
        local index = list:rowAt(x, y)
        local entry = index and list.items[index]
        local link = entry and entry.item and entry.item.profileLink
        -- Match the standalone leaderboard v0.1.19 exactly: rowAt() selects
        -- the clicked row; use the player's name X-hitbox only.  A separate
        -- Y-hitbox can disagree with scrolling-list offsets after scrolling.
        if link and x >= link.x and x < link.x + link.w
                and not list:isMouseOverScrollBar() then
            if LB.OpenProfile then LB.OpenProfile(link.username) end
            return true
        end
        if normalMouseUp then return normalMouseUp(list, x, y) end
        return true
    end
    local normalRightMouseUp = self.list.onRightMouseUp
    self.list.onRightMouseUp = function(list, x, y)
        local mouseX, mouseY = list:getMouseX(), list:getMouseY()
        local index = list:rowAt(mouseX, mouseY)
        local entry = list.items[index]
        local link = entry and entry.item and entry.item.profileLink
        if link and mouseX >= link.x and mouseX < link.x + link.w
                and mouseY >= link.y and mouseY < link.y + link.h
                and not list:isMouseOverScrollBar() and self:showDeleteMenu(link.username) then
            return true
        end
        if normalRightMouseUp then return normalRightMouseUp(list, x, y) end
        return false
    end
    self.list.drawBorder = false
    self.list.backgroundColor = {r=0,g=0,b=0,a=0}
    self.list:setAnchorRight(true)
    self.list:setAnchorBottom(true)
    self:addChild(self.list)
    self.fishingButtons={}
    local gap=3
    local bw=math.floor((self.mainW-gap*4)/5)
    for i,def in ipairs(LB.FishingMetrics) do
        local button=ISButton:new(self.mainX+(i-1)*(bw+gap),self.baseHeaderY,bw,28,
            text(def.labelKey,def.key),self,Window.onFishingTab)
        button.internal=def.key
        button:initialise();button:instantiate();self:addChild(button);Theme.StyleTab(button)
        button:setVisible(false)
        self.fishingButtons[i]=button
    end
    self.journalButton=ISButton:new(self.sidebarX,self.selfRowY-18,self.sidebarW,40,
        text("IGUI_WH_Fish_Journal","Fishing journal"),self,Window.onFishingJournal)
    self.journalButton:initialise();self.journalButton:instantiate();self:addChild(self.journalButton)
    Theme.StyleTab(self.journalButton);self.journalButton:setVisible(false)

    self:updateTabPage()
end

function Window:maxTabOffset()
    return math.max(1, #self.metricDefs - TAB_PAGE_SIZE + 1)
end

function Window:updateTabPage()
    self.tabOffset = math.max(1, math.min(self.tabOffset or 1, self:maxTabOffset()))
    local needsNav = #self.metricDefs > TAB_PAGE_SIZE
    local tabStartY = self.sidebarTop + (needsNav and (26 + self.tabGap) or 0)
    for slot, btn in ipairs(self.tabButtons) do
        btn:setY(tabStartY + (slot - 1) * (self.tabH + self.tabGap))
    end
    if self.prevTabButton then
        self.prevTabButton:setVisible(needsNav)
        self.prevTabButton.enable = self.tabOffset > 1
    end
    if self.nextTabButton then
        self.nextTabButton:setVisible(needsNav)
        self.nextTabButton.enable = self.tabOffset < self:maxTabOffset()
    end

    for slot, btn in ipairs(self.tabButtons) do
        local def = self.metricDefs[self.tabOffset + slot - 1]
        if def then
            btn.internal = def.key
            btn:setTitle(text(def.labelKey, def.key))
            btn:setVisible(true)
            btn.lbActive = def.key == self.activeKey
        else
            btn.internal = nil
            btn:setTitle("")
            btn:setVisible(false)
        end
    end
end

function Window:onPrevTabs()
    if self.tabOffset <= 1 then return end
    self.tabOffset = math.max(1, self.tabOffset - TAB_PAGE_SIZE)
    self:updateTabPage()
end

function Window:onNextTabs()
    local maxOffset = self:maxTabOffset()
    if self.tabOffset >= maxOffset then return end
    self.tabOffset = math.min(maxOffset, self.tabOffset + TAB_PAGE_SIZE)
    self:updateTabPage()
end

function Window:showDeleteMenu(username)
    if not self.snapshot or self.snapshot.canDeletePlayerRanking ~= true then return false end
    if self:activeMetric().entity == "guild" then return false end
    local player = getPlayer()
    if not player then return false end
    local menu = ISContextMenu.get(player:getPlayerNum(), getMouseX(), getMouseY())
    menu:addOption(getText("IGUI_MewrenLeaderboard_Delete"), self, Window.confirmDelete, username)
    return true
end

function Window:confirmDelete(username)
    local dialog = ISModalDialog:new(0, 0, 520, 180,
        getText("IGUI_MewrenLeaderboard_Delete_Confirm", username), true, self,
        function(window, button)
            if button.internal == "YES" and window:getIsVisible() then
                window.deleteMessage = nil
                LB.DeletePlayerRanking(username)
            end
        end)
    dialog:initialise()
    dialog:addToUIManager()
end

function Window:onClaimAll()
    local h=WinterHomeHonorClient
    if h and not h.claimPending and h.claimable()>0 then
        h.claimPending=true;self.claimRequestedAt=getTimestampMs();h.send('claimAll');self:updateClaim()
    end
end
function Window:updateClaim()
    if not self.claimButton then return end
    local h=WinterHomeHonorClient
    if h and h.claimPending and self.claimRequestedAt and getTimestampMs()-self.claimRequestedAt>10000 then h.claimPending=false end
    local n=h and h.claimable() or 0
    self.claimButton:setVisible(self.mode=='weekly')
    self.claimButton.enable=n>0 and not(h and h.claimPending)
    self.claimButton.lbActive=self.claimButton.enable
    for mode,button in pairs(self.modeButtons or {}) do button.lbActive=mode==self.mode end
end
function Window:onMode(button)
    self.mode=button.internal;self.activeKey=nil;self.tabOffset=1
    self:setSnapshot(self.snapshot)
end
function Window:onTab(button)
    if not button or not button.internal then return end
    self.activeKey = button.internal
    self:updateTabPage()
    self:refreshList()
end

function Window:isFishing()
    return self.mode=="total" and self.activeKey=="fishing"
        and type(self.snapshot and self.snapshot.fishingBoards)=="table"
        and self.snapshot.fishingBoards.fishing~=nil
end
function Window:onFishingTab(button)
    if not self:isFishing() or not LB.FishingMetricByKey[button.internal] then return end
    self.fishingKey=button.internal
    self:refreshList()
end
function Window:onFishingJournal()
    if self:isFishing() and type(LB.FishingJournalOpener)=="function" then
        LB.FishingJournalOpener(0)
    end
end
function Window:updateFishingLayout()
    if not self.fishingButtons then return end
    local active=self:isFishing()
    if active and not self.fishingKey then
        self.fishingKey=self.snapshot.fishingSourceReady and "fishWeight" or "fishing"
    end
    for _,b in ipairs(self.fishingButtons) do
        b:setVisible(active)
        b.lbActive=active and b.internal==self.fishingKey
    end
    self.journalButton:setVisible(active and type(LB.FishingJournalOpener)=="function")
    self.headerY=self.baseHeaderY+(active and 34 or 0)
    local y=self.headerY+self.headerH
    self.list:setY(y)
    self.list:setHeight(math.max(30,self.selfRowY-y-8))
end

function Window:activeBoard()
    if self:isFishing() then return self.snapshot.fishingBoards[self.fishingKey or "fishing"] end
    local boards = self.snapshot and (self.mode=='weekly' and self.snapshot.weeklyBoards or self.snapshot.boards) or nil
    return boards and boards[self.activeKey] or nil
end

function Window:activeMetric()
    if self:isFishing() then return LB.FishingMetricByKey[self.fishingKey or "fishing"] end
    return self.metricMap[self.activeKey] or LB.MetricByKey[self.activeKey] or { format = "integer", valueKey = "IGUI_MewrenLeaderboard_Column_Value" }
end

function Window:refreshList()
    if not self.list then return end
    self:updateFishingLayout()
    self.list:clear()
    local board = self:activeBoard()
    local isGuild = self:activeMetric().entity == "guild"
    local me = selfUsername()
    for _, row in ipairs(board and board.rows or {}) do
        local name = tostring((isGuild and row.guildName or row.username) or "")
        self.list:addItem(name, {
            rank = tonumber(row.rank) or 0,
            username = tostring(row.username or ""),
            value = tonumber(row.value) or 0,
            guildName = tostring(row.guildName or ""),
            fullType = tostring(row.fullType or ""),
            owner = tostring(row.owner or ""),
            memberCount = tonumber(row.memberCount) or 0,
            level = tonumber(row.level) or 1,
            isSelf = (isGuild and board.selfRow ~= nil and row.guildName == board.selfRow.guildName)
                or (not isGuild and tostring(row.username or "") == me),
        })
    end
    self.list.selected = 0
    self.list:setYScroll(0)
end

function Window:setSnapshot(snapshot)
    self.snapshot = type(snapshot) == "table" and snapshot or { boards = {} }
    self.loading = false
    if type(snapshot and snapshot.metrics) == "table" then
        self.metricDefs = {}
        self.metricMap = {}
        local definitions=self.mode=='weekly' and {
            {key='weeklyKills',labelKey='IGUI_WH_weeklyKills',valueKey='IGUI_MewrenLeaderboard_Value_Kills',format='integer'},
            {key='weeklySurvival',labelKey='IGUI_WH_weeklySurvival',valueKey='IGUI_MewrenLeaderboard_Value_Time',format='hours'},
            {key='weeklyGuild',labelKey='IGUI_WH_weeklyGuild',nameKey='IGUI_MewrenLeaderboard_Column_Guild',valueKey='IGUI_MewrenGuild_ReputationLabel',format='integer',entity='guild'},
        } or snapshot.metrics
        for _, def in ipairs(definitions) do
            table.insert(self.metricDefs, def)
            self.metricMap[def.key] = def
        end
    end
    if not self.metricMap[self.activeKey] then
        self.activeKey = self.metricDefs[1] and self.metricDefs[1].key or nil
        self.tabOffset = 1
    end
    self:updateTabPage()
    self:refreshList()
    self:updateClaim()
end


-- One geometry source for headers, scrolling rows and the fixed personal row.
local function guildColumns(width)
    local nameX=72
    local tm=getTextManager()
    local levelWidth=tm:MeasureStringX(UIFont.Small,text("IGUI_MewrenLeaderboard_Value_GuildLevel",getText("IGUI_MewrenGuild_SummaryLevel")))
    local membersWidth=tm:MeasureStringX(UIFont.Small,text("IGUI_MewrenLeaderboard_Column_GuildMembers",getText("IGUI_MewrenLeaderboard_Column_GuildMembers")))
    local reputationRight=width-18
    local levelRight=width-110
    local membersRight=levelRight-math.max(64,levelWidth)-18
    local textRight=membersRight-math.max(64,membersWidth)-18
    local textSpace=math.max(0,textRight-nameX-14)
    local nameW=math.floor(textSpace*.44)
    local ownerX=nameX+nameW+14
    local ownerW=textSpace-nameW
    return nameX,nameW,ownerX,ownerW,membersRight,levelRight,reputationRight
end
local function playerColumns(width)
    return 100,math.max(0,width-304),width-34
end

local function fitName(value, width)
    value = tostring(value or "")
    local tm = getTextManager()
    if tm:MeasureStringX(UIFont.Small, value) <= width then return value end
    if tm:MeasureStringX(UIFont.Small,"...")>width then return "" end
    local out = ""
    local index=1
    while index<=#value do
        local char,nextIndex=LB.NextCharacter(value,index)
        if tm:MeasureStringX(UIFont.Small,out..char.."...")>width then break end
        out=out..char;index=nextIndex
    end
    return out .. "..."
end

local function drawRight(target, value, right, y, r, g, b)
    local width = getTextManager():MeasureStringX(UIFont.Small, value)
    target:drawText(value, right - width, y, r, g, b, 1, UIFont.Small)
end

local function drawProfileLink(target,username,x,y,width,r,g,b)
    username=tostring(username or "")
    if username=="" then target:drawText("-",x,y,r,g,b,1,UIFont.Small);return nil end
    local label=fitName(username,width)
    local w=getTextManager():MeasureStringX(UIFont.Small,label)
    target:drawText(label,x,y,r,g,b,1,UIFont.Small)
    if w>0 then target:drawRect(x,y+getTextManager():getFontHeight(UIFont.Small)-1,w,1,.85,r,g,b) end
    return {username=username,x=x,y=y,w=w,h=getTextManager():getFontHeight(UIFont.Small)+2}
end
local function speciesName(fullType)
    if getItemNameFromFullType then
        local ok,name=pcall(getItemNameFromFullType,fullType)
        if ok and type(name)=="string" and name~="" then return name end
    end
    return tostring(fullType or "")
end
local function speciesColumns(width)
    local speciesX=18
    local ownerX=math.floor(width*.43)
    local right=width-18
    return speciesX,math.max(30,ownerX-speciesX-12),ownerX,
        math.max(30,right-ownerX-110),right
end
local function drawGuildRow(target,row,x,width,y,r,g,b)
    local nameX,nameW,ownerX,ownerW,membersRight,levelRight,reputationRight=guildColumns(width)
    target:drawText(fitName(row.guildName,nameW),x+nameX,y,r,g,b,1,UIFont.Small)
    row.profileLink=drawProfileLink(target,row.owner,x+ownerX,y,ownerW,r,g,b)
    drawRight(target,fmtNumber(row.memberCount),x+membersRight,y,r,g,b)
    drawRight(target,fmtNumber(row.level),x+levelRight,y,r,g,b)
    drawRight(target,fmtNumber(row.value or row.reputation),x+reputationRight,y,r,g,b)
    return row.profileLink
end

function Window.drawRow(list, y, item, alt)
    local row = item and item.item or {}
    local h = item and item.height or list.itemheight
    Theme.Row(list, y, h, row.isSelf, alt)

    local rank = tonumber(row.rank) or 0
    local rr, rg, rb = Theme.RankColor(rank)
    -- Match the actual font metrics; the old hard-coded 16px baseline
    -- placed the text too low inside the alternating row backgrounds.
    local fontHeight = getTextManager():getFontHeight(UIFont.Small)
    local yText = y + math.floor((h - fontHeight) / 2) - 2
    local nameR, nameG, nameB = Theme.TextColor(row.isSelf)
    local metric = list.parent and list.parent.activeMetric and list.parent:activeMetric() or { format = "integer" }
    if metric.entity ~= "fishSpecies" then list:drawText(tostring(rank), 26, yText, rr, rg, rb, 1, UIFont.Small) end
    if metric.entity=="fishSpecies" then
        local sx,sw,ox,ow,right=speciesColumns(list.width)
        list:drawText(fitName(speciesName(row.fullType),sw),sx,yText,nameR,nameG,nameB,1,UIFont.Small)
        row.profileLink=drawProfileLink(list,row.username,ox,yText,ow,nameR,nameG,nameB)
        drawRight(list,formatValue(metric.format,row.value),right,yText,nameR,nameG,nameB)
    elseif metric.entity == "guild" then
        drawGuildRow(list, row, 0, list.width, yText, nameR, nameG, nameB)
    else
        local nameX,nameW,valueRight=playerColumns(list.width)
        local value=formatValue(metric.format,row.value)
        nameW=math.min(nameW,valueRight-getTextManager():MeasureStringX(UIFont.Small,value)-18-nameX)
        row.profileLink=drawProfileLink(list,row.username,nameX,yText,nameW,nameR,nameG,nameB)
        drawRight(list,value,valueRight,yText,nameR,nameG,nameB)
    end
    return y + h
end

local function nextRefreshText(snapshot)
    local label = text("IGUI_MewrenLeaderboard_NextRefresh", getText("IGUI_MewrenLeaderboard_NextRefresh"))
    if type(snapshot) ~= "table" then
        return label .. ": " .. text("IGUI_MewrenLeaderboard_NextRefreshPending", getText("IGUI_MewrenLeaderboard_NextRefreshPending"))
    end
    local when = tonumber(snapshot.nextSampleAt) or 0
    if when <= 0 then
        return label .. ": " .. text("IGUI_MewrenLeaderboard_NextRefreshSoon", getText("IGUI_MewrenLeaderboard_NextRefreshSoon"))
    end
    local now = getTimestamp and tonumber(getTimestamp()) or nil
    if now and now >= when then
        return label .. ": " .. text("IGUI_MewrenLeaderboard_NextRefreshSoon", getText("IGUI_MewrenLeaderboard_NextRefreshSoon"))
    end
    local clock = snapshot.nextSampleClock
    if type(clock) == "string" and clock:match("^%d%d:%d%d$") then
        return label .. ": " .. clock
    end
    return label .. ": " .. text("IGUI_MewrenLeaderboard_NextRefreshPending", getText("IGUI_MewrenLeaderboard_NextRefreshPending"))
end

function Window:prerender()
    ISPanel.prerender(self)
    self:updateClaim()
    Theme.Shell(self)
    local colors = Theme.Colors
    local left = self.mainX
    local right = self.width - 12
    local y = self.headerY
    -- Subtle boundary between the left category rail and the table.
    self:drawRect(self.mainX - 9, self.sidebarTop, 1,
        self.selfRowY + self.selfRowH - self.sidebarTop, 0.45, colors.Border.r, colors.Border.g, colors.Border.b)
    self:drawRect(left, y, right - left, self.headerH, 0.96, colors.Row.r, colors.Row.g, colors.Row.b)
    self:drawRectBorder(left, y, right - left, self.headerH, 0.95, colors.Border.r, colors.Border.g, colors.Border.b)
    local ty = y + 8
    local metric = self:activeMetric()
    if metric.entity~="fishSpecies" then self:drawText(text("IGUI_MewrenLeaderboard_Column_Rank", "Rank"), left + 26, ty, colors.Muted.r, colors.Muted.g, colors.Muted.b, 1, UIFont.Small) end
    local valueHeader = text(metric.valueKey or "IGUI_MewrenLeaderboard_Column_Value", "Value")
    if metric.entity=="fishSpecies" then
        local sx,_,ox,_,right=speciesColumns(self.mainW)
        self:drawText(text("IGUI_WH_Fish_Species","Species"),left+sx,ty,colors.Muted.r,colors.Muted.g,colors.Muted.b,1,UIFont.Small)
        self:drawText(text("IGUI_WH_Fish_RecordHolder","Record holder"),left+ox,ty,colors.Muted.r,colors.Muted.g,colors.Muted.b,1,UIFont.Small)
        drawRight(self,valueHeader,left+right,ty,colors.Muted.r,colors.Muted.g,colors.Muted.b)
    elseif metric.entity == "guild" then
        local nameX,_,ownerX,_,membersRight,levelRight,reputationRight=guildColumns(self.mainW)
        drawRight(self,getText('IGUI_MewrenGuild_ReputationLabel'),left+reputationRight,ty,colors.Muted.r,colors.Muted.g,colors.Muted.b)
        self:drawText(text(metric.nameKey or "IGUI_MewrenLeaderboard_Column_Guild",getText("IGUI_MewrenGuild_V021_d9481d323e58")),left+nameX,ty,colors.Muted.r,colors.Muted.g,colors.Muted.b,1,UIFont.Small)
        self:drawText(text("IGUI_MewrenLeaderboard_Column_GuildLeader",getText("IGUI_MewrenLeaderboard_Column_GuildLeader")),left+ownerX,ty,colors.Muted.r,colors.Muted.g,colors.Muted.b,1,UIFont.Small)
        drawRight(self,text("IGUI_MewrenLeaderboard_Column_GuildMembers",getText("IGUI_MewrenLeaderboard_Column_GuildMembers")),left+membersRight,ty,colors.Muted.r,colors.Muted.g,colors.Muted.b)
        drawRight(self,text("IGUI_MewrenLeaderboard_Value_GuildLevel",getText("IGUI_MewrenGuild_SummaryLevel")),left+levelRight,ty,colors.Muted.r,colors.Muted.g,colors.Muted.b)
    else
        local nameX,_,valueRight=playerColumns(self.mainW)
        self:drawText(text("IGUI_MewrenLeaderboard_Column_Player",getText("IGUI_MewrenLeaderboard_Column_Player")),left+nameX,ty,colors.Muted.r,colors.Muted.g,colors.Muted.b,1,UIFont.Small)
        drawRight(self,valueHeader,left+valueRight,ty,colors.Muted.r,colors.Muted.g,colors.Muted.b)
    end

    if self.loading then
        self:drawTextCentre(text("IGUI_MewrenLeaderboard_Loading", "Loading..."), left + self.mainW / 2, self.headerY + self.headerH + 56, colors.Muted.r, colors.Muted.g, colors.Muted.b, 1, UIFont.Medium)
    elseif #self.metricDefs == 0 then
        self:drawTextCentre(text("IGUI_MewrenLeaderboard_AllDisabled", "All leaderboards are disabled"), left + self.mainW / 2, self.headerY + self.headerH + 56, colors.Muted.r, colors.Muted.g, colors.Muted.b, 1, UIFont.Medium)
    elseif metric.entity == "guild" and self:activeBoard() and self:activeBoard().status == "unavailable" then
        self:drawTextCentre(text("IGUI_MewrenLeaderboard_GuildUnavailable", "Guild System data is unavailable"), left + self.mainW / 2, self.headerY + self.headerH + 56, colors.Muted.r, colors.Muted.g, colors.Muted.b, 1, UIFont.Medium)
    elseif not self:activeBoard() or #(self:activeBoard().rows or {}) == 0 then
        self:drawTextCentre(text("IGUI_MewrenLeaderboard_Empty", "No ranking data"), left + self.mainW / 2, self.headerY + self.headerH + 56, colors.Muted.r, colors.Muted.g, colors.Muted.b, 1, UIFont.Medium)
    end

    local board = self:activeBoard()
    local selfRow = board and board.selfRow or nil
    local sy = self.selfRowY
    self.profileLink=nil
    self:drawRect(left, sy, right - left, self.selfRowH, 0.98, colors.Panel.r, colors.Panel.g, colors.Panel.b)
    self:drawRectBorder(left, sy, right - left, self.selfRowH, 0.95, colors.Action.r, colors.Action.g, colors.Action.b)
    if #self.metricDefs == 0 then
        self:drawText(text("IGUI_MewrenLeaderboard_AllDisabled", "All leaderboards are disabled"), left + 26, sy + 9, colors.Muted.r, colors.Muted.g, colors.Muted.b, 1, UIFont.Small)
    elseif selfRow then
        local yText = sy + 9
        self:drawText(tostring(selfRow.rank or "-"), left + 26, yText, colors.Action.r, colors.Action.g, colors.Action.b, 1, UIFont.Small)
        if metric.entity == "guild" then
            self.profileLink=drawGuildRow(self,selfRow,left,self.mainW,yText,colors.Action.r,colors.Action.g,colors.Action.b)
        else
            local nameX,nameW,valueRight=playerColumns(self.mainW)
            local value=formatValue(metric.format,selfRow.value)
            nameW=math.min(nameW,valueRight-getTextManager():MeasureStringX(UIFont.Small,value)-18-nameX)
            self.profileLink=drawProfileLink(self,selfRow.username or selfUsername(),left+nameX,yText,nameW,colors.Action.r,colors.Action.g,colors.Action.b)
            drawRight(self,value,left+valueRight,yText,colors.Action.r,colors.Action.g,colors.Action.b)
        end
    elseif metric.entity == "guild" then
        local key = "IGUI_MewrenLeaderboard_NoGuild"
        if board and board.status == "unavailable" then key = "IGUI_MewrenLeaderboard_GuildUnavailable"
        elseif board and (board.viewerHasGuild or board.status == "pending") then key = "IGUI_MewrenLeaderboard_MyGuildPending" end
        self:drawText(text(key, "My guild: awaiting server data"), left + 26, sy + 9, colors.Muted.r, colors.Muted.g, colors.Muted.b, 1, UIFont.Small)
    elseif self.snapshot and self.snapshot.viewerExcluded == true then
        self:drawText(text("IGUI_MewrenLeaderboard_MyRankExcluded", "This account does not participate in rankings"), left + 26, sy + 9, colors.Muted.r, colors.Muted.g, colors.Muted.b, 1, UIFont.Small)
    elseif metric.entity=="fishSpecies" then
        self:drawText(text("IGUI_WH_Fish_SpeciesHint","One record per fish species"),left+26,sy+9,colors.Muted.r,colors.Muted.g,colors.Muted.b,1,UIFont.Small)
    elseif self.activeKey == "fishing" then
        self:drawText(text("IGUI_MewrenLeaderboard_NoFishRecord", "No fishing record yet"), left + 26, sy + 9, colors.Muted.r, colors.Muted.g, colors.Muted.b, 1, UIFont.Small)
    else
        self:drawText(text("IGUI_MewrenLeaderboard_MyRankPending", "My ranking: waiting for server data"), left + 26, sy + 9, colors.Muted.r, colors.Muted.g, colors.Muted.b, 1, UIFont.Small)
    end

    if self.mode=='weekly' then
        local h=WinterHomeHonorClient
        local code=h and h.claimCode
        local message=code and getText('IGUI_WH_result_'..code) or getText('IGUI_WH_noRewards')
        if message=='IGUI_WH_result_'..tostring(code) then message=getText('IGUI_WH_claimAllHint') end
        if h and h.claimable()>0 and not code then message=getText('IGUI_WH_rewardsReady') end
        local rows=require('MewrenCharacterPanel/MCP_Theme').wrap(message,self.sidebarW-12,15,UIFont.Small)
        for i=1,math.min(4,#rows) do
            self:drawTextCentre(rows[i],self.sidebarX+self.sidebarW/2,self.claimButton.y-20*(#rows-i+1)-6,colors.Muted.r,colors.Muted.g,colors.Muted.b,1,UIFont.Small)
        end
    end
    -- Quiet, window-wide footer: informational only, never initiates sampling.
    self:drawRect(12, self.height - 32, self.width - 24, 1, 0.30, colors.Border.r, colors.Border.g, colors.Border.b)
    self:drawTextCentre(self.deleteMessage or self.profileMessage or (self.mode=='weekly' and getText('IGUI_WH_weekBoundary') or nextRefreshText(self.snapshot)), self.width / 2,
        self.height - 24, colors.Weak.r, colors.Weak.g, colors.Weak.b, 0.85, UIFont.Small)
end

-- Paint the shared frame after children; inherited mouse/drag handlers stay intact.
function Window:render()
    Theme.Frame(self)
end

function Window:onMouseDown(x, y)
    if x<0 or y<0 or x>=self.width or y>=self.height then return false end
    self:bringToTop()
    if y >= 0 and y < Theme.TitleBar.dragBottom then
        self.draggingTitle = true
        self:setCapture(true)
        self:bringToTop()
        return true
    end
    return true
end

function Window:onMouseMove(dx, dy)
    if not self.draggingTitle then return false end
    self:setX(self.x + dx)
    self:setY(self.y + dy)
    return true
end

function Window:onMouseMoveOutside(dx, dy)
    return self:onMouseMove(dx, dy)
end

function Window:finishDrag()
    if not self.draggingTitle then return end
    self.draggingTitle = false
    self:setCapture(false)
    local core = getCore()
    self:setX(math.max(0, math.min(core:getScreenWidth() - self.width, self.x)))
    self:setY(math.max(0, math.min(core:getScreenHeight() - self.height, self.y)))
end

function Window:onMouseUp(x, y)
    if self.draggingTitle then self:finishDrag(); return true end
    local link = self.profileLink
    if link and x >= link.x and x < link.x + link.w
            and y >= link.y and y < link.y + link.h then
        if LB.OpenProfile then LB.OpenProfile(link.username) end
        return true
    end
    return true
end
function Window:onRightMouseUp(x, y)
    local link = self.profileLink
    if link and x >= link.x and x < link.x + link.w
            and y >= link.y and y < link.y + link.h then
        return self:showDeleteMenu(link.username)
    end
    if ISPanel.onRightMouseUp then return ISPanel.onRightMouseUp(self, x, y) end
    return false
end

function Window:onMouseUpOutside() self:finishDrag(); return true end

function Window:close()
    self:finishDrag()
    self:setVisible(false)
    self:removeFromUIManager()
    if LB.Window == self then LB.Window = nil end
end

LB.UI.Window = Window
return Window
