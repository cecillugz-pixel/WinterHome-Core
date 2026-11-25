# WinterHome-Core · 冬日之家综合模组

Project Zomboid B42 · 源码版本 **0.9.46** · Workshop **3817841960** · ModID **Mewren_ActivityCenter**。

**唯一更新主线是 `main`。** 每次开发、检查和交付均沿最新main向前推进。`archive-20261114/*` 仅保存旧分支事故证据，不用于继续开发或构建。版本收束记录及历史功能处置见 [事故调查](docs/maintenance/INCIDENT_20261114.md) 和 [逐分支记录](docs/maintenance/BRANCH_DISPOSITION_20261114.md)。

本轮新增日程入口和活动海报大厅，复用公告图像传输实现服务器热更新；保留黑金称号和现有HUD风格；找回技能页、公会兼容修复与已确认的市场功能删除；依据实际B42 JAR修复远程外观快照接口。**离线检查通过不等于游戏内验收。** 本轮没有自动更新Steam工坊或正式服务器。

**仓库边界：** 公共事件模组（Mod ID `Mewren_WorldEvents`、Workshop ID `3838722894`）已独立维护于 [WinterHome-WorldEvents](https://github.com/cecillugz-pixel/WinterHome-WorldEvents)。Core 不再保存公共事件模组源码、测试、策划和专用打包工作流；活动中心可继续展示独立模组的活动信息，通用奖励/网络接口仍属 Core。

## 开发与构建

先在最新main修改并审查变更；运行文件有变化时更新当前清单并审查其逐文件差异：

```sh
python tools/freeze_release.py --reason '本次修改内容及依据'
python tools/check.py
```

提交到main后，构建完整工坊包与源码包：

```sh
python tools/build.py
```

正式构建要求干净的main，执行同一组完整检查。输出为 `dist/WinterHome_Workshop_v0.9.46_<提交号>.zip`、源码ZIP、逐文件清单及SHA256。仅作本地调试可传 `--development`，产物明确标为DEV，不作为正式交付。CI只有一个检查及构建入口，不另设绕过失败检查的打包流程。

工坊包包含自动加载的版本身份文件，客户端/服务端日志打印 `version`、完整源码 `commit` 与运行端。核对日志及随包清单可判断实际部署是否一致。

## 目录

| 路径 | 用途 |
|---|---|
| `src/modules/` | 公会、活动、任务、称号、个人面板、安全屋、市场、赌场、NPC、车辆等业务 |
| `src/core/` | 通用事件分发、奖励、网络、UI及基础设施 |
| `src/integrations/` | 外部适配和历史加载入口 |
| `assets/` | 贴图、模型、声音、纹理包 |
| `config/` | 工坊路径映射、内容、翻译、配置及服务端示例 |
| `third_party/` | 第三方声明与保留组件 |
| `tests/`、`tools/` | 回归检查、审计与唯一构建入口 |
| `docs/` | 功能依据、调查记录、发布快照和部署说明 |

`config/build/path-map.json` 指定唯一源码到游戏实际加载路径的映射。当前1,622个映射输出全部逐文件核对，构建额外生成一份版本身份Lua。没有第二套工坊源码副本。

[维护要求](AGENTS.md) · [部署](docs/DEPLOYMENT.md) · [验证边界](docs/VALIDATION.md) · [模块清单](docs/architecture/MODULE_MAP.md)

## v0.9.32 活动列表视觉修复

列表缩略图渐变改为单屏幕像素平滑过渡，消除原24段色带；鼠标悬停高亮在图片绘制后覆盖整张卡片。活动类型标签、活动时间格式、调度及奖励机制不变。

## v0.9.33 首页布局调整

活动首页海报由 **1200×525** 扩展为 **1200×597**，使左右及下边距均为 20 设计像素；「全部活动」按钮仍在原位、覆盖在海报右下角。列表及详情图片尺寸不变。旧的 1200×525 海报仍能等比居中裁切显示，但为了完整保留画面文字，建议重新导出 1200×597。

## 活动海报三图标准

首页 **1200×597**、列表 **324×96**、详情 **1168×165**，三张独立 PNG 不可强行拉伸。制作、配置和校验见 [活动图片三位置统一规范](docs/planning/ACTIVITY_IMAGE_STANDARD.md)。

## v0.9.34 活动导航按钮统一

活动首页「全部活动」、列表页「返回活动首页」及详情页「返回」改为同一个 `drawActivityNavButton` 绘制函数：统一 `JournalQuiet` 贴图与按下/悬停视觉、20 设计像素金色文字及绘制式图标，返回按钮高度与首页按钮一致（45）。保留原有各页按钮位置、宽度、文字和返回路径；没有修改活动配置、图片尺寸或服务端功能。细节见 [按钮统一记录](docs/maintenance/ACTIVITY_NAV_0934.md)。

## v0.9.35 周期展示活动及红色标签居中

- 红色活动类型标签只读取 `categoryLabel.CN`，不从时间/技术类型推断。按实际字体尺寸与文字宽度在胶囊框内上下左右居中。
- 无领奖的 `.note.json` 可用 `schedule: {"type":"HOURLY","minute":0}` 显示**每小时整点**，或 `schedule: {"type":"DAILY","hour":8,"minute":30}` 显示**每日 08:30**；无需虚构起止日期，状态持续**进行中**。执行仍由外部世界事件/空投模组负责。
- 单场活动 JSON 的 `images` 包含 `image/listImage/detailImage/artOnly`，自动关联三处图片并参与首页轮播，无需额外创建 `banners.json`；已有 `banners.json` 继续生效且优先，首页最多五张轮播。
- 示例配置见 `docs/examples/hourly_airdrop/`（图像与 TXT 配置可直接作为服务器独立资源使用）。

## v0.9.36 每日限时效果展示

现有 `ZOMBIE_KILL_MONEY_MULTIPLIER` 活动可用 `dailyHours` 每日固定时段执行；本版仅修改客户端列表与详情的 `timeText`：优先显示“每日 20:00—20:30”等实际每日活动时间，而非后端验证要求的长期有效期。后端现有乘倍率及市场结算逻辑完全不改。对应示例和三图由服务器侧独立活动交付包提供。

## v0.9.41 NPC 世界人台迁移（待游戏验收）

旧 UI 人物投影删除，服务端在原坐标创建原生地图人台，通过唯一 ModData 标识解析实际载体。保留 NPC 编辑、对话、剧情及业务。缺失载体拒绝交互；不自动重建已迁移的缺失 NPC，不新增搬运/拆除保护。详细边界见 [NPC 迁移记录](docs/maintenance/NPC_WORLD_MANNEQUIN_0941.md)。

## v0.9.44 NPC 人台修复（待游戏验收）
原生模型着色、隐藏 NPC 衣物容器、姿势与外观解耦，详见 [修复及验证边界](docs/maintenance/NPC_WORLD_PRESENTATION_0944.md)。

## v0.9.45 NPC 固定朝向（待游戏验收）
仅保留靠近交谈按钮；管理面板设置八方向，交谈和业务不再转向。已有 NPC 优先保留已加载人台方向，兼容历史朝向记录。

## v0.9.46 NPC 地图标记（待游戏验收）
原版玩家标记样式的金色方块与名称，显示于大地图及小地图；复用现有 NPC 同步，固定位置不依赖区块加载。
