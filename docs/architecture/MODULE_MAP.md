# WinterHome-Core 模块与公共层地图（初稿，2026-11-08）

> **基线**：当前 `main` 0.9.12（B42.21.0），从 `03_Functions/功能组成清单.txt` 与 `01_Workshop_Upload_Mewren_ActivityCenter/` 的源码目录整理。此为**静态模块归属表**，不是已经解析完整调用图或已验证的运行拓扑。
>
> **重要原则**：本阶段先明确边界，暂时**不移动游戏运行目录**。PZ 的 `client/server/shared` 与 `42/common` 具有实际加载语义，移动路径须单独审核 `require`、事件、原生脚本和资源约定。

## 1. 当前发布目录

```text
01_Workshop_Upload_Mewren_ActivityCenter/
  workshop.txt
  preview.png
  Contents/mods/Mewren_ActivityCenter/
    42/
      mod.info
      media/
        lua/{client,server,shared}/
        textures/ sound/ models_X/ scripts/
        WinterHomeDefaults/ MewrenActivity/ MewrenNPC/ ...
    common/
      media/lua/{client,server,shared}/
      media/textures/ media/scripts/ ...
      java/          # 二进制组件：保留原文件及来源声明
```

### 工程目录与职责

| 当前路径 | 角色 | 未来原则 |
|---|---|---|
| `01_Workshop_Upload_Mewren_ActivityCenter/` | 真实工坊可安装输入目录 | 不为视觉整齐而破坏 B42 加载路径 |
| `02_Maintainer/` | 维护记录和配置参考 | 持续归档，避免重复“当前说明” |
| `03_Functions/` | 现有 19 个功能领域的总目录 | 修复过期版本标识并作为模块索引来源 |
| `03_Server_Config/` | 独立服务端示例配置 | 不得当作游戏安装内容自动覆盖服务器实配 |
| `04_UI_Verification/` 与 `05_CharacterBonus_Verification/` | 现有 UI/加成模拟测试脚本 | 逐步迁到统一 `tests/`，保留历史验证证据 |
| `docs/` | 发布、验证与历史文档 | 扩展 `architecture/`、`maintenance/` |
| `tools/` | 发布校验与打包脚本 | 在保留现有 SHA 清单校验前提下增强 |
| `workshop-latest` | 根目录即 `Contents`/预览/工坊文本的发布镜像 | 只发布构建产物，不作源码日常编辑 |

## 2. 十九个功能领域的初步归属

下表“运行目录”均相对于 `Contents/mods/Mewren_ActivityCenter/`。一项功能可能同时依赖多个子模块或外部模组。

| 序号 | 功能领域 | 当前主要模块 | 关联数据/共享依赖（待核查） |
|---|---|---|---|
| 01 | HUD / UI 基础设施 | `42/media/lua/client/MewrenHUD/`, `MewrenUI/`, `MewrenActivity/MAC_UITheme.lua` | 分辨率、布局、入口注册 |
| 02 | 公告中心 | `42/media/lua/{client,server,shared}/MewrenNotice/` | `shared/MewrenNotice/Legacy/` 仍有真实引用 |
| 03 | 活动 / 签到 | `42/media/lua/{client,server,shared}/MewrenActivity/` | `42/media/MewrenActivity/`, `WinterHomeDefaults/` |
| 04 | 每日任务 | `42/media/lua/{client,server,shared}/MewrenActivity/Tasks/` | 任务定义与活动存档 |
| 05 | 主线 / 剧情 / 日志 | `42/media/lua/{client,server,shared}/MewrenActivity/Mainline/`, `client/MewrenActivity/Journal/` | NPC、赌场、公告富文本 |
| 06 | 公会 | `42/media/lua/{client,server,shared}/MewrenGuild/` 与根级 `MewrenGuild_*.lua` | 成员、账户、贡献、声望 |
| 07 | 个人面板 / 称号 | `42/media/lua/{client,server,shared}/MewrenCharacterPanel/`, `WinterHome/WH_Overhead.lua` | 角色资料、称号、加成显示 |
| 08 | 排行榜 / 周榜 | `42/media/lua/{client,server,shared}/MewrenLeaderboard/` | 击杀、生存、公会排行 |
| 09 | 进度 / 荣誉 / 奖励 | `42/media/lua/{client,server,shared}/WinterHome/` | 奖励、称号定义、显示协议 |
| 10 | 安全屋 | `42/media/lua/{client,server,shared}/MewrenSafehouse/` | 权限、续期、复活、角色身份 |
| 11 | 交易站 / 账户 | `42/media/lua/{client,server,shared}/MewrenTrading/` | 经济账户、交易协议 |
| 12 | 玩家交易 / 拍卖 | `client/MewrenTrading/ui/pages/{trade,auction}.lua`; `server/MewrenTrading/{trade,auction}_service.lua` | 交易、货币、记录 |
| 13 | 商城 / 目录轮换 | `client/MewrenTrading/ui/pages/{goods,managed_catalog}.lua`; `server/MewrenTrading/{catalog_service,market_rotation}.lua` | 商品、轮换、商店私有存储 |
| 14 | 动物 / 家具 / 交易站车辆服务 | `client/MewrenTrading/ui/pages/{animals,furniture,vehicles}.lua`; `server/MewrenTrading/*_service.lua` | 独立于 VCM 的交易服务 |
| 15 | 兑换 / 刮刮乐 / 恢复 | `client/MewrenTrading/ui/pages/{redeem_code,traits,skill_restore}.lua` 与服务端对应服务 | 兑换规则、技能/特质、账户 |
| 16 | 赌场 / 小游戏 | `42/media/lua/{client,server,shared}/MewrenCasino/`, `KnoxGamble*` | 声音、模型、彩票、奖励 |
| 17 | NPC / 固定交互角色 | `client/MewrenBandit/`, `client/MewrenIntegrated/NPC/`, `server/MewrenBandit/` | NPC 来源声明与服务端交互 |
| 18 | 世界交互 | `client/MewrenInteraction/`, `client/MewrenTrading/*patch.lua` 等 | 回收、家具、燃油、交通 |
| 19 | 车辆认领 / 车位 / 收纳召唤 | `common/media/lua/{client,server,shared}/VCM*`, `VCMStorage/`, `common/media/lua/client/UI/VCM*.lua` | 存档键、权限、车辆票据、UI |

上述第 07 项特别注意：**称号业务、个人面板和头顶显示分散在 `MewrenCharacterPanel` 与 `WinterHome`**；整理时必须按“一个功能跨多个子模块”建依赖，不能凭文件夹隔离后再删旧实现。

## 3. 公共层候选（不等于现在可移动）

| 候选公共能力 | 主要出现位置 | 整理前必须收集的证据 |
|---|---|---|
| HUD 注册、统一窗口皮肤、缩放 | `MewrenHUD`、`MewrenUI`、`MewrenActivity/Mainline` | 各个页面真实入口、比例、贴图和字体调用 |
| 角色身份 / 账户 / 权限 | `MewrenTrading`、`MewrenGuild`、`MewrenSafehouse`、`MewrenCharacterPanel` | 实际身份来源、存档键和越权风险 |
| 称号 / 排名 / 加成 | `WinterHome`、`MewrenLeaderboard`、`MewrenCharacterPanel` | 奖励与显示分界、当前装备、到期 |
| 奖励、任务、物品扣除 | `MewrenActivity`、`WinterHome`、`MewrenTrading`、`MewrenCasino` | 服务端权威、事务幂等与失败回滚 |
| 消息总线 / 单机桥 | 各模块客户端/服务端、根级转发 Lua | 网络命令、事件注册及单机分支 |
| 车辆状态 / 票据 / 权限 | `common/VCM*` 与 `MewrenTrading` | 两套服务的职责、原始 ID 与第三方兼容 |
| 富文本解析与公告图片流 | `MewrenNotice/Legacy` 与活动文本 | 当前明确 require，绝不可因 Legacy 命名而删除 |

## 4. 逐模块审计卡片（后续逐项填写）

每个模块建议建立一份 `docs/architecture/modules/<module>.md`，包含：

1. **职责**：此系统负责什么、不负责什么，与谁共享职责。
2. **入口**：所有 Lua 自动加载文件、`require`、`Events.*.Add`、右键菜单/HUD/快捷键。
3. **数据**：服务端存储位置、账号/角色 ID、数据键、迁移/恢复、向客户端下发的只读数据。
4. **依赖**：跨模块 API、第三方前置、所有兼容转发文件，资源纹理/声音/模型 ID。
5. **状态**：哪些 `ACTIVE`、哪些 `COMPAT`、哪些 `TEST_ONLY`、哪些待证实。
6. **验收**：离线静态检查、单机、多人与正式服条件；不会损坏旧档案的证明。
7. **变更记录**：为何增加/删除/替代，历史版本和回退入口。

## 5. 下一轮审计顺序

优先按**跨系统影响范围**来排，而非按文件夹的字母顺序：

1. 统一 UI/HUD 与个人面板、称号、排行榜、公会之间的引用。
2. 角色身份、存储、经济与公会／安全屋的真实数据边界。
3. 交易站与 VCM 的车辆、权限、票据边界。
4. 公告、活动、NPC、赌场联动中的 Legacy/Bridge 依赖。
5. 资源引用索引、测试入口清理、事件注册频率与优化。
6. 工坊发布清单生成、版本发布和回归验收。

> **保护约束**：不删除真实在用的 Legacy/Bridge 文件，不改变现有存档和命令 ID，不覆盖用户近期尚未提交 GitHub 的开发包，不绕开 `validate.py` 的发布快照校验。
