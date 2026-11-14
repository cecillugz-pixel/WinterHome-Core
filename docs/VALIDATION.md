# 验证范围与证据

唯一入口 `python tools/build.py` 先运行 `tools/check.py`，失败即不生成正式包。`python tools/check.py` 可在修改阶段单独运行。

检查包括：当前版本清单全部映射文件的哈希、JSON/XML、JAR、484份Lua语法；称号居中/颜色/缩放模拟；技能页；人物外观原始字段快照及绑定重试；公会旧账本/跨周/幂等；市场删除与旧档保留；架构和分支收束保护；原始个人加成与车辆数据、交互、布局检查。原始检查从本次源码映射临时生成游戏目录，不能读取旧ZIP代替当前源码。

实际JAR核对另运行 `python tools/check_game_api.py --jar <文件>`。`docs/maintenance/appearance-engine-api-20261114.json` 保存本次输入JAR及类哈希/方法签名；游戏文件不进入仓库。HumanVisual与ItemVisual的旧Last Stand字符串方法在该JAR中不存在。

`docs/release-0.9.13-current-manifest.json` 是本轮完整源码的映射快照；旧0.9.12的两个清单保留作取证。源码变更须明确更新并审查当前清单，CI不会自动改写它。哈希检查证明发布来源一致，不能证明所有玩法正确；行为模拟证明已覆盖场景，不能证明原生引擎表现。

本环境没有运行游戏客户端或正式服务器。尚未完成本轮B42.22.2原生预览绘制、多人互见、镜头移动及缩放的游戏内验收；没有更改正式服存档或发布Steam。详见 [事故调查](maintenance/INCIDENT_20261114.md)。
