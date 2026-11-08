# 源码与资源去重审计｜2026-11-08

基线：Project Zomboid B42.21.0，冬日之家 0.9.12。静态数据来自整理后仓库的 GitHub Actions 运行以及用户提供的原 0.9.12 工坊包。

## 已经真正清理的内容

1. 工坊原有 1,448 个文件**不再以第二套发布目录重复保存在仓库**；实际源文件归入 src/modules、src/core、src/integrations、assets、config、third_party。
2. 将 23 个仓库维护、服务端配置示例与测试文件移入 docs、config/server-examples、tests；老编号目录从整理分支移除。
3. 已将五组公共 UI 资源集中在 assets/shared/ui，下列输出路径仍由构建工具自动恢复，**游戏中的图片字节和路径不变**：
   - Surface_Header.png：3 处相同 → 1 份源码（另有 MewrenActivity 同名不同内容，未合并）。
   - Byline_CN.png：3 → 1；Byline_EN.png：3 → 1。
   - UI_Close.png：5 → 1；UI_Coin.png：2 → 1。
4. 已将四份相同的 MewrenCasino_keep_directory.txt 保留一份源文件，并将 42/common 两份完全相同的 MewrenCasino_PackageFingerprint.lua 保留一份源文件，构建时仍输出全部旧路径。
5. 上述 7 组资源与技术兼容文件从 22 个重复源文件折叠到 7 个源文件，**净删除15个物理重复源文件**。完整工坊输出仍为 1,448 个文件，原 SHA-256 全部一致。

### 当前实际数量

- 游戏输出文件：1,448 个（不减少，保护旧资源名称及脚本加载逻辑）。
- 源树对应的独立文件：1,433 个（比原来净减少15）。
- GitHub Actions 已验证构建成功，并检查输出相对路径、逐文件 SHA-256、ZIP CRC 和工坊身份。
- **不要把“减少15个源码副本”写成“游戏加载减少15个文件”**；本轮是仓库去重，不是引擎性能优化。

## 静态依赖审计

GitHub Actions 中的 tools/audit.py 共扫描约：
- **483个运行 Lua 文件**；
- **1,259处 require 调用**；
- **242处 Events.*.Add(...) 形式的事件注册**；
- **12组工坊输出内容完全相同的文件**（包括上述从同一源复制生成多个运行路径的文件；不能把这个数字当成“还有12组需要清理”）。

这些是静态文本指标，**不是执行次数、定时开销或性能热点的测量**。

## 不应删除的重复或历史代码

| 对象 | 已知事实 | 决策 |
|---|---|---|
| MewrenNotice/Legacy/MNC_Legacy* | 仍被公告、活动等模块 require | 保留 |
| MewrenSafehouse/LegacySelectorAPI.lua | 被 AreaSelector.lua 与 Client.lua 直接引用 | 保留 |
| MML_QuickClaimTest.lua | 主线服务端仍 require 并调用 .apply | 保留，待测试配置单独拆分 |
| 根级 MewrenTrading/ui/旧路径包装器等 | 实际存在旧 require 路径兼容 | 整理进 src/integrations/legacy，保留运行输出 |
| preview.png 与 42/icon.png | 今天字节相同，但用途不同 | 各自保留原游戏发布路径 |
| Guild_Name_CN.png / Guild_Name_EN.png | 内容相同，语言语义不同 | 分别保留可独立维护的源文件 |
| MewrenBandit/Theme.lua 与 MewrenIntegrated/NPC/Theme.lua | 内容相同，但旧路径兼容关系须保留 | 当前保留独立源 |
| 多语言 ContextMenu.json | 内容同为极简占位，未来语言内容可不同 | 保留独立源 |

## 有明确删除候选但尚未变更游戏运行输出

- MewrenActivity/Mainline/MML_CasinoTestContext.lua：目前文本只有一段“Retired”说明和顶层 return；在 0.9.12 的 483 个 Lua 中没有发现显式 require 引用。
- **不能仅凭零显式 require 断言其可删除**：PZ 会自动加载 client 目录脚本，并且该空文件历史上有替代旧测试入口的兼容目的。需要先验证“从干净工坊目录安装后右键菜单无旧测试入口”，再另开运行时删除 PR。
- 与性能相关的事件注册、角色扫描、重连补偿等必须结合日志和性能测量判断是否重复运行，不能按名字盲删。

## 下一步的代码级重构

- 统一旧路径包装器的源层归属已经完成；**运行路径兼容层**需要单机/多人测试后逐步退出。
- core/actions、core/kills 目前仍依赖部分旧业务 Lua 名称，先建立接口契约再逐项修改 require，不能一批全部替换。
- 角色身份、公会贡献、经济账户、安全屋、称号装备、VCM 归属等持久化规则应逐系统建不变式测试。
- 发布新版本前需要手动确认实际最新源码（0.9.12 主分支可能落后于聊天中尚未合并的称号渲染试验包）。

当前已完成“物理归档 + 可证明无损的源文件去重”；**运行时废弃逻辑删除仍需专项回归**。
