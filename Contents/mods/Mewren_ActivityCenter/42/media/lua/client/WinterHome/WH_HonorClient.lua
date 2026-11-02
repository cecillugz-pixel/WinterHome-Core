require 'ISUI/ISContextMenu'
local H={}
WinterHomeHonorClient=H
function H.send(command,args)
 if isClient() then sendClientCommand('WinterHomeProgress',command,args or {})
 else triggerEvent('OnClientCommand','WinterHomeProgress',command,getPlayer(),args or {}) end
end
function H.menu()
 H.send('status')
 local menu=ISContextMenu.get(0,getMouseX(),getMouseY())
 local h=H.honor or {titles={},equipped={}}
 local keys={};for key in pairs(h.titles or {}) do keys[#keys+1]=key end;table.sort(keys)
 for _,key in ipairs(keys) do
  local title=h.titles[key]
  local category=title.board=='guild' and 'guild' or 'personal'
  local label=getText('IGUI_WH_title_'..title.board..title.rank)
  if not title.claimed or title.currencyUnconfigured then
   menu:addOption(getText('IGUI_WH_claim')..' '..label,nil,function()H.send('claim',{key=key})end)
  end
  if title.claimed then
   local equipped=h.equipped[category]==key
   menu:addOption(getText('IGUI_WH_'..(equipped and 'unequip' or 'equip'))..' '..label,nil,function()
    H.send('equip',{category=category,key=equipped and '' or key})
   end)
  end
 end
 for i,p in ipairs(H.packs or {}) do
  local option=menu:addOption(getText('IGUI_WH_pack')..' '..i..' ('..p.threshold..')',nil,function()H.send('pack',{tier=i})end)
  option.notAvailable=not p.unlocked or p.claimed or not p.configured
 end
end
Events.OnServerCommand.Add(function(module,command,args)
 if module=='WinterHomeProgress' and command=='honor' then
  H.honor=args.honor;H.packs=args.packs;H.lastCode=args.code
 elseif module=='MewrenServerLeaderboard' and command=='snapshot' then H.honor=args.honor end
end)
Events.OnGameStart.Add(function()H.send('status')end)
