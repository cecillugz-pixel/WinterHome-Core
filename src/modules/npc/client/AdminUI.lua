if isServer() then return end
local N=require "MewrenBandit/API"
local U=require "MewrenIntegrated/NPC/UI"
local T=U.Theme;local C=T.Colors
local G={};N.AdminUI=G
local Panel=ISPanel:derive("MewrenNPCAdminPanel")
local P=require "MewrenBandit/Presentation"
local Poses=require "MewrenBandit/WorldPoses"
local Anchor=require "MewrenBandit/StationaryAnchor"
local D=require "MewrenBandit/Story"
local JSON=require "MewrenActivity/MAC_JSON"
function Panel:new(player,position)
    local sw,sh=getCore():getScreenWidth(),getCore():getScreenHeight()
    local w,h=math.min(920,sw-24),math.min(620,sh-32)
    local o=ISPanel.new(self,math.max(0,(sw-w)/2),math.max(0,(sh-h)/2),w,h)
    o.wantKeyEvents=true
    o.player=player;o.position=position;o.moveWithMouse=true
    o.selectedActions={};o.catalog={};o.status=""
    U.Style(o);return o
end
function Panel:createChildren()
    ISPanel.createChildren(self)
    -- Native container exists before any child is attached.
    self.titleCloseButton=U.Button(self,self.width-53,13,40,40,"",self.Close)
    T.CloseButton(self.titleCloseButton)
    local left=math.floor(self.width*.28)
    self.formX=left+28;self.inputX=self.formX+94
    local iw=self.width-self.inputX-18
    self.npcs=U.List(self,14,64,left-4,self.height-166)
    self.npcs:setOnMouseDownFunction(self,self.Select)
    self.npcs.itemheight=2*getTextManager():getFontHeight(UIFont.Small)+14
    self.npcs.doDrawItem=function(list,y,item,alt)
        local e=item.item
        if list.selected==item.index then
            list:drawRect(0,y,list.width-12,list.itemheight,1,C.Selection.r,C.Selection.g,C.Selection.b)
            list:drawRectBorder(0,y,list.width-12,list.itemheight,.85,C.Action.r,C.Action.g,C.Action.b)
        end
        list:drawText(U.Clip(N.Localize(e.name),list.width-26),8,y+4,.95,.95,.95,1,UIFont.Small)
        local p=e.position
        local info=string.format("%.0f, %.0f, %d",p.x,p.y,p.z).." / "..(e.live and U.Text("Live") or U.Text("Unloaded"))
        list:drawText(U.Clip(info,list.width-26),8,y+7+getTextManager():getFontHeight(UIFont.Small),C.TextMuted.r,C.TextMuted.g,C.TextMuted.b,1,UIFont.Small)
        return y+list.itemheight
    end
    self.newButton=U.Button(self,14,self.height-88,(left-12)/2,30,U.Text("New"),self.New)
    self.refreshButton=U.Button(self,22+(left-12)/2,self.height-88,(left-12)/2,30,U.Text("Refresh"),self.RequestList)
    self.nameField=U.Entry(self,self.inputX,64,iw,30,"")
    self.outfit=U.Combo(self,self.inputX,144,iw,30,self.OnOutfit)
    for _,row in ipairs({{"KeepOutfit","keep"},{"Uniform","uniform"},{"CopyOutfit","copy"}}) do self.outfit:addOptionWithData(U.Text(row[1]),row[2]) end
    local aw=math.floor((self.width-self.formX-28)*.42)
    self.appearanceButton=U.Button(self,self.formX,188,aw,30,U.Text("EditAppearance"),self.EditAppearance)
    self.pose=U.Combo(self,self.formX+aw+10,188,self.width-self.formX-28-aw,30,nil)
    self:FillPoses(Poses.Catalog(),Poses.default)
    self.direction=U.Combo(self,self.inputX,226,iw,30,nil)
    for _,id in ipairs(Anchor.DIRECTIONS) do self.direction:addOptionWithData(U.Text("Direction_"..id),id) end
    self:SetDirection(Anchor.DEFAULT_DIRECTION)
    self.keyField=U.Entry(self,self.inputX,263,iw,28,"")
    self.functions=U.List(self,self.formX,323,self.width-self.formX-18,math.max(30,self.height-435))
    self.functions:setOnMouseDownFunction(self,self.ToggleAction)
    self.functions.owner=self
    self.functions.doDrawItem=function(list,y,item,alt)
        local a=item.item
        list:drawRectBorder(8,y+8,14,14,1,C.Border.r,C.Border.g,C.Border.b)
        if list.owner.selectedActions[a.id] then list:drawRect(11,y+11,8,8,1,C.Action.r,C.Action.g,C.Action.b) end
        list:drawText(U.Clip(N.Localize(a.label),list.width-50),32,y+7,.9,.9,.9,1,UIFont.Small)
        return y+list.itemheight
    end
    -- Keep relocation separate from the general edit: do not rewrite story, outfit or name.
    local cw=self.width-self.inputX-18
    local moveW=math.min(118,math.floor(cw*.28))
    local fieldW=math.floor((cw-moveW-3*8-3*14)/3)
    local px=self.inputX;local py=self.height-88
    self.coordFields={};self.coordLabels={}
    for i,label in ipairs({"X","Y","Z"}) do
        self.coordLabels[i]={label=label,x=px}
        self.coordFields[i]=U.Entry(self,px+14,py,fieldW,26,"")
        px=px+14+fieldW+8
    end
    self.moveButton=U.Button(self,px,py,moveW,26,U.Text("MovePosition"),self.Move)
    local gap=10;local bw=math.floor((self.width-self.formX-18-2*gap)/3)
    self.saveButton=U.Button(self,self.formX,self.height-54,bw,30,U.Text("Create"),self.Save)
    self.deleteButton=U.Button(self,self.formX+bw+gap,self.height-54,bw,30,U.Text("Delete"),self.Delete)
    self.closeButton=U.Button(self,self.formX+2*(bw+gap),self.height-54,bw,30,U.Text("Close"),self.Close)
    local tw=(self.width-self.formX-28)/2
    self.generalTab=U.Button(self,self.formX,100,tw,30,U.Text("GeneralTab"),function(t)t:SetTab("general")end)
    self.dialogueTab=U.Button(self,self.formX+tw+10,100,tw,30,U.Text("DialogueTab"),function(t)t:SetTab("dialogue")end)
    local fw=self.width-self.formX-18
    self.mode=U.Combo(self,self.formX,140,math.floor(fw*.44),30,self.OnMode)
    self.mode:addOptionWithData(U.Text("StoryModeSimple"),"simple");self.mode:addOptionWithData(U.Text("StoryModeBranch"),"story")
    self.portrait=U.Combo(self,self.formX+math.floor(fw*.44)+10,140,fw-math.floor(fw*.44)-10,30,nil)
    for _,row in ipairs(P.portraits) do self.portrait:addOptionWithData(getText(row.label),row.id) end
    local dh=math.max(50,math.min(164,self.height-400))
    self.dialogueEntry=U.Entry(self,self.formX,196,fw,dh,"");self.dialogueEntry:setMultipleLine(true)
    self.portraitY=dh+210
    local eh=math.max(64,math.min(148,math.floor(self.height*.24)))
    self.storySelector=U.Combo(self,self.formX,178,fw,28,self.OnStorySelection)
    self.storySelector:addOptionWithData(U.Text("StoryManual"),"")
    local storyH=math.max(44,math.min(94,self.height-404))
    self.storyText=U.Entry(self,self.formX,214,fw,storyH,"");self.storyText:setMultipleLine(true)
    -- Native text entry supports Ctrl+A/C/V. No filesystem or clipboard bridge.
    if self.storyText.javaObject then self.storyText.javaObject:setMaxTextLength(D.MAX_LENGTH) end
    local by=220+storyH;local bw=math.floor((fw-20)/3)
    self.importStory=U.Button(self,self.formX,by,bw,28,U.Text("StoryImportVerify"),self.ImportStory)
    self.exportStory=U.Button(self,self.formX+bw+10,by,bw,28,U.Text("StoryExportSaved"),self.ExportStory)
    self.reloadStory=U.Button(self,self.formX+2*(bw+10),by,bw,28,U.Text("StoryReload"),self.ReloadStory)
    self.nodeCombo=U.Combo(self,self.formX,by+54,fw,28,self.PreviewNode)
    self.preview=U.List(self,self.formX,by+90,fw,math.max(30,self.height-104-(by+90)))
    self.preview.itemheight=getTextManager():getFontHeight(UIFont.Small)+6
    self.preview.doDrawItem=function(list,y,item)
        list:drawText(item.item.value,8,y+3,C.Text.r,C.Text.g,C.Text.b,1,UIFont.Small)
        return y+list.itemheight
    end
    self.storyInfoY=by+36
    self.generalControls={self.outfit,self.appearanceButton,self.pose,self.direction,self.keyField,self.functions,self.moveButton}
    for _,field in ipairs(self.coordFields) do self.generalControls[#self.generalControls+1]=field end
    self.dialogueControls={self.mode,self.portrait}
    self.storyControls={self.storySelector,self.storyText,self.importStory,self.exportStory,self.reloadStory,self.nodeCombo,self.preview}
    self:SetTab("general")
    self:New()
end
function Panel:SetTab(tab)
    U.ClosePopups(self)
    self.tab=tab
    self.generalTab.ymNavId="general";self.generalTab.ymNavActive=tab=="general"
    self.dialogueTab.ymNavId="dialogue";self.dialogueTab.ymNavActive=tab=="dialogue"
    for _,c in ipairs(self.generalControls)do c:setVisible(tab=="general")end
    for _,c in ipairs(self.dialogueControls)do c:setVisible(tab=="dialogue")end
    self:OnMode()
end
function Panel:SetBusy(value)
    self.busy=value
    local linked=self:ChosenStoryKey()~=""
    if self.storyText and self.storyText.javaObject then self.storyText.javaObject:setEditable(not value and self.storyReady~=false and not linked) end
    if self.importStory then self.importStory:setEnable(not value and self.storyReady~=false and not linked) end
    if self.exportStory then self.exportStory:setEnable(not value and self.storyReady~=false and not linked) end
    -- B42.21.0 ISComboBox has no setEnable(); it uses the disabled field.
    if self.storySelector then self.storySelector.disabled = (value == true) end
    if self.reloadStory then self.reloadStory:setEnable(not value and self.selectedID~=nil) end
    self.appearanceButton:setEnable(not value)
    self.pose.disabled=(value==true)
    self.direction.disabled=(value==true)
    self.saveButton:setEnable(not value and self.storyReady~=false)
    self.deleteButton:setEnable(not value and self.selectedID~=nil)
    self.newButton:setEnable(not value);self.refreshButton:setEnable(not value)
    local canMove=not value and self.selectedID~=nil
    self.moveButton:setEnable(canMove)
    for _,field in ipairs(self.coordFields) do
        if field.javaObject then field.javaObject:setEditable(canMove) end
    end
end
function Panel:FillFunctions()
    self.functions:clear()
    for _,a in ipairs(self.catalog) do self.functions:addItem(N.Localize(a.label),a) end
end
function Panel:SetDirection(id)
    for i,option in ipairs(self.direction.options) do
        if option.data==id then self.direction.selected=i;return end
    end
    self.direction.selected=5 -- default S in the eight-direction list
end
function Panel:ChosenDirection()
    local option=self.direction.options[self.direction.selected]
    return option and option.data or Anchor.DEFAULT_DIRECTION
end
function Panel:ChosenPose()
    local option=self.pose.options[self.pose.selected]
    return option and option.data or Poses.default
end
function Panel:FillPoses(catalog,selected)
    self.poseCatalog=catalog or self.poseCatalog or Poses.Catalog()
    self.pose:clear()
    self.pose.selected=1
    local found=false
    for _,row in ipairs(self.poseCatalog) do
        local label=U.Text("Pose")..": "..U.Text("Pose_"..row.id)
        self.pose:addOptionWithData(label,row.id)
        if row.id==selected then self.pose.selected=#self.pose.options;found=true end
    end
    if not found and selected and selected~=Poses.default then
        self.pose:addOptionWithData(U.Text("PoseMissing")..": "..U.Text("Pose_"..selected),selected)
        self.pose.selected=#self.pose.options
    end
end
function Panel:SetCoordinates(pos)
    self.coord=N.Copy(pos)
    for i,k in ipairs({"x","y","z"}) do
        self.coordFields[i]:setText(tostring(math.floor(pos[k])))
    end
end
function Panel:Move()
    if self.busy or not self.selectedID then return end
    local pos=N.Position({x=tonumber(self.coordFields[1]:getText()),y=tonumber(self.coordFields[2]:getText()),z=tonumber(self.coordFields[3]:getText())})
    if not pos or pos.x~=math.floor(pos.x) or pos.y~=math.floor(pos.y) then
        self:ShowFeedback(U.Text("MoveInvalidPosition"));return
    end
    self:SetBusy(true);self.busyUntil=getTimestampMs()+8000
    N.Client.Send(self.player,"admin",{operation="move",id=self.selectedID,expectedLease=self.selectedLease,position=pos})
end
function Panel:New()
    self.storyReady=true;self.savedStoryText="";self.previewData=nil
    self.mode.selected=1;self.storySelector.selected=1
    self.storyText:setText("");self.nodeCombo:clear();self.preview:clear();self.storyInfo=U.Text("StoryUnconfigured")
    self.draftAppearance=nil;self.savedAppearance=nil
    self.selectedID=nil;self.selectedLease=nil;self.deleteArmed=false
    self.nameField:setText("");self.keyField:setText("");self.npcKeyLocked=false
    if self.keyField.javaObject then self.keyField.javaObject:setEditable(true) end
    self.outfit.selected=2;self:FillPoses(self.poseCatalog,Poses.default)
    self.dialogueEntry:setText(N.Localize(P.DefaultText()));self.portrait.selected=1
    self:SetDirection(Anchor.DEFAULT_DIRECTION);self.selectedActions={}
    self.saveButton:setTitle(U.Text("Create"));self.deleteButton:setTitle(U.Text("Delete"))
    self:SetCoordinates(self.position);self:SetBusy(false);self:OnMode()
end
function Panel:Select(entry)
    if not entry then return end
    self.draftAppearance=nil;self.savedAppearance=N.Copy(entry.appearance)
    self.selectedID=entry.id;self.selectedLease=entry.lease;self.deleteArmed=false
    self.keyField:setText(entry.npcKey or entry.id);self.npcKeyLocked=entry.hasCustomKey==true
    self.keyField.javaObject:setEditable(not self.npcKeyLocked)
    self.loadedStoryKey=entry.storyKey or ""
    self:SetSelectedStoryKey(self.loadedStoryKey)
    self.mode.selected=entry.dialogueMode=="story" and 2 or 1
    self.storyReady=false;self.savedStoryText="";self.storyText:setText("");self.previewData=nil
    self.nodeCombo:clear();self.preview:clear();self.storyInfo=(entry.storyMissing and U.Text("StoryMissing") or (entry.storyTitle or U.Text("StoryUnconfigured"))).." / "..tostring(entry.storyCount or 0)..U.Text("StoryNodesSuffix")
    self.nameField:setText(N.Localize(entry.name))
    self.dialogueEntry:setText(N.Localize(entry.dialogue or P.DefaultText()));self.portrait.selected=1
    local preset=P.Get(entry.portrait)
    for i,row in ipairs(P.portraits)do if row==preset then self.portrait.selected=i;break end end
    self.outfit.selected=1;self:SetDirection(entry.direction)
    self:FillPoses(self.poseCatalog,entry.pose or Poses.default)
    self.selectedActions={}
    for _,a in ipairs(entry.actions or {}) do self.selectedActions[a.id]=true end
    self.saveButton:setTitle(U.Text("Save"));self.deleteButton:setTitle(U.Text("Delete"))
    self:SetCoordinates(entry.position);self:SetBusy(false);self:OnMode()
    self.storyLoadUntil=getTimestampMs()+5000
    N.Client.Send(self.player,"admin",{operation="storyLoad",id=self.selectedID,expectedLease=self.selectedLease})
end
function Panel:OnMode()
    local story=self.mode.selected==2;local visible=self.tab=="dialogue"
    self.dialogueEntry:setVisible(visible and not story)
    for _,control in ipairs(self.storyControls) do control:setVisible(visible and story) end
end
function Panel:ChosenStoryKey()
    local combo=self.storySelector
    local option=combo and combo.options and combo.options[combo.selected]
    return option and option.data or ""
end
function Panel:SetSelectedStoryKey(key)
    self.storySelector.selected=1
    for i,choice in ipairs(self.storySelector.options) do
        if choice.data==key then self.storySelector.selected=i;return end
    end
    if key and key~="" then
        self.storySelector:addOptionWithData(U.Text("StoryMissing")..": "..key,key)
        self.storySelector.selected=#self.storySelector.options
    end
end
function Panel:OnStorySelection()
    local key=self:ChosenStoryKey()
    self.previewData=nil;self.nodeCombo:clear();self.preview:clear()
    self:SetBusy(self.busy==true)
    if key=="" then
        self.storyText:setText(self.savedStoryText or "")
        self.storyInfo=U.Text("StoryManual")
        if self.savedStoryText and self.savedStoryText~="" then self:ImportStory() end
    else
        self.storyText:setText("")
        self.storyInfo=U.Text("StoryReading")..": "..key
        N.Client.Send(self.player,"admin",{operation="storyPreview",id=self.selectedID,storyKey=key})
    end
end
function Panel:ReceiveStoryPreview(data)
    if data.storyKey~=self:ChosenStoryKey() or data.id~=self.selectedID then return end
    self.storyText:setText(data.storyJSON or "")
    self:ImportStory()
    self.status=U.Text("StoryLinkedPreview")
    self:SetBusy(self.busy==true)
end
function Panel:ImportStory()
    local raw,err=D.Parse(self.storyText:getText())
    if not raw then self:ShowFeedback(U.Text("StoryInvalidFormat")..tostring(err));return false end
    self.previewData=raw;self.nodeCombo:clear()
    for _,node in ipairs(raw.nodes) do self.nodeCombo:addOptionWithData(node.id,node.id) end
    self.nodeCombo.selected=1
    self.storyInfo=raw.title.." / "..#raw.nodes..U.Text("StoryNodesSuffix").." / "..#self.storyText:getText()..U.Text("StoryLengthSuffix")
    self:PreviewNode();self.status=U.Text("StoryValidateSuccess")
    return true
end
function Panel:ShowFeedback(message)
    message=N.Localize(message)
    self.status=message
    if self.preview then
        self.preview:clear()
        for _,line in ipairs(U.Wrap(message,self.preview.width-32)) do self.preview:addItem("",{value=line}) end
    end
end
function Panel:PreviewNode()
    self.preview:clear()
    local option=self.nodeCombo.options[self.nodeCombo.selected]
    local node=option and self.previewData and D.Index(self.previewData)[option.data]
    if not node then return end
    local function add(value)
        for _,line in ipairs(U.Wrap(N.Localize(value),self.preview.width-32)) do self.preview:addItem("",{value=line}) end
    end
    add(U.Text("StoryNodePrefix")..node.id..U.Text("StoryPreviewSuffix"))
    if node.when then add(U.Text("StoryWhenPrefix")..JSON.encode(node.when)) end
    for page=1,D.Pages(node) do add("["..page.."/"..D.Pages(node).."] "..D.Text(node,page)) end
    if node.next then add(U.Text("StoryNextPrefix")..node.next) end
    for _,o in ipairs(node.options or {}) do
        add("- "..o.label.." ["..o.id.."]"..(o.next and U.Text("StoryArrow")..o.next or (o.close and U.Text("StoryArrowEnd") or "")))
        for _,field in ipairs({"when","enabledWhen","event","submit","setFlag"}) do if o[field] then add("  "..field..": "..JSON.encode(o[field])) end end
        if o.service then add("  service: "..o.service) end
        if o.disabledText then add(U.Text("StoryHintPrefix")..o.disabledText) end
    end
    self.preview:setYScroll(0)
end
function Panel:ExportStory()
    if not self.storyReady then self:ShowFeedback(U.Text("StoryLoading"));return end
    if self:ChosenStoryKey()~="" then self:ShowFeedback(U.Text("StoryLinkedPreview"));return end
    self.storyText:setText(self.savedStoryText or "")
    if self.savedStoryText and self.savedStoryText~="" then self:ImportStory() end
    self.status=U.Text("StoryExportHint")
end
function Panel:ReloadStory()
    if self.busy or not self.selectedID then self:ShowFeedback(U.Text("StorySelectNPC"));return end
    self.storyReady=false;self:SetBusy(false);self.storyLoadUntil=getTimestampMs()+5000
    N.Client.Send(self.player,"admin",{operation="storyLoad",id=self.selectedID,expectedLease=self.selectedLease})
end
function Panel:ReceiveStory(data)
    if data.id~=self.selectedID or data.lease~=self.selectedLease then return end
    self.storyReady=true;self.storyLoadUntil=nil;self.savedStoryText=data.storyJSON or ""
    self:SetBusy(false)
    self:OnStorySelection()
    if self:ChosenStoryKey()=="" and self.savedStoryText=="" then self.storyInfo=U.Text("StoryUnconfigured") end
    self.status=self.savedResult or U.Text("StoryLoadedHint");self.savedResult=nil
end
function Panel:OnOutfit()
    self.draftAppearance=nil
end
function Panel:ToggleAction(action)
    if action then self.selectedActions[action.id]=not self.selectedActions[action.id] end
end
function Panel:RequestList()
    self:SetBusy(true)
    N.Client.Send(self.player,"admin",{operation="list"})
end
function Panel:Receive(data)
    self:SetBusy(false);self.catalog=data.catalog or {}
    self:FillPoses(data.poseCatalog or self.poseCatalog,self:ChosenPose())
    local previous=self:ChosenStoryKey()
    self.storySelector:clear()
    self.storySelector:addOptionWithData(U.Text("StoryManual"),"")
    for _,row in ipairs(data.storyCatalog or {}) do
        self.storySelector:addOptionWithData(row.id..getText("IGUI_MewrenActivity_RewardSeparator")..N.Localize(row.title),row.id)
    end
    self:SetSelectedStoryKey(previous)
    self:FillFunctions();self.npcs:clear()
    local selected=data.selected or self.selectedID
    local found
    for _,e in ipairs(data.entries or {}) do
        local state=e.live and U.Text("Live") or U.Text("Unloaded")
        self.npcs:addItem(U.Clip(N.Localize(e.name).." / "..state,self.npcs.width-26),e)
        if e.id==selected then found=e end
    end
    if found then self:Select(found)
    elseif self.selectedID then self:New() end
end
function Panel:Save()
    if self.busy or not self.storyReady then return end
    local key=self:ChosenStoryKey()
    local source=key~="" and nil or self.storyText:getText()
    if key=="" and source~="" and not self:ImportStory() then return end
    if self.mode.selected==2 and key=="" and source=="" then self:ShowFeedback(U.Text("StoryRequiresJSON"));return end
    local ids={}
    for _,a in ipairs(self.catalog) do if self.selectedActions[a.id] then ids[#ids+1]=a.id end end
    local outfit=self.outfit.options[self.outfit.selected]
    self:SetBusy(true);self.busyUntil=getTimestampMs()+8000
    N.Client.Send(self.player,"admin",{operation=self.selectedID and "update" or "create",
        id=self.selectedID,expectedLease=self.selectedLease,name=self.nameField:getText(),npcKey=self.keyField:getText(),storyKey=key,
        position=self.position,actionIDs=ids,
        dialogueMode=self.mode.selected==2 and "story" or "simple",storyJSON=source,
        dialogue=self.dialogueEntry:getText(),portrait=self.portrait.options[self.portrait.selected].data,
        outfit=self.draftAppearance and "editor" or (outfit and outfit.data or "keep"),appearance=self.draftAppearance,direction=self:ChosenDirection(),pose=self:ChosenPose()})
end
function Panel:EditAppearance()
    if self.busy then return end
    local editor=require "MewrenBandit/AppearanceEditor"
    local _,reason=editor.Open(self,self.draftAppearance or self.savedAppearance,self.nameField:getText(),function(data)
        if G.current~=self then return end
        self.draftAppearance=data;self.outfit.selected=1
        self:Save()
    end)
    if reason then self.status=U.Text(reason) end
end
function Panel:Delete()
    if self.busy or not self.selectedID then return end
    if not self.deleteArmed then
        self.deleteArmed=true;self.deleteButton:setTitle(U.Text("ConfirmDelete"))
        self.status=U.Text("DeleteHint");return
    end
    self:SetBusy(true)
    N.Client.Send(self.player,"admin",{operation="remove",id=self.selectedID,expectedLease=self.selectedLease})
end
function Panel:onKeyRelease(key)
    if key==Keyboard.KEY_ESCAPE and self:isVisible() then self:Close() end
end
function Panel:Close()
    if N.AppearanceEditor and N.AppearanceEditor.current and N.AppearanceEditor.current.owner==self then N.AppearanceEditor.current:Close() end
    U.ClosePopups(self)
    self:setVisible(false);self:removeFromUIManager()
    if G.current==self then G.current=nil end
end
function Panel:prerender()
    if self.busyUntil and getTimestampMs()>=self.busyUntil then self.busyUntil=nil;self:SetBusy(false);self.status=U.Text("StorySaveTimeout") end
    if self.storyLoadUntil and getTimestampMs()>=self.storyLoadUntil then self.storyLoadUntil=nil;self.status=U.Text("StoryLoadTimeout") end
    T.Frame(self)
    T.Header(self,60)
    if not N.Admin(self.player) then self:Close() end
end
function Panel:render()
    ISPanel.render(self)
    self:drawText(U.Text("AdminTitle"),28,math.floor((60-getTextManager():getFontHeight(UIFont.Medium))/2),C.Text.r,C.Text.g,C.Text.b,1,UIFont.Medium)
    self:drawText(U.Text("Name"),self.formX,70,C.Text.r,C.Text.g,C.Text.b,1,UIFont.Small)
    if self.tab=="general" then
        self:drawText(U.Text("Outfit"),self.formX,150,C.Text.r,C.Text.g,C.Text.b,1,UIFont.Small)
        self:drawText(U.Text("Direction"),self.formX,232,C.Text.r,C.Text.g,C.Text.b,1,UIFont.Small)
        self:drawText(U.Text("FixedNPCKey"),self.formX,268,C.Text.r,C.Text.g,C.Text.b,1,UIFont.Small)
        self:drawText(U.Text("Functions"),self.formX,302,C.Text.r,C.Text.g,C.Text.b,1,UIFont.Small)
    else
        if self.mode.selected==1 then
            self:drawText(U.Text("DialogueText"),self.formX,176,C.Text.r,C.Text.g,C.Text.b,1,UIFont.Small)
            local option=self.portrait.options[self.portrait.selected];local row=option and P.Get(option.data)
            local texture=row and getTexture(row.texture)
            local maxH=math.max(24,self.height-self.portraitY-104)
            local imageW=math.min(240,self.width-self.formX-18,maxH*P.aspect)
            if texture then self:drawTextureScaled(texture,self.formX,self.portraitY,imageW,imageW/P.aspect,1,1,1,1) end
        else
            self:drawText(U.Clip(self.storyInfo or U.Text("StoryPastePlaceholder"),self.width-self.formX-18),self.formX,self.storyInfoY,C.TextMuted.r,C.TextMuted.g,C.TextMuted.b,1,UIFont.Small)
        end
    end
    local p=self.coord or self.position
    if self.tab=="general" then
        self:drawText(U.Text("Position"),self.formX,self.height-83,C.TextMuted.r,C.TextMuted.g,C.TextMuted.b,1,UIFont.Small)
        for _,label in ipairs(self.coordLabels) do
            self:drawText(label.label,label.x,self.height-83,C.TextMuted.r,C.TextMuted.g,C.TextMuted.b,1,UIFont.Small)
        end
    else
        self:drawText(U.Clip(U.Text("Position")..": "..string.format("%.1f, %.1f, %d",p.x,p.y,p.z),
            self.width-self.formX-18),self.formX,self.height-84,C.TextMuted.r,C.TextMuted.g,C.TextMuted.b,1,UIFont.Small)
    end
    self:drawText(U.Clip(N.Localize(self.status or ""),self.width-32),14,self.height-20,C.Action.r,C.Action.g,C.Action.b,1,UIFont.Small)
end
function G.Open(player,position)
    if not N.Admin(player) then return end
    if G.current then G.current:Close() end
    local panel=Panel:new(player,position);panel:initialise();panel:instantiate();panel:addToUIManager()
    G.current=panel
    panel:RequestList();return panel
end
function G.Receive(data)
    if G.current and G.current:isVisible() then G.current:Receive(data) end
end
function G.StoryPreview(data)
    if G.current and G.current:isVisible() then G.current:ReceiveStoryPreview(data) end
end
function G.StoryConfig(data)
    if G.current and G.current:isVisible() then G.current:ReceiveStory(data) end
end
function G.Result(data,message)
    local panel=G.current
    if panel and panel:isVisible() then
        if data.reason=="updated" or data.reason=="live" or data.reason=="placement_saved" or data.reason=="moved" then panel.savedResult=message end
        panel.busyUntil=nil;panel:SetBusy(false);panel:ShowFeedback(message) end
end
Events.OnGameStart.Add(function()if G.current then G.current:Close()end end)
return G

