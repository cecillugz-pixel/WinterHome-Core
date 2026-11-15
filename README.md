# WinterHome-Core · 冬日之家综合模组

Project Zomboid B42 · 源码版本 **0.9.32** · Workshop **3817841960** · ModID **Mewren_ActivityCenter**。

**唯一更新主线是 `main`。** 每次开发、检查和交付均沿最新main向前推进。`archive-20261114/*` 仅保存旧分支事故证据，不用于继续开发或构建。版本收束记录及历史功能处置见 [事故调查](docs/maintenance/INCIDENT_20261114.md) 和 [逐分支记录](docs/maintenance/BRANCH_DISPOSITION_20261114.md)。

本轮新增日程入口和活动海报大厅，复用公告图像传输实现服务器热更新；保留黑金称号和现有HUD风格；找回技能页、公会兼容修复与已确认的市场功能删除；依据实际B42 JAR修复远程外观快照接口。**离线检查通过不等于游戏内验收。** 本轮没有自动更新Steam工坊或正式服务器。

## 开发与构建

先在最新main修改并审查变更；运行文件有变化时更新当前清单并审查其逐文件差异：

```sh
python tools/freeze_release.py --reason '本次修改内容及依据'
python tools/check.py
```

提交到main后，构建完整工坊包与源码包：

```sh
python tools/build.py
```

正式构建要求干净的main，执行同一组完整检查。输出为 `dist/WinterHome_Workshop_v0.9.32_<提交号>.zip`、源码ZIP、逐文件清单及SHA256。仅作本地调试可传 `--development`，产物明确标为DEV，不作为正式交付。CI只有一个检查及构建入口，不另设绕过失败检查的打包流程。

工坊包包含自动加载的版本身份文件，客户端/服务端日志打印 `version`、完整源码 `commit` 与运行端。核对日志及随包清单可判断实际部署是否一致。

## 目录

| 路径 | 用途 |
|---|---|
| `src/modules/` | 公会、活动、任务、称号、个人面板、安全屋、市场、赌场、NPC、车辆等业务 |
| `src/core/` | 公共事件、奖励、网络、UI及基础设施 |
| `src/integrations/` | 外部适配和历史加载入口 |
| `assets/` | 贴图、模型、声音、纹理包 |
| `config/` | 工坊路径映射、内容、翻译、配置及服务端示例 |
| `third_party/` | 第三方声明与保留组件 |
| `standalone/` | 同一主线保存的独立工坊工程；不混入Core工坊加载路径 |
| `tests/`、`tools/` | 回归检查、审计与唯一构建入口 |
| `docs/` | 功能依据、调查记录、发布快照和部署说明 |

`config/build/path-map.json` 指定唯一源码到游戏实际加载路径的映射。当前1,449个映射输出全部逐文件核对，构建额外生成一份版本身份Lua。没有第二套工坊源码副本。

[维护要求](AGENTS.md) · [部署](docs/DEPLOYMENT.md) · [验证边界](docs/VALIDATION.md) · [模块清单](docs/architecture/MODULE_MAP.md)

## v0.9.32 活动列表视觉修复

列表缩略图渐变改为单屏幕像素平滑过渡，消除原24段色带；鼠标悬停高亮在图片绘制后覆盖整张卡片。活动类型标签、活动时间格式、调度及奖励机制不变。

## 活动海报三图标准

首页 **1200×525**、列表 **324×96**、详情 **1168×165**，三张独立 PNG 不可强行拉伸。制作、配置和校验见 [活动图片三位置统一规范](docs/planning/ACTIVITY_IMAGE_STANDARD.md)。
