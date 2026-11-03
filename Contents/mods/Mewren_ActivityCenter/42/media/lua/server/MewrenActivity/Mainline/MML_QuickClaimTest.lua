-- Opt-in from the external singleplayer TEST config, never the bundled content.
-- Make old accepted goals match this pack; claims and all reward receipts stay real.
local C=require "MewrenActivity/Mainline/MML_Core"
local F=require "MewrenActivity/Mainline/MML_Config"
local JSON=require "MewrenActivity/MAC_JSON"
local H={}
function H.apply(row,cfg)
    if not cfg.quickClaimTest or row.pending or row.broken then return false end
    local edits={}
    for i=1,3 do
        local chapter=cfg.chapters[cfg.chapterOrder[i]]
        assert(chapter and chapter.mode=="SEQUENTIAL","quick claim requires three sequential chapters")
        local saved=row.chapters[chapter.id]
        for _,id in ipairs((saved and saved.definition or chapter).tasks or {}) do
            local target=cfg.tasks[id]
            assert(target,"quick claim must preserve the accepted chapter's future tasks: "..id)
            local goal=target.objective
            assert((goal.type=="ONLINE" or (i==1 and goal.type=="MAINLINE_START")) and goal.amount==1,
                "quick claim requires instant goals in all first-three-chapter tasks")
            local task=row.tasks[id]
            if task and not task.completedAt and JSON.encode(task.definition.objective)~=JSON.encode(goal) then
                edits[#edits+1]={task=task,target=target}
            end
        end
    end
    if #edits==0 then return false end
    local original=JSON.encode(row)
    local path=F.base.."state/quick_claim_backup_"..row.account.."_"..row.seq..".json"
    local previous=F.read(path,16777216)
    if previous then assert(previous==original,"quick claim backup differs") else F.write(path,original,16777216) end
    for _,edit in ipairs(edits) do
        local task,target=edit.task,edit.target
        task.definition.objective=C.copy(target.objective)
        task.definition.contentVersion=target.contentVersion
        task.definition.body=target.body
        task.progress={[target.objective.key]=1}
        task.quickClaimTest=true
        -- No completedAt, reward, acceptedAt or chapter sequence is modified here.
    end
    return true
end
return H
