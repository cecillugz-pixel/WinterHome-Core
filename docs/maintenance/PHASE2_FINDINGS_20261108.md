# 第二阶段｜旧入口与事件扫描结果（2026-11-08）

基线：`main` 的 0.9.12，整理分支 `maintenance/phase2-legacy-and-events-20261108`。结果来自 `tools/phase2_audit.py`、人工读取关键 Lua 和 GitHub Actions 自动构建。**静态记录不等于多人运行时采样**。

## 已执行的安全清理

- **保留旧工坊 1,448 条运行输出路径**，原内容 SHA-256 校验通过。Mod ID、Workshop ID、装备称号、数据存档和奖励逻辑未改变。
- 将 `MML_CasinoTestContext.lua` 从 `src/modules/mainline/client/` 移至 `src/integrations/legacy/42/client/MewrenActivity/Mainline/`。这不是删除：它是明确的**旧右键测试菜单屏蔽占位**，直到确认没有其它旧模组需要 shadow 时不可移除工坊输出。
- 将 `MewrenBandit/InteractionUI.lua` 与 `MewrenIntegrated/NPC/InteractionUI.lua` 的相同源代码合并；`Theme.lua` 同理，共**净减两个重复源文件**，但仍从一份源文件生成各自两个原运行路径。
- 新建逐入口审计 `tools/phase2_audit.py` 及 6 项单元测试，CI 构建通过。

## 真实静态数量

| 指标 | 结果 | 说明 |
|---|---:|---|
| 工坊 Lua 输出路径 | 483 | 游戏加载路径，不是物理源文件数 |
| 不重复的 Lua 源文件 | 480 | 上述 NPC 去重后 |
| 纯 `return require` 旧兼容转发入口 | 107 | **107 个目标均能在包内找到**，不等于 107 个可删文件 |
| 只执行 `return` 的占位入口 | 1 | `MML_CasinoTestContext`，已保留在兼容层 |
| 文字扫描的 `require` | 1,259 | 包括潜在注释/字符串假阳性 |
| `Events.*.Add` 匹配 | 242 | 不代表 242 个重复事件 |
| `OnTick` 匹配 | 36 | 客户端18、服务端18；部分是先加后移除的一次性引导 |

工具本次**自动批准删除数为 0**：只是暂未找到足够理由去删除游戏运行路径，不能把“代码已不属于业务层”当成“游戏中已经不使用”。

## 实际检查：几个值得纠正的误判

1. **VCM 的两个 OnTick 并非重复常驻**：`common/media/lua/client/VCMClient.lua` 首帧注册 `VCM.AfterGameStart`，在其回调中注册真正的 `VCM.trackVehicleStateTick`，并 `Events.OnTick.Remove(VCM.AfterGameStart)`。如果直接删除任意一个就可能破坏初始化。
2. **击杀服务端两个 OnZombieDead 不应直接合并**：交易站 `MewrenTrading/command_router.lua` 负责原权威奖励归属；`MAC_KillRouter` 有 `marketEnabled()` 门槛，市场工作时不发布原生死亡 fallback。请保留原“市场判定 → 公共发布 → 任务/活动/主线订阅”关系。
3. **赌场服务器 9 处 OnTick，不等于9套同一逻辑**：棋牌/轮盘/骰子/老虎机/麻将/扑克等各有不同会话与计时；`BoardServer` 约 500ms 常规 tick、`Craps/Darts/Roulette` 约 250ms、`SlotServer` 约 1000ms；麻将和扑克需要连续的 AI/操作循环。优化须对照真实活跃桌数和时间预算，不能直接合并删除。
4. **交易站 OnTick 是后续性能检查优先目标**：`MewrenTrading/command_router.lua` 每帧调用 `MaybeProcessTradeExpiryIndex()`（内部具有下一次检查时间门槛），以及 `ProcessLowPriceListingRecycles()`。后者逐次访问交易数据桶/回收队列。在无活跃队列时值得验证是否有多余开销；不能草率统一改为低频，因为到期积压每轮最多处理数量受限，降频可能延迟结算。
5. **NPC 的 OnTick/OnZombieCreate**：`MewrenBandit/StationaryServer.lua` 仍有退役旧载体的处理；`LEGACY_CARRIER_RETIRED` 日志恰恰表明需要检查旧实体清理，不能按文件名删除。

## 下一批真正修改运行时逻辑前的验收

- **候选 A（交易站）**：在本地主持多人测试中记录到期处理函数的实际每秒调用、队列规模、单次耗时与峰值处理量；区分正常定时器检查和每帧遍历大列表。只在有量化证据时制定节流／空队列快速返回补丁。
- **候选 B（赌场）**：活跃桌数为零/一/多桌时单独测 Mahjong/Poker/Board/Craps/Slot 的 tick 调用频率与服务器耗时；不牺牲 AI、下注回合计时和退款恢复。
- **候选 C（旧兼容）**：逐路径审核旧 `require` 调用、第三方依赖和 PZ Lua 自动加载优先级；确认可以删除后独立提高版本号并重建发布清单，明确被删除的**工坊输出路径**，而非只删除 src 的一份拷贝。

以上 A/B/C 涉及游戏运行逻辑的清理须另起 PR，经静态+游戏内验收后合并；本次 PR 保持工坊字节零差异。回退到本次主分支基线可直接恢复全部兼容路径。

## 自动化证据

- 构建入口：`python tools/validate.py`、`python tools/audit.py`、`python tools/phase2_audit.py`、`python tools/build.py`
- 单元测试：`python -m unittest discover -s tests/architecture -p 'test_*.py'`
- CI 运行：`https://github.com/cecillugz-pixel/WinterHome-Core/actions/runs/42440287529`
- 工坊 ZIP SHA-256 前缀：`6646a008e768`（与上阶段冻结 0.9.12 发布快照一致）
