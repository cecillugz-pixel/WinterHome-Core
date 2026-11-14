# Mewren_WorldEvents · 冬日之家公共事件系统

这是独立 Steam 创意工坊模组 **Mewren_WorldEvents** 的完整源码工程，不是 WinterHome-Core 主模组的一部分。

- 版本：**v0.2.16**
- Workshop ID：**3838722894**
- Mod ID：**Mewren_WorldEvents**
- 游戏目标：Project Zomboid B42.22.x（正式联机仍需实机验证）

## 目录

- `Contents/`、`workshop.txt`、`preview.png`：完整独立工坊工程；**不得并入** Core 的原发布输出。
- `tests/`：独立项目的离线回归测试。
- `RELEASE_NOTES.md`：本次更新内容和验证边界。

## 发布与维护

当前 GitHub 连接不支持创建仓库，先在现有 `WinterHome-Core/main` 的本独立目录保存完整源码；与 Core 的源码映射、构建产物、版本号互不影响。后续若建立专用仓库，应迁移为其 `main`，避免两处并行更新。

**所有后续正式更新坚持单线维护：以 GitHub `main` 的最新提交作为唯一基线，修改、校验、提交完成之后才构建工坊上传包；不得仅更新本地文件，亦不得创建测试分支。**

Steam 工坊实际上传与游戏内多人联机验收需另行确认，离线模拟通过不代表已上线。

## v0.2.16 物品选择

空投方案与空投背包选择调用原版管理员物品列表查看器，沿用其筛选和模组分类。选中后仅将物品完整 ID 提交给配置流程，不刷入管理员背包；没有另建搜索器。
