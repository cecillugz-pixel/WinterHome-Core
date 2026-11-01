require "MewrenTrading/ui/page_registry"
local Grid = require "MewrenTrading/ui/components/catalogue_grid"
local Goods = require "MewrenTrading/ui/pages/goods"
YeseMarket = YeseMarket or {}
local function now() return getTimestampMs and getTimestampMs() or 0 end
local function create(context)
    local root = Grid.Create(context, {
        title="MewShopTitle", priceChangeGuard=true, quantity=function(view) return view.raw.isExtraLifeService~=true end,
        rows=function(snapshot,ctx)
            local rows={}
            for _,row in ipairs(snapshot.mewGoods or {}) do
                if row.marketVisible~=false then
                    local view
                    if row.isExtraLifeService==true then
                        local pdata=snapshot.player or {}
                        view={id=row.serviceId,raw=row,name=ctx.text("ExtraLifeServiceName"),
                            texture=getTexture and getTexture("media/textures/ui/status_extra_life.png") or nil,
                            price=math.max(0,math.floor(tonumber(row.marketPrice) or 0)),
                            category="service",categoryName=ctx.text("Market_Service"),badge=ctx.text("Market_Rotation"),
                            description=ctx.text("MewShopExtraLifeDescription",tostring(pdata.extraLifeCharges or 0),tostring(pdata.extraLifeMax or (YeseMarket.Const or {}).EXTRA_LIFE_MAX or 5)),
                            valid=(YeseMarket.Const or {}).EXTRA_LIFE_ENABLED ~= false and (tonumber(pdata.extraLifeCharges) or 0)<(tonumber(pdata.extraLifeMax) or (YeseMarket.Const or {}).EXTRA_LIFE_MAX or 5)}
                    else view=Goods.ProductView(ctx,row) end
                    view.currency="mew";rows[#rows+1]=view
                end
            end
            return rows
        end,
        command=function(row,amount) return "BuyMewMarket",{id=row.id or row.serviceId,amount=amount or 1} end,
        syncCard=function(card,view,grid)
            if view and grid.pendingPurchase then
                card.buy:setEnable(grid.retryReady==true and view.id==grid.pendingPurchase.id)
            end
        end,
        activated=function(grid) YeseMarket.ActiveMewMarketPage=grid end,
        deactivated=function(grid) if YeseMarket.ActiveMewMarketPage==grid then YeseMarket.ActiveMewMarketPage=nil end end,
    })
    local refresh=root.refresh
    function root:refresh(domains)
        refresh(self,domains)
        if self.pendingPurchase then self.requestPending=not self.retryReady;self:rebuild() end
    end
    function root:sendPurchase(view,amount)
        if not self.active or not view or view.valid==false then return false end
        if self.pendingPurchase and (not self.retryReady or self.pendingPurchase.id~=view.id) then return false end
        local purchase=self.pendingPurchase
        if not purchase then
            local nonce=context.store.Snapshot(context.player).player.mewCheckoutNonce
            if type(nonce)~="string" or nonce=="" then
                context.actions.Send("RequestState",{});return false
            end
            purchase={id=view.id,amount=amount or 1,token=nonce,unitPrice=view.price,started=now()}
            self.pendingPurchase=purchase
        end
        purchase.started=now();self.retryReady=false;self.requestPending=true;self:rebuild()
        local sent=context.actions.Send("BuyMewMarket",{id=purchase.id,amount=purchase.amount,token=purchase.token,unitPrice=purchase.unitPrice})==true
        if not sent then self.retryReady=true;self.requestPending=false;self:rebuild() end
        return sent
    end
    local purchase=root.purchase
    function root:purchase(view)
        if self.pendingPurchase then
            if self.retryReady and view and view.id==self.pendingPurchase.id then
                self:sendPurchase(view,self.pendingPurchase.amount)
            end
            return
        end
        purchase(self,view)
    end
    function root:onPurchaseResult(args)
        if not self.pendingPurchase or args.token~=self.pendingPurchase.token then return end
        if args.nonce and YeseMarket.PlayerData then YeseMarket.PlayerData(context.player).mewCheckoutNonce=args.nonce end
        self.pendingPurchase=nil;self.retryReady=false;self.requestPending=false
        self:refresh({full=true})
    end
    local frame=root.prerender
    function root:prerender()
        if frame then frame(self) end
        if self.pendingPurchase and not self.retryReady and now()-self.pendingPurchase.started>=12000 then
            self.retryReady=true;self.requestPending=false;self:rebuild()
        end
    end
    return root
end
YeseMarket.UIPageRegistry.Register("mew",create)
return {Create=create}
