# WinterHome-Core 存储规范 v1（单服单世界扁平架构）

- **适用版本**：`WinterHome-Core`（基线 `0.9.51` / 上游 `0c39d2b` 及后续存储规范化版本）
- **运行环境**：Project Zomboid Build 42.23.0（Linux / Pterodactyl，单服单世界）
- **核心目标**：所有 WinterHome-Core 业务存档与可编辑配置统一收口至 `<ModStorage>/` 扁平目录（一模块一目录），彻底摆脱旧 `GlobalModData` 单点膨胀与散落路径，保证资产完整性、可回滚性与零新增轮询。

## 1. `<ModStorage>/` 扁平目录规范（15 个规范目录）

| 目录 | 负责模块 / 职责 | 持久化策略 |
| --- | --- | --- |
| `currency/` | 6 币种统一主账本（`coins`, `mew_coins`, `guild_contrib`, `casino_chips`, `recipe_pages`, `research_data`） | A/B 双槽 + `.tx` + 脏账侧车 |
| `market/` | 市场全局桶、玩家桶、`market/tables/` 统一导入导出表与 `_bucket_index.json` | A/B 双槽（高价值桶）+ 单文件 |
| `guild/` | 公会注册表 `registry.json`、贡献双槽账本、可编辑配置 `shop.txt` / `weekly_activity_config.json` / `recovery/` | 单文件 + A/B 双槽（贡献账本） |
| `casino/` | 赌场主账本 `accounts`（含 `accounts_character_test`）与骰宝 `craps` | A/B 双槽 + `.tx` 恢复锁 |
| `handbook/` | 手册配置与进度数据 | 单文件 |
| `activity/` | 活动中心账户 `accounts`、事件 `events/`、流水日志分片、`config.json` | 单文件 + A/B 双槽（分片账本） |
| `safehouse/` | 安全屋房间标签配置 `SafehouseRoomTags.txt` 及相关数据 | 单文件 / 文本配置 |
| `progression/` | 成长/称号/外观配置（`config.json`, `titles.json`, `appearance_config.json`）及 `WH_Store` 双槽账本 | A/B 双槽 + 配置 JSON |
| `leaderboard/` | 排行榜与统计快照 | 单文件 |
| `character/` | 角色档案 `profiles` 与 NPC 服务 `npc_services` | 单文件 |
| `settlements/` | 聚落/据点相关持久化数据 | 单文件 |
| `notices/` | 公告模块可编辑文本与配置数据 | 单文件 / 文本配置 |
| `tx/` | 跨模块业务事务锁（`.biztx`） | 文本事务标记 |
| `logs/` | 审计与运行日志归档 | 文本/JSON 日志 |
| `backup/` | 离线冷备（`backup/<id>_index.json` + 分片）、迁移命令 `migration_command.txt`、命令锁 `migration_command_lock.txt`、维护锁 `migration_maintenance.lock`、迁移报告与清理结果 | 文本锁 + 分片冷备 JSON |

> **禁止事项**：单服单世界架构下，不再新增 `worlds/<namespace>/...` 嵌套目录；旧版 `worlds/<ns>/...` 仅在迁移阶段作为只读历史来源识别并提升至扁平规范目录。

## 2. 外部可编辑配置与图片媒体边界

### 2.1 模块内可编辑配置（统一位于 `<ModStorage>/`）
- 活动中心：`activity/config.json`、`activity/events/...`
- 公会商店与周活跃：`guild/shop.txt`、`guild/weekly_activity_config.json`、`guild/recovery/...`
- 安全屋房间标签：`safehouse/SafehouseRoomTags.txt`
- 成长/称号/外观：`progression/config.json`、`progression/titles.json`、`progression/appearance_config.json`
- 公告文本配置：`notices/...`
- 市场导入导出表：`market/tables/`（`ManagedCatalog.txt`、`AnimalCatalog.txt`、`VehiclePool.txt`、`FurnitureCatalog.txt`、`AccountBalances.json`、`MewCoinAccounts.json`）

> 读取顺序严格遵循：**优先读取 `<ModStorage>/` 规范路径**；仅当规范文件不存在时，执行一次只读回退读取旧 `Zomboid/Lua/` 路径；若规范文件已存在但损坏或不可读，直接失败关闭，绝不静默回退旧文件。

### 2.2 `Zomboid/Lua/` 外部图片媒体白名单（仅保留 2 个目录）
由于 PZ 引擎贴图加载限制，`Zomboid/Lua/` 下仅保留以下 2 个 PNG 媒体目录：
1. `Zomboid/Lua/activity/`（只读回退兼容旧路径 `MewrenActivityCenter/activities/images`）
2. `Zomboid/Lua/notices/`（只读回退兼容旧路径 `MewrenActivityCenter/notices/images`）

## 3. 绝对不可触碰红线

以下目录、键名与外部模组严禁被 WinterHome-Core 存储迁移器或清理器修改、覆盖或删除：
- `VCMVehicleStorage/` 目录及所有 `VCM*` GlobalModData 键（车辆永久档案红线）
- Project Zomboid 原版存档数据
- 独立外部模组：`Weapons`、`WorldEvents`、`KeepGear`、`ServerGameplayExpansion`

## 4. M1 / M2 资产安全与事务锁语义

1. **A/B 双槽原子写（`WH_Storage.saveDualSlot`）**：
   - 先写 `<key>.tx = PENDING:<seq>` -> 写目标槽位 `_0.json` 或 `_1.json` 并回读校验 -> 写 `<key>.tx = OK:<seq>`。
   - 若 `<key>.tx` 存在未解除的 `LOCKED:`、`PENDING:` 或损坏状态，或内存中存在因 `setPersistentLock()` 写盘失败产生的粘性保护锁，普通 `saveDualSlot()` 一律拒绝覆盖；跨账户 `.tx` 写入或失败的管理员覆盖尝试均不会提前抹除粘性锁，仅显式管理员恢复流程（`opts.allowLockedOverride = true`）在 Phase 3 `OK:<seq>` 真正提交成功后才解除。
2. **跨模块业务事务锁（`WH_Storage.beginBusinessTx` / `finishBusinessTx`）**：
   - 在任何跨账本资产变动（如赌场与骰宝结算）前先落盘 `tx/<key>.biztx = OPEN:...`，双账本提交完成后再写入 `CLOSED:...`。
   - 若部分提交失败（例如赌场账户已落盘而骰宝槽位写失败），立即冻结牌桌、写入 `casino/craps.tx = LOCKED:...`，禁止普通世界存盘覆盖、禁止所有玩家下注/加注/撤注/掷骰/离桌/关桌维护、并跳过赌场公共恢复入口中的 `craps:*` 托管筹码（不影响其他赌场游戏的一次性开机恢复）。
3. **只读核验与维护锁门禁**：
   - 迁移前后的 6 币种对账强制走纯只读接口（`loadDualSlotReadOnly`、`WH_Store.loadReadOnly`、`MewrenGuildServer.currencyShopTotalsReadOnly`），严禁产生任何写盘或槽位补全副作用；公会接口缺失、异常或存在未决交易一律归类为 `unverifiable`（阻断）。
   - 启动迁移命令失败后标记为 `FAILED:`（而非 `DONE:`）并落盘 `backup/migration_maintenance.lock`；只要维护锁未解除，即使执行只读 `DRY_RUN` / `BACKUP` 成功，启动门禁依然阻断业务模块初始化。

## 5. 数据保留与清理策略（Retention Policy）

为防止历史流水无限膨胀并严格保护玩家资产与取证数据，保留策略分为三类：

1. **已接入运行的按需清理（通过 `WH_StorageMigration.runRetentionCleanup()` 调用并校验落盘）**：
   - 市场过期账户流水：`YeseMarketServer.SweepStaleAccountFlowLedgers()`（清理超期流水条目）+ `YeseMarketServer.PersistDirtyBuckets()`。
   - 市场已终态结算求购单：`YeseMarketServer.PruneSettledBuyOrders()` + 脏桶持久化校验。
   - 赌场终态已结算彩票：`MewrenCasino.Services.pruneTerminalTickets()`（返回 `deleted, stripped, remaining`；任一 `> 0` 时调用 `MewrenCasino.Accounts.saveDb()` 并校验落盘结果）。
2. **建议后续维护窗口按需规划的归档项（当前未自动删除）**：
   - `<ModStorage>/logs/` 下超期历史运行与审计文本日志（建议由运维按月离线打包归档）。
   - 已关闭的历史 `.biztx` 事务记录（默认保留作审计依据，可在离线维护窗口核验后人工归档）。
3. **永久禁止自动清理的数据**：
   - 全部 6 币种玩家主账本、公会注册表与成员贡献、市场有效在售/求购单、角色档案、成长与称号进度。
   - `<ModStorage>/backup/` 下的离线冷备索引与分片（`backup/<id>_index.json` 与 `backup/<id>_part_*.json`）。
   - `VCMVehicleStorage/` 及所有 `VCM*` 车辆档案与外部独立模组数据。

> **零轮询红线**：严禁在运行时新增周期性磁盘轮询；恢复锁状态通过内存缓存 `persistentLockCache` 维护，空闲牌桌 250ms tick 保持 0 磁盘读取。
