# WinterHome-Core

冬日之家**完整整合模组源码与资源**。当前版本 **0.9.7 / 2026-11-05 角色账户自动恢复交付**，目标 Project Zomboid **Build 42.21.0**。

## 直接下载（无需编译）

- **[下载最新完整工坊包（固定链接）](https://github.com/cecillugz-pixel/WinterHome-Core/archive/refs/heads/workshop-latest.zip)**：用于 Steam 创意工坊上传，包含整个整合模组；每次发布都会更新此固定链接对应的内容。
- **[下载完整项目（ZIP）](https://github.com/cecillugz-pixel/WinterHome-Core/archive/refs/heads/main.zip)**：包含源码、资源、维护工具和部署说明。

下载后在电脑上对 ZIP 选择“全部解压”。工坊包解压出的 `WinterHome-Core-workshop-latest` 文件夹内直接包含 `Contents`、`preview.png` 和 `workshop.txt`，选择这个文件夹上传工坊即可。完整项目中的相同上传目录是 `01_Workshop_Upload_Mewren_ActivityCenter/`。

浏览器一般将 ZIP 保存到电脑的“下载”文件夹；按 `Ctrl+J` 可查看下载记录。若 GitHub 提示登录，请使用能够访问本仓库的账号。**安装时使用新的干净目录，整目录替换旧包，不能覆盖解压后残留旧 NPC 文件。** 游戏内表现仍待实服验收。

Workshop ID：`3817841960`；Mod ID：`Mewren_ActivityCenter`。基线为用户提供的 v0.8.57 Hotfix 2 完整分卷包。

这里包含活动、每日/主线任务、签到、公告、交易站、公会、人物面板、排行、赌场、奖励桥、HUD，以及全部随包图片、声音、模型和纹理包。不是 NPC 示例工程。

已用用户上传的服务器模组逐字节验证基线。本次公会按角色独立保存，历史账户由配套工具自动核对并汇总；导出后使用工坊包内 `RecoveryTool/恢复贡献.html` 生成导入文件。无需逐个角色填写金额。详见 [本次交付说明](01_Workshop_Upload_Mewren_ActivityCenter/Delivery/20261105-角色账户与自动恢复.md)。

## 目录

| 路径 | 内容 |
|---|---|
| `01_Workshop_Upload_Mewren_ActivityCenter/` | 完整工坊上传目录，含 Contents、预览与 workshop.txt |
| `02_Maintainer/` | 维护、验证、来源与历史基线 |
| `03_Functions/` | 整合包功能清单 |
| `tools/` | 完整性检查、原包差异审计、可重复打包 |
| `docs/` | 部署及未解决项 |
| `dist/` | 构建产物，不提交 Git |

## 固定展示 NPC

旧 NPC Vendor、生成、保护、血量同步、AI、加载入口和战斗动画已从发布树物理删除。现有 `MewrenBandit` 公共路径只接入当前实现，兼容原剧本、管理器和服务接口，没有并排运行第二套 NPC。

服务器沿用 `MewrenBanditServices_v1` 的定义和坐标，校验权限、距离、用户、会话与票据。原管理菜单、换装、剧本和服务窗口保留。客户端把每个可见岗位显示为不接收鼠标输入的 UI 人物模型，并投影到保存坐标。

显示器不创建玩家、僵尸、人台或 AI，不加入世界模拟、网络身份或地图保存，也没有生命值和保护标志。没有全局受击 Hook、回血、普通僵尸操作或扫描。客户端和服务端均不需要 NPC Agent；原 SteamBridge 保留，玩家仍只需工坊。

**0.9.7 根据实际日志删除未暴露的地图临时物件调用，恢复已经实际显示成功的 UI 模型方案。NPC 可以覆盖玩家，世界遮挡不再处理。** 方案边界与实测步骤见 [WORLD_DISPLAY.md](docs/WORLD_DISPLAY.md)。离线检查不能证明目标客户端最终表现已经通过。请勿热重载。

## 检查与构建

需要 Python 3.9+、Node.js，以及 Lua 5.3/5.4 或 LuaTeX。无需 JDK 或 NPC Agent。

```sh
python tools/validate.py
python tools/build.py
```

`dist/` 生成完整工坊 ZIP、完整项目交付 ZIP、文件清单与 SHA-256。构建会检查内部 require、数据和资源、旧 NPC 清理、其他玩法保留，并执行契约及 Lua 语法检查。ZIP 使用固定元数据以便重打包复核。

部署见 [DEPLOYMENT.md](docs/DEPLOYMENT.md)，验证边界见 [VALIDATION.md](docs/VALIDATION.md)。**请使用干净的新工坊目录，不能覆盖解压后留下旧 Lua。** 不改变原条目 ID、可见性，也不自动发布 Steam。

完整 v0.8.57 原包作为独立导入提交保存在 Git 历史。`02_Maintainer/history/v0.8.57/baseline_manifest.json` 记录所有输入文件 SHA-256；审计工具核对非 NPC 文件的保留情况。

原包仅提供 `common/java/Mewren_ActivityCenter_SteamBridge.jar`，没有该组件的原 Java 源文件。仓库保留原二进制和校验值，不伪造源码，也不宣称能从源码重建该组件。其他实际提供的源码、资源及声明均已纳入。
