# WinterHome-Core

冬日之家综合模组，当前版本 **0.9.12**，目标 Project Zomboid **Build 42.21.0**。

本次将 GitHub 当前源码完整同步到2026年11月7日交付的0.9.12工坊上传包，清理新版包中已删除的旧文件。模组名称、介绍、作者、资源、Mod ID和Workshop ID直接沿用交付包。

## 下载与上传

- [最新完整工坊目录 ZIP](https://github.com/cecillugz-pixel/WinterHome-Core/archive/refs/heads/workshop-latest.zip)
- [完整源码与维护资料 ZIP](https://github.com/cecillugz-pixel/WinterHome-Core/archive/refs/heads/main.zip)

工坊分支解压后的根目录直接包含 `Contents`、`preview.png`、`workshop.txt`；完整项目对应上传目录为 `01_Workshop_Upload_Mewren_ActivityCenter/`。请选择干净目录解压，避免旧文件残留。

Workshop ID：`3817841960`。Mod ID：`Mewren_ActivityCenter`。

## 本次版本

个人面板总览新增简洁“加成”栏：接入公会和装备称号的实际生效结果，悬停查看来源；保留徽章区域，不包含原版职业/特质/技能倍率，支持后续自研来源登记。[接口与验证](docs/CHARACTER_BONUSES.md)。

- 车辆主窗口和权限窗口进一步放大，主要文字增大约20%；列表加宽，三个状态图标放大并拉开间距，调整信息卡片留白。
- 使用每个窗口独立设计尺寸按屏幕空间适配：1080P至2K保持100%，4K平滑放大到130%；放不下时才缩小。游戏字体设置不改变窗口尺寸。
- 车辆记录、到期和认领时间统一显示北京时间；保留原始时间戳和到期计算。
- 沙盒11项默认值按已确认配置设置；缺失/空白配置使用缺省值，保留已有显式设置。
- 沿用原车位与车辆归属存档键，增加车位ModData备份恢复保护；关闭购买或降低上限不会削减已购车位。

本轮说明见 [个人面板加成说明](个人面板加成说明.txt)，车辆历史说明见 [车辆UI修正说明](车辆UI修正说明.txt)。本仓库同步本次交付包全量内容，不只包含上述车辆文件。

## 目录

| 路径 | 内容 |
|---|---|
| `01_Workshop_Upload_Mewren_ActivityCenter/` | 完整工坊上传工程 |
| `02_Maintainer/` | 当前交付包维护说明与配置参考 |
| `03_Functions/` | 功能组成清单 |
| `05_CharacterBonus_Verification/` | 个人加成前后端回归脚本及结果 |
| `04_UI_Verification/` | 离线预览、布局及数据回归脚本和结果 |
| `03_Server_Config/` | 仓库原有独立服务器配置，原样保留，不自动覆盖实际配置 |
| `docs/` | 当前部署、验证说明、发布文件校验表及旧版文档档案 |
| `tools/` | 当前校验、打包工具及原有独立配置迁移工具 |

## 校验与构建

```sh
python tools/validate.py
python tools/build.py
```

校验会检查工坊目录与0.9.12交付快照逐文件一致、身份和版本、JSON/XML、JAR CRC；环境有Lua5.3/5.4共享库时另做Lua语法检查。校验表刻意固定本次发布快照，后续修改源码应同时更新发布校验表。

当前离线检查已通过；尚未完成游戏引擎内实测，不以离线预览或模拟接口代替游戏验收。服务器真实历史存档未提供，不能声称已经检查或恢复正式服数据。本次只同步GitHub，不执行Steam发布或服务器部署。

旧版本源码保留在Git提交历史；[旧版文档](docs/history/pre-v0.9.11/)只供历史查阅。当前部署请以[部署说明](docs/DEPLOYMENT.md)和[验证说明](docs/VALIDATION.md)为准。
