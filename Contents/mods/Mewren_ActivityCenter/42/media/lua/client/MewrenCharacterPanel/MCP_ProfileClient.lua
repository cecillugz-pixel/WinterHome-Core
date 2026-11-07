local MCP=require "MewrenCharacterPanel/MCP_Core"
local D=require "MewrenCharacterPanel/MCP_ProfileData"
MCP.profileRequestId=0
function MCP.requestProfile(username)
    MCP.profileRequestId=MCP.profileRequestId+1
    local args={username=username,requestId=MCP.profileRequestId}
    if isClient and isClient() then sendClientCommand(D.MODULE,"viewProfile",args)
    else triggerEvent("OnClientCommand",D.MODULE,"viewProfile",getPlayer(),args) end
end
local function receive(module,command,args)
    if module~=D.MODULE or command~="profile" or type(args)~="table" then return end
    local window=MCP.window
    if not window or not window.readOnly or window.targetName~=args.username
            or args.requestId~=MCP.profileRequestId then return end
    if args.status=="ready" and type(args.data)=="table" and args.data.username==args.username then
        window.viewPlayer=D.preview(args.data)
        window.bonusSnapshot=args.data.bonuses
        window.bonusOffline=args.online~=true
        window.bonusReceivedAt=MCP.now()
        window.profileStatus=MCP.text(args.online and "ProfileOnline" or "ProfileOffline","")
        window.profileDetail=nil
    else
        window.viewPlayer=nil
        window.profileStatus=MCP.text(args.status=="error" and "ProfileUnavailable" or "ProfileMissing","")
        window.profileDetail=args.status~="error" and MCP.text("ProfileMissingDetail","") or nil
    end
    window.loadingProfile=false
    window:refreshOverview()
    window.equipment.needsRefresh=true
    window:selectPageById(window.current or "overview")
end
Events.OnServerCommand.Add(receive)
return MCP
