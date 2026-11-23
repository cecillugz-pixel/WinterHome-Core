# 2026-11-23 公共事件独立仓库分离与 Core 清理

- **维护仓库**：[WinterHome-WorldEvents](https://github.com/cecillugz-pixel/WinterHome-WorldEvents)，唯一开发主线为其 `main`；Mod ID：`Mewren_WorldEvents`；Workshop ID：`3838722894`。
- **独立工程核对**：旧 Core 工程 21 个版本化文件在新仓库均有对应路径；16 项 Git Blob 与旧版一致，另 5 项是独立仓库的整数 HUD 修复、版本信息与说明更新。
- **策划迁移**：4 份旧策划逐字节归档于新仓库 `docs/planning/legacy-20261109/`；新仓库提交 `aab8b8762f5003151f8273bb39ab1cc793f06e99`，4/4 Blob SHA 一致。
- **从 Core 删除**：旧 `standalone/Mewren_WorldEvents/` 下 21 个源码/工坊/测试/说明文件，`docs/planning/world-events/` 下 4 份旧策划，旧发布工作流 `.github/workflows/worldevents-delivery.yml`，共 26 个文件。
- **同步调整**：Core 的 `tools/check.py` 不再自动运行独立工程的测试；`README.md`、`AGENTS.md` 和架构文档明确仓库边界。
- **保留的 Core 职责**：原有活动中心的世界 Boss/空投展示、宣传海报及 Core 通用事件/经济/奖励接口；旧发布清单与历史事实记录保留。它们并非 `Mewren_WorldEvents` 的重复运行实现。
- **验收边界**：没有修改 Core 游戏运行 `src/` 或 `config/build/path-map.json`；此次为版本库源文件/维护工具清理。Steam 发布、完整 Core 构建及 B42 多人实服验证另行进行。
- **CI 补清理**：通用 `.github/workflows/validate.yml` 中的四条 `standalone/Mewren_WorldEvents/tests/` 调用已移除；保留 Core 自身 `python tools/build.py` 入口及手动触发限制，避免 Core 删除旧工程后工作流失败。
