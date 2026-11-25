# WinterHome Safehouse 引擎补丁 v2（Project Zomboid B42.22.2）

Project Zomboid **B42.22.2** 的 `projectzomboid.jar` 已启用官方 JAR 数字签名（`META-INF/PROJECTZ.SF` / `PROJECTZ.EC`），直接修改 JAR 内 `.class` 文件会破坏签名并触发 `SecurityException`。

因此，本版本改用与正式服现有 `Mewren_SteamIdentity.jar`、`MewrenSaveGuard.jar` 一致的 **JVM `-javaagent` 运行时字节码转换方案**（`WinterHomeSafehouseAgent.jar`），**完全不修改原版 `projectzomboid.jar`**。

## 三种部署模式兼容性

1. **纯工坊 Lua 模式（未挂载 Java Agent）**
   - 已完整修复安全屋登录续期（事件驱动 `OnClientCommand` + `EveryOneMinute` + `OnServerStartSaving`）、外部管理员转让/变更对账、安全屋与复活审计日志（`writeLog("Safehouse", ...)` / `writeLog("SafehouseRespawn", ...)`），以及单安全屋场景下选择死亡点/城镇复活不再被原版强制劫持回安全屋。
2. **仅服务端挂载 `-javaagent`（推荐，40+ 人正式服无需玩家手动安装客户端补丁！）**
   - 在纯 Lua 能力基础上，服务端获得：
     - `GameServer.receivePlayerConnect` 即时登录续期事件 `OnWinterHomePlayerLogin`
     - `SafeHouse` 创建/修改/删除/到期回收与管理员转让的精确事件 `OnWinterHomeSafehouseMutation`（管理员转让自动续期 `lastVisited`）
     - 权威服务端复活入口 `CreatePlayerPacket.processServer` → `HousingBridge.resolve`：彻底移除原版无条件安全屋覆盖、修复原版 W/H 坐标对调、支持多安全屋精确指定复活（`WHSH:area:x:y:w:h`）、支持安全屋中心格被遮挡时自动就近寻找合法空地（不再踢出玩家）、支持断线重连/重启后的持久化死亡点复活、并输出 `SafehouseRespawn` 完整诊断日志。
3. **服务端 + 客户端均挂载 `-javaagent`**
   - 额外启用客户端单安全屋进入/搜刮策略、客户端 `IsoWorld.init` 区块预加载修复及多安全屋聊天切换。

## Linux 正式服部署步骤

1. 将交付包中的 `WinterHomeSafehouseAgent.jar` 上传至服务器目录（例如 `/home/container/WinterHomeSafehouseAgent.jar`）。
2. 编辑服务器 `ProjectZomboid64.json`，在 `vmArgs` 数组中新增一行（与 `Mewren_SteamIdentity.jar` 同级）：
   ```json
   "-javaagent:/home/container/WinterHomeSafehouseAgent.jar"
   ```
3. 重启服务端，检查启动日志：
   - 控制台应输出：`[WinterHomeSafehouseAgent] v2.0.0 (B42.22.2) attached via -javaagent`
   - `Zomboid/Logs/*_Safehouse.txt` 应输出：`event=ENGINE_STATUS ... engine=true engineVersion=2 ...`
4. 如需回滚，只需删除 `ProjectZomboid64.json` 中该行并重启，原版 `projectzomboid.jar` 始终保持原样未修改。

## 从源码重新构建（JDK 21/25 + Python 3）

```sh
python3 engine_patch/build_agent.py \
  --game-jar /path/to/B42.22.2/projectzomboid.jar \
  --asm-jar /path/to/asm.jar \
  --asm-tree-jar /path/to/asm-tree.jar \
  --output dist/WinterHomeSafehouseAgent.jar
```
