# 冬日之家｜开放世界事件（World Events）

> **策划预留，不代表已开发或已上线。** 2026-11-09
>
> 本目录归属 WinterHome-Core 大整合包，现阶段仅保存三套子项目策划。

## 一、模块层级

按当前源码重整规范，**任务、公会、现有限时活动、世界事件是平级模块**。活动中心不是所有业务的上级。世界事件包含三个独立子项目：

```text
WinterHome-Core/
├── src/
│   └── modules/
│       ├── activity/             现有活动模块（平级）
│       ├── tasks/                每日任务（平级）
│       ├── guild/                公会（平级）
│       ├── world/                世界交互（平级，非世界事件父级）
│       └── world-events/         未来拟新增的平级模块（目前未创建运行源码）
│           ├── world-boss/       定时世界 Boss
│           ├── siege-defense/    定时尸潮防守／围剿
│           └── airdrop/          动态开放世界空投
└── docs/
    └── planning/
        └── world-events/         当前实际建成的策划目录
            ├── world-boss/PLAN.md
            ├── siege-defense/PLAN.md
            └── airdrop/PLAN.md
```

这里把 `world-events` 看成与 `activity`、`tasks`、`guild` 同级的**业务模块**，三个活动是它内部的**子项目**。实际源码开始开发后，才进一步按职责分出 client/server/shared 或其他技术层；不应提前把业务项目和技术分层混淆。

## 二、三套策划入口

| 子项目 | 策划文档 | 完成度 | 开发依赖 |
|---|---|---|---|
| 定时世界 Boss | [world-boss/PLAN.md](world-boss/PLAN.md) | 相对详细 | 人物/枪械成长及材料体系 |
| 定时尸潮防守 | [siege-defense/PLAN.md](siege-defense/PLAN.md) | 初步 | 防守目标与寻路、刷怪/性能验证 |
| 动态世界空投 | [airdrop/PLAN.md](airdrop/PLAN.md) | 初步 | 空投位置、容器、守卫、回收机制验证 |

## 三、模块职责和现有系统的关系

- `world-events`：未来负责世界事件调度、场次状态、活动专属实体、贡献统计、胜负结算和清理。
- `core/`：复用通用调度、消息、网络、UI、奖励等基础能力，但**不**把事件业务规则写进公共核心。
- `activity/`、`notices/`、`leaderboard/`：按需复用活动入口、预告/公告与展示；这几个模块不是世界事件的父级，是否复用其界面要在开发时核对实际代码。
- `progression/`：未来统一确定成长材料用途；世界事件作为产出渠道，不另建强化机制。
- `market/` / 现有经济接口：发放冬日币应复用已存在的权威账本和奖励发放路径。
- 原有 Tank、感染区等外部系统：仅适配经验证的原生机制，不复制战斗逻辑，也不做僵尸二次转换。

三个活动可分别开关，尽量以服务器端事件驱动；不能引入全图高频扫描。具体接口、独立开关和发布配置均属于后续开发工作。

## 四、为什么不在 src 下创建空源码目录

现有 `tools/validate.py` 要求 `src/`、`assets/` 等受管理目录下的文件均在 `config/build/path-map.json` 有明确映射，且必须满足 0.9.12 冻结版发布文件校验。单纯新增 `.gitkeep`、占位 README 或空 Lua 会破坏校验约束（GitHub 也无法提交真正的空目录）。

因此本次**真实创建的是 docs/planning/world-events 下的三个三级子项目目录**，并在架构文档预留未来源码路径。等正式开发时再创建真实 `src/modules/world-events/` 运行源码，按既有版本、路径映射和发布流程处理。

## 五、当前明确不做

暂不编写 Lua 或修改 B42 世界事件行为，不改 Workshop ID、Mod ID、VERSION、沙盒配置、`path-map.json`、`workshop-latest` 或正式服。世界 Boss 的材料奖励待成长体系定稿，不为策划提前创造物品 ID。

本目录是未来开发的策划依据和项目入口，不是已启用的功能声明。
