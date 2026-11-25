# NPC 来源与署名（0.9.41）

新版已经删除旧 Bandits 载体生成、战斗、保护、AI、血量同步及动画实现。固定展示改为原版世界人台及独立 SurvivorDesc；不恢复旧 AI、受击 Hook 或僵尸载体。

AppearanceSupport.lua 中的 Build 42 身体部位顺序和 RGB 颜色打包保持用户原包兼容数据，来源见下方原作者声明；不将这些内容宣称为原创。common/media/clothing/clothing.xml 仅保留旧服装注册数据，以维持存档中的原生身份映射，便于精确退役旧载体；没有用于新 NPC 的生成器、行为或保护逻辑。

以下是 v0.8.57 原包的历史来源声明。其“内置子集”范围描述对应旧版本，不代表新版仍包含旧运行系统。

---

# Bandits 来源与署名

原作 Bandits，作者 Slayer，原 Mod ID Bandits2。来源为用户提供的 Bandits.rar，使用其中42.21分支及对应公共资源。内置子集包含原作人物生成、人形视觉、动画、兼容接口和必要更新与恢复代码；使用私有命名空间，并为固定服务 NPC 适配站位、交互及存档恢复。

本整合的署名不替代原作者的许可条件，不将原作素材或代码宣称为本项目原创。

## 0.9.41 世界人台参考

- IZHumanMannequin（INVASION Z HUMAN MANNEQUIN，Workshop 3795477389），用户提供的 B42 源码：参考真人皮肤脚本格式、原生人台接口、衣物转移锁定与人台换装按钮隐藏。
- InteractiveNPCs（Workshop 3795085114），用户提供的 B42 源码：参考 WorldObjectUtils 的精确 ModData 身份与 missing/unloaded 区分。保留来源说明；本项目不分发其 UI、通用库或其他资源。
- 原版 `ISMoveableSpriteProps`、`ClientCommands`：人台构造、地图注册与联机旋转。使用 Core 独立命名的脚本与原版人体/原版站姿，不需要 FuusRoleplayPoses 或额外第三方资源。未核实的许可不视为授权转发整包。

## 0.9.43 单 Core 姿势资源

Fuu 姿势及 FBX：fuu.exe 与 B42 compatibility release 作者；原始工坊 2876610875。IZHumanMannequin 来源：Workshop 3795477389，包含 TTRP（crystalchris）及其他上游动画。仅导入 NPC 使用的 44 个原始动作文件；不移植玩家动作菜单、网络脚本或玩家 AnimSet。参考包授权说明仅证明原 B42 移植获得许可，未明确允许本项目再次公开分发；公开发布前核实许可。
