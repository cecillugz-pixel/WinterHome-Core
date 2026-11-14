# 0.9.13 清理候选：退役未启用的「低价寄售自动回收」

状态：**独立源码清理 PR；未部署 B42.21.0 本地主持多人游戏；未发布 Steam；原 main/workshop-latest 维持 0.9.12。**

## 判断依据

原 `src/modules/market/shared/settings.lua` 中 `LOW_PRICE_LISTING_RECYCLE_RATE = 0`，沙盒 `LowPriceListingRecycleRate` 默认 0，服务端当比例 <=0 时直接退出判断。这是**未启用的后台可选规则**，与交易站前端「回收中心」无关。

原逻辑在玩家寄售低于商品管理售价／回收价阈值时，延迟或立即把剩余寄售物品“由系统自动买走”，按寄售价格向卖家发币。此前 0.9.13 PR #5 仅优化它的空队列 OnTick；用户现在明确决定**删除整个机制**，PR #5 已关闭，不合并这套优化。

## 已删除的实际运行机制

- `src/modules/market/server/trade_service.lua`：低价阈值计算、`LowPriceListingRecycleTotal`、入队、排队计划、即时结算、整套回收订单处理与60秒重试、低价自动收购的挂单分支。
- `src/modules/market/server/command_router.lua`：每帧低价自动回收函数调用；保留原本的交易到期检查 Tick。
- `src/modules/market/shared/settings.lua` 和 `config/game/42/sandbox-options.txt`：两个未启用配置项及常量，`LowPriceListingRecycleRate` 和 `LowPriceListingRecycleDelaySeconds`。
- `config/translations/42/shared/{CN,EN}/Sandbox.json`：4 个对应沙盒配置翻译键。
- `src/modules/market/client/ui/pages/guide.lua`：移除管理员指南中的过时自动回收介绍和配置数值。
- `config/translations/42/shared/{CN,EN,CH}/IG_UI.json`：6 个指南文字翻译键。

## 特别保护的原有功能

- `YeseMarketServer.Recycle()`、`RecycleAllToday()`：**主动回收中心**，保留。
- `ListItem()`、`BuyTrade()`、`CancelTrade()`：玩家寄售、购买、撤单，保留。
- `ProcessTradeExpiryIndex()` 和 `MaybeProcessTradeExpiryIndex()`：寄售和求购的正常到期／退回及待结算账户处理，保留。
- 活动/每日任务、交易到账、物品快照、拍卖、公会、安全屋、称号、NPC、VCM 一律未改。
- 工坊文件仍为 **1,448 个**，0.9.12 → 0.9.13 **仅11个实际游戏输出文件变化**（两个服务端Lua、共享设置、沙盒选项、CN/EN沙盒翻译、管理员指南Lua、CN/EN/CH指南翻译及mod.info）。

## 旧存档清理：仅一次性的迁移

`src/modules/market/server/command_router.lua` 中的 `clearRetiredListingAutomationState()` 在 `onServerStart` 的 `NormalizeServerData()` 之后执行：

1. 清除持久化交易桶中的 `lowPriceRecycleQueue`。
2. 逐个现有挂单去掉 **两个专用标记**：`lowPriceRecycleVersion`、`lowPriceRecycleDueAt`。
3. 仅当确有变化才通知交易桶写入；启动流程已有 `persistAuthoritativeBuckets()` 负责持久保存。
4. **不删除现有寄售单，不退款、不发币、不更改物品价格、卖家或物品快照。** 若旧服务器曾把比例调成非0，未结算的旧自动回收工作将停止，挂单仍按普通交易存在，直至卖出、撤销或到期处理。

兼容清理本身被保留，目的是避免已有服务器存档长久残留废弃字段；它不再拥有每帧任务，也不会产生新自动订单。

## 测试及发布

- `tests/modules/market/test_low_price_retirement.py` 覆盖原 Lua 函数的真实执行（旧队列、含历史挂单、干净数据、多次调用幂等），其他核心交易接口仍存在、配置/翻译去除、全源码与全部翻译禁用引用、发布文件变更白名单。
- `docs/release-0.9.13-manifest.json` 是 1,448 个工坊输出的逐文件 SHA-256，构建工具会校验变化范围。
- 自动化通过并不等于在 PZ B42.21.0 多人测试服完成验收。**此 PR 暂不自动合并主分支，也不发布 Steam。**

## 本地主持多人验收清单

1. 普通寄售上架、同类补货、玩家购买、撤单和退款仍与旧版一致。
2. 求购、取消求购、交易过期时的物品/余额回退正常。
3. 主动回收中心仍能单项回收与一键回收，正确入账、扣减物品。
4. 旧存档如果存在 `lowPriceRecycleQueue`：第一次启动清理字段，旧挂单数量和快照仍完整；第二次启动不重复清理或发币。
5. 旧沙盒文件如仍含两个废弃参数，它们不再触发行为；正式删除服务器实配字段前建议先备份配置和存档。

若出现任何存档或余额异常，不合并；使用原 0.9.12 发布快照回退，并保留原存档备份。
