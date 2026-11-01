if isServer() then return end
local N=require "MewrenBandit/API"
local U=require "MewrenIntegrated/NPC/UI"
local P=require "MewrenBandit/Presentation"
local I={panels={},revision="0.8.57"};N.InteractionUI=I
local messages={submitted="StoryMessageSubmitted",no_items="StoryMessageNoItems",goal_ready="StoryMessageGoalReady",invalid_task="StoryMessageInvalidTask",invalid_action="StoryMessageInvalidAction",area="StoryMessageArea",review_required="StoryMessageReviewRequired",storage_error="StoryMessageStorageError",busy="StoryMessageBusy",mainline_empty="StoryMessageMainlineEmpty",consumer_failed="StoryMessageConsumerFailed",consumer_busy="StoryMessageBusy",steam_pending="StoryMessageSteamPending",steam_bridge_missing="StoryMessageSteamBridgeMissing",stale_dialogue="StoryMessageStaleDialogue",too_far="StoryMessageTooFar",flag_limit="StoryMessageFlagLimit",service_error="StoryMessageServiceError"}
function I.Message(code)
 local key=messages[code]
 return N.Localize(key and U.Text(key) or tostring(code or ""))
end

local Style=require "MewrenActivity/Mainline/MML_JournalStyle"
local Shared=require "MewrenActivity/MAC_UITheme"
local C=Style.colors
local Panel=ISPanel:derive("MewrenNPCDialoguePanel")
function Panel:new(player,num,data)
 local sw,sh=getPlayerScreenWidth(num),getPlayerScreenHeight(num)
 local w=math.min(1120,math.max(220,sw-24))
 local o=ISPanel.new(self,0,0,w,math.min(580,sh-32))
 o.player=player;o.playerNum=num;o.selectedID=data.id;o.data=data
 o.moveWithMouse=true;o.wantKeyEvents=true;o.margin=28;o.columnsGap=12;o.contentTop=76;o.bottom=64
 o.background=false;o.scale=1;o.chromeKind="notice"
 o.shellMetrics={HeaderBottom=60,TitleX=28,TitleY=18,BylineX=28,BylineY=18,CloseGlyphSize=26}
 o.borderColor={r=0,g=0,b=0,a=0};o.status=""
 return o
end
function Panel:Layout(rowCount)
 local sh=getPlayerScreenHeight(self.playerNum);local maxH=math.max(200,sh-32)
 local available=self.width-2*self.margin
 self.stacked=self.width<640
 local pictureH=math.min(math.floor((available*.43)/P.aspect),math.max(40,math.floor(maxH*.30)))
 if self.stacked then pictureH=math.min(math.floor(available/P.aspect),math.max(40,math.floor(maxH*.18))) end
 self.portraitH=pictureH;self.portraitW=math.floor(pictureH*P.aspect)
 self.textX=self.stacked and self.margin or self.margin+self.portraitW+self.columnsGap
 self.textY=self.stacked and self.contentTop+pictureH+8 or self.contentTop
 self.textW=self.width-self.margin-self.textX
 self.textH=self.stacked and math.max(40,math.floor(maxH*.18)) or pictureH
 local actionY=self.textY+self.textH+12
 local desired=actionY+math.min(7,math.max(0,rowCount))*self.rowH+self.bottom
 local h=math.min(maxH,desired)
 self:setHeight(h)
 local left,top=getPlayerScreenLeft(self.playerNum),getPlayerScreenTop(self.playerNum)
 if not self.laidOut then
  self:setX(left+math.floor((getPlayerScreenWidth(self.playerNum)-self.width)/2));self:setY(top+math.floor((sh-h)/2));self.laidOut=true
 else
  self:setX(math.max(left,math.min(self.x,left+getPlayerScreenWidth(self.playerNum)-self.width)))
  self:setY(math.max(top,math.min(self.y,top+sh-h)))
 end
 self.text:setX(self.textX);self.text:setY(self.textY);self.text:setWidth(self.textW);self.text:setHeight(self.textH)
 self.actions:setY(actionY);self.actions:setHeight(rowCount>0 and math.max(24,h-actionY-self.bottom) or 0)
 self.actions:setVisible(rowCount>0)
end
function Panel:createChildren()
 ISPanel.createChildren(self)
 self.text=U.List(self,0,self.contentTop,100,100)
 self.text.background=false;self.text.borderColor={r=0,g=0,b=0,a=0}
 self.text.itemheight=getTextManager():getFontHeight(UIFont.Small)+6
 self.text.doDrawItem=function(list,y,item)
  local color=item.item.speaker and C.Action or C.Text
  list:drawText(item.item.value,12,y+4,color.r,color.g,color.b,1,UIFont.Small)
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
  local left=2+gutter;local width=list.width-2*left;local height=list.itemheight-6
  Style.quietButton(list,left,y+3,width,height,hover,false)
  local c=not ready and C.TextWeak or C.Text
  local lines=a.lines or {N.Localize(a.label)};local fh=getTextManager():getFontHeight(UIFont.Small)
  local top=y+3+math.floor((height-#lines*fh)/2)
  for i,line in ipairs(lines) do list:drawTextCentre(line,list.width/2,top+(i-1)*fh,c.r,c.g,c.b,c.a,UIFont.Small) end
  return y+list.itemheight
 end
 self.closeButton=ISButton:new(self.width-53,13,40,40,"",self,self.Close)
 self.closeButton:initialise();self.closeButton:instantiate();self.closeButton:setDisplayBackground(false)
 self.closeButton.prerender=function(b)if b.updateTooltip then b:updateTooltip()end end
 self.closeButton.render=function()end;self:addChild(self.closeButton)
 self:ApplyData(self.data,true)
end
function Panel:ApplyData(data,initial)
 local old=self.data and self.data.story;local story=data.story
 local same=not initial and old and story and old.session==story.session and old.revision==story.revision
 self.data=data;self.busy=false;self.pendingUntil=nil;self.polling=false
 self.status=""
 if story and messages[story.message] and story.message~="submitted" and story.message~="goal_ready" then self.status=I.Message(story.message) end
 if same then return end
 local rows={}
 if story then
  for _,o in ipairs(story.options or {}) do rows[#rows+1]={kind="choice",id=o.id,label=o.label,ready=o.ready,reason=o.reason} end
  if story.canContinue then rows[#rows+1]={kind="continue",label=story.page<story.pages and U.Text("StoryContinueReading") or U.Text("StoryContinue"),ready=true} end
 end
 for _,a in ipairs(data.actions or {}) do rows[#rows+1]={kind="service",id=a.id,label=a.label,ready=a.ready,reason=U.Text("StoryServiceUnavailable")} end
 local maxLines=1
 for _,a in ipairs(rows) do a.lines=U.Wrap(N.Localize(a.label),math.max(48,self.actions.width-70));maxLines=math.max(maxLines,#a.lines) end
 self.rowH=math.max(40,maxLines*getTextManager():getFontHeight(UIFont.Small)+18)
 self.actions.itemheight=self.rowH;self:Layout(#rows)
 local content=N.Localize(data.name or "")..":\n"..N.Localize(data.dialogue or P.DefaultText())
 if content~=self.lastText or initial then
  self.text:clear()
  self.text:addItem("",{value=U.Clip(N.Localize(data.name or "")..":",math.max(48,self.textW-36),UIFont.Small),speaker=true})
  for _,line in ipairs(U.Wrap(N.Localize(data.dialogue or P.DefaultText()),math.max(48,self.textW-36))) do self.text:addItem("",{value=line}) end
  self.text:setYScroll(0);self.lastText=content
 end
 self.actions:clear();for _,a in ipairs(rows) do self.actions:addItem("",a) end
 self.actions:setYScroll(0)
end
function Panel:SendStory(operation,option)
 if self.busy then return end
 local story=self.data.story;if not story then return end
 if operation~="refresh" then self.busy=true;self.status="" else self.polling=true end
 self.pendingUntil=getTimestampMs()+5000
 N.Client.Send(self.player,"story",{id=self.selectedID,lease=self.data.lease,session=story.session,revision=story.revision,operation=operation,option=option})
end
function Panel:Refresh(nearby)
 local found
 for _,e in ipairs(nearby)do if e.id==self.selectedID and e.lease==self.data.lease then found=true end end
 if not found then self:Close() end
end
function Panel:OnAction(action)
 if not action or self.busy or self.polling then return end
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
 -- The exact shell used by activity/task/notice windows, with NPC geometry.
 -- The speaker name belongs to the dialogue body; the shell has a generic title.
 Style.shell(self,"","")
 -- Portrait and dialogue surfaces share exactly the same top/bottom bounds.
 local m=self.margin;local t=self.contentTop
 local textX=self.textX;local textW=self.textW;t=self.textY
 self:drawRect(textX,t,textW,self.textH,1,Shared.Colors.Black.r,Shared.Colors.Black.g,Shared.Colors.Black.b)
 self:drawRectBorder(textX,t,textW,self.textH,Shared.Colors.Border.a,Shared.Colors.Border.r,Shared.Colors.Border.g,Shared.Colors.Border.b)
 if getTimestampMs()>=(self.nextCheck or 0)then
  self.nextCheck=getTimestampMs()+450;self:Refresh(N.Client.Nearby(self.player))
 end
 local now=getTimestampMs()
 if self.pendingUntil and now>=self.pendingUntil then
  self.busy=false;self.polling=false;self.pendingUntil=nil;self.status=U.Text("StoryResponseTimeout")
 end
 if self:isVisible() and self.data.story and not self.busy and not self.polling and now>=(self.nextStoryRefresh or 0) then
  self.nextStoryRefresh=now+1500;self:SendStory("refresh")
 end
end
function Panel:render()
 ISPanel.render(self)
 self:drawText(U.Text("StoryWindowTitle"),28,math.floor((60-getTextManager():getFontHeight(UIFont.Medium))/2),C.Text.r,C.Text.g,C.Text.b,1,UIFont.Medium)
 -- Show only actionable failures; normal transport acknowledgements stay invisible.
 local info=self.status or ""
 local lines=U.Wrap(info,self.width-2*self.margin)
 for i=1,math.min(2,#lines) do self:drawText(lines[i],self.margin,self.height-self.bottom+10+(i-1)*getTextManager():getFontHeight(UIFont.Small),C.TextMuted.r,C.TextMuted.g,C.TextMuted.b,1,UIFont.Small) end
 local preset=P.Get(self.data.portrait) or P.Get(P.default)
 local image=preset and getTexture(preset.texture)
 if image then self:drawTextureScaled(image,self.margin,self.contentTop,self.portraitW,self.portraitH,1,1,1,1)end
 self:drawRectBorder(self.margin,self.contentTop,self.portraitW,self.portraitH,Shared.Colors.Border.a,Shared.Colors.Border.r,Shared.Colors.Border.g,Shared.Colors.Border.b)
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
  print("[WinterHomeNPC 0.9.1] Dialogue window opened: MAC_NPCDialogue -> MML_JournalStyle.shell.")
 end
 return panel
end
function I.Open(player,num,id)N.Client.RequestDialogue(player,id)end
Events.OnGameStart.Add(function()for _,p in pairs(I.panels)do p:Close()end;I.panels={}end)
print("[WinterHomeNPC 0.9.1] Shared dialogue window loaded: MewrenActivity/Journal/MAC_NPCDialogue.")
return I
