-- Four service views; presentation only. Requests and NPC lifecycle stay in the client.
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"
return function(U,C,request,blankCard,notify)
local P=ISPanel:derive("MewrenCasinoServiceWindow")
local K=KnoxGamble.Client
local MemberCard=require "MewrenCasino/MemberCardView"
local GOLD=K.GOLD or {.85,.70,.32}
local WHITE={.94,.92,.85}
local MUTED={.64,.67,.66}
local GREEN={.56,.81,.66}
local RED={.95,.58,.46}
local KEYS={chips="IGUI_MewrenCasino_UI_026",membership="IGUI_MewrenCasino_UI_025",tickets="IGUI_MewrenCasino_UI_027",gifts="IGUI_MewrenCasino_UI_028"}
local TICKETS={"lucky","sevens","gold","jackpot"}
local textures={}
local giftIcons={}
local function tex(path)
 if textures[path]==nil then textures[path]=getTexture(path) or false end
 return textures[path] or nil
end
local function L(key,...) return getText("IGUI_MewrenCasino_Desk_"..key,...) end
local function num(n)
 local s=string.format("%.2f",tonumber(n) or 0):gsub("0+$",""):gsub("%.$","")
 local a,b=s:match("^(%-?%d+)(.*)$")
 local sign=a:sub(1,1)=="-" and "-" or "";a=a:gsub("^-","")
 return sign..a:reverse():gsub("(%d%d%d)","%1,"):reverse():gsub("^,","")..b
end
-- Kahlua uses Java strings (UTF-16 code units); native Lua uses UTF-8 bytes.
-- Iterate both representations without dropping Chinese or splitting a glyph.
local function chars(value)
 local text=tostring(value);local i=1
 return function()
  local first=string.byte(text,i)
  if not first then return nil end
  local count=1
  if first>=194 and first<=244 then
   local expected=first<224 and 2 or (first<240 and 3 or 4)
   local valid=true
   for j=1,expected-1 do
    local byte=string.byte(text,i+j)
    if not byte or byte<128 or byte>191 then valid=false;break end
   end
   if valid then count=expected end
  elseif first>=55296 and first<=56319 then
   local second=string.byte(text,i+1)
   if second and second>=56320 and second<=57343 then count=2 end
  end
  local char=string.sub(text,i,i+count-1);i=i+count;return char
 end
end
function P:px(n) return math.floor(n*self.scale+.5) end
function P:measure(text,font) return getTextManager():MeasureStringX(font or self.fontS,tostring(text))*self.textZoom end
-- Retain the existing native font tier; trim text by only 10% while geometry
-- shrinks 20%, so Chinese remains readable instead of dropping a font tier.
function P:write(ui,text,x,y,color,font,align)
 font=font or self.fontS;color=color or WHITE;text=tostring(text or "")
 local width=self:measure(text,font)
 if align=="center" then x=x-width/2 elseif align=="right" then x=x-width end
 if ui.javaObject then
  ui.javaObject:DrawText(font,text,math.floor(x+.5),math.floor(y+.5),self.textZoom,color[1],color[2],color[3],1)
 else ui:drawText(text,x,y,color[1],color[2],color[3],1,font) end
end
function P:text(text,x,y,color,font,maxWidth)
 text=tostring(text or "");font=font or self.fontS;color=color or WHITE
 if maxWidth and self:measure(text,font)>self:px(maxWidth) then
  local cut=""
  for c in chars(text) do
   if self:measure(cut..c.."...",font)>self:px(maxWidth) then break end
   cut=cut..c
  end
  text=cut.."..."
 end
 self:write(self,text,self:px(x),self:px(y),color,font)
end
function P:wrap(text,x,y,w,color,maxLines)
 local line,lines="",{}
 for c in chars(text) do
  if c=="\n" then lines[#lines+1]=line;line=""
  elseif self:measure(line..c)>self:px(w) and line~="" then lines[#lines+1]=line;line=c
  else line=line..c end
 end
 if line~="" then lines[#lines+1]=line end
 for i=1,math.min(#lines,maxLines or #lines) do
  local value=lines[i]
  if maxLines and i==maxLines and #lines>maxLines then value=value.."..." end
  self:text(value,x,y+(i-1)*(self.hS/self.scale+3),color,self.fontS,w)
 end
end
function P:rect(x,y,w,h,c,a) self:drawRect(self:px(x),self:px(y),self:px(w),self:px(h),a or 1,c[1],c[2],c[3]) end
function P:box(x,y,w,h,active)
 self:rect(x,y,w,h,active and {.13,.115,.075} or {.064,.070,.071})
 local c=active and GOLD or {.22,.235,.225}
 self:drawRectBorder(self:px(x),self:px(y),self:px(w),self:px(h),1,c[1],c[2],c[3])
end
function P:image(path,x,y,w,h,alpha)
 local t=tex(path)
 if t then self:drawTextureScaledAspect(t,self:px(x),self:px(y),self:px(w),self:px(h),alpha or 1,1,1,1) end
end
function P:style(b,primary)
 K.styleButton(b,primary and GOLD or {.40,.42,.39})
 b.backgroundColorMouseOver={r=.43,g=.34,b=.13,a=1}
 b.textColor=primary and {r=1,g=.94,b=.72,a=1} or {r=.89,g=.90,b=.85,a=1}
end
function P:button(x,y,w,h,title,fn,primary,guard)
 local b=ISButton:new(self:px(x),self:px(y),self:px(w),self:px(h),title,self,fn)
 b:initialise();b:instantiate();b.font=self.fontS;self:style(b,primary)
 b.render=function(row)
  local enabled=row.enable~=false
  local c=enabled and (primary and {1,.94,.72} or WHITE) or MUTED
  local height=getTextManager():getFontHeight(row.font)*self.textZoom
  self:write(row,row.title,row.width/2,(row.height-height)/2,c,row.font,"center")
 end
 b.mcGuard=guard;self:addChild(b)
 if guard then self.buttons[#self.buttons+1]=b end
 return b
end
function P:action(x,y,w,h,title,cmd,args,guard)
 return self:button(x,y,w,h,title,function(target)
  request(cmd,type(args)=="function" and args(target) or args)
 end,true,guard)
end
function P:new(context,data)
 local sw,sh=getCore():getScreenWidth(),getCore():getScreenHeight()
 local previousScale=math.min(K.uiScale(),(sw-24)/880,(sh-24)/650)
 local scale=previousScale*.8
 local o=ISPanel.new(self,math.floor((sw-880*scale)/2),math.floor((sh-650*scale)/2),math.floor(880*scale),math.floor(650*scale))
 o.scale=scale;o.context=context;o.section=data.section;o.moveWithMouse=true
 o.buttons={};o.giftPage=1;o.direction="in";o.blankCardID=blankCard()
 o.fontS,o.fontM,o.fontL=K.fontsFor(previousScale)
 o.textZoom=.9
 o.hS=getTextManager():getFontHeight(o.fontS)*o.textZoom
 o.backgroundColor={r=.037,g=.043,b=.044,a=.99};o.borderColor={r=GOLD[1],g=GOLD[2],b=GOLD[3],a=1}
 o.renewAt=getTimestampMs()+90000
 return o
end
function P:amountValue()
 local text=self.amount and self.amount:getText() or ""
 if not text:match("^%d+$") then return nil end
 local n=tonumber(text)
 if not n or n<1 or n~=math.floor(n) or n>(C.Config.maxTransaction or 1000000) then return nil end
 return n
end
function P:exchangeLimit()
 local s=U.state
 return math.max(0,math.floor(math.min(self.direction=="in" and (s.marketCoins or 0) or (s.redeemable or 0),C.Config.maxTransaction or 1000000,
  (C.Config.maxBalance or 2000000000)-(self.direction=="in" and (s.total or 0) or (s.marketCoins or 0)))))
end
function P:exchange()
 local n=self:amountValue()
 if not n then notify(false,L("InvalidAmount",num(C.Config.maxTransaction)));return end
 request("exchange",{amount=n,direction=self.direction})
end
function P:chooseDirection(direction)
 self.direction=direction
 self:style(self.inButton,direction=="in");self:style(self.outButton,direction=="out")
 self.confirmButton:setTitle(L(direction=="in" and "ConfirmIn" or "ConfirmOut"))
end
function P:buildGifts()
 local gifts=U.state.gifts or {}
 self.giftPage=math.max(1,math.min(self.giftPage,math.max(1,math.ceil(#gifts/4))))
 local found=false
 for _,g in ipairs(gifts) do if g.sku==self.selectedSKU then found=true end end
 if not found then self.selectedSKU=gifts[1] and gifts[1].sku or nil end
 for i,b in ipairs(self.giftRows or {}) do
  local g=gifts[(self.giftPage-1)*4+i]
  b.mcGift=g;b:setVisible(g~=nil);b.tooltip=g and (tostring(g.label or g.sku).." / "..num(g.price)..L("ChipUnit")) or nil
  self:style(b,g and g.sku==self.selectedSKU)
 end
 if self.previous then self.previous:setEnable(self.giftPage>1);self.next:setEnable(self.giftPage*4<#gifts) end
end
function P:selectedGift()
 for _,g in ipairs(U.state.gifts or {}) do if g.sku==self.selectedSKU then return g end end
end
function P:refreshFromState()
 self.blankCardID=blankCard()
 if self.section=="gifts" then self:buildGifts() end
end
-- Geometry matches the Activity Center's square frame and chevron/close art.
-- Only casino colors are used; there is no dependency on the activity mod.
function P:headerButton(x,kind,action,tooltip)
 local b=self:button(x,10.5,25,25,"",action,false)
 b.mcHeaderKind=kind;b.tooltip=tooltip
 b:setDisplayBackground(false)
 b.prerender=function(row)
  if row.updateTooltip then row:updateTooltip() end
  local hovered=row.mouseOver==true and row:isMouseOver()
  local ink=hovered and GOLD or WHITE
  local border=hovered and GOLD or {.40,.42,.39}
  row:drawRect(0,0,row.width,row.height,1,.065,.059,.048)
  if hovered then row:drawRect(0,0,row.width,row.height,.16,GOLD[1],GOLD[2],GOLD[3]) end
  row:drawRectBorder(0,0,row.width,row.height,.85,border[1],border[2],border[3])
  if kind=="close" then
   local icon=tex("media/textures/MewrenCasino/UI_Close.png")
   local size=self:px(18.75)
   if icon then row:drawTextureScaled(icon,(row.width-size)/2,(row.height-size)/2,size,size,1,ink[1],ink[2],ink[3]) end
  else
   local cx,cy=math.floor(row.width/2),math.floor(row.height/2)
   local half=math.max(4,math.floor(row.width*.2))
   for y=-half,half do row:drawRect(cx-3+math.abs(y),cy+y,2,1,1,ink[1],ink[2],ink[3]) end
  end
 end
 b.render=function()end
 return b
end
function P:initialise()
 ISPanel.initialise(self)
 self.backButton=self:headerButton(20,"back",self.BackToNPC,L("BackTip"))
 self.closeButton=self:headerButton(835,"close",self.Close,L("Close"))
 if self.section=="chips" then
  self.inButton=self:button(38,232,190,38,L("IntoChips"),function(t)t:chooseDirection("in")end,true)
  self.outButton=self:button(238,232,190,38,L("IntoCoins"),function(t)t:chooseDirection("out")end,false)
  self.amount=ISTextEntryBox:new("100",self:px(38),self:px(316),self:px(390),self:px(48))
  self.amount:initialise();self.amount:instantiate();self.amount:setOnlyNumbers(true);self.amount.font=self.fontM
  self.amount.backgroundColor={r=.025,g=.03,b=.03,a=1};self.amount.borderColor={r=.54,g=.46,b=.27,a=1};self:addChild(self.amount)
  for i,n in ipairs({100,1000,10000}) do
   self:button(38+(i-1)*98,378,90,34,num(n),function(t)t.amount:setText(tostring(n))end,false)
  end
  self:button(332,378,96,34,L("Maximum"),function(t)t.amount:setText(string.format("%.0f",t:exchangeLimit()))end,false)
  self.confirmButton=self:button(488,468,354,44,L("ConfirmIn"),function(t)t:exchange()end,true,"exchange")
 elseif self.section=="gifts" then
  self.giftRows={}
  for i=1,4 do
   local b=self:button(20,232+(i-1)*64,392,58,"",function(t,row)t.selectedSKU=row.mcGift.sku;t:buildGifts()end,false)
   self.giftRows[i]=b
  end
  self.previous=self:button(20,504,84,32,L("Previous"),function(t)t.giftPage=t.giftPage-1;t:buildGifts()end,false)
  self.next=self:button(328,504,84,32,L("Next"),function(t)t.giftPage=t.giftPage+1;t:buildGifts()end,false)
  self.giftBuy=self:action(470,480,372,44,L("RedeemGift"),"gift",function(t)local g=t:selectedGift();return {sku=g and g.sku}end,"gift")
  self:buildGifts()
 elseif self.section=="membership" then
  self.buyButton=self:action(470,388,372,44,L("BuyCard"),"buyCard",nil,"buy")
  self:action(470,446,178,36,L("BindCard"),"bindCard",function(t)return {itemId=t.blankCardID}end,"bind")
  self:button(660,446,182,36,L("ViewCard"),function(t)
   U.openMembership();t.cardDetail=K.rwWindow
  end,false,"inspect")
  self.reissueButton=self:action(470,496,372,44,L("ReissueCard",num(C.Config.reissuePrice)),"reissueCard",nil,"reissue")
 else
  self.ticketRows={}
  for i,kind in ipairs(TICKETS) do
   local b=self:action(32+(i-1)*214,402,196,38,L("RedeemTicket"),"ticket",{kind=kind},"ticket")
   b.mcKind=kind;self.ticketRows[i]=b
  end
  self:action(38,538,194,32,L("CashWinners"),"cashTickets",nil,"card")
  self:action(470,538,194,32,L("TradeLosers"),"tradeLosers",nil,"card")
 end
end
function P:stat(x,w,label,value,unit)
 self:box(x,108,w,76)
 self:text(label,x+14,118,MUTED)
 self:text(value,x+14,143,GOLD,self.fontM,w-28)
 if unit then self:write(self,unit,self:px(x+w-14),self:px(150),MUTED,self.fontS,"right") end
end
function P:rule(text,x,y,w) self:wrap(text,x,y,w,MUTED,2) end
function P:renderChips(s)
 self:stat(20,272,L("Coins"),s.marketReady and num(s.marketCoins) or "--")
 self:stat(304,272,L("Redeemable"),num(s.redeemable))
 self:stat(588,272,L("Bonus"),num(s.reward))
 self:box(20,202,426,358);self:box(464,202,396,358)
 self:text(L("ExchangeDirection"),38,206,MUTED)
 self:text(L("Amount"),38,284,WHITE,self.fontM)
 self:rule(L("ExchangeLimit",num(self:exchangeLimit())),38,428,390)
 self:text(L("Preview"),488,222,GOLD,self.fontM)
 self:text(L("Rate"),488,262,MUTED)
 local n=self:amountValue();local value=n and num(n) or "--"
 local source=self.direction=="in" and L("Coins") or L("Redeemable")
 local dest=self.direction=="in" and L("Redeemable") or L("Coins")
 self:text(L("Pay"),488,308,MUTED);self:text(value.." "..source,488,336,WHITE,self.fontM,352)
 self:rect(488,376,354,1,{.24,.24,.20})
 self:text(L("Receive"),488,390,MUTED);self:text(value.." "..dest,488,418,GOLD,self.fontM,352)
 self:rule(L("BonusRule"),488,520,354)
end
function P:giftImage(g)
 local key=tostring(g.item or g.sku)
 if giftIcons[key]==nil then
  local ok,value=pcall(function()local item=g.item and instanceItem(g.item);return item and item:getTex()end)
  giftIcons[key]=(ok and value) or false
 end
 local icon=giftIcons[key]
 if icon then self:drawTextureScaledAspect(icon,self:px(608),self:px(228),self:px(88),self:px(88),1,1,1,1)
 else
  -- A neutral gift-box fallback, never a currency plaque or a different product.
  self:rect(616,252,72,58,{.18,.15,.08});self:rect(610,244,84,14,{.40,.32,.13})
  self:rect(646,244,12,66,GOLD);self:rect(626,228,24,12,{.40,.32,.13})
  self:rect(654,228,24,12,{.40,.32,.13})
 end
end
function P:renderGifts(s)
 self:stat(20,272,L("Redeemable"),num(s.redeemable))
 self:stat(304,272,L("Bonus"),num(s.reward))
 self:stat(588,272,L("GiftCount"),num(#(s.gifts or {})))
 self:text(L("ChooseGift"),20,202,WHITE,self.fontM)
 self:box(446,202,414,358)
 local count=#(s.gifts or {})
 if count==0 then self:rule(U.ready and L("EmptyGifts") or L("Loading"),38,278,340) end
 self:write(self,L("Page",self.giftPage,math.max(1,math.ceil(count/4))),self:px(216),self:px(509),MUTED,self.fontS,"center")
 local g=self:selectedGift()
 if not g then self:rule(L("ChooseGift"),470,270,372);return end
 self:giftImage(g)
 self:text(g.label or g.sku,470,328,WHITE,self.fontL,372)
 self:text(L("OneItem"),470,370,MUTED)
 self:text(L("Price",num(g.price)),470,404,GOLD,self.fontM,372)
 local remainder=(s.redeemable or 0)-(g.price or 0)
 self:rule(L(remainder>=0 and "GiftAfter" or "GiftShort",num(math.abs(remainder))),470,444,372)
 self:rule(L("GiftRule"),470,532,372)
end
function P:renderMembership(s)
 local tier=C.tier(s.growth or 0)
 self:stat(20,272,L("Status"),s.member and C.localize(tier.name) or L("NotMember"))
 self:stat(304,272,L("Growth"),num(s.growth))
 self:stat(588,272,L("Points"),num(s.points))
 self:box(20,202,426,358);self:box(452,202,408,358)
 -- Reuse the same painter as the original member-card inspection window.
 -- The original card already contains its black information field.
 MemberCard.draw(self,self:px(38),self:px(220),self:px(390),self:px(246),{
  tierLabel=s.member and C.localize(tier.name) or L("ClubCard"),tier=s.tier,
  points=s.points,owner=getPlayer():getUsername(),
 },self.fontS,self.fontM,self.fontL)
 self:text(s.hasCard and L("CardPresent") or (s.member and L("CardMissing") or L(s.identityMode=="character" and "CardAutoBindCharacter" or "CardAutoBind")),38,474,s.hasCard and GREEN or GOLD,self.fontS,390)
 if s.member and s.nextTier then
  local progress=math.max(0,math.min(1,((s.growth or 0)-tier.at)/math.max(1,s.nextTier.at-tier.at)))
  self:rect(38,514,390,6,{.17,.18,.17});self:rect(38,514,390*progress,6,GOLD)
  self:text(L("NextTier",C.localize(s.nextTier.name),num(math.max(0,s.nextTier.at-(s.growth or 0)))),38,530,MUTED,self.fontS,390)
 else self:text(s.member and L("TopTier") or L("StartGrowth"),38,524,MUTED,self.fontS,390) end
 self:text(L("MemberBenefits"),470,218,GOLD,self.fontM)
 self:rule(L("EarnPoints",num(s.pointsPer or C.Config.pointsPer)),470,258,372)
 self:rule(L("MemberLosers",num(s.losersNeed or tier.second)),470,306,372)
 self:text(L("CardCost",num(s.cardPrice or C.Config.cardPrice)),470,350,WHITE,self.fontM,372)
 self.buyButton:setTitle(L(s.member and "AlreadyMember" or "BuyCard"))
 self:rule(L("BindHelp"),470,545,372)
end
function P:renderTickets(s)
 self:stat(20,272,L("Points"),num(s.points))
 self:stat(304,272,L("Bonus"),num(s.reward))
 self:stat(588,272,L("Card"),s.hasCard and L("CardPresent") or L("CardRequired"))
 self:text(L("SelectTicket"),20,202,WHITE,self.fontM)
 for i,kind in ipairs(TICKETS) do
  local x=20+(i-1)*214;local prices=s.ticketPrices or C.Config.ticketPrices
  self:box(x,232,208,222)
  self:image("media/textures/KnoxGamble/Tickets/"..kind..".png",x+16,244,176,100)
  self:text(getText("IGUI_MewrenCasino_UI_"..string.format("%03d",12+i)),x+12,348,WHITE,self.fontM,184)
  self:text(L("PointPrice",num(prices[kind])),x+12,376,GOLD,self.fontS,184)
 end
 self:box(20,470,426,108);self:box(452,470,408,108)
 self:text(L("WinnerTitle"),38,480,GOLD,self.fontM)
 self:text(L("WinnerHint"),38,508,MUTED,self.fontS,390)
 self:text(L("LoserTitle"),470,480,GOLD,self.fontM)
 self:text(L("LoserHint",s.losersNeed or 10),470,508,MUTED,self.fontS,372)
end
function P:disabledReason(b)
 local s=U.state;local guard=b.mcGuard
 if not self.context or not self.context.valid then return L("Expired") end
 if U.inflight then return L("Processing") end
 if not U.ready then return L("Loading") end
 if guard=="exchange" then
  if not s.marketReady then return L("MarketOffline") end
  local n=self:amountValue()
  if not n then return L("InvalidAmount",num(C.Config.maxTransaction)) end
  if n>self:exchangeLimit() then return L("OverLimit") end
 elseif guard=="buy" then
  if s.member then return L("AlreadyMember") end
  if not s.marketReady then return L("MarketOffline") end
  if (s.marketCoins or 0)<(s.cardPrice or C.Config.cardPrice) then return L("CoinsLow") end
 elseif guard=="reissue" then
  if not s.member then return L("NotMember") end
  if not s.marketReady then return L("MarketOffline") end
  if (s.marketCoins or 0)<(s.reissuePrice or C.Config.reissuePrice) then return L("CoinsLow") end
 elseif guard=="bind" then
  if not self.blankCardID then return L("NoBlankCard") end
 elseif guard=="inspect" then
  if not s.member then return L("NotMember") end
 elseif guard=="card" or guard=="ticket" then
  if not s.hasCard then return L("CardRequired") end
  if guard=="ticket" then
   local price=(s.ticketPrices or C.Config.ticketPrices)[b.mcKind]
   if type(price)~="number" or (s.points or 0)<price then return L("PointsLow") end
  end
 elseif guard=="gift" then
  local g=self:selectedGift()
  if not g then return L("ChooseGift") end
  if type(g.price)~="number" or (s.redeemable or 0)<g.price then return L("ChipsLow") end
 end
end
function P:footer()
 local message=U.message;local color=U.messageOK and GREEN or RED
 if not message or message=="" then
  color=MUTED
  if U.inflight then message=L("Processing")
  elseif not U.ready then message=L("Loading")
  elseif (self.section=="chips" or (self.section=="membership" and not U.state.member)) and not U.state.marketReady then message=L("MarketOffline");color=RED
  elseif self.section=="tickets" and not U.state.hasCard then message=L("CardRequired");color=GOLD
  elseif self.confirmButton then message=self:disabledReason(self.confirmButton) or L("Ready");color=message==L("Ready") and MUTED or GOLD
  elseif self.giftBuy then message=self:disabledReason(self.giftBuy) or L("Ready")
  else message=L("Ready") end
 end
 self:rect(20,584,840,1,{.24,.225,.17})
 self:wrap(message,26,598,828,color,2)
end
function P:prerender()
 ISPanel.prerender(self)
 local s=U.state
 self:rect(1,1,878,46,{.105,.068,.056});self:rect(20,46,840,1,GOLD,.6)
 self:text(getText(KEYS[self.section] or KEYS.chips),80,10,GOLD,self.fontM,680)
 self:text(L("Brand"),20,64,MUTED,self.fontS,840)
 if self.section=="chips" then self:renderChips(s)
 elseif self.section=="gifts" then self:renderGifts(s)
 elseif self.section=="membership" then self:renderMembership(s)
 else self:renderTickets(s) end
 for _,b in ipairs(self.buttons) do
  local reason=self:disabledReason(b);b:setEnable(reason==nil);b.tooltip=reason
 end
 self:footer()
end
-- UIElement draws: parent prerender -> child controls -> parent render.
-- Keep opaque surfaces in prerender so they can never cover child controls.
function P:render() end
-- Gift rows draw their labels in their own render pass, above the button background.
local baseInit=P.initialise
function P:initialise()
 baseInit(self)
 for _,b in ipairs(self.giftRows or {}) do
  local baseRender=b.render
  b.render=function(row)
   baseRender(row)
   local g=row.mcGift;if not g then return end
   local name=tostring(g.label or g.sku)
   local max=self:px(354);local out=""
   for c in chars(name) do if self:measure(out..c.."...",self.fontM)>max then out=out.."...";break end;out=out..c end
   self:write(row,out,self:px(16),self:px(6),WHITE,self.fontM)
   self:write(row,L("Price",num(g.price)),self:px(16),self:px(33),GOLD,self.fontS)
   if g.sku==self.selectedSKU then row:drawRect(0,self:px(8),self:px(3),row.height-self:px(16),1,GOLD[1],GOLD[2],GOLD[3]) end
  end
 end
end
return P
end
