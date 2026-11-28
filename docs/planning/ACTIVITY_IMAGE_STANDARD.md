# 活动图片标准

活动资源统一位于服务器 `Zomboid/Lua/MewrenActivityCenter/activities/images/`。
活动定义中的 `images` 独立配置三个槽位：`image` 1200 × 597（首页主图），
`listImage` 324 × 96（列表图），`detailImage` 1168 × 165（详情图）。
PNG 文件单张最多 2 MiB；没有总张数/总发布体积限制。三个位置可分别省略；
参与轮播的活动需有主图。列表、详情不从轮播配置读取，也不互相替代。
`artOnly` 为 true 时主图不叠加标题和时间。分类标签使用 categoryLabel.CN 或字符串。

共享资源服务按命名空间读取已发布的图片，按需分片传输、校验、缓存和淘汰。
公告仍使用 notices/images，任务正文图片沿用公告图片命名空间。
活动正文中的 images/filename.png 属于活动图片命名空间。
旧活动图片需要从 notices/images 迁移，不能删除公告仍在引用的文件。
使用 tools/check_activity_posters.py 检查正式服目录或样例目录。
