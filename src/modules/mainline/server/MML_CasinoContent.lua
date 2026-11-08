-- Static bundled content extends the real installed mainline, preserving chapters 1-3.
if isClient() then return end
local JSON=require "MewrenActivity/MAC_JSON"
local Pack={}
local cached
local function read(path)
    local reader=getModFileReader("Mewren_ActivityCenter","media/MewrenMainline/Casino/"..path,false)
    if not reader then return nil end
    local ok,result=pcall(function()
        local lines,size={},0
        while true do local line=reader:readLine();if line==nil then break end
            size=size+#line+1;assert(size<=262144,"casino content too large");lines[#lines+1]=line
        end
        return table.concat(lines,"\n")
    end)
    reader:close();assert(ok,result);return result
end
function Pack.merge(files,base)
    if not getModFileReader or not files[base.."config.json"] then return files end
    if not cached then
        local raw=read("index.json");if not raw then return files end
        local index=JSON.decode(raw);assert(index.schemaVersion==1 and type(index.files)=="table","invalid casino content index")
        local candidate={}
        for _,path in ipairs(index.files) do
            assert(type(path)=="string" and path:match("^[%w_/%-%.]+$") and not path:find("..",1,true),"invalid casino content path")
            candidate[path]=assert(read(path),"missing casino content: "..path)
        end
        cached=candidate
    end
    local root=JSON.decode(files[base.."config.json"])
    assert(type(root.chapters)=="table" and #root.chapters>=3,"casino story requires the installed first three chapters")
    for i=1,3 do
        local chapter=JSON.decode(assert(files[base.."chapters/"..root.chapters[i]..".chapter.json"]))
        assert(chapter.mode=="SEQUENTIAL","casino story requires three existing sequential chapters")
    end
    local id=root.chapters[4] or "chapter_04"
    assert(#root.chapters<=4,"casino story requires chapter four to be the exploration chapter")
    local path=base.."chapters/"..id..".chapter.json"
    local chapter=files[path] and JSON.decode(files[path]) or {schemaVersion=1,id=id,title=getText("IGUI_WinterHome0844_66b67d064b0c"),mode="EXPLORATION"}
    assert(chapter.mode=="EXPLORATION","existing fourth chapter is not exploration; preserved without replacing its tasks")
    chapter.guide=JSON.decode(cached["guide.json"])
    root.chapters[4]=id;root.branches=root.branches or {}
    local present=false;for _,bid in ipairs(root.branches) do if bid=="wh4_casino" then present=true end end
    if not present then root.branches[#root.branches+1]="wh4_casino" end
    local out={};for key,value in pairs(files) do out[key]=value end
    for relative,value in pairs(cached) do
        if relative~="guide.json" then out[base..relative]=out[base..relative] or value end
    end
    local branchPath=base.."branches/wh4_casino.branch.json"
    local branch=JSON.decode(out[branchPath]);branch.chapterId=id;out[branchPath]=JSON.encode(branch)
    out[path]=JSON.encode(chapter);out[base.."config.json"]=JSON.encode(root)
    return out
end
return Pack
