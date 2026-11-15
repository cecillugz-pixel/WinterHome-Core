# 世界首领每日活动配置样例（非正式服自动部署）

这个目录仅用于固定三张图片的尺寸、字段和活动内容关联，不替代管理员服务器 `Zomboid/Lua/MewrenActivityCenter/` 下的正式配置。不要整个目录直接覆盖服务器。

- `banners.json`：声明 `image` / `listImage` / `detailImage` 三个位置，`artOnly` 表示主页海报已有美术文字。
- `notices/images/*.png`：对应 1200×525、324×96、1168×165。
- `wh_daily_worldboss_2030_test.activity.json`：每日 20:30–21:00 的展示/流程演示，只有时段在线进度及钉子奖励，**没有真正生成 Boss、击杀结算或伤害排名**。
- `90_每日世界首领讨伐_测试.CN.txt`：文本的内部文件名保留了此前测试名称，玩家看到的是 JSON 的正式标题。内部 `id` 保持不变以兼容之前部署的活动记录。

验证：`python tools/check_activity_posters.py docs/examples/worldboss_2030`（工具也支持直接读取 `MewrenActivityCenter/` 目录）。
