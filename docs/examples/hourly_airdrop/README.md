# 整点空投争夺：v0.9.35 展示型周期活动

活动中心将本活动视作**仅用于展示的公告**，不是领奖任务。当前 `categoryLabel.CN` 写成“日常活动”，但该标签完全自由填写，不与 `schedule` 绑定。

- `schedule: {"type":"HOURLY","minute":0}` 显示“每小时整点”，状态保持“进行中”。
- 需要展示“每日 08:30”时，用 `schedule: {"type":"DAILY","hour":8,"minute":30}`；不能给公告同时填固定起止日期。
- 首页/列表/详情三图由**此 JSON 的 `images` 字段**直接关联。服务器图片仍存放在 `Zomboid/Lua/MewrenActivityCenter/notices/images/`；只需放 JSON、对应 TXT 和三张 PNG，不强制新建 `banners.json`。
- 旧的 `banners.json` 若已经存在，明确列出的轮播项仍优先，并可与直接关联的图片共存，总轮播数量至多 5 张。
- 空投执行、通知、掉落由独立世界事件模组负责；此展示活动永远不会创建领取流程或额外发奖。
