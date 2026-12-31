require "ISUI/ISPanel"
require "MewrenTrading/ui/page_registry"
local Grid = require "MewrenTrading/ui/components/catalogue_grid"
local Goods = require "MewrenTrading/ui/pages/goods"

YeseMarket = YeseMarket or {}

local function now() return getTimestampMs and getTimestampMs() or 0 end

local function emoteDisplayName(row)
    local id = row and (row.emoteId or row.id) or ""
    local catalog = YeseMarket.ManagedCatalog
    if catalog ~= nil and type(catalog.GetEmoteDisplayName) == "function" then
        local name = catalog.GetEmoteDisplayName(id)
        if type(name) == "string" and name ~= "" then
            return name
        end
    end
    return tostring(row and row.displayName or id)
end

local function emoteIconTexture(emoteId)
    local catalog = YeseMarket.ManagedCatalog
    if catalog ~= nil and type(catalog.GetEmoteIcon) == "function" then
        return catalog.GetEmoteIcon(emoteId)
    end
    return getTexture and getTexture("media/ui/TooManyEmotes/category.png") or nil
end

local function currentCheckoutNonce(context)
    local pdata = YeseMarket.ClientPlayerData
    if type(pdata) ~= "table" and YeseMarket.PlayerData then
        pdata = YeseMarket.PlayerData(context and context.player or nil)
    end
    return type(pdata) == "table" and pdata.mewCheckoutNonce or nil
end

local function currentPending(context)
    if type(YeseMarket.MewPendingPurchase) ~= "table" then
        return nil
    end
    local nonce = currentCheckoutNonce(context)
    if YeseMarket.GetMewPendingPurchase then
        return YeseMarket.GetMewPendingPurchase(nonce)
    end
    return YeseMarket.MewPendingPurchase
end

local function create(context)
    local container = ISPanel:new(0, 0, 1, 1)
    container:initialise()
    container:instantiate()
    container.background = false
    container.border = false
    container.activeSubTab = "general"
    container.rotationBannerText = ""
    container.tabBarRightX = 320
    container.tabBarHeight = 30

    local function isEmoteTab()
        return container.activeSubTab == "emotes"
    end

    local function updateRotationBanner(snapshot)
        if not isEmoteTab() then
            container.rotationBannerText = ""
            return
        end
        local meta = snapshot and snapshot.emoteRotation
        if type(meta) ~= "table" then
            local catalog = YeseMarket.ManagedCatalog
            if catalog and type(catalog.CurrentRotationMeta) == "function" then
                meta = catalog.CurrentRotationMeta()
            end
        end
        if type(meta) == "table" then
            container.rotationBannerText = context.text(
                "MewEmoteRotationBanner",
                tostring(meta.group or 1),
                tostring(meta.totalGroups or 10),
                tostring(meta.nextRotationText or "")
            )
        else
            container.rotationBannerText = ""
        end
    end

    local grid = Grid.Create(context, {
        title = "MewShopTitle",
        priceChangeGuard = true,
        quantity = function(view)
            return view.raw.isExtraLifeService ~= true and view.raw.isEmote ~= true
        end,
        rows = function(snapshot, ctx)
            updateRotationBanner(snapshot)
            local rows = {}
            local wantEmotes = isEmoteTab()
            for _, row in ipairs(snapshot.mewGoods or {}) do
                if row.marketVisible ~= false then
                    local isEmote = row.isEmote == true
                    if isEmote == wantEmotes then
                        local view
                        if isEmote then
                            local emoteId = row.emoteId or row.id
                            local unlocked = ctx.store.IsEmoteUnlocked and ctx.store.IsEmoteUnlocked(emoteId) == true
                            view = {
                                id = emoteId,
                                raw = row,
                                name = emoteDisplayName(row),
                                texture = emoteIconTexture(emoteId),
                                price = math.max(0, math.floor(tonumber(row.marketPrice) or 0)),
                                category = "emote",
                                categoryName = ctx.text("MewTabEmotes"),
                                badge = unlocked and ctx.text("MewEmoteUnlocked") or nil,
                                description = unlocked and ctx.text("MewEmoteUnlockedHint") or ctx.text("MewEmotePermanentHint"),
                                valid = not unlocked,
                                unlocked = unlocked,
                            }
                        elseif row.isExtraLifeService == true then
                            local pdata = snapshot.player or {}
                            view = {
                                id = row.serviceId,
                                raw = row,
                                name = ctx.text("ExtraLifeServiceName"),
                                texture = getTexture and getTexture("media/textures/ui/status_extra_life.png") or nil,
                                price = math.max(0, math.floor(tonumber(row.marketPrice) or 0)),
                                category = "service",
                                categoryName = ctx.text("Market_Service"),
                                badge = ctx.text("Market_Rotation"),
                                description = ctx.text("MewShopExtraLifeDescription",
                                    tostring(pdata.extraLifeCharges or 0),
                                    tostring(pdata.extraLifeMax or (YeseMarket.Const or {}).EXTRA_LIFE_MAX or 5)),
                                valid = (YeseMarket.Const or {}).EXTRA_LIFE_ENABLED ~= false
                                    and (tonumber(pdata.extraLifeCharges) or 0) < (tonumber(pdata.extraLifeMax) or (YeseMarket.Const or {}).EXTRA_LIFE_MAX or 5),
                            }
                        else
                            view = Goods.ProductView(ctx, row)
                        end
                        view.currency = "mew"
                        rows[#rows + 1] = view
                    end
                end
            end
            return rows
        end,
        command = function(row, amount)
            return "BuyMewMarket", { id = row.id or row.serviceId, amount = amount or 1 }
        end,
        syncCard = function(card, view, g)
            if not view then return end
            if view.raw and view.raw.isEmote == true and view.unlocked == true then
                card.buy:setTitle(context.text("MewEmoteUnlocked"))
                card.buy:setEnable(false)
                return
            end
            card.buy:setTitle(context.text("Buy"))
            local pending = currentPending(context)
            if pending then
                card.buy:setEnable(g.retryReady == true and view.id == pending.id)
            end
        end,
        activated = function(g) YeseMarket.ActiveMewMarketPage = g end,
        deactivated = function(g) if YeseMarket.ActiveMewMarketPage == g then YeseMarket.ActiveMewMarketPage = nil end end,
    })

    local gridRefresh = grid.refresh
    function grid:refresh(domains)
        domains = domains or { full = true }
        if domains.emoteEntitlements or domains.mewMarket then
            domains = { full = true }
        end
        gridRefresh(self, domains)
        local pending = currentPending(context)
        if pending then
            self.requestPending = not self.retryReady
            self:rebuild()
        else
            self.retryReady = false
            self.requestPending = false
        end
    end

    function grid:sendPurchase(view, amount)
        if not self.active or not view or view.valid == false then return false end
        local isEmote = view.raw and view.raw.isEmote == true
        if isEmote then
            if context.store.IsEmoteUnlocked and context.store.IsEmoteUnlocked(view.id) then
                return false
            end
            amount = 1
        end
        local purchase = currentPending(context)
        if purchase and (not self.retryReady or purchase.id ~= view.id) then return false end
        if not purchase then
            local nonce = currentCheckoutNonce(context)
            if type(nonce) ~= "string" or nonce == "" then
                context.actions.Send("RequestState", {})
                return false
            end
            purchase = {
                id = view.id,
                amount = amount or 1,
                token = nonce,
                unitPrice = view.price,
                started = now(),
                sentAtMs = now(),
                isEmote = isEmote == true,
            }
            if YeseMarket.StartMewPendingPurchase then
                YeseMarket.StartMewPendingPurchase(purchase)
            else
                YeseMarket.MewPendingPurchase = purchase
            end
        end
        purchase.started = now()
        purchase.sentAtMs = purchase.started
        self.retryReady = false
        self.requestPending = true
        self:rebuild()
        local sent = context.actions.Send("BuyMewMarket", {
            id = purchase.id,
            amount = purchase.amount,
            token = purchase.token,
            unitPrice = purchase.unitPrice,
        }) == true
        if not sent then
            self.retryReady = true
            self.requestPending = false
            self:rebuild()
        end
        return sent
    end

    local gridPurchase = grid.purchase
    function grid:purchase(view)
        if view and view.raw and view.raw.isEmote == true and view.unlocked == true then
            return
        end
        local pending = currentPending(context)
        if pending then
            if self.retryReady and view and view.id == pending.id then
                self:sendPurchase(view, pending.amount)
            end
            return
        end
        gridPurchase(self, view)
    end

    function grid:onPurchaseResult(args)
        local pending = currentPending(context)
        if pending and args and args.token and pending.token ~= args.token then return end
        self.retryReady = false
        self.requestPending = false
        self:refresh({ full = true })
    end

    local gridPrerender = grid.prerender
    function grid:prerender()
        if gridPrerender then gridPrerender(self) end
        local pending = currentPending(context)
        if pending and not self.retryReady and now() - (pending.started or 0) >= 12000 then
            self.retryReady = true
            self.requestPending = false
            self:rebuild()
        elseif not pending and (self.requestPending or self.retryReady) then
            self.retryReady = false
            self.requestPending = false
            self:rebuild()
        end
    end

    local function ensureEntitlementsSynced()
        local state = YeseMarket.EmoteEntitlements
        if type(state) ~= "table" or state.synced ~= true then
            context.actions.Send("RequestEmoteEntitlements", {})
        end
    end

    -- Discrete refresh when client crosses Monday 00:00 UTC+8 while window remained open (V2-P2-03).
    local function requestStateIfRotationExpired()
        local meta = YeseMarket.EmoteRotation
        local catalog = YeseMarket.ManagedCatalog
        local nowSec = catalog and type(catalog.CurrentUnixTime) == "function" and catalog.CurrentUnixTime() or 0
        if type(meta) ~= "table" or (tonumber(meta.nextRotationUnix) and nowSec >= tonumber(meta.nextRotationUnix)) then
            context.actions.Send("RequestState", {})
        end
    end

    local function updateTabStyles()
        if container.generalTabButton.setTone then
            container.generalTabButton:setTone(container.activeSubTab == "general" and "primary" or "muted")
        end
        if container.emotesTabButton.setTone then
            container.emotesTabButton:setTone(container.activeSubTab == "emotes" and "primary" or "muted")
        end
    end

    local function selectSubTab(tabId)
        if container.activeSubTab == tabId then return end
        container.activeSubTab = tabId
        updateTabStyles()
        grid.category = "all"
        if grid.viewport and grid.viewport.setYScroll then
            grid.viewport:setYScroll(0)
        end
        if tabId == "emotes" then
            ensureEntitlementsSynced()
            requestStateIfRotationExpired()
        end
        grid:refresh({ full = true })
    end

    container.generalTabButton = context.primitives.CreateButton(0, 0, 148, 30, context.text("MewTabGeneral"), container, function()
        selectSubTab("general")
    end, "primary")
    container.generalTabButton:initialise()
    container.generalTabButton:instantiate()
    container:addChild(container.generalTabButton)

    container.emotesTabButton = context.primitives.CreateButton(0, 0, 148, 30, context.text("MewTabEmotes"), container, function()
        selectSubTab("emotes")
    end, "muted")
    container.emotesTabButton:initialise()
    container.emotesTabButton:instantiate()
    container:addChild(container.emotesTabButton)

    container:addChild(grid)
    container.grid = grid

    function container:render()
        ISPanel.render(self)
        if self.activeSubTab == "emotes" and type(self.rotationBannerText) == "string" and self.rotationBannerText ~= "" then
            local m = context.theme.Metrics
            local font = UIFont and UIFont.Small or nil
            local textH = m.SmallFontHeight or 16
            local y = math.floor(math.max(0, (self.tabBarHeight - textH) / 2))
            self:drawText(self.rotationBannerText, self.tabBarRightX + 12, y, 0.85, 0.88, 0.92, 0.95, font)
        end
    end

    function container:refresh(domains)
        grid:refresh(domains)
    end

    function container:activate()
        self.active = true
        self:setVisible(true)
        updateTabStyles()
        ensureEntitlementsSynced()
        requestStateIfRotationExpired()
        grid:activate()
    end

    function container:deactivate()
        self.active = false
        grid:deactivate()
        self:setVisible(false)
    end

    function container:destroy()
        self:deactivate()
        grid:destroy()
        self:removeFromUIManager()
    end

    function container:relayout(rect)
        rect = rect or { x = 0, y = 0, width = 1, height = 1 }
        local w = math.max(1, math.floor(rect.w or rect.width or 1))
        local h = math.max(1, math.floor(rect.h or rect.height or 1))
        self:setX(math.floor(rect.x or 0))
        self:setY(math.floor(rect.y or 0))
        self:setWidth(w)
        self:setHeight(h)
        local m = context.theme.Metrics
        local tabH = math.max(m.FormControlHeight or 30, (m.SmallFontHeight or 18) + 10)
        local tabGap = 8
        local tabW = math.min(168, math.max(120, math.floor((w - tabGap) / 2)))
        self.generalTabButton:setX(0)
        self.generalTabButton:setY(0)
        self.generalTabButton:setWidth(tabW)
        self.generalTabButton:setHeight(tabH)
        self.emotesTabButton:setX(tabW + tabGap)
        self.emotesTabButton:setY(0)
        self.emotesTabButton:setWidth(tabW)
        self.emotesTabButton:setHeight(tabH)
        self.tabBarRightX = tabW * 2 + tabGap
        self.tabBarHeight = tabH
        local gridY = tabH + 8
        grid:relayout({ x = 0, y = gridY, width = w, height = math.max(1, h - gridY) })
    end

    container:setVisible(false)
    return container
end

YeseMarket.UIPageRegistry.Register("mew", create)
return { Create = create }
