# 世界首领讨伐 · 活动中心展示样例

活动中心用现有 TXT 公告机制展示海报、时间和参战说明。保留内部 ID `wh_daily_worldboss_2030_test`，以便既有轮播配置继续引用三张海报。活动中心显示「活动预告」，实际场次状态以公共世界事件的公告和现场 HUD 为准。

部署到服务器 `Zomboid/Lua/MewrenActivityCenter/` 时：

- 从 `activities/definitions/` 移走旧的 `wh_daily_worldboss_2030_test.activity.json`，否则 Core 仍会加载原在线任务和钉子奖励。
- 用本样例更新 `activities/texts/90_每日世界首领讨伐_测试.CN.txt`。保留原文件名和首行 ID，避免同一 ID 同时绑定两篇 TXT。
- 将 `banners.json` 中的该活动条目合入服务器现有的 `activities/banners.json`，三张 PNG 放到 `notices/images/`。保留其他活动的轮播条目。

验证海报尺寸：`python tools/check_activity_posters.py docs/examples/worldboss_2030`。
