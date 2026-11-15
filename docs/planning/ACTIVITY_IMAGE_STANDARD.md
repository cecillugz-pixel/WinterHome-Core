# 冬日之家 · 活动图片三位置统一规范（v0.9.31）

**本规范为活动中心海报制作、服务器配置及 UI 实现的共同约束。新增活动必须制作三张独立 PNG，不得将一张图硬性拉伸用于三个位置。**

## 唯一标准尺寸（UI 设计像素）

| 位置 | `banners.json` 字段 | PNG 分辨率（宽×高） | 宽高比 | 内容与用途 |
|---|---|---:|---:|---|
| 首页轮播大海报 | `image` | **1200 × 525** | **16:7**（约 2.2857） | 可把“每日活动 / 世界首领讨伐 / 每晚20:30”等视觉文字直接烘焙在图片中；推荐 `artOnly: true`，整个海报可点击跳到详情，不额外绘制“查看详情”按钮 |
| 「全部活动」列表左侧缩略图 | `listImage` | **324 × 96** | **27:8**（3.375） | 只绘制主体场景与角色；**不烘焙活动标题、时间、标签**，这些由真实活动数据绘制在缩略图右侧 |
| 活动详情页顶部横幅 | `detailImage` | **1168 × 165** | **约 7.0788:1** | 可按详情横幅的独立构图烘焙活动名称和小标题；不要放交互按钮；真正的返回按钮由 UI 负责 |

这些数值对应代码中的逻辑坐标，实际屏幕大小可能随 UI 缩放比同比变化，但**原始 PNG 必须是上述固定像素**。

## 美术制作与客户端展示要求

1. **三图三用**：一场活动固定一组 `home / list / detail` 三张图，各自重新裁切、构图；即使源自同一张原画，也必须导出三份不同尺寸 PNG。不得用同一张图给三处复用以换取省事。
2. **严禁变形**：展示时保持图片原始宽高比，尽量 1:1 匹配设计区域；窗口缩放时按同一 UI 比例缩放。非标准旧图只能等比例 cover 居中裁切，不能分别拉伸 X/Y。
3. **文字与交互职责明确**：`artOnly: true` 表示首页主海报上的类型、活动标题与时间已烘焙，客户端不叠加第二套标题/详情按钮；**海报整张可点击进入详情**。列表图禁止烘焙文字，由列表组件显示配置中的 `categoryLabel.CN` 等真实文字。详情图可烘焙标题但不可烘焙功能按钮。
4. **不使用随机替代图**：没有真实图片时使用黑色/深色空态，不能用任务中心、场景图或其他无关素材冒充。
5. **安全与尺寸**：使用标准 PNG（建议优化压缩，使用 sRGB），每张 **≤ 512 KiB**；公告/活动共用图片传输合计 **≤ 4 MiB**、图片总数 **≤ 20**。新图投放前检查是否超限，文件名仅英文字母、数字、下划线、连字符与点，扩展名 `.png`。
6. **清晰度**：画面重点避开文字区及四边极端裁切区，尤其是高度仅 96/165 像素的横图；不要把首页大字机械裁切成列表图。
7. **动态数据**：活动类型标签不是由日程推断的，必须在活动定义 JSON 中显式设置 `categoryLabel.CN`（例如“每日活动”“限时活动”“每周活动”）。此标签与 `artOnly` 图片上的美术字是两条不同展示路径。

## 配置样例与目录

服务器配置路径：`Zomboid/Lua/MewrenActivityCenter/activities/banners.json`，文件中的 `eventId` 必须与**已经存在且可见**的活动 JSON `id` 对应。

```json
{
  "intervalSeconds": 7,
  "slides": [
    {
      "eventId": "wh_daily_worldboss_2030_test",
      "image": "wh_daily_worldboss_2030_home.png",
      "listImage": "wh_daily_worldboss_2030_list.png",
      "detailImage": "wh_daily_worldboss_2030_detail.png",
      "artOnly": true
    }
  ]
}
```

三张图片都在同一服务器目录：`Zomboid/Lua/MewrenActivityCenter/notices/images/`。PNG 名称不能带子目录，不要手工覆盖已有其他活动的轮播配置；应将 `slides` 项合并进现有列表，最多 5 张轮播、间隔 5—30 秒。保留服务端既有的热更新/图片分发机制。

## 仓库中的实施位置与验证

- 首页设计尺寸：`src/modules/activity/client/MAC_Client.lua`，`LOBBY.w=1200`、`LOBBY.h=525`，使用 `Style.cover`。
- 列表缩略图：`src/modules/activity/client/MACE_CatalogPage.lua`，`PHOTO_W=324`、`CARD_H=96`。
- 详情顶部横幅：`src/modules/activity/client/MACE_JournalPage.lua`，`hw=1168`、`hh=165`。
- 服务器轮播配置验证与三图转发：`src/modules/activity/server/MACE_Server.lua`，字段 `image/listImage/detailImage`。
- 本仓库提供图片尺寸校验工具：`python tools/check_activity_posters.py /path/to/Zomboid/Lua/MewrenActivityCenter`，可在上传之前检查三图、路径与大小。
- 样例（不是正式服覆盖文件）：`docs/examples/worldboss_2030/`。实际活动结算、时间、奖励仍以正式服 JSON 为准；世界 Boss 实体生成与排行榜尚未接入该演示活动。

**变更规范**：若将来确需调整任一固定尺寸，必须同时修改 3 处 UI 逻辑、此文档、校验工具、回归测试和样例原图，并确保三页的显示仍不变形；不能只在某一个页面单方面改变比例。
