# 冬日之家综合模组｜当前源码模块地图
2026-11-08；整理分支：maintenance/repository-audit-20261108

> 本文反映**已实际迁移的目录**。原 B42 工坊的运行路径由 config/build/path-map.json 还原，现有 Lua require 与脚本 ID 尚未批量重命名。对于 Legacy 名称、历史兼容入口和跨模块引用，必须审计并实测后才能删除。

## 1. 一级 / 二级 / 三级目录

- src/core/*：公共完成行为、击杀分发、网络、UI 与条件工具。
- src/modules/*：每个业务系统独立平级，无“公会套在活动里”之类历史从属。
- src/integrations/*：旧路径转发与外部系统交接；这些文件在仓库中集中但构建时输出原路径。
- assets/<system>/*、assets/shared/*：业务和共用美术、音频、模型。
- config/build/path-map.json：整理后来源到原游戏输出的唯一映射。
- third_party/*：需要保留的二进制和来源声明。
- tests/modules/*：按业务归档的模拟验收，不能冒充原生引擎测试。

## 2. 当前实际源码目录及物理文件数量

以下数字是**当前仓库唯一源文件数**，同一文件经映射输出两个或更多游戏路径时只计一次；不含图片、JSON、配置和历史维护资料。

| 目录 | 源码文件 |
|---|---:|
| core/actions/ | 1 |
| core/conditions/ | 1 |
| core/inventory/ | 1 |
| core/kills/ | 1 |
| core/network/ | 1 |
| core/rewards/ | 2 |
| core/scheduler/ | 1 |
| core/storage/ | 1 |
| core/ui/ | 9 |
| integrations/casino/ | 2 |
| integrations/legacy/ | 102 |
| modules/activity/ | 38 |
| modules/casino/ | 59 |
| modules/character/ | 21 |
| modules/guild/ | 12 |
| modules/leaderboard/ | 8 |
| modules/mainline/ | 14 |
| modules/market/ | 87 |
| modules/notices/ | 18 |
| modules/npc/ | 35 |
| modules/progression/ | 9 |
| modules/safehouse/ | 17 |
| modules/tasks/ | 7 |
| modules/titles/ | 3 |
| modules/vehicles/ | 30 |
| modules/world/ | 2 |

## 3. 业务职责与公共依赖

| 系统 | 当前目标目录 | 应拥有的数据与行为 | 共享依赖 |
|---|---|---|---|
| 公会 | src/modules/guild/ | 成员、公会声望、角色贡献、管理 | 身份/权限、通用 UI |
| 活动 / 签到 | src/modules/activity/ | 活动配置、每日/阶段进度、活动奖励 | 行为总线、击杀分发、通用条件 |
| 每日任务 | src/modules/tasks/ | 任务抽取、完成进度、领取次数、账户存档 | 行为总线、击杀分发、通用条件 |
| 主线 / 剧情 | src/modules/mainline/ | 章节进度、NPC/赌场目标、奖励存档 | 行为总线、条件、交易站 |
| 排行榜 | src/modules/leaderboard/ | 击杀/生存/公会统计与排行结算 | 角色身份、真实击杀事件 |
| 称号 | src/modules/titles/ | 装备/到期、称号收益及头顶显示 | 排行榜奖励、角色面板展示 |
| 个人面板 | src/modules/character/ | 个人资料、外观、加成及资料 UI | 公会、称号的只读效果 |
| 安全屋 | src/modules/safehouse/ | 成员、权限、续期、复活点 | 账户角色、游戏安全屋接口 |
| 市场 / 交易 / 拍卖 | src/modules/market/ | 经济账本、交易、商城与商品服务 | 角色身份、车辆服务 |
| 赌场 | src/modules/casino/ | 小游戏、票据与奖励 | 经济账户、NPC 剧情 |
| NPC | src/modules/npc/ | 交互、角色展示、任务对话 | 主线、赌场、第三方兼容 |
| 车辆 | src/modules/vehicles/ | 认领、车位、权限、收纳/召唤 | 经济票据、原 VCM 存档 |
| 公告 | src/modules/notices/ | 公告、富文本、图片与发布管理 | Legacy 解析代码仍被引用 |
| 成长与荣誉 | src/modules/progression/ | 原成长系统、奖励记录 | 称号/排行榜、经济 |
| 世界交互 | src/modules/world/ | 客户端世界交互入口 | 市场、VCM、游戏事件 |

## 4. 公共行为库：已有真实实现

| 新归属 | 现有 Lua 文件 | 定位 |
|---|---|---|
| src/core/kills/server/ | MAC_KillRouter.lua | 发布“可信已确认击杀”；市场仍是原来的归属、防重及支付权威 |
| src/core/actions/server/ | MAC_ActionCore.lua | 客户端不可上报的服务器行为完成事件总线 |
| src/core/conditions/shared/ | MAC_Conditions.lua | 通用任务条件；部分 Boss 特例以后可拆出 |
| src/core/inventory/shared/ | MAC_ActionInventory.lua | 通用物品匹配和扣取工具 |
| src/core/network/shared/ | MAC_Transport.lua | 通用网络通信包装 |
| src/core/ui/ | MewrenHUD/MewrenUI 与样式代码 | UI 主题、布局、通知等 |
| src/core/rewards/ | MAC_RewardGrant、MAC_TaskRewardState | 共享奖励适配和状态，不接管每个业务结算 |
| src/core/scheduler/ | MAC_ConfigScheduler.lua | 配置扫描与节流 |
| src/integrations/legacy/ | 旧根级 Lua 转发入口 | 兼容旧 require；未证明无用前保留 |

活动、每日任务和主线各自使用公共事件，但仍拥有**自己的条件完成状态、幂等领取和持久化**。后续不应让 core 变成第二套业务数据库。

## 5. 字节一致的工坊还原

路径例子：

    src/modules/tasks/server/MAT_Server.lua
      -> Contents/mods/Mewren_ActivityCenter/42/media/lua/server/MewrenActivity/Tasks/MAT_Server.lua

    src/core/kills/server/MAC_KillRouter.lua
      -> Contents/mods/Mewren_ActivityCenter/42/media/lua/server/MewrenActivity/MAC_KillRouter.lua

    assets/shared/ui/UI_Close.png
      -> 5 个原 UI 贴图路径（构建阶段复制，原名称和字节不变）

**整理分支的旧 01_Workshop_Upload_Mewren_ActivityCenter/ 已物理移除。** 不在游戏目录里直接新建 src/modules；工坊上传根目录仍以 Contents/ 为入口。主分支与 workshop-latest 尚未变动。

## 6. 下一轮逻辑清理的证据标准

1. 校验所有实际的 require、自动加载、网络命令、存档键、事件注册、动态纹理 ID。
2. 只从有证据的候选开始；每个运行文件删除需要单独测试和回退记录。
3. 不合并授权/语义不同的 CN/EN 资源，即便今天恰好二进制相同。
4. 优先核实旧兼容转发、死的测试入口、重复计时器和旧 NPC 方案。
5. 所有改动必须跑自动构建，涉及行为的改动还需要 B42.21.0 单机与多人测试。

## 7. 独立公共事件模组（2026-11-23 迁出）

- **源码与发布归属**：公共事件 `Mewren_WorldEvents`（Workshop `3838722894`）由独立仓库 [WinterHome-WorldEvents](https://github.com/cecillugz-pixel/WinterHome-WorldEvents) 的 `main` 维护；Core 不再存放其 Lua、工坊工程、测试或单独的 GitHub Actions 发布入口。
- **历史策划**：原 `docs/planning/world-events/` 四份规划文件逐字节归档于独立仓库 `docs/planning/legacy-20261109/`；早期计划不是现行运行规范。
- **Core 仍负责**：活动中心可展示世界 Boss／空投的预告及图像；Core 的通用事件、奖励、网络和经济接口可供独立模组调用。这些不是公共事件的第二套实现。
- **维护边界**：世界事件的调度、空投、Boss 场次、HUD、伤害排行与奖励领取只能在独立仓库维护，不在 Core 恢复平行的 `src/modules/world-events/` 或 `standalone/Mewren_WorldEvents/`。
