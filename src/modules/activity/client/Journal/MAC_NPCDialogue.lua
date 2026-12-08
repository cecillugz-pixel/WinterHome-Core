if isServer() then return end
local N=require "MewrenBandit/API"
local U=require "MewrenIntegrated/NPC/UI"
local P=require "MewrenBandit/Presentation"
local I={panels={},revision="0.9.49"};N.InteractionUI=I
local messages={submitted="StoryMessageSubmitted",no_items="StoryMessageNoItems",goal_ready="StoryMessageGoalReady",invalid_task="StoryMessageInvalidTask",invalid_action="StoryMessageInvalidAction",area="StoryMessageArea",review_required="StoryMessageReviewRequired",storage_error="StoryMessageStorageError",busy="StoryMessageBusy",mainline_empty="StoryMessageMainlineEmpty",consumer_failed="StoryMessageConsumerFailed",consumer_busy="StoryMessageBusy",steam_pending="StoryMessageSteamPending",steam_bridge_missing="StoryMessageSteamBridgeMissing",stale_dialogue="StoryMessageStaleDialogue",too_far="StoryMessageTooFar",flag_limit="StoryMessageFlagLimit",service_error="StoryMessageServiceError"}
function I.Message(code)
 local key=messages[code]
 return N.Localize(key and U.Text(key) or tostring(code or ""))
end

local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
local Shared=require "MewrenActivity/MAC_UITheme"
local C=Style.colors
local Gold={r=.88,g=.70,b=.36,a=1}
local Panel=ISPanel:derive("MewrenNPCDialoguePanel")
function Panel:new(player,num,data)
 local sw,sh=getPlayerScreenWidth(num),getPlayerScreenHeight(num)
 local w=math.min(1280,math.max(220,sw-24))
 local o=ISPanel.new(self,0,0,w,math.min(580,sh-32))
 o.player=player;o.playerNum=num;o.selectedID=data.id;o.data=data
 o.moveWithMouse=true;o.wantKeyEvents=true;o.margin=12;o.columnsGap=12;o.headerH=58;o.contentTop=70
 o.background=false;o.scale=1;o.chromeKind="notice"
 o.shellMetrics={HeaderBottom=o.headerH}
 o.borderColor={r=0,g=0,b=0,a=0};o.status=""
 return o
end
function Panel:Layout(rows)
 local sw,sh=getPlayerScreenWidth(self.playerNum),getPlayerScreenHeight(self.playerNum)
 local maxH=math.max(1,sh-32)
 local available=self.width-2*self.margin
 local bodyMax=math.max(1,maxH-self.contentTop-self.margin)
 local gap=self.columnsGap
 self.stacked=self.width<720 or bodyMax<140
 local pictureW=math.floor((available-gap)*.57)
 local pictureH=math.min(math.floor(pictureW/P.aspect),bodyMax)
 if self.stacked then
  pictureH=math.min(math.floor(available/P.aspect),math.floor(bodyMax*.42))
 end
 self.portraitH=math.max(1,pictureH);self.portraitW=math.floor(self.portraitH*P.aspect)
 self.portraitX=self.stacked and math.floor((self.width-self.portraitW)/2) or self.margin
 self.textX=self.stacked and self.margin or self.margin+self.portraitW+gap
 self.textY=self.stacked and self.contentTop+self.portraitH+gap or self.contentTop
 self.textW=self.width-self.margin-self.textX
 local rightH=self.stacked and math.max(1,bodyMax-self.portraitH-gap) or self.portraitH
 self.bodyFont=self.width>=720 and UIFont.Medium or UIFont.Small
 self.actionFont=self.bodyFont
 local tm=getTextManager();local fh=tm:getFontHeight(self.actionFont)
 local maxLines=1
 for _,a in ipairs(rows) do
  a.lines=U.Wrap(N.Localize(a.label),math.max(24,self.textW-46),self.actionFont)
  maxLines=math.max(maxLines,#a.lines)
 end
 self.rowH=math.max(44,maxLines*fh+18)
 local actionH=0
 if #rows>0 then
  local minText=math.min(math.floor(rightH*.55),math.max(80,math.floor(rightH*.36)))
  actionH=math.min(#rows*self.rowH,math.max(1,rightH-minText-gap))
 end
 self.textH=math.max(1,rightH-actionH-(actionH>0 and gap or 0))
 self.speakerH=math.min(math.max(1,self.textH-1),tm:getFontHeight(self.bodyFont)+20)
 local h=math.min(maxH,self.textY+rightH+self.margin)
 self:setHeight(h)
 local left,top=getPlayerScreenLeft(self.playerNum),getPlayerScreenTop(self.playerNum)
 if not self.laidOut then
  self:setX(left+math.floor((sw-self.width)/2));self:setY(top+math.floor((sh-h)/2));self.laidOut=true
 else
  self:setX(math.max(left,math.min(self.x,left+sw-self.width)))
  self:setY(math.max(top,math.min(self.y,top+sh-h)))
 end
 self.text:setX(self.textX+8);self.text:setY(self.textY+self.speakerH)
 self.text:setWidth(math.max(1,self.textW-16));self.text.itemheight=tm:getFontHeight(self.bodyFont)+8
 self.actions:setX(self.textX);self.actions:setY(self.textY+self.textH+gap)
 self.actions:setWidth(self.textW);self.actions:setHeight(actionH)
 self.actions.itemheight=self.rowH;self.actions:setVisible(#rows>0)
 self.statusLayoutKey=nil;self:LayoutStatus()
end
function Panel:LayoutStatus()
 local info=self.status or ""
 if self.statusLayoutKey==info then return end
 self.statusLayoutKey=info
 self.statusLines={}
 local fh=getTextManager():getFontHeight(UIFont.Small)
 local available=math.max(1,self.textH-self.speakerH-6)
 if info~="" then
  local lines=U.Wrap(info,math.max(24,self.textW-24),UIFont.Small)
  local count=math.min(2,#lines,math.max(0,math.floor((available-4)/fh)))
  for i=1,count do self.statusLines[i]=lines[i] end
 end
 local statusH=#self.statusLines>0 and (#self.statusLines*fh+6) or 0
 self.statusY=self.textY+self.textH-statusH
 self.text:setHeight(math.max(1,available-statusH))
end
function Panel:createChildren()
 ISPanel.createChildren(self)
 self.text=U.List(self,0,self.contentTop,100,100)
 self.text.background=false;self.text.borderColor={r=0,g=0,b=0,a=0}
 self.text.itemheight=getTextManager():getFontHeight(UIFont.Small)+6
 self.text.doDrawItem=function(list,y,item)
  list:drawText(item.item.value,4,y+3,C.Text.r,C.Text.g,C.Text.b,1,self.bodyFont)
  return y+list.itemheight
 end
 self.actions=U.List(self,self.margin,200,self.width-self.margin*2,100)
 self.actions.background=false;self.actions.borderColor={r=0,g=0,b=0,a=0};self.actions.owner=self
 self.actions:setOnMouseDownFunction(self,self.OnAction)
 self.actions.doDrawItem=function(list,y,item)
  local a=item.item;local owner=list.owner
  local ready=a.ready and not owner.busy
  local hover=ready and list:isMouseOver() and list.mouseoverselected==item.index
  local gutter=#list.items*list.itemheight>list.height and (list.vscroll and list.vscroll:getWidth() or 13) or 0
  local left=2;local width=list.width-left*2-gutter;local height=list.itemheight-6
  -- Armory action-button palette: native fills and a one-pixel frame.
  -- A 99x40 control texture stretched to this width distorts its corners.
  if not ready then
   list:drawRect(left,y+3,width,height,1,.13,.14,.14)
   list:drawRectBorder(left,y+3,width,height,.8,.36,.35,.31)
  elseif hover then
   list:drawRect(left,y+3,width,height,1,.27,.23,.16)
   list:drawRectBorder(left,y+3,width,height,1,Gold.r,Gold.g,Gold.b)
  else
   list:drawRect(left,y+3,width,height,1,.16,.17,.17)
   list:drawRectBorder(left,y+3,width,height,.9,.57,.49,.35)
  end
  local c=not ready and C.TextWeak or (hover and Gold or C.Text)
  local lines=a.lines or {N.Localize(a.label)};local fh=getTextManager():getFontHeight(owner.actionFont)
  local top=y+3+math.floor((height-#lines*fh)/2)
  for i,line in ipairs(lines) do list:drawTextCentre(line,left+width/2,top+(i-1)*fh,c.r,c.g,c.b,1,owner.actionFont) end
  return y+list.itemheight
 end
 self.closeButton=ISButton:new(self.width-50,9,40,40,"",self,self.Close)
 self.closeButton:initialise();self.closeButton:instantiate();self.closeButton:setDisplayBackground(false)
 self.closeButton.prerender=function(b)if b.updateTooltip then b:updateTooltip()end end
 self.closeButton.render=function()end;self:addChild(self.closeButton)
 self:ApplyData(self.data,true)
end
function Panel:ApplyData(data,initial)
 local old=self.data and self.data.story;local story=data.story
 local same=not initial and old and story and old.session==story.session and old.revision==story.revision
 local acknowledged=story and story.ack~=nil and story.ack==self.pendingRequest
 if initial or acknowledged then self.busy=false;self.pendingUntil=nil;self.pendingRequest=nil;self.status="" end
 -- A late acknowledgement can unlock its own request, but never roll back a newer push.
 if old and story and old.session==story.session and story.revision<old.revision then return end
 self.data=data
 if acknowledged and messages[story.message] and story.message~="submitted" and story.message~="goal_ready" then self.status=I.Message(story.message) end
 if same then return end
 local rows={}
 if story then
  for _,o in ipairs(story.options or {}) do rows[#rows+1]={kind="choice",id=o.id,label=o.label,ready=o.ready,reason=o.reason} end
  if story.canContinue then rows[#rows+1]={kind="continue",label=story.page<story.pages and U.Text("StoryContinueReading") or U.Text("StoryContinue"),ready=true} end
 end
 for _,a in ipairs(data.actions or {}) do rows[#rows+1]={kind="service",id=a.id,label=a.label,ready=a.ready,reason=U.Text("StoryServiceUnavailable")} end
 self:Layout(rows)
 local content=N.Localize(data.dialogue or P.DefaultText())
 local key=content.."\n"..self.textW..":"..tostring(self.bodyFont)
 if key~=self.lastText or initial then
  self.text:clear()
  for _,line in ipairs(U.Wrap(content,math.max(24,self.text.width-34),self.bodyFont)) do self.text:addItem("",{value=line}) end
  self.text:setYScroll(0);self.lastText=key
 end
 self.actions:clear();for _,a in ipairs(rows) do self.actions:addItem("",a) end
 self.actions:setYScroll(0)
end
function Panel:SendStory(operation,option)
 if self.busy then return end
 local story=self.data.story;if not story then return end
 self.busy=true;self.status=""
 self.actionSerial=(self.actionSerial or 0)+1;self.pendingRequest=self.actionSerial
 self.pendingUntil=getTimestampMs()+5000
 N.Client.Send(self.player,"story",{id=self.selectedID,lease=self.data.lease,session=story.session,revision=story.revision,operation=operation,option=option,request=self.pendingRequest})
end
function Panel:Refresh(nearby)
 local found
 for _,e in ipairs(nearby)do if e.id==self.selectedID and e.lease==self.data.lease then found=true end end
 if not found then self:Close() end
end
function Panel:OnAction(action)
 if not action or self.busy then return end
 if not action.ready then self.status=I.Message(action.reason or U.Text("StoryChoiceUnavailable"));return end
 local found
 for _,e in ipairs(N.Client.Nearby(self.player)) do if e.id==self.selectedID and e.lease==self.data.lease then found=e end end
 if not found then self:Close();return end
 if action.kind=="end" then self:Close();return end
 if action.kind=="choice" then self:SendStory("choose",action.id);return end
 if action.kind=="continue" then self:SendStory(action.kind);return end
 if action.kind=="service" then
  for _,a in ipairs(found.actions) do if a.id==action.id and a.ready then
   self:Close(true);N.Client.RequestOpen(self.player,self.selectedID,a.id,true);return
  end end
 end
end
function Panel:onKeyRelease(key)if key==Keyboard.KEY_ESCAPE then self:Close()end end
function Panel:Close(keepInteraction)
 N.Client.dialogueRequest=nil
 if self.data.story then
  local story=self.data.story;self.data.story=nil
  N.Client.Send(self.player,"story",{id=self.selectedID,lease=self.data.lease,session=story.session,revision=story.revision,operation="end"})
 end
 self:setVisible(false);self:removeFromUIManager()
 if I.panels[self.playerNum]==self then I.panels[self.playerNum]=nil end
 if keepInteraction==true then
  if N.Client.interactionWindow==self then N.Client.interactionWindow=nil end
 else N.Client.FinishInteraction(self)end
end
function Panel:prerender()
 -- NPC-only clean shell; retain the original mountain header and close glyph.
 self:drawRect(0,0,self.width,self.height,1,.075,.085,.087)
 Style.header(self,1,self.shellMetrics,"notice")
 self:drawRect(0,self.headerH,self.width,1,.9,.42,.40,.32)
 self:drawRectBorder(0,0,self.width,self.height,.9,.42,.40,.32)
 self:drawRect(self.textX,self.textY,self.textW,self.textH,1,.095,.105,.105)
 self:drawRectBorder(self.textX,self.textY,self.textW,self.textH,.8,.42,.40,.32)
 self:drawRect(self.textX+10,self.textY+self.speakerH-5,self.textW-20,1,.55,.42,.40,.32)
 if getTimestampMs()>=(self.nextCheck or 0)then
  self.nextCheck=getTimestampMs()+450;self:Refresh(N.Client.Nearby(self.player))
 end
 local now=getTimestampMs()
 if self.pendingUntil and now>=self.pendingUntil then
  self.busy=false;self.pendingUntil=nil;self.pendingRequest=nil;self.status=U.Text("StoryResponseTimeout")
 end
 self:LayoutStatus()
end
function Panel:render()
 ISPanel.render(self)
 local tm=getTextManager();local font=self.bodyFont
 local name=N.Localize(self.data.name or "")
 self:drawRect(16,16,4,self.headerH-32,1,Gold.r,Gold.g,Gold.b)
 self:drawText(U.Text("StoryWindowTitle"),28,math.floor((self.headerH-tm:getFontHeight(UIFont.Medium))/2),C.Text.r,C.Text.g,C.Text.b,1,UIFont.Medium)
 local close=self.closeButton;local hover=close.mouseOver==true and close:isMouseOver()
 Shared.DrawTexture(self,"UI_Close",close.x+9,close.y+9,22,22,hover and 1 or .8,hover and Gold or C.TextMuted)
 local preset=P.Get(self.data.portrait) or P.Get(P.default)
 local image=preset and getTexture(preset.texture)
 local x,y,w,h=self.portraitX,self.contentTop,self.portraitW,self.portraitH
 if image then self:drawTextureScaled(image,x,y,w,h,1,1,1,1) end
 self:drawRectBorder(x,y,w,h,.9,.42,.40,.32)
 local band=math.min(h,math.max(28,tm:getFontHeight(font)+20))
 Style.fade(self,x+1,y+h-band,w-2,band-1,{r=.035,g=.04,b=.04},.02,.94,false)
 if h>=30 then
  local ny=y+h-tm:getFontHeight(font)-10
  self:drawRect(x+12,ny,3,tm:getFontHeight(font),1,Gold.r,Gold.g,Gold.b)
  self:drawText(U.Clip(name,math.max(24,w-36),font),x+24,ny,C.Text.r,C.Text.g,C.Text.b,1,font)
 end
 self:drawText(U.Clip(name,math.max(24,self.textW-24),font),self.textX+12,self.textY+8,Gold.r,Gold.g,Gold.b,1,font)
 local fh=tm:getFontHeight(UIFont.Small)
 for i,line in ipairs(self.statusLines or {}) do
  self:drawText(line,self.textX+12,self.statusY+3+(i-1)*fh,C.TextMuted.r,C.TextMuted.g,C.TextMuted.b,1,UIFont.Small)
 end
end
function I.Show(player,num,data)
 local found
 for _,e in ipairs(N.Client.Nearby(player))do if e.id==data.id and e.lease==data.lease then found=true end end
 if not found then return end
 if I.panels[num] and I.panels[num].selectedID==data.id and I.panels[num].data.lease==data.lease then
  I.panels[num]:ApplyData(data);return I.panels[num]
 end
 if I.panels[num]then I.panels[num]:Close()end
 local panel=Panel:new(player,num,data);panel:initialise();panel:instantiate();panel:addToUIManager();I.panels[num]=panel
 N.Client.interacting=true;N.Client.interactionWindow=panel
 if not I.loggedOpen then
  I.loggedOpen=true
  print("[WinterHomeNPC 0.9.1] Dialogue window opened: MAC_NPCDialogue -> clean NPC shell.")
 end
 return panel
end
function I.Open(player,num,id)N.Client.RequestDialogue(player,id)end
Events.OnGameStart.Add(function()for _,p in pairs(I.panels)do p:Close()end;I.panels={}end)
print("[WinterHomeNPC 0.9.1] Shared dialogue window loaded: MewrenActivity/Journal/MAC_NPCDialogue.")
return I
