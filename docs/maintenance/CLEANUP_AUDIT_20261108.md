# WinterHome-Core 仓库清理审计（2026-11-08）

> 只读基线：`main` 的 0.9.12 快照，及同版本用户提供的完整工坊包。本文是**静态审计与执行计划**，不是“已经删干净”的声明。不要把清理候选直接批量删除。
>
> 目标：将游戏运行代码、跨系统公共组件、第三方/兼容层、图像音频模型、测试和交付流程梳理成长期可维护的工程；**保持 B42.21.0、Workshop ID 3817841960、Mod ID Mewren_ActivityCenter、存档字段和现有玩法兼容**。

## 1. 基线核对与边界

- `main` 文件树约 **1,500 个文件**、**60,211,348 字节**（Git 文件大小之和；不含历史仓库体积）：包括 **488 个 .lua**、**629 个 .png**、**72 个 .glb**、**70 个 .ogg**。
- `01_Workshop_Upload_Mewren_ActivityCenter/` 含 **1,448 个发布文件**。对比 `workshop-latest` 分支去掉前缀后的 Git blob SHA，**1,448/1,448 全部相同，无新增/缺失/修改**（审计时点）。
- `main` 与 `workshop-latest` 的 Git 提交历史不同且目录根布局不同，这是源码分支与发布分支的设计差别；**不能直接 merge 两条分支来实现发布同步**。
- 现有 `tools/validate.py` 固定检查 `docs/release-0.9.12-manifest.json` 的逐文件 SHA-256；`tools/build.py` 会先调用它。任何游戏文件修改都必须同步生成新版本 manifest；不能用修改工具跳过核验。
- 本次审计未执行 PZ B42.21.0 原生引擎、多人联机或旧存档兼容验证；不能依据静态扫描断言某代码“在游戏里完全无效”。
- 本仓库 `main` 的静态快照不一定包含所有聊天中随后交付的称号渲染测试包；后续实施清理前必须**选定实际最新源码基线**，避免旧版本覆盖新修复。

## 2. 已核实的清理对象

| 优先级 | 文件/位置 | 核查证据 | 处理策略 |
|---|---|---|---|
| P1 | `42/media/lua/client/MewrenActivity/Mainline/MML_CasinoTestContext.lua` | 文件自述“Retired”，只含退役说明及 `return`；此前用于覆盖右键测试入口 | 清理候选。先搜索其它 `require` 与旧版兼容约束；发布整目录替换后做单机/多人菜单回归 |
| P1 | `03_Functions/功能组成清单.txt` | 文件顶部仍写“当前模组版本：0.9.8”，与 `VERSION/README` 的 0.9.12 不一致 | 更正“当前版本”并把“功能首次加入版本”独立记载 |
| P1 | `README.md`、`DELIVERY_STATUS.md` | 指向 `docs/history/pre-v0.9.12/`，实查当前文件树为 `docs/history/pre-v0.9.11/` | 修复失效链接、消除重复的当前部署说明 |
| P1 | `docs/release-0.9.12-manifest.json` + `tools/validate.py` | 构建绑定固定旧版 SHA，改源码后若不更新清单会失败 | 增加受控版本发布／清单生成流程，而不是取消校验 |
| P2 | `42/media/lua/client/gas_pump_patch.lua`、`single_player_bridge.lua`、`vehicle_ticket_patch.lua`、`42/media/lua/shared/bus_stop_bridge.lua` | 这些根路径文件是薄层 `return require` 转发到 `MewrenTrading/` | **不是已确认死代码**；在全库及外部依赖兼容审计后决定是否移除 |
| P2 | `42/media/lua/server/MewrenActivity/Mainline/MML_QuickClaimTest.lua` | 被 `MML_Server.lua` 直接 require；内部按 `quickClaimTest` 条件进入 | 保留，先核对测试配置是否可从生产流程剥离 |
| P2 | `42/media/lua/server/MewrenActivity/Mainline/MML_CasinoTest.lua` | 提供单机测试辅助函数，不是单凭名称即可断言无效 | 查找动态入口与测试配置，再决定是否迁出工坊 |
| P2 | 当前源码中的 `OnTick` / `EveryTenMinutes` 等处理器 | 有多个不同子系统注册事件，且部分兼容层也包含事件逻辑 | 建立事件注册表，记录回调频率、对象数量、服务端/客户端作用域；先测量后优化 |
| P3 | 完全相同的图片素材 | 精确 SHA-256 扫描发现 6 组重复，按重复拷贝合计约 **166,288 字节** | 仅在纹理路径、自动注册和跨模块引用可迁移后统一存放；不是性能优化首要目标 |

### 不得作为“Legacy 文件”直接删除的现行代码

- `42/media/lua/shared/MewrenNotice/Legacy/MNC_LegacyCore.lua`、`MNC_LegacyImage.lua`、`MNC_LegacyParser.lua`、`MNC_LegacyReaderHelpers.lua`：目前被公告、富文档、活动文本布局、客户端和服务端解析逻辑明确 `require`。名称虽为 Legacy，**实际在用**。
- `42/media/lua/client/MewrenSafehouse/LegacySelectorAPI.lua`：被 `MewrenSafehouse/AreaSelector.lua` 和 `MewrenSafehouse/Client.lua` 引用。**实际在用**。
- 原有 `common/java/Mewren_ActivityCenter_SteamBridge.jar`、VCM及 Bandits/第三方素材和署名文件：当前缺少足够证据证明可移除，不能误删，亦不能在无源码条件下声称可重建 Java 组件。

### 完全相同的图片组（复制内容的候选）

1. `Surface_Header.png`：`MewrenGuild/Template`、`MewrenMarket`、`common/media/textures/MewrenCharacterPanel` 三处。
2. `Byline_CN.png`：`MewrenActivity`、`MewrenGuild/Template`、`MewrenMarket` 三处。
3. `Byline_EN.png`：上述三处。
4. `UI_Coin.png`：`MewrenActivity` 与 `MewrenMarket`。
5. `42/icon.png` 与工坊根 `preview.png`：虽然二进制相同，但分别是游戏和工坊展示入口，**不建议为了去重而删除其中之一**。
6. `MewrenGuild/Guild_Name_CN.png` 和 `Guild_Name_EN.png`：当前二进制相同，但语义不同；应由美术/本地化规则决定是否合并。

> 资源是否“未引用”不能仅凭全局字符串搜索确定；游戏物品注册、纹理命名约定、模型/脚本元数据、动态字符串拼接、外部模组接口都可能构成实际引用。

## 3. 应建立的工程规则

1. **工坊路径原样有效**：保留 `Contents/mods/Mewren_ActivityCenter/{42,common}/media/` 的游戏加载约束；清理初期不批量搬迁 Lua。
2. **模块归属表**：为每个子系统登记入口脚本、服务端／共享文件、事件注册、使用的公共组件、纹理/音效/模型、外部前置、持久化存档键、网络命令、测试负责人。
3. **公共组件收敛**：HUD/窗口缩放、UI 样式、账户、权限、奖励、网络协议及数据存储有明确唯一维护位置；业务模块通过接口调用，避免互相复制改造。
4. **状态标签**：`ACTIVE`（在用）、`COMPAT`（兼容）、`TEST_ONLY`（测试）、`CANDIDATE`（待审计）、`RETIRED`（已退役且证据齐全）。文件名含 `Legacy/Patch/Bridge` 不等于 `RETIRED`。
5. **自动化检查**：至少检查 Lua 语法、JSON/XML、`require` 解析、资源/纹理键、网络消息路由、事件注册索引、模组身份、发布文件清单和重复资源候选。
6. **发布单向生成**：`main` 做唯一经校验的源码基线，自动打包并更新 `workshop-latest` 发布镜像；镜像分支不进行日常源码开发，不直接合并回 main。
7. **严格保留兼容**：不得未经专项回归修改账户/角色身份、贡献、公会、称号、交易、车位/车辆归属、安全屋、NPC 和已存档物品 ID、现有网络命令与沙盒变量。
8. **历史可追溯**：移除的文件写明“何时、为何、替代者、验证结果”；历史版本从 Git tag/commit 获取，必要文档归 `docs/history/`，不长期混放在运行目录。
9. **证据分层**：静态代码证明、模拟契约测试、单机游戏内测试、多人测试服测试、正式服验收分别记录，不能用前两者冒充后者。

## 4. 分阶段执行与验收

### 阶段 A：冻结基线、做索引（不动运行代码）

- 确认最新工坊源码版本、当前分支提交与 `workshop-latest` 的完整镜像。
- 输出 `docs/architecture/MODULE_MAP.md`、系统间依赖图、事件清单、资源引用表、存档键与网络协议索引。
- 修正过时文档链接、归档旧说明；恢复所有可运行的回归脚本入口。
- 验收：每个源文件有模块归属；当前发布校验与工坊镜像一致；所有旧功能均仍存在。

### 阶段 B：低风险清理（每项独立 PR）

- 先处理明确退役且无人引用的入口、坏链接、旧临时产物、真正冗余的资源拷贝。
- 每项都提供候选证据、替代路径、测试结果、回退方式；不跨多个系统同时清理。
- 验收：文件差异与删除名单完全吻合；构建/静态检查通过；涉及 UI、单机/联机/第三方接口者执行对应实测。

### 阶段 C：公共层与性能整理

- 绘制 HUD/窗口、账户与角色身份、权限、消息总线、存储、事件注册的实际依赖图。
- 按最小接口迁移重复逻辑，明确服务端权威与客户端只读展示的边界。
- 记录每帧/每 tick 函数的频率、调用数与耗时；未经测量不以“优化”为由删核心逻辑。
- 验收：关键业务、存档迁移、事件订阅无回归；无重复挂载和残留旧实现。

### 阶段 D：发布链与长期开发约定

- 按模块做可重复的检查任务；工具统一放 `tools/`、测试逐步收敛 `tests/`、生产用发布目录保持游戏原生结构。
- 每次发布由 `main` 的固定提交生成 manifest、ZIP、SHA-256；仅校验/复核后更新 `workshop-latest`。
- 逐版本补齐变更日志、模块影响、数据兼容检查与回滚方案。

## 5. 当前结论

**可立即做文档修复、依赖/资源索引；暂不删核心 Lua、未证实无用的素材、历史兼容接口。**
现行 0.9.12 发布镜像经 Git blob 对比与 main 对应子目录一致；不能把“Git 分支历史分叉”误当成“工坊内容不同步”。

## 更新：结构迁移已实施（2026-11-08）

- 实际移动 1,448 个原工坊文件，1,448/1,448 Git blob SHA 对比一致，旧工坊源码目录仅在整理分支中移除。
- 另归档 23 个历史维护/测试/配置文件，改为 docs、tests 与 config/server-examples；重写 README、DEPLOYMENT、VALIDATION 以匹配当前目录。
- 增加 config/build/path-map.json、tools/validate.py、tools/build.py 和 GitHub Actions，首次自动构建检查成功。
- 增加 tools/audit.py：资源精确重复、require 解析、事件注册与 Legacy 命名统计；**不依据名称自动删除**。
- 游戏运行逻辑未改变；历史称号渲染试验包未自动并入整理基线。下一阶段才是经过专项测试的运行时代码/素材淘汰。
