-- Singleplayer test preparation. No rewards are granted and casino progress is never erased.
local C=require "MewrenActivity/Mainline/MML_Core"
local H={}
function H.prepare(original,cfg,now)
    assert(cfg and cfg.enabled and #cfg.chapterOrder==4,getText("IGUI_WinterHome0844_e2caa8573b03"))
    assert(not original.pending and not original.broken,getText("IGUI_WinterHome0844_5fe429927ab7"))
    local fourth=cfg.chapterOrder[4]
    assert(cfg.chapters[fourth].mode=="EXPLORATION" and cfg.branches.wh4_casino
        and cfg.branches.wh4_casino.chapterId==fourth,getText("IGUI_WinterHome0844_3e667755123e"))
    assert(not original.branches.wh4_casino,getText("IGUI_WinterHome0844_1bdfdcb536e8"))
    for id in pairs(original.tasks) do
        assert(not id:match("^wh4_casino_"),getText("IGUI_WinterHome0844_1bdfdcb536e8"))
    end
    -- A replaced root must not hide an older, still-active sequence.
    local covered={}
    for i=1,3 do
        local id=cfg.chapterOrder[i]
        local chapter=original.chapters[id]
        for _,tid in ipairs((chapter and chapter.definition or cfg.chapters[id]).tasks or {}) do covered[tid]=true end
    end
    for tid,task in pairs(original.tasks) do
        assert(C.released(task) or covered[tid],getText("IGUI_WinterHome0844_78ef7bb86058"))
    end
    local row=C.copy(original)
    row.started=true;row.completedAt=nil
    for i=1,3 do
        local id=cfg.chapterOrder[i]
        local d=cfg.chapters[id]
        assert(d.mode=="SEQUENTIAL",getText("IGUI_WinterHome0844_536434332d86"))
        local chapter=row.chapters[id] or {definition=C.copy(d),enteredAt=now}
        row.chapters[id]=chapter
        for _,tid in ipairs(chapter.definition.tasks or {}) do
            local task=row.tasks[tid]
            if not task then
                assert(cfg.tasks[tid],getText("IGUI_WinterHome0844_2901a9bc06ff"))
                task=C.activate(row,cfg.tasks[tid],now)
            end
            if not task.completedAt then
                C.leaves(task.definition.objective,function(goal)task.progress[goal.key]=goal.amount or 1 end)
                task.completedAt=now
            end
            assert(task.reward.status~="pending" and task.reward.status~="review",getText("IGUI_WinterHome0844_d2cf2b5ad23e"))
            if task.reward.status~="done" then task.reward.status="done";task.reward.testSkipped=true end
            task.testSkipped=true
            row.unread["task:"..tid]=nil
        end
        chapter.completedAt=chapter.completedAt or now
        chapter.testSkipped=true
    end
    C.advance(row,cfg,now)
    assert(row.currentChapter==fourth,getText("IGUI_WinterHome0844_ee1dabac781f"))
    row.casinoTestPreparedAt=now
    return row
end
return H
