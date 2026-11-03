-- All three windows share the existing Activity Center theme and artwork.
require "MewrenActivity/MAC_UITheme"
MewrenNoticeClient = MewrenNoticeClient or {}
MewrenNoticeClient.UITheme = MewrenActivityClient.UITheme
local T=MewrenNoticeClient.UITheme
local JournalStyle=require "MewrenActivity/Mainline/MML_JournalStyle"
T.NoticeShellMetrics=JournalStyle.shellMetrics(1)
return T
