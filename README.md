# WinterHome-Core · 冬日之家综合模组

目标游戏：**Project Zomboid Build 42.21.0**；冻结基线：**0.9.12**；Workshop ID **3817841960**；Mod ID **Mewren_ActivityCenter**。

> 本分支是工程源码整理分支。1,448 个原工坊文件已移动到分层工程源码目录。**只调整仓库归属、保持游戏运行文件内容不变。** main 与 workshop-latest 仍保留先前的发布快照；这里尚未经游戏内多人验收，不是正式服更新指令。

## 一级目录

| 路径 | 职责 |
|---|---|
| src/modules/ | 平级业务：公会、活动、每日任务、主线、排行、称号、个人面板、安全屋、市场、赌场、NPC、车辆等 |
| src/core/ | 公共击杀事件、行为总线、条件判断、物品、网络、UI、调度和奖励 |
| src/integrations/ | 外部适配与历史 Lua 加载路径兼容入口 |
| assets/ | 按业务归属管理的贴图、模型、声音和纹理包 |
| config/ | 工坊路径映射、玩法内容、多语言、游戏配置与服务器示例 |
| third_party/ | 随包保留的第三方声明及二进制组件 |
| tests/ | 角色加成、车辆 UI 与数据回归材料 |
| tools/ | 审计、发布快照核对与 ZIP 构建 |
| docs/ | 架构、维护审计、发布说明与历史 |
| dist/ | 本地构建输出（被 .gitignore 排除） |

目录设计：[REPOSITORY_LAYOUT_V1](docs/architecture/REPOSITORY_LAYOUT_V1.md)；模块清单：[MODULE_MAP](docs/architecture/MODULE_MAP.md)。

**仓库路径和游戏加载路径不一样。** config/build/path-map.json 逐文件指定“整理后的唯一源码 → 原 B42 工坊输出路径”。例如 src/modules/tasks/server/MAT_Server.lua 仍输出到 Contents/mods/Mewren_ActivityCenter/42/media/lua/server/MewrenActivity/Tasks/MAT_Server.lua。原有 require、资源 ID、存档字段均不因单纯的路径搬迁而改动。

## 检查与构建（Python 3.9+）

    python tools/validate.py
    python tools/build.py

构建产物位于 dist/：WinterHome_Workshop_v0.9.12.zip、WinterHome_Integrated_v0.9.12.zip、对应 manifest 和 SHA256SUMS.txt。工坊 ZIP 解压后进入其中的 WinterHome_Workshop_v0.9.12 文件夹，其下直接包含 Contents、preview.png、workshop.txt。

validate.py 要求输出的 **1,448 个文件的每一个 SHA-256** 与 docs/release-0.9.12-manifest.json 完全一致，另检验 JSON/XML、JAR CRC、模组身份、源映射和可用时的 Lua 语法。单纯目录迁移不允许改变任何游戏文件字节。未来真实代码更新须更新版本与审核后的发布清单，不能跳过验证。

## 当前工作状态

- main：既有 0.9.12 源码快照；不保证包含聊天中所有尚未提交的称号渲染实验补丁。
- maintenance/repository-audit-20261108：本次实际源码迁移、审计、构建调整（尚待联机游戏验收）。
- workshop-latest：原有可上传的工坊镜像，本轮不修改、不直接上线。
- 服务端实际配置与玩家存档未写入或更改。

[部署说明](docs/DEPLOYMENT.md) · [验证边界](docs/VALIDATION.md) · [清理审计](docs/maintenance/CLEANUP_AUDIT_20261108.md) · [第三方声明](third_party/)
