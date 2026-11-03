-- Seven tasks, arbitrary proportions; each category must appear at least once.
-- User clarification supersedes the earlier two fixed ratios.
MAT_Draw=MAT_Draw or {}
local D=MAT_Draw
local cats={"COMBAT","DELIVERY","CRAFT"}
local quotas={}
for combat=1,5 do
 for delivery=1,6-combat do
  quotas[#quotas+1]={combat,delivery,7-combat-delivery}
 end
end
local function solve(tasks,quota,retained,random,copy)
 local used,selected,need={}, {}, {quota[1],quota[2],quota[3]}
 for _,t in ipairs(retained or {}) do
  local d=t.definition
  for i,c in ipairs(cats) do if d.category==c then need[i]=need[i]-1 end end
  used[d.exclusiveGroup or d.id]=true;selected[#selected+1]=copy(t)
 end
 for _,n in ipairs(need) do if n<0 then return nil end end
 local slots={}
 for i,n in ipairs(need) do for j=1,n do slots[#slots+1]=cats[i] end end
 local candidates={}
 for _,c in ipairs(cats) do
  local rows={}
  for _,d in ipairs(tasks) do if d.category==c and not used[d.exclusiveGroup or d.id] then rows[#rows+1]=d end end
  if random then
   -- Weighted order without replacement; quota feasibility is checked by search.
   local order={}
   while #rows>0 do
    local total=0;for _,d in ipairs(rows) do total=total+(d.weight or 1) end
    local ticket=random(total)
    for i,d in ipairs(rows) do ticket=ticket-(d.weight or 1);if ticket<=0 then order[#order+1]=table.remove(rows,i);break end end
   end
   rows=order
  end
  candidates[c]=rows
 end
 table.sort(slots,function(a,b)return #candidates[a]<#candidates[b] end)
 -- Augmenting-path matching bounds invalid-pool validation to seven slots
 -- times the pool size, instead of exponential permutation backtracking.
 local matched,chosen={},{}
 local function match(slot,seen)
  for _,d in ipairs(candidates[slots[slot]]) do
   local key=d.exclusiveGroup or d.id
   if not used[key] and not seen[key] then
    seen[key]=true
    if not matched[key] or match(matched[key],seen) then
     matched[key]=slot;chosen[slot]=d;return true
    end
   end
  end
  return false
 end
 for i=1,#slots do if not match(i,{}) then return nil end end
 for i=1,#slots do selected[#selected+1]={definition=copy(chosen[i]),progress=0,claimed=false} end
 return selected
end
function D.valid(tasks,count)
 if count~=7 then return false,"taskCount must be seven" end
 for _,q in ipairs(quotas) do if solve(tasks,q,{},nil,function(v)return v end) then return true end end
 return false,"pool requires seven distinct exclusive groups covering all three categories"
end
function D.draw(pool,random,copy,retained)
 random=random or function(n)return ZombRand(n)+1 end
 local first=random(#quotas)
 for i=0,#quotas-1 do
  local rows=solve(pool.tasks,quotas[(first+i-1)%#quotas+1],retained,random,copy)
  if rows then
   for j=#rows,2,-1 do local k=random(j);rows[j],rows[k]=rows[k],rows[j] end
   return rows
  end
 end
 error("task pool cannot preserve completed tasks and cover all three categories")
end
return D
