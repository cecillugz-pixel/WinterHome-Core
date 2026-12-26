# WinterHome-Core 存储运维一页纸（Pterodactyl 面板管理员手册）

本手册面向冬日之家服务器管理员，覆盖日常配置修改、图片放置、离线迁移命令、锁状态排查与紧急回滚。

## 1. 日常配置与图片放在哪里？

- **可编辑业务配置（改完按模块热更新或重启生效）**：全部位于 `<ModStorage>/` 下对应模块目录：
  - 活动中心：`activity/config.json`、`activity/events/`
  - 公告文本配置：`notices/`
  - 公会商店：`guild/shop.txt`
  - 公会周活跃：`guild/weekly_activity_config.json`
  - 安全屋房间标签：`safehouse/SafehouseRoomTags.txt`
  - 成长 / 称号 / 外观：`progression/config.json`、`progression/titles.json`、`progression/appearance_config.json`
  - 市场导入导出表：`market/tables/`（`ManagedCatalog.txt`、`AnimalCatalog.txt`、`VehiclePool.txt`、`FurnitureCatalog.txt`、`AccountBalances.json`、`MewCoinAccounts.json`）
- **活动与公告 PNG 图片**：仍放在 `Zomboid/Lua/activity/` 与 `Zomboid/Lua/notices/`（无需改名，旧路径保留只读兼容）。
- **绝对不要手动删除或移动**：`VCMVehicleStorage/` 及任何 `VCM*` 文件。

## 2. 离线迁移标准流程（通过 `backup/migration_command.txt` 一次性执行）

> **重要前提**：执行迁移或清理前，请先通过 Pterodactyl 面板**停服并做完整服务器冷备**，确认无玩家在线。

在 `<ModStorage>/backup/migration_command.txt` 写入**单行命令**后启动服务器，启动阶段会在业务模块加载前自动执行一次并写回结果标记：

| 步骤 | 写入 `backup/migration_command.txt` 的命令 | 作用与预期结果 |
| --- | --- | --- |
| 1. 迁移前只读体检 | `DRY_RUN JOB=20261220_01` | 纯只读扫描历史数据并生成 `backup/migration_report.json`，**不改任何存档**；**迁移前**报告状态预期为 `pending`（因旧档尚未迁入），**迁移后**再次执行预期为 `verified` |
| 2. 离线冷备 | `BACKUP 20261220_pre` | 将历史权威 GlobalModData 分片备份至 `backup/20261220_pre_index.json` 与 `backup/20261220_pre_part_001.json`...（单片 < 256 KB） |
| 3. 全量迁移 | `MIGRATE 20261220_pre` | 加维护锁 -> 执行业务与 6 币种离线迁移 -> 自动只读对账 -> 全量 `verified` 后释放维护锁 |
| 4. 清理旧档（可选，谨慎） | `PRUNE PRUNE_LEGACY_VERIFIED JOB=20261227_01` | 仅在迁移报告 `verified` 且通过实机观察期后执行，结果写入 `backup/migration_prune_result.json` |

- **防重放机制**：命令执行成功后文件自动改写为 `DONE:<cmd>:<fp>:OK:<ts>`；若需再次运行同一命令，只需更换新的 `JOB=<自定义ID>`。
- **失败保护**：命令执行失败时文件自动改写为 `FAILED:...` 并启用 `backup/migration_maintenance.lock`，**下次重启不会自动放行开服**，防止带病启动。

## 3. 常见锁状态排查与处理

### 3.1 维护锁（`backup/migration_maintenance.lock`）
- 内容为 `LOCKED:<原因>:<时间戳>` 时，所有资产写入与业务预加载会被阻断（即使再跑一次 `DRY_RUN` 成功也不会自动解除）。
- **处理步骤**：
  1. 用离线审计脚本检查原因：`python3 tools/storage_migration_audit.py <ModStorage路径>`。
  2. 查看 `backup/migration_report.json` 与服务器日志定位失败项。
  3. 修复问题后，可在锁定的副本上使用新 `JOB` 重跑 `DRY_RUN`；成功只代表预检完成，不代表维护锁解除。现有维护锁会使新的 `MIGRATE` 返回 `maintenance_already_locked`，不要直接重试迁移或手工删除锁。
  4. 保留失败现场和命令锁；在隔离环境中恢复迁移前的完整冷备，部署经验证的修复版本，重新从 `DRY_RUN` 开始。确认冷备一致性和预检结果后，才可按标准流程重新迁移。

### 3.2 骰宝持久化恢复锁（`casino/craps.tx`）
- 若双账本部分提交失败，骰宝牌桌会自动冻结并在 `casino/craps.tx` 写入 `LOCKED:craps_partial_commit:<玩家>`。
- 锁定期间：正常世界存盘不会覆盖该锁，玩家无法下注/撤注/掷骰，赌场公共恢复入口也不会误退骰宝托管筹码（二十一点/扑克等其他游戏不受影响）。
- **处理步骤**：停服核对 `casino/accounts_*.json` 与 `casino/craps_*.json` 中该玩家的筹码托管记录，确认账实一致后走管理员核查恢复流程解除锁。

### 3.3 货币账户恢复锁（`currency/<玩家>.tx`）
- 出现 A/B 槽位异常或不确定写入时，单个玩家货币账户进入恢复锁（仅影响该玩家，不影响全服）。
- 管理员核对日志与双槽文件后，通过服务端管理员解锁接口 `WH_Currency.clearRecoveryLock(playerOrKey)` 自动重载磁盘权威数据并解除锁。

## 4. 紧急回滚步骤

1. 立即通过 Pterodactyl 停止服务器，禁止玩家上线。
2. 保留当前 `<ModStorage>/backup/` 目录作为事故取证副本。
3. 使用迁移前制作的整服冷备恢复 `Saves/Multiplayer/<server>/` 与 `<ModStorage>/`。
4. 确认 `backup/migration_command.txt` 已清空或注释（`#`），再启动服务器核验玩家余额与车辆档案（`VCM*`）。
