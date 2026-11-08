require "ISUI/ISPanel"
require "ISUI/ISLabel"
require "ISUI/ISImage"
require "ISUI/ISRichTextPanel"
require "MewrenTrading/settings"
require "MewrenTrading/trait_rules"
require "MewrenTrading/ui/page_registry"
local TraitRollDialog = require "MewrenTrading/ui/dialogs/trait_roll"

YeseMarket = YeseMarket or {}

local Page = {}

local function isResolvedTranslation(value, key)
    value = tostring(value or "")
    key = tostring(key or "")
    return value ~= "" and value ~= key and value ~= "IGUI_YeseMarket_" .. key
end

local function tx(context, key, ...)
    if context ~= nil and context.text ~= nil then
        local ok, value = pcall(context.text, key, ...)
        if ok and isResolvedTranslation(value, key) then
            return tostring(value)
        end
        if key ~= "State_ContentUnavailable" then
            local fallbackOk, fallback = pcall(context.text, "State_ContentUnavailable")
            if fallbackOk and isResolvedTranslation(fallback, "State_ContentUnavailable") then
                return tostring(fallback)
            end
        end
    end
    return ""
end

local function priceForCount(count)
    local traits = YeseMarket.Traits
    if traits ~= nil and traits.RollPrice ~= nil then
        return math.max(1, math.floor(tonumber(traits.RollPrice(count)) or 1))
    end
    local constants = YeseMarket.Const or {}
    count = math.max(0, math.floor(tonumber(count) or 0))
    if count <= 1 then return constants.TRAIT_ROLL_PRICE_TIER_1 or 1000 end
    if count <= 3 then return constants.TRAIT_ROLL_PRICE_TIER_2 or 1500 end
    if count <= 5 then return constants.TRAIT_ROLL_PRICE_TIER_3 or 2000 end
    return constants.TRAIT_ROLL_PRICE_TIER_4 or 2500
end

local function rowName(row)
    if type(row) ~= "table" then return "" end
    return tostring(row.displayName or row.name or row.label or "")
end

local function rowDescription(row)
    if type(row) ~= "table" then return "" end
    return tostring(row.description or row.desc or "")
end

local function localizedTrait(context, row)
    if TraitRollDialog ~= nil and TraitRollDialog.ResolveTraitDisplay ~= nil then
        local ok, value = pcall(TraitRollDialog.ResolveTraitDisplay, context, row)
        if ok and type(value) == "table" then return value end
    end
    return {
        displayName = tx(context, "TraitUnknownName"),
        name = tx(context, "TraitUnknownName"),
        description = tx(context, "TraitDescriptionUnavailable"),
        texture = nil,
        definition = nil,
    }
end

local function escapeRichText(value)
    local text = tostring(value or "")
    text = string.gsub(text, "<", "&lt;")
    text = string.gsub(text, ">", "&gt;")
    return text
end

local function textWidth(font, value)
    local manager = getTextManager and getTextManager() or nil
    if manager == nil then return 0 end
    return manager:MeasureStringX(font or UIFont.Small, tostring(value or ""))
end

local function fontHeight(font)
    local manager = getTextManager and getTextManager() or nil
    if manager == nil then return 18 end
    return math.max(1, manager:getFontHeight(font or UIFont.Small))
end

-- Vanilla rich text wraps on spaces; split continuous CJK text into measured
-- lines so a confirmation never runs out of the right edge of its viewport.
local function wrappedLines(value,width)
    local lines, line = {}, ""
    for character in string.gmatch(tostring(value or ""), ".[\128-\191]*") do
        if character=="\n" then lines[#lines+1]=line; line=""
        elseif line~="" and textWidth(UIFont.Small,line..character)>width then
            lines[#lines+1]=line; line=character
        else line=line..character end
    end
    lines[#lines+1]=line
    return lines
end

local function wrappedRichText(value,width)
    local lines=wrappedLines(value,width)
    for i,line in ipairs(lines) do lines[i]=escapeRichText(line) end
    return table.concat(lines," <LINE> ")
end

-- Fixed rule copy has no scrolling controls, handlers or rich-text scrollbar.
-- Fit the text inside the assigned area when the window or font size changes.
local function fixedRules(context)
    local panel=ISPanel:new(0,0,1,1)
    panel:initialise();panel:instantiate()
    panel.background=false;panel.border=false
    function panel:setRuleText(text)
        local nativeHeight=fontHeight(UIFont.Small)
        local size=nativeHeight
        repeat
            local zoom=size/nativeHeight
            self.lines=wrappedLines(text,math.max(1,self.width/zoom))
            self.lineHeight=size
            if #self.lines*size<=self.height or size<=10 then break end
            size=size-1
        until false
        self.fontSize=size
    end
    function panel:render()
        local theme=context.theme
        for i,line in ipairs(self.lines or {}) do
            theme.Write(self,line,0,(i-1)*self.lineHeight,UIFont.Small,theme.Colors.Text,self.fontSize)
        end
    end
    return panel
end

local TraitsRoot = ISPanel:derive("YeseMarketPageTraitsRoot")

function TraitsRoot:new(context)
    local o = ISPanel.new(self, 0, 0, 1, 1)
    o.context = context
    o.controls = {}
    o.active = false
    o.snapshot = {}
    o.rows = {}
    o.selected = nil
    o.rollPrice = 0
    o.activeTraitRollModal = nil
    o.background = false
    o.border = false
    return o
end

function TraitsRoot:initialise()
    ISPanel.initialise(self)
    local primitives = self.context and self.context.primitives
    if primitives == nil then return end

    self.controls.ownedCard = primitives.CreateCard(0, 0, 1, 1, { title = tx(self.context, "Trait_Owned") })
    self.controls.ownedCard:initialise()
    self:addChild(self.controls.ownedCard)

    self.controls.ownedCount = ISLabel:new(0, 0, 18, "0", 0.62, 0.7, 0.78, 1, UIFont.Small, true)
    self.controls.ownedCount:initialise(); self.controls.ownedCard:addChild(self.controls.ownedCount)

    self.controls.list = primitives.CreateList(0, 0, 1, 1)
    self.controls.list:initialise()
    self.controls.list.itemheight = math.max(self.context.theme.Metrics.RowHeight, fontHeight(UIFont.Small) + 18)
    self.controls.list.doDrawItem = function(list, y, item, alt)
        local itemHeight = item and item.height or list.itemheight
        local visibleY = y + list:getYScroll()
        if visibleY + itemHeight < 0 or visibleY >= list:getHeight() then
            return y + itemHeight
        end

        local row = item and item.item or nil
        local selected = list.selected == item.index
        local theme = self.context.theme
        local colors = theme.Colors
        if selected then
            theme.DrawRoundedSurface(list, 2, y + 2, math.max(0, list.width - 4), math.max(0, itemHeight - 4), {
                fill = colors.Selection,
                border = colors.Action,
                radius = 6,
            })
        else
            list:drawRect(8, y + itemHeight - 1, math.max(0, list.width - 16), 1,
                0.28, colors.BorderSoft.r, colors.BorderSoft.g, colors.BorderSoft.b)
        end
        local iconSize = math.min(28, math.max(18, itemHeight - 10))
        local textX = 12
        if row ~= nil and row.texture ~= nil then
            list:drawTextureScaledAspect(row.texture, 10, y + math.floor((itemHeight - iconSize) / 2), iconSize, iconSize, 1, 1, 1, 1)
            textX = 10 + iconSize + 10
        end
        local textY = y + math.max(4, math.floor((itemHeight - fontHeight(UIFont.Small)) / 2))
        list:drawText(rowName(row), textX, textY, colors.Text.r, colors.Text.g, colors.Text.b, colors.Text.a or 1, UIFont.Small)
        return y + itemHeight
    end
    self.controls.list:setOnMouseDownFunction(self, function(target, row)
        target.selected = row
        self:updateButtons()
    end)
    self.controls.ownedCard:addChild(self.controls.list)

    self.controls.detailCard = primitives.CreateCard(0, 0, 1, 1, { title = tx(self.context, "Trait_Details") })
    self.controls.detailCard:initialise()
    self:addChild(self.controls.detailCard)

    self.controls.remove = primitives.CreateButton(0, 0, 1, 36, tx(self.context, "Trait_Remove"), self, self.onRemove, "danger")
    self.controls.remove:initialise()
    self.controls.detailCard:addChild(self.controls.remove)

    self.controls.rollCard = primitives.CreateCard(0, 0, 1, 1, { title = tx(self.context, "Trait_Title") })
    self.controls.rollCard:initialise()
    self:addChild(self.controls.rollCard)

    self.controls.roll = primitives.CreateButton(0, 0, 1, 44, tx(self.context, "Trait_Roll"), self, self.onRoll, "primary")
    self.controls.roll:initialise()
    self.controls.rollCard:addChild(self.controls.roll)

    self.controls.detailName = ISLabel:new(0, 0, 24, tx(self.context, "Trait_Empty"), 0.9, 0.94, 0.99, 1, UIFont.Medium, true)
    self.controls.detailName:initialise(); self.controls.detailCard:addChild(self.controls.detailName)
    self.controls.detailIcon = ISImage:new(0, 0, 40, 40, nil)
    self.controls.detailIcon.autoScale = true
    self.controls.detailIcon:initialise(); self.controls.detailCard:addChild(self.controls.detailIcon)
    self.controls.detailDescription = ISRichTextPanel:new(0, 0, 1, 1)
    self.controls.detailDescription:initialise()
    self.controls.detailDescription:instantiate()
    self.controls.detailDescription.background = false
    self.controls.detailDescription.border = false
    self.controls.detailDescription.autosetheight = false
    self.controls.detailDescription.clip = true
    self.controls.detailDescription.defaultFont = UIFont.Small
    self.controls.detailDescription:setMargins(0, 0, 12, 0)
    self.controls.detailDescription:addScrollBars()
    self.controls.detailDescription:setText("")
    self.controls.detailDescription:paginate()
    self.controls.detailCard:addChild(self.controls.detailDescription)
    local money=self.context.theme.Colors.Currency
    self.controls.rollCost = ISLabel:new(0,0,18,"",money.r,money.g,money.b,1,UIFont.Small,true)
    self.controls.rollCost:initialise(); self.controls.rollCard:addChild(self.controls.rollCost)
    self.controls.rollStatus = ISLabel:new(0,0,18,"",0.75,0.75,0.72,1,UIFont.Small,true)
    self.controls.rollStatus:initialise(); self.controls.rollCard:addChild(self.controls.rollStatus)
    self.controls.rollNote = fixedRules(self.context)
    self.controls.rollCard:addChild(self.controls.rollNote)

    self.controls.restoreCard = primitives.CreateCard(0,0,1,1,{title=tx(self.context,"TraitRestoreTitle")})
    self.controls.restoreCard:initialise(); self:addChild(self.controls.restoreCard)
    self.controls.restoreStatus = ISLabel:new(0,0,18,"",0.75,0.75,0.72,1,UIFont.Small,true)
    self.controls.restoreStatus:initialise(); self.controls.restoreCard:addChild(self.controls.restoreStatus)
    self.controls.restoreCost = ISLabel:new(0,0,18,"",money.r,money.g,money.b,1,UIFont.Small,true)
    self.controls.restoreCost:initialise(); self.controls.restoreCard:addChild(self.controls.restoreCost)
    self.controls.restoreNote = fixedRules(self.context)
    self.controls.restoreCard:addChild(self.controls.restoreNote)
    for _,spec in ipairs({{"storeTraits","TraitRestoreStore",self.onStoreTraits},
        {"restoreTraits","TraitRestoreRecover",self.onRestoreTraits}}) do
        local button=primitives.CreateButton(0,0,1,1,tx(self.context,spec[2]),self,spec[3],"muted")
        button:initialise(); button:instantiate(); self.controls.restoreCard:addChild(button)
        self.controls[spec[1]]=button
    end
end

function TraitsRoot:prerender()
    ISPanel.prerender(self)
    if self.snapshotRequestAt and getTimestampMs and getTimestampMs()-self.snapshotRequestAt>=12000 then
        self.snapshotRequestAt=nil; self:updateButtons()
        self.context.actions.Send("RequestState",{})
    end
end

-- Both service cards use the same fee, status, rules and action geometry.
function TraitsRoot:layoutTraitServices()
    local c=self.controls
    local h=fontHeight(UIFont.Small)
    local buttonHeight=self.context.theme.Metrics.ControlHeight
    local stacked=false
    for _,spec in ipairs({{c.rollCard,c.rollCost,"Trait_Title"},{c.restoreCard,c.restoreCost,"TraitRestoreTitle"}}) do
        if textWidth(UIFont.Small,tx(self.context,spec[3]))+textWidth(UIFont.Small,spec[2].name or "")+44>spec[1].width then stacked=true end
    end
    local statusY=stacked and (36+h+6) or 36
    for _,prefix in ipairs({"roll","restore"}) do
        local card,cost,status,note=c[prefix.."Card"],c[prefix.."Cost"],c[prefix.."Status"],c[prefix.."Note"]
        cost:setX(math.max(16,card.width-textWidth(UIFont.Small,cost.name or "")-16))
        cost:setY(stacked and 36 or 10)
        status:setX(16);status:setY(statusY)
        note:setX(16);note:setY(statusY+h+8)
        note:setWidth(math.max(1,card.width-32))
        local actionY=card.height-buttonHeight-12
        note:setHeight(math.max(1,actionY-note.y-10))
        local text=prefix=="roll" and self.rollRulesText or tx(self.context,"TraitRestoreNote")
        note:setRuleText(text or "")
    end
    local rw=c.rollCard.width
    c.roll:setX(16);c.roll:setY(c.rollCard.height-buttonHeight-12)
    c.roll:setWidth(math.max(1,rw-32));c.roll:setHeight(buttonHeight)
    local bw=math.max(1,(c.restoreCard.width-44)/2)
    c.storeTraits:setX(16);c.restoreTraits:setX(28+bw)
    for _,control in ipairs({c.storeTraits,c.restoreTraits}) do
        control:setY(c.restoreCard.height-buttonHeight-12);control:setWidth(bw);control:setHeight(buttonHeight)
    end
end

function TraitsRoot:render()
    ISPanel.render(self)
end

function TraitsRoot:updateButtons()
    local restore = (self.snapshot.player or {}).traitRestore
    local ready = type(restore)=="table" and not self.snapshotRequestAt
    if self.controls.storeTraits then self.controls.storeTraits:setEnable(ready) end
    if self.controls.restoreTraits then self.controls.restoreTraits:setEnable(ready and restore.hasSnapshot==true) end
    local selectedId = self.selected ~= nil and tostring(self.selected.id or "") or ""
    if self.controls.remove ~= nil then self.controls.remove:setEnable(self.selected ~= nil and selectedId ~= "") end
    if self.controls.detailName ~= nil then
        local name = self.selected ~= nil and rowName(self.selected) or tx(self.context, "Trait_Empty")
        self.controls.detailName:setNameWithoutMoving(name)
        local rawDescription = self.selected ~= nil and rowDescription(self.selected) or ""
        local description = escapeRichText(rawDescription)
        self.controls.detailDescription:setText(description)
        self.controls.detailDescription:paginate()
        self.controls.detailDescription:setYScroll(0)
        local texture = self.selected ~= nil and self.selected.texture or nil
        self.controls.detailIcon.texture = texture
        self.controls.detailIcon:setVisible(texture ~= nil)
        self.controls.detailName:setX(texture ~= nil and 70 or 18)
    end
end

function TraitsRoot:rebuildRows()
    if YeseMarket.ApplySandboxOptions then YeseMarket.ApplySandboxOptions() end
    local state = self.snapshot.player or {}
    local ready = state.traitShopOwnedTraitsReady == true
    local source = type(state.traitShopOwnedTraits) == "table" and state.traitShopOwnedTraits or {}
    self.rows = {}
    for _, row in ipairs(source) do self.rows[#self.rows + 1] = localizedTrait(self.context, row) end
    table.sort(self.rows, function(a, b) return rowName(a) < rowName(b) end)
    self.selected = nil
    local list = self.controls.list
    if list ~= nil then
        list:clear()
        list.selected = 0
        list.smoothScrollTargetY = nil
        list.smoothScrollY = nil
        list:setYScroll(0)
        if ready then
            for _, row in ipairs(self.rows) do list:addItem(rowName(row), row) end
        end
    end
    self:updateButtons()
    local ownedCountText = tostring(#self.rows)
    self.controls.ownedCount:setNameWithoutMoving(ownedCountText)
    local ownedCountWidth = textWidth(UIFont.Small, ownedCountText)
    self.controls.ownedCount:setX(math.max(12, self.controls.ownedCard.width - ownedCountWidth - 16))
    local count = math.max(0, math.floor(tonumber(state.traitShopAddedCount) or 0))
    self.rollPrice = priceForCount(count)
    self.controls.rollCost:setNameWithoutMoving(tx(self.context,"TraitRollCost",tostring(self.rollPrice)))
    self.controls.rollStatus:setNameWithoutMoving(tx(self.context,"TraitRollStatus",tostring(count),tostring(count+1)))
    self.rollRulesText=tx(self.context,"TraitRollRules",tostring(priceForCount(0)),tostring(priceForCount(2)),tostring(priceForCount(4)),tostring(priceForCount(6)))
    local restore = state.traitRestore or {}
    local status = restore.hasSnapshot and tx(self.context,"TraitRestoreSummaryLoss",tostring(restore.count or 0),tostring(restore.lossCount or 0))
        or tx(self.context,"TraitRestoreNoSnapshot")
    self.controls.restoreStatus:setNameWithoutMoving(status)
    self.restorePrice=math.max(1,math.floor(tonumber(restore.cost) or (YeseMarket.Const or {}).TRAIT_RESTORE_PRICE or 1000))
    self.controls.restoreCost:setNameWithoutMoving(tx(self.context,"TraitRestoreCost",tostring(self.restorePrice)))
    if self.controls.restoreCard.width>1 then self:layoutTraitServices() end
    self.controls.restoreTraits.tooltip=nil
end

function TraitsRoot:onRoll()
    local actions = self.context and self.context.actions
    if actions ~= nil then actions.Send("RollRandomTrait", {}) end
end

function TraitsRoot:onRemove()
    if self.selected == nil or tostring(self.selected.id or "") == "" then return end
    local actions = self.context and self.context.actions
    if actions ~= nil then actions.Send("RemoveTrait", { id = tostring(self.selected.id) }) end
end

function TraitsRoot:sendTraitSnapshot(command,args)
    self.snapshotRequestAt=getTimestampMs and getTimestampMs() or 0
    self:updateButtons()
    local sent=self.context.actions.Send(command,args)
    if sent~=true then self.snapshotRequestAt=nil;self:updateButtons() end
end

function TraitsRoot:onStoreTraits()
    if self.snapshotRequestAt or self.snapshotModal then return end
    local state=(self.snapshot.player or {}).traitRestore
    if type(state)~="table" then return end
    self:sendTraitSnapshot("StoreTraitSnapshot",{revision=state.revision or 0})
end

function TraitsRoot:onRestoreTraits()
    if self.snapshotRequestAt or self.snapshotModal then return end
    local state=(self.snapshot.player or {}).traitRestore
    if type(state)~="table" then return end
    if state.hasSnapshot~=true then return end
    local context=self.context
    local m=context.theme.Metrics
    local core=getCore()
    local width=math.min(530,core:getScreenWidth()-30)
    local height=math.min(270,core:getScreenHeight()-30)
    local modal=context.primitives.CreateModal((core:getScreenWidth()-width)/2,(core:getScreenHeight()-height)/2,
        width,height,{title=tx(context,"TraitRestoreRecover")})
    modal:initialise(); modal:instantiate()
    local quotedPrice=math.max(1,math.floor(tonumber(state.cost) or (YeseMarket.Const or {}).TRAIT_RESTORE_PRICE or 1000))
    local message=tx(context,"TraitRestoreConfirmRecover",tostring(quotedPrice),tostring(state.lossCount or 0))
    local body=ISRichTextPanel:new(18,m.ModalHeaderHeight+14,width-36,height-m.ModalHeaderHeight-m.ControlHeight-48)
    body:initialise(); body:instantiate(); body.background=false; body.border=false
    body.defaultFont=UIFont.Small; body.autosetheight=false; body.clip=true
    body:setMargins(0,0,0,0); body:addScrollBars(); body:setText(wrappedRichText(message,width-60)); body:paginate()
    modal:addChild(body)
    local function close()
        context.modalLayer.Close(modal); self.snapshotModal=nil
    end
    modal.close=close
    local function button(x,label,fn,kind)
        local control=context.primitives.CreateButton(x,height-m.ControlHeight-14,(width-48)/2,m.ControlHeight,
            tx(context,label),modal,fn,kind)
        control:initialise(); control:instantiate(); modal:addChild(control)
    end
    local expectedRevision=state.revision or 0
    button(18,"TraitRestoreConfirm",function()
        close()
        self:sendTraitSnapshot("RestoreTraitSnapshot",{confirm=true,revision=expectedRevision,cost=quotedPrice,lossRule=state.lossRule})
    end,"primary")
    button(width/2+6,"Action_Cancel",close,"muted")
    self.snapshotModal=modal
    if context.modalLayer.Open(modal,self)~=true then self.snapshotModal=nil end
end

function TraitsRoot:openRollDialog(payload)
    if not self.active then return end
    local dialogModule = TraitRollDialog or YeseMarket.DialogTraitRoll
    if dialogModule == nil or dialogModule.Create == nil then return end
    if self.activeTraitRollModal ~= nil and self.context ~= nil and self.context.modalLayer ~= nil then
        self.context.modalLayer.Close(self.activeTraitRollModal)
        self.activeTraitRollModal = nil
    end
    local modal = dialogModule.Create(self.context, self, payload or {})
    if modal ~= nil and self.context ~= nil and self.context.modalLayer ~= nil then
        self.activeTraitRollModal = modal
        if self.context.modalLayer.Open(modal, self) ~= true then
            self.activeTraitRollModal = nil
        end
    end
end

function TraitsRoot:activate(params)
    self.active = true
    self:setVisible(true)
    YeseMarket.ActiveTraitPage = self
    self:refresh({ full = true })
end

function TraitsRoot:deactivate()
    self.active = false
    if YeseMarket.ActiveTraitPage == self then YeseMarket.ActiveTraitPage = nil end
    if self.context ~= nil and self.context.modalLayer ~= nil then self.context.modalLayer.CloseOwner(self) end
    self.activeTraitRollModal = nil
    self.snapshotModal=nil; self.snapshotRequestAt=nil
    self:setVisible(false)
end

function TraitsRoot:refresh(domains)
    domains = domains or {}
    if domains.full ~= true and domains.player ~= true then return end
    if self.context ~= nil and self.context.store ~= nil then self.snapshot = self.context.store.Snapshot(self.context.player) or {} end
    self.snapshotRequestAt=nil
    self:rebuildRows()
end

function TraitsRoot:relayout(rect)
    if rect == nil then return end
    self:setX(rect.x or 0); self:setY(rect.y or 0); self:setWidth(rect.width or 1); self:setHeight(rect.height or 1)
    local gap = 12
    local Metrics = self.context.theme.Metrics
    local smallHeight = fontHeight(UIFont.Small)
    local mediumHeight = fontHeight(UIFont.Medium)
    local preferredShopHeight = math.max(210, smallHeight * 7 + Metrics.ControlHeight + 64)
    local minimumTopHeight = math.max(150, smallHeight * 2 + mediumHeight + 86)
    local availableHeight = math.max(1, self.height - gap)
    local bottom = math.min(preferredShopHeight, math.max(120, availableHeight - minimumTopHeight))
    local topHeight = math.max(1, self.height - bottom - gap)
    local leftWidth = math.max(1, math.floor((self.width - gap) * 0.43))
    local detailX = leftWidth + gap
    local detailWidth = math.max(1, self.width - detailX)
    self.controls.ownedCard:setX(0); self.controls.ownedCard:setY(0); self.controls.ownedCard:setWidth(leftWidth); self.controls.ownedCard:setHeight(topHeight)
    local countWidth = textWidth(UIFont.Small, self.controls.ownedCount.name or "0")
    local titleWidth = textWidth(UIFont.Small, tx(self.context, "Trait_Owned"))
    local countY = 10
    if titleWidth + countWidth + 40 > leftWidth then countY = 14 + smallHeight end
    self.controls.ownedCount:setX(math.max(12, leftWidth - countWidth - 16)); self.controls.ownedCount:setY(countY)
    local listTop = math.max(44, countY + smallHeight + 10)
    listTop = math.min(listTop, math.max(34, topHeight - 13))
    self.controls.list:setX(12); self.controls.list:setY(listTop); self.controls.list:setWidth(math.max(1, leftWidth - 24)); self.controls.list:setHeight(math.max(1, topHeight - listTop - 12))
    self.controls.detailCard:setX(detailX); self.controls.detailCard:setY(0); self.controls.detailCard:setWidth(detailWidth); self.controls.detailCard:setHeight(topHeight)
    local detailHeaderBottom = math.max(44, 10 + smallHeight + 12)
    local detailNameY = detailHeaderBottom + 6
    local removeY = math.max(detailNameY + mediumHeight + 18, topHeight - Metrics.ControlHeight - 12)
    removeY = math.min(removeY, math.max(0, topHeight - Metrics.ControlHeight - 6))
    self.controls.remove:setX(18); self.controls.remove:setY(removeY); self.controls.remove:setWidth(math.max(1, detailWidth - 36)); self.controls.remove:setHeight(math.min(Metrics.ControlHeight, math.max(24, topHeight - removeY - 6)))
    local rollWidth = math.floor((self.width-gap)/2)
    local restoreWidth=self.width-rollWidth-gap
    local shopY=topHeight+gap
    self.controls.rollCard:setX(0); self.controls.rollCard:setY(shopY); self.controls.rollCard:setWidth(rollWidth); self.controls.rollCard:setHeight(bottom)
    local rc=self.controls.restoreCard
    rc:setX(rollWidth+gap); rc:setY(shopY); rc:setWidth(restoreWidth); rc:setHeight(bottom)
    self:layoutTraitServices()
    self.controls.detailName:setY(detailNameY)
    self.controls.detailIcon:setX(18); self.controls.detailIcon:setY(detailNameY - 4); self.controls.detailIcon:setWidth(40); self.controls.detailIcon:setHeight(40)
    local descriptionY = math.max(detailNameY + mediumHeight + 10, detailNameY + 44)
    self.controls.detailDescription:setX(18); self.controls.detailDescription:setY(descriptionY)
    self.controls.detailDescription:setWidth(math.max(1, detailWidth - 36))
    self.controls.detailDescription:setHeight(math.max(1, removeY - descriptionY - 10))
    self.controls.detailDescription:paginate()
end

function TraitsRoot:destroy()
    self:deactivate()
    while self.children ~= nil and #self.children > 0 do self:removeChild(self.children[#self.children]) end
    self.controls = {}
end

function Page.Create(context)
    local root = TraitsRoot:new(context)
    root:initialise()
    root:setVisible(false)
    return root
end

YeseMarket.UIPageRegistry.Register("traits", Page.Create)
return Page
