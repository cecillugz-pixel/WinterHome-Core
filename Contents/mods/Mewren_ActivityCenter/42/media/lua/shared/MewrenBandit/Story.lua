-- Data-only dialogue schema shared by import/preview and authoritative server.
local JSON=require "MewrenActivity/MAC_JSON"
local D={MAX_LENGTH=65536,MAX_NODES=128,MAX_OPTIONS=16,MAX_FLAGS=128}
local function check(ok,path,message) if not ok then error(path..": "..message,0) end end
local function id(v) return type(v)=="string" and #v>0 and #v<=64 and v:match("^[%w_%-%.]+$")~=nil end
local function text(v,n,empty) return type(v)=="string" and #v<=n and (empty or #v>0) and not v:find("[%z\1-\8\11\12\14-\31]") end
local function fields(v,allowed,path)
 check(type(v)=="table",path,"object required")
 for k in pairs(v) do check(allowed[k]==true,path,"unknown field "..tostring(k)) end
end
local function array(v,lo,hi,path)
 check(type(v)=="table" and #v>=lo and #v<=hi,path,"array size "..lo..".."..hi.." required")
 local count=0;for k in pairs(v) do count=count+1;check(type(k)=="number" and k==math.floor(k) and k>=1 and k<=#v,path,"dense array required") end
 check(count==#v,path,"dense array required")
end
local function integer(v) return type(v)=="number" and v==math.floor(v) and v>=0 and v<=10000000 end
local function conditions(list,path)
 if list==nil then return end
 array(list,1,16,path)
 for i,c in ipairs(list) do
  local p=path.."["..i.."]"
  fields(c,{task=true,state=true,goal=true,min=true,max=true,flag=true,value=true},p)
  if c.flag~=nil then
   check(id(c.flag) and type(c.value)=="boolean" and c.task==nil and c.goal==nil and c.state==nil and c.min==nil and c.max==nil,p,"flag + boolean value required")
  else
   check(id(c.task) and c.value==nil,p,"task ID required")
   if c.goal~=nil then
    check(id(c.goal) and c.state==nil and (c.min~=nil or c.max~=nil) and (c.min==nil or integer(c.min)) and (c.max==nil or integer(c.max)) and (not c.min or not c.max or c.min<=c.max),p,"goal + min/max required")
   else
    check(({active=true,completed=true,claimed=true,inactive=true})[c.state]==true and c.min==nil and c.max==nil,p,"task state active/completed/claimed/inactive required")
   end
  end
 end
end
function D.Validate(raw)
 fields(raw,{schemaVersion=true,title=true,entry=true,entries=true,nodes=true},"story")
 check(raw.schemaVersion==1 and id(raw.entry) and text(raw.title,240),"story","schemaVersion=1, title and entry required")
 array(raw.nodes,1,D.MAX_NODES,"nodes")
 local nodes={};local flags={}
 local function scanFlags(list) for _,c in ipairs(list or {}) do if c.flag then flags[c.flag]=true end end end
 for i,node in ipairs(raw.nodes) do
  local p="nodes["..i.."]"
  fields(node,{id=true,text=true,options=true,next=true,when=true,allowBack=true},p)
  check(id(node.id) and not nodes[node.id],p,"unique stable node ID required");nodes[node.id]=node
  if type(node.text)=="table" then
   array(node.text,1,16,p..".text");for _,line in ipairs(node.text) do check(text(line,8192),p,"invalid text page") end
  else check(text(node.text,8192),p,"text or array of text pages required") end
  conditions(node.when,p..".when");scanFlags(node.when)
  check(node.allowBack==nil or type(node.allowBack)=="boolean",p,"allowBack boolean required")
  check(node.next==nil or id(node.next),p,"invalid next")
  if node.options~=nil then array(node.options,0,D.MAX_OPTIONS,p..".options") end
  local seen={}
  for j,o in ipairs(node.options or {}) do
   local op=p..".options["..j.."]"
   fields(o,{id=true,label=true,next=true,topic=true,close=true,when=true,enabledWhen=true,disabledText=true,event=true,submit=true,service=true,setFlag=true},op)
   check(id(o.id) and not seen[o.id] and text(o.label,240),op,"unique option ID and label required");seen[o.id]=true
   check(o.next==nil or id(o.next),op,"invalid next")
   check(o.topic==nil or (id(o.topic) and not o.next and not o.close and not o.event and not o.submit and not o.service and not o.setFlag),op,"topic is a pure player-selected conversation destination")
   check(o.close==nil or type(o.close)=="boolean",op,"close boolean required")
   check(not (o.close and o.next),op,"close and next are exclusive")
   check(o.next or o.topic or o.close or o.event or o.submit or o.service or o.setFlag,op,"option has no action")
   conditions(o.when,op..".when");conditions(o.enabledWhen,op..".enabledWhen");scanFlags(o.when);scanFlags(o.enabledWhen)
   check(o.disabledText==nil or text(o.disabledText,240),op,"invalid disabledText")
   local effects=0
   if o.event~=nil then effects=effects+1;fields(o.event,{dialogueId=true},op..".event");check(id(o.event.dialogueId),op,"event dialogueId required") end
   if o.submit~=nil then effects=effects+1;fields(o.submit,{task=true,goal=true},op..".submit");check(id(o.submit.task) and id(o.submit.goal),op,"submit task/goal required") end
   if o.service~=nil then effects=effects+1;check(id(o.service) and not o.next and not o.close,op,"service action ID required; no next/close on handoff") end
   if o.setFlag~=nil then
    effects=effects+1;fields(o.setFlag,{key=true,value=true},op..".setFlag")
    check(id(o.setFlag.key) and type(o.setFlag.value)=="boolean",op,"setFlag key/boolean value required");flags[o.setFlag.key]=true
   end
   check(effects<=1,op,"one side effect per option; use separate nodes")
  end
 end
 check(nodes[raw.entry]~=nil and not nodes[raw.entry].when,"entry","unconditional fallback node required")
 for _,node in ipairs(raw.nodes) do for _,o in ipairs(node.options or {}) do
  if o.topic then check(nodes[o.topic]~=nil,"nodes."..node.id,"unknown topic destination") end
 end end
 if raw.entries then
  array(raw.entries,1,32,"entries")
  for i,e in ipairs(raw.entries) do fields(e,{node=true,when=true},"entries["..i.."]");check(id(e.node) and nodes[e.node],"entries","unknown node");conditions(e.when,"entries.when");scanFlags(e.when) end
 end
 local count=0;for _ in pairs(flags) do count=count+1 end;check(count<=D.MAX_FLAGS,"story","too many flags")
 -- Automatic/linear forward cycles remain invalid. Pure topic choices may revisit
 -- a question only after a new player click; they never replay session history.
 local visiting,done={},{}
 local function visit(key)
  check(nodes[key]~=nil,"nodes."..key,"unknown node reference")
  check(not visiting[key],"nodes."..key,"forward cycle; use the Back control")
  if done[key] then return end
  visiting[key]=true;local node=nodes[key]
  if node.next then visit(node.next) end
  for _,o in ipairs(node.options or {}) do if o.next then visit(o.next) end end
  visiting[key]=nil;done[key]=true
 end
 for key in pairs(nodes) do visit(key) end
 local encoded=JSON.encode(raw);check(#encoded<=D.MAX_LENGTH,"story","configuration exceeds 65536 string units")
 return raw,nodes,encoded
end
function D.Parse(source)
 if type(source)~="string" or #source>D.MAX_LENGTH then return nil,"{MN:IGUI_MewrenBandit_StoryJSONTooLong}" end
 local ok,raw,nodes,encoded=pcall(function()return D.Validate(JSON.decode(source))end)
 if not ok then return nil,tostring(raw) end
 return raw,nil,nodes,encoded
end
function D.Index(story) local out={};for _,n in ipairs(story.nodes) do out[n.id]=n end;return out end
function D.Text(node,page) return type(node.text)=="table" and node.text[page or 1] or node.text end
function D.Pages(node) return type(node.text)=="table" and #node.text or 1 end
function D.Match(list,context)
 for _,c in ipairs(list or {}) do
  if c.flag then
   local value,err=context.flag(c.flag);if err or (value==true)~=c.value then return false,err or "{MN:IGUI_MewrenBandit_StoryConditionFailed}" end
  else
   local t,err=context.task(c.task);if err or not t then return false,err or "{MN:IGUI_MewrenBandit_StoryTaskUnavailable}" end
   if c.goal then
    local value=t.goals and t.goals[c.goal]
    if value==nil or (c.min and value<c.min) or (c.max and value>c.max) then return false,"{MN:IGUI_MewrenBandit_StoryGoalInsufficient}" end
   elseif t.state~=c.state and not (c.state=="completed" and t.state=="claimed") then return false,"{MN:IGUI_MewrenBandit_StoryTaskInsufficient}" end
  end
 end
 return true
end
return D
