# WinterHome-Core 存储规范化审计、发布与 B42.23.0 实机预检清单

> **验证边界声明**：当前开发与复审阶段的自动化测试及独立反例均在隔离的标准 Lua 5.1 / 5.3 模拟环境中完成，**尚未在 Project Zomboid Build 42.23.0 原生 Kahlua 服务端与真实生产存档上执行**。正式上线前，必须逐项完成本清单中的测试服实机预检。

## 1. B42.23.0 原生 Kahlua 实机预检清单（上线前必做）

请在**独立测试服（复制一份脱敏/测试存档，严禁直接动生产存档）**上逐项验证并勾选：

- [ ] **1.1 `getModStorage()` 目录枚举 API 实机核验**：
  - 验证 B42.23.0 原生 Kahlua 环境中 `getModStorage()` 提供的枚举方法是 `listFiles(dir)` 还是 `getFileList(dir)`，返回值是 Lua table 还是 Java `ArrayList`（`userdata` 且带 `:size()` / `:get(i)`）。
  - 确认 `WH_Storage.listFiles("activity/events")` 在空目录返回 `{}, nil`，在有文件目录准确返回全部文件名，**不触发 `list_files_unsupported` 或 `list_files_invalid_format`**。
- [ ] **1.2 大型赌场账本冷备分片实机压测**：
  - 使用接近生产规模（> 1 MB）的 `MewrenCasino_V2` 测试存档运行 `BACKUP` + `MIGRATE`。
  - 确认 `backup/<id>_index.json` 与 `backup/<id>_part_*.json` 下所有嵌套分片单文件均 < 256 KB、无 Kahlua 字符串/栈溢出，且 `tools/storage_migration_audit.py` 校验分片完整性与指纹通过。
- [ ] **1.3 Kahlua 语法与禁用函数实机加载无报错**：
  - 服务器完整冷启动至 `SERVER STARTED`，检查 `server-console.txt` 无 `WH_Storage` / `WH_StorageMigration` / `WH_Currency` / `KnoxGamble_CrapsServer` / `Accounts` 报错或 `nil` 索引异常。
- [ ] **1.4 业务模块启动顺序核验**：
  - 确认 `WH_StorageMigration.ensureStartupMigration()` 在 `MAC_Server.initialize()` 与 `command_router.onInitGlobalModData()` 之前执行；构造失败命令时，市场与活动模块均中止初始化且重启后保持阻断。
- [ ] **1.5 6 币种全量对账实机核验**：
  - 执行 `DRY_RUN`（迁移前预期 `pending`）-> `BACKUP` -> `MIGRATE` -> `DRY_RUN`（迁移后预期 `verified`），核对 `backup/migration_report.json` 中 `coins`、`mew_coins`、`guild_contrib`、`casino_chips`、`recipe_pages`、`research_data` 6 个币种全部为 `verified`，且在线/离线玩家抽样核对余额一致。
- [ ] **1.6 性能与零轮询核验（模拟多玩家 / 空闲牌桌）**：
  - 开启骰宝牌桌后观察服务端 TPS 与磁盘 IO，确认空闲牌桌 250ms tick 不触发重复 `casino/craps.tx` 磁盘读取；无新增后台轮询任务。
- [ ] **1.7 外部可编辑配置与 2 个 PNG 媒体目录核验**：
  - 修改 `<ModStorage>/activity/config.json`、`notices/`、`guild/shop.txt`、`guild/weekly_activity_config.json`、`safehouse/SafehouseRoomTags.txt`、`progression/config.json`，验证读取正常。
  - 验证 `Zomboid/Lua/activity/` 与 `Zomboid/Lua/notices/` 下活动海报与公告图在客户端正常显示。
- [ ] **1.8 红线资产完整性核验**：
  - 核对 `VCMVehicleStorage/` 与 `VCM*` GlobalModData 文件哈希与迁移前逐字节一致。
  - 核对 `Weapons`、`WorldEvents`、`KeepGear`、`ServerGameplayExpansion` 功能与存档无任何异常。
- [ ] **1.9 B42.23.0 `getModStorage()` 多字节 UTF-8 与大行读写实机核验**：
  - 在原生 Kahlua 中用含中文角色名、公会名、商品标题的记录执行写入与回读，确认无乱码、无行截断、无编码不一致导致的校验失败。
- [ ] **1.10 真实多人断线、日常定时重启与 `OnSave` 生命周期核验**：
  - 模拟玩家交易/下注后正常下线与 Pterodactyl 日常重启，确认 `PersistDirtyBuckets`、货币脏账侧车与双槽 `.tx` 提交完整落盘，无资产回滚或残余 `PENDING:`。
- [ ] **1.11 旧路径只读回退与损坏主文件失败关闭实机核验**：
  - 验证 `<ModStorage>/market/tables/` 与可编辑配置在主文件缺失时可只读读取旧 `Zomboid/Lua/` 文件；在主文件存在但损坏时直接报错阻断，绝不静默回退旧文件。
- [ ] **1.12 货币与骰宝异常恢复锁实机演练**：
  - 在测试服触发 `currency/<玩家>.tx` 与 `casino/craps.tx` 恢复锁，确认正常存盘不解锁、二十一点等其他赌场游戏不重复退款，并通过 `WH_Currency.clearRecoveryLock` 与管理员核查流程演练完整恢复。
- [ ] **1.13 按需留存清理 `runRetentionCleanup()` 实机核验**：
  - 在测试存档上执行 `WH_StorageMigration.runRetentionCleanup()`，确认过期市场流水、已终态求购单与赌场终态彩票正确清理并落盘，且活跃余额与未结算挂单零受影响。
- [ ] **1.14 完整仓库发布校验 `tools/validate.py` 通过**：
  - 在包含全部二进制贴图/音频资产的完整仓库检出目录中运行 `python3 tools/validate.py`，确认 manifest 哈希、路径映射、JSON 与 Lua 语法 100% 通过后再打包上线。

## 2. 离线迁移审计脚本执行检查

每次在测试服或正式服执行 `DRY_RUN` / `BACKUP` / `MIGRATE` / `PRUNE` 后，运行只读离线审计工具检查 `<ModStorage>/` 健康度：

```bash
python3 tools/storage_migration_audit.py /path/to/ModStorage --json
```

通过标准（退出码 `0`）：
- `maintenance_lock.locked == false`（迁移完成后）
- `command_lock.failed == false` 且 `command_lock.in_progress == false`（含 `backup/migration_command.txt` 与 `backup/migration_command_lock.txt`）
- `active_tx_locks == 0` 且 `active_biztx_locks == 0`
- `dual_slot_errors == 0`（A/B 双槽 `_seq` 与 `.tx` 提交序号完全一致）
- `cold_backups_checked >= 1`（存在冷备时索引、分片、字节数与指纹全部校验通过）
- `migration_report.overallStatus == "verified"` 且 `currencyReconciliationStatus == "verified"`（迁移完成后）
- `vcm_redline_violations == 0`
- `legacy_worlds_dirs == 0`（无新增嵌套目录）

## 3. 生产发布窗口与回滚清单

### 3.1 发布前（停服窗口）
1. 提前公告停服维护，确认在线人数为 `0` 后通过 Pterodactyl 停止服务器。
2. 完整打包备份 `Saves/Multiplayer/<server>/`、`<ModStorage>/` 及 `Zomboid/Lua/`（记录 SHA-256 并异地留存）。
3. 部署新版本 `WinterHome-Core`（不删除任何旧存档）。
4. 按 `DRY_RUN`（迁移前）-> `BACKUP` -> `MIGRATE` 分步执行，迁移完成后运行 `tools/storage_migration_audit.py` 确认退出码为 `0`。
5. **严禁在上线当天执行 `PRUNE`**：至少保留旧 GlobalModData 只读观察 **7 天**，确认全服无资产异常后再安排独立维护窗口执行 `PRUNE PRUNE_LEGACY_VERIFIED JOB=<自定义ID>`。

### 3.2 触发回滚条件（满足任一条立即回滚）
- `ensureStartupMigration()` 返回失败或维护锁持续生效。
- `backup/migration_report.json` 在迁移后出现任何非 `verified` 状态（`pending` / `unverifiable` / `mismatch` / `blocked`）。
- 实机出现 `WH_Storage` IO 报错、Kahlua 异常、或任意玩家 6 币种余额/公会/赌场资产对不上。
- 发现任何 `VCM*` 车辆档案异常。

### 3.3 回滚操作
1. 立即停服，保留现场 `<ModStorage>/backup/` 与 `server-console.txt` 日志。
2. 恢复停服前整服冷备与上一版 `WinterHome-Core`。
3. 清空或注释 `backup/migration_command.txt`，重启并抽查玩家资产与车辆档案。
