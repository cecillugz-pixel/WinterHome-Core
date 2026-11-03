require "ISUI/ISPanel"
require "ISUI/ISTextEntryBox"
require "MewrenTrading/ui/page_registry"


local Grid = {}
local function add(parent, control)
    control:initialise(); control:instantiate(); parent:addChild(control); return control
end
local function bounds(control, x, y, w, h)
    control:setX(x); control:setY(y); control:setWidth(math.max(1, w)); control:setHeight(math.max(1, h))
end
local function integer(value) return math.max(0, math.floor(tonumber(value) or 0)) end

-- Card geometry is shared by item sprites, furniture and native 3D vehicles.
-- The rotation/permanent label stays on each card, independent of the heading.
function Grid.CardContentLayout(card, view)
    local u=card.unit or 1
    local pad=math.max(7,math.floor(10*u+.5))
    local size=card.textSize or 17
    local nameSize=card.nameSize or 21
    local badgeSize=math.max(10,11*u)
    local badge=tostring(view.badge or "")
    local manager=getTextManager()
    local badgeWidth=badge~="" and math.min(card.width*.43,
        manager:MeasureStringX(UIFont.Small,badge)*badgeSize/(card.nativeFontHeight or 18)) or 0
    local badgeX=card.width-pad-badgeWidth
    local descriptionSize=math.max(10,13*u)
    local descriptionY=pad+nameSize+math.max(2,3*u)
    local previewY=descriptionY+descriptionSize+math.max(3,4*u)
    local stockSize=math.max(10,11*u)
    local previewBottom=card.buy.y-math.max(4,5*u)
    if view.stock~=nil then previewBottom=previewBottom-stockSize-math.max(2,2*u) end
    local previewHeight=math.max(1,previewBottom-previewY)
    local coin=math.max(12,math.floor(18*u+.5))
    local priceSize=math.max(12,18*u)
    local trendSize=view.trendTexture and math.max(10,math.floor(12*u+.5)) or 0
    local priceX=pad+coin+math.max(3,4*u)
    local available=math.max(1,card.buy.x-priceX-math.max(5,6*u)-trendSize)
    local valueWidth=manager:MeasureStringX(UIFont.Small,tostring(view.price))
    priceSize=math.min(priceSize,available/math.max(1,valueWidth)*(card.nativeFontHeight or 18))
    local priceY=card.buy.y+(card.buy.height-priceSize)/2
    return {pad=pad,size=size,nameSize=nameSize,nameX=pad,nameY=pad,
        nameWidth=math.max(1,(badgeWidth>0 and badgeX-math.max(6,6*u) or card.width-pad)-pad),
        badgeX=badgeX,badgeY=pad+(nameSize-badgeSize)/2,badgeWidth=badgeWidth,badgeSize=badgeSize,showBadge=badgeWidth>0,
        descriptionY=descriptionY,descriptionSize=descriptionSize,
        hasIcon=not not(view.texture or view.previewScript),vehicle=view.previewScript~=nil or view.largePreview==true,
        iconSize=math.min(70*u,previewHeight,card.width-pad*2),
        previewX=pad,previewY=previewY,previewWidth=math.max(1,card.width-pad*2),previewHeight=previewHeight,
        priceX=priceX,priceY=priceY,priceSize=priceSize,priceWidth=available,coinSize=coin,
        stockY=card.buy.y-stockSize-math.max(3,3*u),stockSize=stockSize,trendSize=trendSize}
end

function Grid.CardHovered(card)
    if card.isMouseOver and card:isMouseOver() then return true end
    local button=card.buy
    return button and button.mouseOver==true and button:isMouseOver() or false
end

function Grid.Create(context, spec)
    local root = ISPanel:new(0, 0, 1, 1)
    root:initialise(); root:instantiate()
    root.context, root.spec = context, spec
    root.background, root.border = false, false
    root.rows, root.cards = {}, {}
    root.category, root.sort, root.active = "all", "name", false
    local text, primitives = context.text, context.primitives
    root.search = add(root, primitives.CreateTextEntry(0, 0, 1, "", {}))
    root.search:setClearButton(true)
    local searchKeys={Animals_Title="Animals_SearchHint",Vehicle_Title="Vehicle_SearchHint",Furniture_Title="Furniture_SearchHint"}
    root.searchHint=text(searchKeys[spec.title] or "Market_Search")
    root.search.tooltip=root.searchHint
    local renderSearch = root.search.render
    function root.search:render()
        if renderSearch then renderSearch(self) end
        if self:getText() == "" and not self:isFocused() then
            local c = context.theme.Colors.TextMuted
            local glyph=context.theme.Texture("Nav_search")
            local iconSize=math.min(18,self.height-8)
            if glyph then self:drawTextureScaled(glyph,8,(self.height-iconSize)/2,iconSize,iconSize,1,c.r,c.g,c.b) end
            local inset=glyph and 8+iconSize+6 or 8
            self:drawText(primitives.FitText(root.searchHint, UIFont.Small, self.width-inset-20), inset,
                math.max(0, (self.height - context.theme.Metrics.SmallFontHeight) / 2), c.r, c.g, c.b, 1, UIFont.Small)
        end
    end
    local function filterChanged(target)
        target.category = tostring(target.categoryCombo:getOptionData(target.categoryCombo.selected) or "all")
        target.sort = tostring(target.sortCombo:getOptionData(target.sortCombo.selected) or "name")
        target.viewport:setYScroll(0); target:rebuild()
    end
    root.search.target = root
    root.search.onTextChangeFunction = function(target) target.viewport:setYScroll(0); target:rebuild() end
    root.categoryCombo = add(root, primitives.CreateComboBox(0, 0, 1, root, filterChanged, {}))
    root.sortCombo = add(root, primitives.CreateComboBox(0, 0, 1, root, filterChanged, {}))
    for _, sort in ipairs({ { "Market_SortName", "name" }, { "Market_SortPriceAsc", "priceAsc" },
            { "Market_SortPriceDesc", "priceDesc" }, { "Market_SortStock", "stockDesc" } }) do
        root.sortCombo:addOptionWithData(text(sort[1]), sort[2])
    end
    root.viewport = add(root, ISPanel:new(0,0,1,1))
    root.viewport.background,root.viewport.border = false,false
    root.viewport.useStencilForChildren = true
    root.viewport:setScrollChildren(false)
    local setScroll = root.viewport.setYScroll
    function root.viewport:setYScroll(value)
        local overflow = math.max(0,self:getScrollHeight()-self.height)
        setScroll(self,math.max(-overflow,math.min(0,tonumber(value) or 0)))
        root:syncVisibleCards()
    end
    function root.viewport:onMouseWheel(del)
        self:setYScroll(self:getYScroll()-del*48)
        return true
    end
    function root.viewport:prerender()
        self:setStencilRect(0,0,self.width,self.height)
        if root.scroll then root.scroll:refresh() end
    end
    function root.viewport:render() self:clearStencilRect() end
    root.scroll = primitives.AttachVerticalScroll(root.viewport,{})
    -- Four columns and up to three complete rows, plus a recycling row.
    -- Controls stay bounded even for thousands of catalogue entries.
    for i = 1, 16 do
        local card = add(root.viewport, ISPanel:new(0, 0, 1, 1))
        card:setScrollWithParent(false)
        card.background, card.border, card.owner = false, false, root
        card.buy = add(card, primitives.CreateButton(0, 0, 1, 1, text("Buy"), root,
            function(target) target:purchase(card.view) end, "purchase"))
        card.buy.ymCataloguePurchase=true
        function card:onMouseWheel(del) return root.viewport:onMouseWheel(del) end
        function card.buy:onMouseWheel(del) return root.viewport:onMouseWheel(del) end
        function card:prerender()
            if self.view==nil then return end
            context.theme.DrawCatalogueCard(self,Grid.CardHovered(self))
        end
        function card:render()
            local v=self.view;if v==nil then return end
            local t,c=context.theme,context.theme.Colors
            local money=v.currency=="mew" and c.MewCurrency or c.Currency
            local g=Grid.CardContentLayout(self,v)
            local function label(value,x,y,width,color,size,align)
                local zoom=t.TextZoom(UIFont.Small,size)
                t.Write(self,primitives.FitText(value,UIFont.Small,math.max(0,width)/zoom),x,y,UIFont.Small,color,size,align)
            end
            label(v.name,g.nameX,g.nameY,g.nameWidth,c.Text,g.nameSize)
            if g.showBadge then
                label(v.badge,self.width-g.pad,g.badgeY,g.badgeWidth,c.Currency,g.badgeSize,"right")
            end
            label(v.description or "",g.pad,g.descriptionY,self.width-g.pad*2,c.TextMuted,g.descriptionSize)
            if v.texture then
                if v.largePreview then
                    self:drawTextureScaledAspect(v.texture,g.previewX,g.previewY,g.previewWidth,g.previewHeight,1,1,1,1)
                else
                    local size=g.iconSize
                    self:drawTextureScaledAspect(v.texture,(self.width-size)/2,g.previewY+(g.previewHeight-size)/2,size,size,1,1,1,1)
                end
            end
            local coinY=self.buy.y+(self.buy.height-g.coinSize)/2
            t.DrawTexture(self,"UI_Coin",g.pad,coinY,g.coinSize,g.coinSize,1,money)
            label(tostring(v.price),g.priceX,g.priceY,g.priceWidth,money,g.priceSize)
            if g.trendSize>0 then
                local tw=getTextManager():MeasureStringX(UIFont.Small,tostring(v.price))*t.TextZoom(UIFont.Small,g.priceSize)
                self:drawTextureScaledAspect(v.trendTexture,g.priceX+math.min(g.priceWidth,tw)+3,
                    self.buy.y+(self.buy.height-g.trendSize)/2,g.trendSize,g.trendSize,1,1,1,1)
            end
            if v.stock~=nil then
                label(text("Market_Stock",tostring(integer(v.stock))),self.width-g.pad,g.stockY,
                    self.width-g.pad*2,c.TextWeak,g.stockSize,"right")
            end
        end
        root.cards[i] = card
    end

    function root:rebuildCategories()
        self.categoryCombo:clear(); self.categoryCombo:addOptionWithData(text("Market_All"), "all")
        local categories, labels = {}, {}
        for _, v in ipairs(self.rows) do
            if v.category and not labels[v.category] then categories[#categories + 1] = v.category; labels[v.category] = v.categoryName or v.category end
        end
        table.sort(categories)
        local found = self.category == "all"
        for _, category in ipairs(categories) do
            self.categoryCombo:addOptionWithData(labels[category], category)
            if category == self.category then self.categoryCombo.selected = #self.categoryCombo.options; found = true end
        end
        if not found then self.category = "all"; self.categoryCombo.selected = 1; self.viewport:setYScroll(0) end
    end

    function root:rebuild()
        local query = string.lower(tostring(self.search:getText() or "")):gsub("^%s+", ""):gsub("%s+$", "")
        local rows = {}
        for _, v in ipairs(self.rows) do
            local matches = query == "" or string.find(string.lower(v.name .. " " .. tostring(v.id or "") .. " " .. (v.description or "")), query, 1, true)
            if matches and (self.category == "all" or v.category == self.category) then rows[#rows + 1] = v end
        end
        table.sort(rows, function(a, b)
            if self.sort == "priceAsc" and a.price ~= b.price then return a.price < b.price end
            if self.sort == "priceDesc" and a.price ~= b.price then return a.price > b.price end
            if self.sort == "stockDesc" and (a.stock or 0) ~= (b.stock or 0) then return (a.stock or 0) > (b.stock or 0) end
            if a.name ~= b.name then return a.name < b.name end
            return tostring(a.id) < tostring(b.id)
        end)
        self.filteredRows = rows
        self:updateScrollExtent()
    end

    function root:updateScrollExtent()
        if not self.cardPitch then return end
        local rows = math.ceil(#(self.filteredRows or {})/4)
        self.viewport:setScrollHeight(math.max(self.viewport.height,rows*self.cardPitch-self.gridGap))
        self.viewport:setYScroll(self.viewport:getYScroll())
        self.scroll:refresh()
    end

    function root:syncVisibleCards()
        if not self.cardPitch then return end
        local offset = math.max(0,-self.viewport:getYScroll())
        local firstRow = math.floor(offset/self.cardPitch)
        self.visibleRows = {}
        for slot,card in ipairs(self.cards) do
            local row = firstRow+math.floor((slot-1)/4)
            local index = row*4+((slot-1)%4)+1
            local v = self.filteredRows[index]
            local y = row*self.cardPitch-offset
            local visible = v~=nil and y<self.viewport.height and y+self.cardHeight>0
            card.view = visible and v or nil
            card:setVisible(visible)
            card:setY(y)
            if visible then
                self.visibleRows[#self.visibleRows+1] = v
                card.buy.tooltip = v.name .. "\n" .. (v.tooltip or v.description or "") .. (v.badge and ("\n" .. v.badge) or "")
                    .. "\n" .. text(v.currency == "mew" and "StatusMewBalance" or "StatusBalance") .. " " .. tostring(v.price)
                    .. "\n" .. (v.stock ~= nil and text("Market_Stock", tostring(integer(v.stock))) or text("Market_Available"))
                card.tooltip = spec.syncCard and card.buy.tooltip or nil
                card.buy:setEnable(not self.requestPending and v.valid ~= false and (v.stock == nil or v.stock > 0) and v.price > 0)
            end
            if spec.syncCard then spec.syncCard(card, card.view, self) end
        end
    end

    function root:sendPurchase(view, amount)
        if not self.active or self.requestPending or not view or view.valid == false then return false end
        local command, args = spec.command(view.raw, amount)
        -- A local/SP reply can refresh this page inside Send. Set pending first
        -- so that reply can clear it instead of being overwritten on return.
        self.requestPending = true
        self:rebuild()
        local sent = context.actions.Send(command, args) == true
        if not sent then self.requestPending = false; self:rebuild() end
        return sent
    end

    function root:purchase(view)
        if not view or self.requestPending then return end
        local quantity = type(spec.quantity) == "function" and spec.quantity(view) or spec.quantity == true
        if not quantity then self:sendPurchase(view, 1); return end
        if self.purchaseModal then return end
        local core, metrics = getCore(), context.theme.Metrics
        local w = math.min(460, core:getScreenWidth() - 30)
        local h = metrics.ModalHeaderHeight + metrics.SmallFontHeight * 2 + metrics.ControlHeight * 2 + 66
        local modal = primitives.CreateModal((core:getScreenWidth() - w) / 2, (core:getScreenHeight() - h) / 2, w, h, { title = text("Buy") })
        modal:initialise(); modal:instantiate()
        modal.entry = add(modal, primitives.CreateTextEntry(20, metrics.ModalHeaderHeight + metrics.SmallFontHeight * 2 + 25, w - 40, "1", {height = metrics.ControlHeight}))
        modal.entry:setOnlyNumbers(true)
        local function close() context.modalLayer.Close(modal); self.purchaseModal = nil end
        modal.close = close
        add(modal, primitives.CreateButton(20, h - metrics.ControlHeight - 15, (w - 50) / 2, metrics.ControlHeight, text("Action_Cancel"), modal, close, "muted"))
        modal.confirm = add(modal, primitives.CreateButton(w / 2 + 5, h - metrics.ControlHeight - 15, (w - 50) / 2, metrics.ControlHeight, text("Buy"), modal, function()
            -- Revalidate against the latest server snapshot, not the stale dialog row.
            local current
            for _, v in ipairs(self.rows) do if v.id == view.id then current = v; break end end
            local amount = tonumber(modal.entry:getText())
            if current and spec.priceChangeGuard and current.price ~= view.price then
                if YeseMarket.ShowRadioNotice then YeseMarket.ShowRadioNotice(context.player,text("MewShopPriceChanged")) end
                close(); return
            end
            if current and amount and amount % 1 == 0 and amount >= 1 and amount <= (current.stock or 0) then
                if self:sendPurchase(current, amount) then close() end
            end
        end, "purchase"))
        local frame = modal.render
        function modal:render()
            frame(self)
            local c = context.theme.Colors
            self:drawText(primitives.FitText(view.name, UIFont.Small, w - 40), 20, metrics.ModalHeaderHeight + 10, c.Text.r, c.Text.g, c.Text.b, 1, UIFont.Small)
            self:drawText(text("Goods_Quantity"), 20, metrics.ModalHeaderHeight + metrics.SmallFontHeight + 15, c.TextMuted.r, c.TextMuted.g, c.TextMuted.b, 1, UIFont.Small)
            local amount = tonumber(self.entry:getText())
            if spec.priceChangeGuard then
                local total=text("Market_TotalPrice") .. " " .. tostring(integer(amount)*view.price) .. " " .. text("StatusMewBalance")
                self:drawTextRight(primitives.FitText(total,UIFont.Small,(w-40)/2),w-20,
                    metrics.ModalHeaderHeight+metrics.SmallFontHeight+15,c.MewCurrency.r,c.MewCurrency.g,c.MewCurrency.b,1,UIFont.Small)
                self.confirm.tooltip=total
            end
            self.confirm:setEnable(amount ~= nil and amount % 1 == 0 and amount >= 1 and amount <= (view.stock or 0))
        end
        self.purchaseModal = modal
        if context.modalLayer.Open(modal, self) ~= true then self.purchaseModal = nil end
    end

    function root:refresh(domains)
        domains = domains or { full = true }
        if not (domains.full or domains.shared or domains.player or domains.furniture or domains.vehicles) then return end
        self.requestPending = false
        if domains.full or domains.shared or domains.furniture or domains.vehicles then
            self.rows = spec.rows(context.store.Snapshot(context.player), context)
            self:rebuildCategories()
        end
        self:rebuild()
    end
    function root:activate()
        self.active = true; self:setVisible(true); self:refresh({ full = true })
        if spec.activated then spec.activated(self) end
    end
    function root:deactivate()
        self.active = false; self.requestPending = false; self:setVisible(false)
        context.modalLayer.CloseOwner(self); self.purchaseModal = nil
        if spec.deactivated then spec.deactivated(self) end
    end
    function root:destroy() self:deactivate(); self:removeFromUIManager() end
    function root:relayout(rect)
        bounds(self,rect.x,rect.y,rect.w or rect.width,rect.h or rect.height)
        local m=context.theme.Metrics
        -- Scale card text, previews and purchase controls with the enlarged shell.
        local u=math.min(1.3,self.width/990,self.height/515)
        local gap=math.max(6,math.floor(10*u+.5))
        local h=math.max(m.SmallFontHeight+8,math.floor(30*u+.5))
        local extraW=self.extraButton and self.extraButton:getIsVisible() and math.min(190*u,self.width*.23) or 0
        local titleW=spec.title and math.floor(self.width*.36) or 0
        local toolbarW=self.width-titleW-(extraW>0 and extraW+gap or 0)
        local top=0
        self.headingSize=math.max(18,25*u)
        if toolbarW<math.max(340*u,(m.SmallFontHeight or 18)*20) then
            top=self.headingSize+math.max(6,7*u)
            titleW=0
            toolbarW=self.width-(extraW>0 and extraW+gap or 0)
        end
        self.headingWidth=titleW>0 and titleW-gap or self.width
        self.headingY=top>0 and 0 or math.max(0,(h-self.headingSize)/2)
        self.headingVisible=spec.title~=nil
        local searchWidth=math.floor(toolbarW*.45)
        local filterWidth=toolbarW-searchWidth-gap
        bounds(self.search,titleW,top,searchWidth,h)
        bounds(self.categoryCombo,titleW+searchWidth+gap,top,(filterWidth-gap)/2,h)
        bounds(self.sortCombo,titleW+searchWidth+gap+(filterWidth+gap)/2,top,(filterWidth-gap)/2,h)
        if self.extraButton then bounds(self.extraButton,self.width-extraW,top,extraW,h) end
        local gridTop=top+h+math.max(9,12*u)
        bounds(self.viewport,0,gridTop,self.width,math.max(1,self.height-gridTop))
        local gutter=m.ScrollBarWidth+math.max(3,3*u)
        local cw=math.floor((self.width-gutter-gap*3)/4)
        local ch=math.max(math.floor(math.max(90,124*u)),math.floor((self.viewport.height-gap*2)/3))
        self.cardHeight,self.cardPitch,self.gridGap=ch,ch+gap,gap
        local buyH=math.max(20,math.floor(28*u+.5))
        for i,card in ipairs(self.cards)do
            local pad=math.max(7,math.floor(10*u+.5))
            local buyW=math.min(cw*.41,math.max(52,92*u))
            bounds(card,((i-1)%4)*(cw+gap),0,cw,ch)
            bounds(card.buy,cw-pad-buyW,ch-pad-buyH,buyW,buyH)
            card.unit=u;card.nativeFontHeight=m.SmallFontHeight or 18
            card.textSize=math.max(12,17*u);card.nameSize=math.max(15,21*u)
            card.buy.ymFontSize=math.max(12,16*u)
        end
        self:updateScrollExtent()
    end
    function root:render()
        if self.headingVisible then
            local t=context.theme
            local size=self.headingSize
            local label=primitives.FitText(text(spec.title),UIFont.Medium,self.headingWidth/t.TextZoom(UIFont.Medium,size))
            t.Write(self,label,0,self.headingY,UIFont.Medium,t.Colors.Action,size)
        end
        if #(self.filteredRows or {})==0 then
            local c=context.theme.Colors
            self:drawText(text("Market_Empty"),12,self.viewport.y+20,c.TextMuted.r,c.TextMuted.g,c.TextMuted.b,1,UIFont.Small)
        end
    end
    root:rebuildCategories(); root:rebuild(); root:setVisible(false)
    return root
end

return Grid
