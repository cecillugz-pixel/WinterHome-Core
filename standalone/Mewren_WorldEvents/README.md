# Mewren_WorldEvents · 冬日之家公共事件系统

这是独立 Steam 创意工坊模组 **Mewren_WorldEvents** 的完整源码工程，不是 WinterHome-Core 主模组的一部分。

- 版本：**v0.2.14**
- Workshop ID：**3838722894**
- Mod ID：**Mewren_WorldEvents**
- 游戏目标：Project Zomboid B42.22.x（正式联机仍需实机验证）

## 目录

- `Contents/`、`workshop.txt`、`preview.png`：完整独立工坊工程；**不得并入** Core 的原发布输出。
- `tests/`：独立项目的离线回归测试。
- `RELEASE_NOTES.md`：本次更新内容和验证边界。

## 世界 Boss 联调

公共世界事件负责开场、预告、地图标记、击杀/超时结束与实体清理时机。兼容分区感染 v0.5.2.11 的独立暴君接口。管理员可以手动开始或停止。固定战场在 `WHWE_Config.lua` 的 `boss.points` 中单独配置，使用与空投相同的坐标字段 `x/y/z/name`。默认没有固定战场，自动调度关闭。

开启 `boss.enabled` 并配置战场后，按北京时间 20:20 预告、20:30 开始，窗口 15 分钟。错过当天开场分钟时跳过。区块未加载时先公布集结点，实体生成成功后才广播暴君现身。重启取消保存中的 Boss 场次。主动结束时按活动 ID 和暴君 PID 请求移除；暂不可移除时最多重试 15 分钟，每分钟一次。超出窗口后在日志记录仍待管理员核查的实体。

战场 HUD 使用原生文字和矩形，默认在战场坐标 100 格内显示，可设置 `boss.hudRadius`。HUD 显示前 10 名及个人成绩。定时场提前击败后保留最终榜单，仍在北京时间 20:45 收起。手动场沿用该场的结束时刻。

`WHWE_Server.recordBossDamage(eventId, pid, player, effectiveDamage)` 只接收可信的服务端有效伤害。尚未接通分区感染伤害来源时，HUD 显示等待数据。`WHWE_Server.notifyBossReward(player, eventId, detail)` 供奖励系统在发放成功后发送个人提示。正式发奖规则及发放渠道待接入，效果图数值为示意。测试服还需验证多人场景中的实际显示和同步。

## 发布与维护

当前 GitHub 连接不支持创建仓库，先在现有 `WinterHome-Core/main` 的本独立目录保存完整源码；与 Core 的源码映射、构建产物、版本号互不影响。后续若建立专用仓库，应迁移为其 `main`，避免两处并行更新。

**所有后续正式更新坚持单线维护：以 GitHub `main` 的最新提交作为唯一基线，修改、校验、提交完成之后才构建工坊上传包；不得仅更新本地文件，亦不得创建测试分支。**

Steam 工坊实际上传与游戏内多人联机验收需另行确认，离线模拟通过不代表已上线。
