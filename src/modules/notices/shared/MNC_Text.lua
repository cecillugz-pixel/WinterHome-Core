-- Chinese UI strings live in a UTF-8 resource, never in Lua literals.
-- PZ's Lua compiler narrows source characters to bytes.
require "MewrenNotice/MNC_JSON"
MNC_Text=MNC_Text or {}
local X=MNC_Text
if X.loaded then return X end
X.loaded=true
local fallback={UpdateSuffix=" update",HomeSubtitle="Server news and survival guide",BackHome="Home",Reload="Reload",
    ReloadRequested="Reload requested",Retry="Sync again",ViewUpdates="Full update log >",
    NoArticle="No articles",EmptyCategory="No notices in this category",RecentUpdates="Recent updates",
    NoSummary="No update summary",Loading="Syncing notices...",ReaderTitle="Notices",Image="Image",
    LinkCopied="Link copied",LinkUnavailable="Unable to open link",SyncFailed="Notice sync failed; retrying",
    SyncMissing="Notices unavailable; check that the server mod is also updated",
    UpdatesTitle="Update log",LegacyUpdatesTitle="Updates",RulesDescription="Rules and management notices",
    LegacyRulesDescription="Rules",DateYear="year",DateMonth="month",DateDay="day",NoPublishedUpdates="No updates published",
    ViewCategory="View >",HudTitle="Notices",Ellipsis="...",ListBullet="- ",
    Refresh="Refresh",RefreshRequested="Refreshing notices...",ListLoading="Loading articles...",
    RefreshUpdated="Notices updated",RefreshCurrent="Already up to date",RefreshBusy="Please wait before refreshing again",
    RefreshTimeout="Refresh timed out; try again",RefreshConfigError="Unable to read notices; contact an administrator",
    RefreshFailed="Notice refresh failed; try again",
    RenderFailed="Unable to display this notice; refresh and try again",
    StorageUnavailable="Notice storage unavailable; check the directory and refresh",
    JournalTitle="Notice Board",JournalByline="Mewren"}
local reader
local ok,data=pcall(function()
    local separator=getFileSeparator and getFileSeparator() or "/"
    local path=("media/MewrenNotice/ui_zh.json"):gsub("/",function()return separator end)
    reader=getModFileReader("Mewren_ActivityCenter",path,false)
    assert(reader,"Chinese UI resource unavailable")
    local lines={}
    while true do
        local line=reader:readLine();if line==nil then break end
        lines[#lines+1]=line;assert(#lines<=256,"Chinese UI resource too large")
    end
    return MNC_JSON.decode(table.concat(lines,"\n"))
end)
if reader then pcall(function()reader:close()end) end
if ok and type(data)=="table" then X.values=data
else X.values=fallback;print("[MewrenNotice] UI text resource error: "..tostring(data)) end
function X.get(key) return X.values[key] or fallback[key] or key end
return X
