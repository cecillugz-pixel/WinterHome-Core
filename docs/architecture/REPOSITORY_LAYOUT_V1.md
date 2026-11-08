# WinterHome-Core 目录规范 v1（已完成物理搬迁；运行逻辑清理仍待审计）
日期：2026-11-08

## 当前已执行（2026-11-08）

- 已按本规范把 1,448 个工坊文件物理迁移到 src/assets/config/third_party，并建立 config/build/path-map.json。Git blob SHA 对照旧主分支 1,448/1,448 一致。
- 已迁移 23 个原维护与测试文件到 docs/tests/config/server-examples。旧工坊源码根目录从整理分支删除，main/workshop-latest 均未改变。
- 工坊包由 tools/build.py 按路径映射生成；GitHub Actions 首次检查已成功。
- **并非所有目标子目录都已有文件**，例如 identity/permissions 的公共抽象尚待真实边界厘清，不能为目录好看强行重写代码。
- 后续阶段：识别真正无用的旧代码和资源、统一公共服务、确认真实最新游戏测试分支，最后实测并发布。

## 设计决策

**仓库给开发者看，工坊包给 PZ 引擎加载。两套目录要分离，但构建产物必须忠实保留 B42 的运行加载路径。**

- 所有第一方业务模块在 `src/modules/` 下平级；**公会、活动、每日任务、主线、排行、称号等不再因历史来源被套进另一个业务模块的目录**。
- 真正跨多个业务的可复用行为／事件／条件／账户／通信／UI 放 `src/core/`；业务规则、任务额度、奖励结算、存档版本仍由原业务模块负责。
- 与游戏原生、交易站底层、外部模组或过渡旧接口的适配放 `src/integrations/`，第三方原始代码和授权文件放 `third_party/`。
- 资源按**使用者/所有者**归档到 `assets/<module>/`、公共资源到 `assets/shared/`；资源路径映射由构建清单负责，不能擅自改原有纹理/声音/模型 ID。
- 单机/多人、B42.21.0、Mod ID、Workshop ID、持久化键、Lua 的 `require`、自动加载和每个事件回调注册必须与已验收发布版兼容。

## 一、三级目录——优先落实的规范

```text
WinterHome-Core/                        # 仓库根（一级目录）
├── src/                                 # 一级：源码
│   ├── core/                            # 二级：公共底座
│   │   ├── events/                      # 三级：事件总线、事件订阅
│   │   ├── kills/                       # 三级：已确认击杀的事件分发（非击杀归属判定）
│   │   ├── actions/                     # 三级：行为完成事件／共享观察器
│   │   ├── conditions/                  # 三级：通用目标条件、数值／物品判断
│   │   ├── identity/                    # 三级：已有身份获取的规范入口
│   │   ├── permissions/                 # 三级：通用访问控制
│   │   ├── storage/                     # 三级：通用存储工具，不托管业务存档
│   │   ├── network/                     # 三级：客户端－服务端协议工具
│   │   └── ui/                          # 三级：HUD 注册、主题、缩放、通用控件
│   ├── modules/                         # 二级：平级业务系统
│   │   ├── guild/                       # 三级：公会
│   │   ├── activity/                    # 三级：限时活动
│   │   ├── tasks/                       # 三级：每日任务
│   │   ├── mainline/                    # 三级：主线／剧情任务
│   │   ├── leaderboard/                 # 三级：排行榜、周榜
│   │   ├── titles/                      # 三级：称号的发放、装备、显示
│   │   ├── character/                   # 三级：个人面板／资料
│   │   ├── safehouse/                   # 三级：安全屋
│   │   ├── market/                      # 三级：交易站、商品、拍卖、经济业务
│   │   ├── casino/                      # 三级：赌场／小游戏
│   │   ├── npc/                         # 三级：NPC 和固定交互角色
│   │   ├── vehicles/                    # 三级：VCM 车辆认领／车位／收纳
│   │   ├── notices/                     # 三级：公告、富文本
│   │   ├── progression/                 # 三级：角色成长、荣誉、记录
│   │   └── world/                       # 三级：世界物体／交互服务
│   └── integrations/                    # 二级：外部适配及兼容
│       ├── pz/                          # 三级：B42 游戏原生接口适配
│       ├── market/                      # 三级：现存 YeseMarket 击杀／货币适配
│       ├── bandits/                     # 三级：相关 NPC 兼容
│       ├── vcm/                         # 三级：VCM 原协议兼容
│       └── legacy/                      # 三级：旧路径兼容层（待证据充分后逐步淘汰）
├── assets/                              # 一级：资源
│   ├── shared/                          # 二级：真正公共的 UI、音效、纹理
│   ├── guild/                           # 二级：公会资源
│   ├── activity/                        # 二级：活动资源
│   ├── tasks/                           # 二级：任务资源
│   ├── casino/                          # 二级：赌场资源
│   ├── vehicles/                        # 二级：车辆资源
│   └── ...                              # 每个业务域同名二级目录
├── config/                              # 一级：配置
│   ├── defaults/                        # 二级：随模组发布的默认配置
│   ├── server-examples/                 # 二级：独立服务器配置模板
│   └── build/                           # 二级：源码→B42 安装路径映射表
├── third_party/                         # 一级：第三方来源（原始快照及授权）
│   ├── licenses/                        # 二级：来源/版权信息
│   └── upstream/                         # 二级：确实保存的上游代码/资源
├── tests/                               # 一级：可复现测试
│   ├── core/                            # 二级：公共协议/条件/击杀行为契约
│   ├── modules/                         # 二级：分业务系统回归
│   └── integration/                     # 二级：B42、单机/联机、跨模块
├── tools/                               # 一级：构建、审计、校验、发布
├── docs/                                # 一级：架构、策划、变更及历史
│   ├── architecture/                    # 二级：目录/依赖/模块映射
│   ├── maintenance/                     # 二级：遗留代码与素材清理记录
│   ├── planning/                        # 二级：总体策划及子系统方案
│   └── history/                         # 二级：历史迭代文档
└── dist/                                 # 一级：不入库的构建产物
    └── workshop/                        # 二级：根部含 Contents, workshop.txt, preview.png
```

注：以上是**目标**，尚未把 1,448 个工坊文件移动。Git 本身不追踪空目录，实际迁移时由真实文件逐步形成目录，不提前建立大量无意义空文件夹。

## 二、业务模块（三级）内部统一四级结构

```text
src/modules/guild/
  client/          # UI/交互/客户端只读展示
  server/          # 业务权威、校验、持久化、奖励发放
  shared/          # 协议 DTO、常量、纯逻辑
src/modules/activity/
  client/
  server/
  shared/
src/modules/tasks/
  client/
  server/
  shared/
src/modules/mainline/
  client/
  server/
  shared/
```

- `assets/<module>/{textures,sounds,models}` 保存该系统拥有的资源，统一公共资产放 `assets/shared`。
- `config/defaults/<module>/` 放该模块公开配置；独立服务器数据目录不提交真实玩家隐私/账户存档。
- `tests/modules/<module>/` 放对应测试，**不要混入游戏自动加载目录**。

## 三、公共击杀 / 行为 / 条件到底放哪里？

### 公共代码归属（根据现有真实文件初判）

| 现有路径（均在 `42/media/lua/` 下） | 新仓库候选位置 | 原有职能及边界 |
|---|---|---|
| `server/MewrenActivity/MAC_KillRouter.lua` | `src/core/kills/confirmed-kill-feed.lua` | 分发已确认的击杀；**市场 YeseMarketServer 继续负责归属、防重复、支付**。内部 Tank/Boss 专用打击标记须拆到专有适配层后才能迁移 |
| `server/MewrenActivity/MAC_ActionCore.lua` | `src/core/actions/action-bus.lua` | 真实完成行为的广播；订阅者分别维护自己的任务进度、奖励和存储 |
| `shared/MewrenActivity/MAC_Conditions.lua` | `src/core/conditions/native.lua` + 专项谓词 | 包含一般任务条件与特殊僵尸判断；不要把 Boss 特例原封不动放公共条件层 |
| `shared/MewrenActivity/Events/MACE_BehaviorHooks.lua` | `src/core/actions/observers.lua` 的候选 | 原始成功操作的观察器；先核对客户端/服务端加载与防重复包装 |
| `shared/MewrenActivity/Mainline/MML_Objectives.lua` | `src/modules/mainline/shared/objectives.lua` | 主线自有的目标验证、完成条件 |
| `shared/MewrenActivity/Tasks/MAT_Core.lua` | `src/modules/tasks/shared/core.lua` | 每日任务状态、抽取、身份兼容等；并非全部通用，不能整体划入 core |
| `server/MewrenActivity/Tasks/MAT_Server.lua` | `src/modules/tasks/server/service.lua` | 每日任务进度、存档、额度、领奖 |
| `server/MewrenActivity/Events/MACE_Server.lua` | `src/modules/activity/server/service.lua` | 活动配置、事件进度、活动领奖 |
| `server/MewrenActivity/Mainline/MML_Server.lua` | `src/modules/mainline/server/service.lua` | 主线任务进度、持久化、解锁 |
| `server/MewrenLeaderboard/MewrenLeaderboard_KillTracker.lua` | `src/modules/leaderboard/server/kill-tracker.lua` | 排行榜生命周期、统计及持久记录；不能与一次确认击杀事件总线混为一谈 |

### 击杀的理想数据流

```text
游戏击杀事件
  → 现有服务端权威归属 / 防重复（YeseMarket）
  → core/kills: 统一发布“已确认击杀”
  ├─ modules/tasks: 判断每日任务目标、加进度
  ├─ modules/activity: 判断活动规则、加进度
  ├─ modules/mainline: 判断主线规则、加进度
  ├─ modules/leaderboard: 自己维护统计，不重复结算
  └─ modules/progression: 依据自身规则处理荣誉、奖励
```

### “任务完成”必须区分两件事

- `core/actions/`：发布**真实行为已完成**（如修理完成、制作成功、物资交付确认等），给各模块统一订阅。
- `modules/tasks/` 或 `modules/mainline/`：判断**这项任务是否完成**，更新进度、幂等发奖、保存存档；在完成并持久化后可向公共事件层发布任务完成事实，但**核心库不替代各任务系统发奖和存档**。

这符合现在 `MAC_ActionCore.lua` 的注释设计：“各消费者仍拥有自己的计数、窗口、奖励和持久交易协议”。

## 四、从整齐的源码结构映射回工坊目录

**核心做法：先移“仓库中的源码归属”，暂不改“生成后在游戏中的路径/文件名/字节”。**

例如 `src/modules/guild/server/MewrenGuild_Server.lua` 经 `config/build/path-map.json` 生成：
```
dist/workshop/Contents/mods/Mewren_ActivityCenter/
  42/media/lua/server/MewrenGuild_Server.lua
```

而 `src/core/kills/confirmed-kill-feed.lua` **初期仍输出到原来的** `42/media/lua/server/MewrenActivity/MAC_KillRouter.lua`，这样现有 `require "MewrenActivity/MAC_KillRouter"` 可以不改。之后只有在完成依赖审计时才更新运行时文件名和 require。

同理，资源从 `assets/` 映射回原来的 `42/media/textures/`、`common/media/sound/`、`models_X/`、`scripts/` 等，兼容旧材质 ID/脚本 ID。

### 迁移过程的硬性检查

1. **已完成**：先审计、设计映射并保留 main/workshop-latest 已发布工坊包。
2. **已完成**：1,448 个原工坊文件已整体按类别移动到 `src/`、`assets/`、`config/`、`third_party/`，逐文件映射输出，不存在输出冲突。
3. 构建后的相对路径与文件 SHA 必须与迁移前 0.9.12 冻结基线完全相同（仅目录搬迁阶段）。**即使改仓库结构，发布工坊二进制仍然零差异**。
4. **已完成**：整理分支已删除作为源码副本的旧工坊根目录；构建包仍输出全部原 B42 运行路径，避免两份源码并行。
5. 再对单项功能逐步处理逻辑去重与路径迁移，每项改动单独 PR、版本清单、单机和多人回归。
6. **仅整理分支已移走旧工坊源码树**；正式 main/workshop-latest 在多人验收和合并批准之前不会变更。
7. `workshop-latest` 始终由构建产生，使用固定输出 SHA 校验；**它是产物镜像，不是第二个可手工修改的源码库**。

## 五、迁移次序

- **第零步**：确认当前真正最新的可用源码（GitHub 0.9.12 可能落后于聊天中后续称号测试交付），建立固定 SHA 基线，不拿旧版覆盖新版。
- **第一步**：建立归属表，逐文件分配 `src/modules`、`src/core`、`src/integrations`、`third_party`；图片与音频映射 `assets/`。
- **第二步**：移项目管理和测试资料，再迁移一组纯业务模块并生成**字节一致的工坊包**。
- **第三步**：逐步迁移所有平级业务模块，处理混合的 `MewrenActivity`、`WinterHome`、`MewrenTrading`、`common/VCM`。
- **第四步**：公共层按调用关系拆分，把旧兼容代码按证据下线，单独回归存档与行为。
- **第五步**：完成构建迁移、发布镜像校验、模块化契约测试与正式服回滚方案。

**最终目标是文件真的被整理到分层目录，而不仅仅在文档里画漂亮树形图。** 当前版本已落实仓库的物理目录迁移；后续需要继续解决逻辑去重、废弃内容删除与原生游戏联机验收。
