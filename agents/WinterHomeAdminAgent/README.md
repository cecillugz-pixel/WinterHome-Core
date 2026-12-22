# WinterHomeAdminAgent 1.0.2
目标 B42.23 Linux / OpenJDK 25。仅将 WinterHomeAdminAgent.jar 放在服务端。未更改 Core、工坊、客户端、其他 Agent 或存档格式。沿用 WinterHome-Core 的 `WH_Currency` 与 `MAC_RewardGrant` 现有接口。

## v1.0.2 最小整改（基于 v1.0.1）
1. **P1（车型全名严格校验）**：`admin.lua` 发券前校验 `YeseMarketServer.GetVehicleScript(id)` 返回对象的 `getFullName()` 与输入完整车型 ID 严格一致，不一致返回 `FAIL vehicle mismatch: <full>` 拒绝发放，规避 Core 短名称回退导致的错发风险；`tests/mock.lua` 与 `tests/cases.txt` 新增错误模块名（`WrongMod.78lamboCountachLP400`）回归用例。
2. **P2（发券日志表述精确化）**：`admin.lua` 发券成功返回 `OK server granted ticket x<N> (client sync unverified)`，明确仅表示服务端发放成功，不承诺客户端已完成同步（不修改 Core，不增加重复补发机制）。
3. **车券本地化命名复用**：删除 `entry.ticketName`，复用客户端原有本地化车券名称逻辑；同步移除 `tests/mock.lua` 中的英文名称断言。
4. **其余冻结项**：v1.0.1 的 OpenJDK 25 `java.lang.classfile` 重写、`ClassFile.verify`、`-XDstringConcat=inline`、原始流缓存、前置 `FAIL` 与执行期 `REVIEW` 隔离、`pending` 币对账口径及 `Console` 缓存均保持不变。

## 安装与验收
1. 先用目标服的 OpenJDK 25 和实际 **B42.23 `projectzomboid.jar`** 核验（系统 shell 命令，非游戏控制台）：
   ```
   java -jar WinterHomeAdminAgent.jar /实际路径/projectzomboid.jar
   ```
   （兼容 `java -javaagent:WinterHomeAdminAgent.jar -jar WinterHomeAdminAgent.jar /实际路径/projectzomboid.jar`）。PASS 表示静态结构与 `ClassFile.verify` 通过。
2. 若本地有 `projectzomboid.jar` 与 `MAC_RewardGrant.lua`，可一并运行 Kahlua 回归测试：
   ```
   sh test.sh /实际路径/projectzomboid.jar /实际路径/MAC_RewardGrant.lua
   ```
3. 清理以前的临时发券片段，保留原模块返回语句。将 JAR 放在 `/home/container/ServerEngine/`，在 JVM 参数末尾、游戏主类之前追加：
   ```
   -javaagent:/home/container/ServerEngine/WinterHomeAdminAgent.jar
   ```
   重启检查 `[Admin] console hook installed`。`disabled` 表示未接入，先停用查版本。回退即删除该参数重启，不撤销已发生的资产变动。
4. 仅在翼龙控制台逐条输入，无斜杠：
   ```
   balance "测试账号"
   money "测试账号" 冬日币 1
   money "测试账号" coins -1
   money "测试账号" 喵喵币 1
   money "测试账号" mew_coins -1
   car "测试账号" Base.78lamboCountachLP400 1
   ```
5. 测试服需验收：B42.23 挂载全量现役 Agent 启动、`pending > 0` 账号加减冬日币、车券本地化名称显示与实际兑换、重登/重启持久化、原版 `save` 透传、聊天与 RCON 隔离。

## 验证状态（如实标注）
- **已完成（OpenJDK 25.0.5.1 LTS）**：`build.sh` 编译打包（class version 69，`-XDstringConcat=inline`，`javap` 确认无 `StringConcatFactory` 与内部 ASM）；`tests/Parser` 25 用例；模拟 `GameServer` `-Xverify:all` + `ClassFile.verify` 透传与入口隔离测试；Lua 5.1 运行 `tests/cases.txt` 全部 15 用例（含错误模块名回归）。
- **未实测（待测试服/本地文件补测）**：未接入真实 B42.23 `projectzomboid.jar` 执行 `Hook.patch` / `ClassFile.verify` / Kahlua `Smoke.java`，未挂载真实 `WinterHome-Core`（`WH_Currency.lua`、`MAC_RewardGrant.lua`）与现役全量 Java Agent 实服联调。
