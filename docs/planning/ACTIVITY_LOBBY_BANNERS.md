# 首页推荐位及活动状态

唯一配置来源是活动定义。删除 activities/banners.json。
在 activities/config.json 设置 carouselIntervalSeconds（默认7秒）。
在每个活动定义设置 carousel.enabled 与 carousel.priority（数值越大越靠前）。
仅 visible 不为 false、有主图且明确 enabled 的活动加入轮播；排序相同按 ID。
图片槽位、正文、分类标签和活动状态独立于轮播。
活动正文只写介绍；timeText 是自由展示文字，省略时由权威日程生成。
note 类型可使用 statusSource 对接 WorldEvents 的 world.airdrop、world.boss、world.fishing；
也可配置纯展示 schedule 或固定日期。展示状态与玩家领奖资格分离。
effect/activity/campaign 的执行规则及持久化奖励机制保持原职责。
外部状态提供方缺失时返回 unknown，不推测实际活动正在进行。
