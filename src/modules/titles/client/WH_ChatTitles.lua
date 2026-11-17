-- Optional MMORPGChat integration. Core owns title meaning and presentation;
-- the public chat owns inline layout. No player lookup or network request here.
if isServer() and not isClient() then return end
local H=require 'WinterHome/WH_HonorClient'
local B={}
WinterHomeChatTitles=B
local providerId='WinterHome.equippedTitle'
local installed,signature=nil,nil

local function titles()
 return H.chatTitles
end
local function label(t)
 local rows=H.chatDefinitions[t.board]
 local d=rows and rows[t.rank]
 return tostring(d and d.name or t.name or getText('IGUI_WH_title_'..t.board..t.rank)):gsub('[%c]',' ')
end
local function current(author)
 local t=titles()[author]
 local rows=t and H.chatDefinitions[t.board]
 local d=rows and rows[t.rank]
 if t and (not d or d.enabled~=false) and t.expiresAt>H.serverNow() then return t end
end
local function provider(record,font)
 if record.isServer then return end
 -- ChatMessage.getAuthor() is the login name. Do not match character display
 -- names, lowercase aliases, Steam IDs or transient online IDs on the client.
 local t=current(record.author)
 if not t then return end
 local name=label(t)
 if name=='' then return end
 local tm=getTextManager()
 local color=H.titleColor(t)
 local textWidth=tm:MeasureStringX(font,name)
 -- Keep long configured titles within the chat provider's 512px limit.
 -- Remove whole UTF-8 codepoints, never split a Chinese character.
 if textWidth>480 then
  repeat
   name=name:gsub('[%z\1-\127\194-\244][\128-\191]*$','')
   textWidth=tm:MeasureStringX(font,name..'…')
  until textWidth<=480 or name==''
  name=name..'…'
 end
 local height=tm:getFontHeight(font)+4
 local width=textWidth+16
 return {width=width+5,height=height,draw=function(panel,x,y,_,_,alpha)
  -- Expiry is checked at paint time too; a quiet chat need not wait for a
  -- new message/rebuild to stop showing an expired card.
  if not current(record.author) or t.expiresAt<=H.serverNow() then return end
  panel:drawRect(x+2,y,width-4,height,alpha*0.68,color.r,color.g,color.b)
  panel:drawRect(x,y+2,width,height-4,alpha*0.68,color.r,color.g,color.b)
  panel:drawRect(x+2,y+1,width-4,height-2,alpha*0.96,0.045,0.038,0.044)
  panel:drawRect(x+1,y+2,width-2,height-4,alpha*0.96,0.045,0.038,0.044)
  panel:drawRect(x+8,y+1,width-16,1,alpha*0.30,color.r,color.g,color.b)
  panel:drawText(name,x+8,y+2,color.r,color.g,color.b,alpha,font)
 end}
end

function B.refresh()
 local mmo=MMORPGChat
 if not mmo or type(mmo.registerInlineProvider)~='function' then return end
 if installed~=mmo or not mmo.inlineProviders or mmo.inlineProviders[providerId]~=provider then
  mmo.registerInlineProvider(providerId,provider)
  installed=mmo;signature=nil
 end
 -- Called by title events only; ordinary overhead packets do not enter here.
 local names,parts={},{}
 for username in pairs(titles()) do names[#names+1]=username end
 table.sort(names)
 for _,username in ipairs(names) do
  local t=current(username)
  if t then
   local name=label(t)
   parts[#parts+1]=#username..':'..username..#name..':'..name..':'..tostring(t.rank)..':'..tostring(t.expiresAt)
  end
 end
 local value=table.concat(parts,'\n')
 if signature~=value then signature=value;mmo.needsRebuild=true end
end
B.refresh()
Events.OnGameStart.Add(B.refresh)
-- The engine fires this after removing a disconnected player from its full
-- client ID map. Cleanup stays client-side and sends no scoreboard request.
if Events.OnMiniScoreboardUpdate then Events.OnMiniScoreboardUpdate.Add(function()
 local online=getOnlinePlayers and getOnlinePlayers()
 if not online then return end
 local names={}
 for i=0,online:size()-1 do names[online:get(i):getUsername()]=true end
 local own=getSpecificPlayer(0)
 if own then names[own:getUsername()]=true end
 local changed=false
 for name in pairs(H.chatTitles) do
  if not names[name] then H.chatTitles[name]=nil;changed=true end
 end
 if changed then H.titlesChanged() end
end) end
return B
