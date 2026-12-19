# WinterHome Stage 5 (M1–M4) 最终仓库覆盖整合包 R4 说明

本包基于 R3 整合包，仅按减法原则精准修改 **`Core/WH_Currency.lua`** 这 **1 个文件**（取消 `clearRecoveryLock` 清理侧车后的非必要二次账户写盘，消除二次写盘失败导致的解锁状态误报），其余 **81 个模组文件** 与 R3 保持字节级完全一致。

## 一、R3 精准整改明细（3 项 P1）

- **P1-01（`Core/WH_Currency.lua`）**：`commitDraft` 及 `credit`/`debit` 现对**所有币种**（含 `recipe_pages`、`research_data`、`mew_coins` 及公会商城对账）统一将待入账 `dirtyBatches[key]` 原子合流至 `draft.balances.coins` 后再清理缓冲，彻底杜绝非冬日币交易误清击杀奖励缓冲。
- **P1-02（`Core/WH_Currency.lua`）**：引入持久化标记 `sidecarCleanupPending`。当 `clearRecoveryLock` 清理 `currency_pending` 侧车失败时保持该标记为 `true`，**禁止裁剪任何 `wh_dirty:*` 回执**，并在后续提交中自动重试清理侧车；仅在侧车确认清空落盘后才恢复有界裁剪（`MAX_DIRTY_RECEIPTS = 16`），彻底杜绝二次恢复重复发钱。
- **P1-03（`MewrenTrading/server_runtime.lua` + `Core/WH_Currency.lua`）**：移除 `FlushZombieKillRewardFlows` 中对后置局部函数 `notifyZombieKillReward` 的前向错误调用，改由 `WH_Currency.onPendingCoinsCommitted` 统一注册落盘后置回调；无论触发源是 10 秒批刷、`OnSave`/`EveryOneMinute` 自动存盘还是跨币种/交易合流存盘，均在落盘成功后统一发送集中到账提示并同步客户端余额。

## 二、GitHub 仓库覆盖与构建映射同步清单（精确计数）

### 1. `WinterHome-Core`（映射至 `mods/Mewren_ActivityCenter/`）
- **新增文件（需加入 Core 构建映射，共 15 个）**：
  - `Mewren_ActivityCenter/42/media/lua/client/Core/WH_CurrencyClient.lua`
  - `Mewren_ActivityCenter/42/media/lua/client/Core/WH_ItemTint.lua`
  - `Mewren_ActivityCenter/42/media/lua/client/Core/WH_NotifyClient.lua`
  - `Mewren_ActivityCenter/42/media/lua/server/Core/WH_Currency.lua`
  - `Mewren_ActivityCenter/42/media/lua/server/Core/WH_NotifyServer.lua`
  - `Mewren_ActivityCenter/42/media/lua/server/Core/WH_Runtime.lua`
  - `Mewren_ActivityCenter/42/media/lua/server/Core/WH_Storage.lua`
  - `Mewren_ActivityCenter/42/media/lua/shared/Core/WH_Conditions.lua`
  - `Mewren_ActivityCenter/42/media/lua/shared/Core/WH_CurrencyMeta.lua`
  - `Mewren_ActivityCenter/42/media/lua/shared/Core/WH_ItemMeta.lua`
  - `Mewren_ActivityCenter/42/media/lua/shared/Core/WH_Json.lua`
  - `Mewren_ActivityCenter/42/media/lua/shared/Core/WH_Notify.lua`
  - `Mewren_ActivityCenter/42/media/textures/WinterHomeCore/Currency/Journal_Coin.png`
  - `Mewren_ActivityCenter/42/media/textures/WinterHomeCore/Currency/pages.png`
  - `Mewren_ActivityCenter/42/media/textures/WinterHomeCore/Currency/research.png`
- **覆盖修改文件（共 59 个）**：见下方 SHA-256 清单。
- **退役删除文件（需 `git rm` 并从 Core 构建映射移除，共 67 个）**：见 `RETIRE_LEGACY_FILES.txt`（已核实 `42/media/lua/shared/000_MACE_BehaviorBootstrap.lua` 已负责 `MACE_BehaviorHooks.installVRO()`）。

### 2. `WinterHome-Weapons` / `WinterHomeGrowth`（映射至模组根目录）
- **新增文件（共 0 个）** / **覆盖修改文件（共 8 个）**：
  - `WinterHomeGrowth/42/media/lua/client/WHG_R1Theme.lua`
  - `WinterHomeGrowth/42/media/lua/client/WinterHomeGrowth/WHG_Bayonet.lua`
  - `WinterHomeGrowth/42/media/lua/client/WinterHomeGrowth/WHG_MuzzleSmoke.lua`
  - `WinterHomeGrowth/42/media/lua/client/WinterHomeGrowth/WHG_ThermalImaging.lua`
  - `WinterHomeGrowth/42/media/lua/client/WinterHomeGrowth/WHG_UnderbarrelClient.lua`
  - `WinterHomeGrowth/42/media/lua/client/WinterHomeGrowth/WHG_UnderbarrelFX.lua`
  - `WinterHomeGrowth/42/media/lua/server/WHG_R1Service.lua`
  - `WinterHomeGrowth/42/media/lua/shared/WHG_R1QualityRegistration.lua`
- **退役删除旧图标（共 3 个）**：见 `RETIRE_LEGACY_FILES.txt`。
- **退役合计**：67 个 Core 文件 + 3 个 Weapons 图标 = **共 70 个**。

## 三、包内完整独立测试套件（全部随包附带，强制 `_G.next = nil`）

```bash
lua tests/test_final_overlay_r4.lua
lua tests/test_m2_r12_standalone.lua
lua tests/test_m3_r4_standalone.lua
lua tests/test_m4_r3_standalone.lua
```

## 四、全量 82 个模组文件 SHA-256 清单

| 文件路径 | SHA-256 (前12位) |
| :--- | :--- |
| `Mewren_ActivityCenter/42/media/lua/client/Core/WH_CurrencyClient.lua` | `8f72315c98bc` |
| `Mewren_ActivityCenter/42/media/lua/client/Core/WH_ItemTint.lua` | `de093227303d` |
| `Mewren_ActivityCenter/42/media/lua/client/Core/WH_NotifyClient.lua` | `0b3b3c416141` |
| `Mewren_ActivityCenter/42/media/lua/client/KnoxGamble_Client.lua` | `c6f984858b39` |
| `Mewren_ActivityCenter/42/media/lua/client/MewrenActivity/Mainline/MML_Client.lua` | `9562b93acdd9` |
| `Mewren_ActivityCenter/42/media/lua/client/MewrenBandit/Nameplates.lua` | `a5891605c0aa` |
| `Mewren_ActivityCenter/42/media/lua/client/MewrenBandit/StationaryClient.lua` | `9ffd9a35d2e6` |
| `Mewren_ActivityCenter/42/media/lua/client/MewrenCharacterPanel/MCP_ItemLinksClient.lua` | `574cea2c3e53` |
| `Mewren_ActivityCenter/42/media/lua/client/MewrenTrading/event_handlers.lua` | `732af722a09e` |
| `Mewren_ActivityCenter/42/media/lua/client/MewrenTrading/vehicle_ticket_patch.lua` | `3fbda8a15ecc` |
| `Mewren_ActivityCenter/42/media/lua/server/Core/WH_Currency.lua` | `219f4143ed62` |
| `Mewren_ActivityCenter/42/media/lua/server/Core/WH_NotifyServer.lua` | `202b3c247aa2` |
| `Mewren_ActivityCenter/42/media/lua/server/Core/WH_Runtime.lua` | `529878b4d0db` |
| `Mewren_ActivityCenter/42/media/lua/server/Core/WH_Storage.lua` | `45c3c7c685ab` |
| `Mewren_ActivityCenter/42/media/lua/server/KnoxGamble_BoardServer.lua` | `d82a4c28baeb` |
| `Mewren_ActivityCenter/42/media/lua/server/KnoxGamble_CrapsServer.lua` | `4cd200159cfc` |
| `Mewren_ActivityCenter/42/media/lua/server/KnoxGamble_DartServer.lua` | `2422933de8c0` |
| `Mewren_ActivityCenter/42/media/lua/server/KnoxGamble_MahjongServer.lua` | `b684f94213f4` |
| `Mewren_ActivityCenter/42/media/lua/server/KnoxGamble_PokerServer.lua` | `a8903d88a997` |
| `Mewren_ActivityCenter/42/media/lua/server/KnoxGamble_RouletteServer.lua` | `755e44308807` |
| `Mewren_ActivityCenter/42/media/lua/server/KnoxGamble_SlotServer.lua` | `6750de4f9109` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenActivity/Events/MACE_Campaign.lua` | `b4c8199eb891` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenActivity/Events/MACE_Effects.lua` | `76644f57fcb8` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenActivity/Events/MACE_Server.lua` | `957638b34369` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenActivity/MAC_ConfigScan.lua` | `de07516149c2` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenActivity/MAC_ConfigScheduler.lua` | `11eb4ae36378` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenActivity/MAC_KillRouter.lua` | `b387951f801e` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenActivity/MAC_ProgressBanners.lua` | `c0c37c81d892` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenActivity/MAC_RewardGrant.lua` | `eeeb39d65da9` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenActivity/MAC_Server.lua` | `54f27d350e20` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenActivity/Mainline/MML_Rewards.lua` | `98a862db58b2` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenAssets/AssetServer.lua` | `9ff2c02ac912` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenBandit/StationaryServer.lua` | `c6b2ea5f018c` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenCasino/Accounts.lua` | `ee47787233c6` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenCasino/HouseCards.lua` | `1f30f8ff6c58` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenCasino/Services.lua` | `d698469a3b3e` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenGuild/MewrenGuild_Backend.lua` | `333a64008187` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenLeaderboard/MewrenLeaderboard_Server.lua` | `901622670df1` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenNotice/MNC_Server.lua` | `27ecc4e8990d` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenSafehouse/Permissions.lua` | `66fb1645951f` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenSafehouse/ServerCore.lua` | `59ccc01a95fc` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenSafehouse/Transactions.lua` | `78773cf23e75` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/admin_commands.lua` | `a4bee4c61c93` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/auction_service.lua` | `a925127bd2b6` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/catalog_service.lua` | `78e772176db5` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/command_router.lua` | `23786f527d4b` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/economy_service.lua` | `75b978f08959` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/extra_life_service.lua` | `191ca9ce14f8` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/fuel_service.lua` | `dfd74512130e` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/mew_currency_service.lua` | `4154f9e86521` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/mew_market_service.lua` | `1d61a9dcf163` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/redeem_code_service.lua` | `96b6fc5fba7b` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/server_runtime.lua` | `19f79f2d13c9` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/skill_restore_service.lua` | `aa3b8422bf10` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/state_sync.lua` | `18e921537e06` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/trade_service.lua` | `005196f80dea` |
| `Mewren_ActivityCenter/42/media/lua/server/MewrenTrading/trait_restore_service.lua` | `41bf36fbebf1` |
| `Mewren_ActivityCenter/42/media/lua/server/WinterHome/WH_Progress.lua` | `29c920b575d6` |
| `Mewren_ActivityCenter/42/media/lua/server/WinterHomeAppearance/Server.lua` | `64bd64dd6383` |
| `Mewren_ActivityCenter/42/media/lua/shared/Core/WH_Conditions.lua` | `7f4b665d0626` |
| `Mewren_ActivityCenter/42/media/lua/shared/Core/WH_CurrencyMeta.lua` | `b19f6bad23f5` |
| `Mewren_ActivityCenter/42/media/lua/shared/Core/WH_ItemMeta.lua` | `a14cc0accf98` |
| `Mewren_ActivityCenter/42/media/lua/shared/Core/WH_Json.lua` | `57562ae9f2a3` |
| `Mewren_ActivityCenter/42/media/lua/shared/Core/WH_Notify.lua` | `94571ff81c10` |
| `Mewren_ActivityCenter/42/media/lua/shared/MewrenGuild/MewrenGuild_Shared.lua` | `8dff17e6fdbe` |
| `Mewren_ActivityCenter/42/media/lua/shared/Translate/CH/IG_UI.json` | `b5fcc6d7cc39` |
| `Mewren_ActivityCenter/42/media/lua/shared/Translate/CN/IG_UI.json` | `7a226cc24dbd` |
| `Mewren_ActivityCenter/42/media/lua/shared/Translate/EN/IG_UI.json` | `35f8f32bee1f` |
| `Mewren_ActivityCenter/42/media/textures/WinterHomeCore/Currency/Journal_Coin.png` | `4ec22c8205f0` |
| `Mewren_ActivityCenter/42/media/textures/WinterHomeCore/Currency/pages.png` | `61092f265e15` |
| `Mewren_ActivityCenter/42/media/textures/WinterHomeCore/Currency/research.png` | `6080995b7684` |
| `Mewren_ActivityCenter/common/media/lua/client/VCMStorage/Effects.lua` | `700fb5d5fb45` |
| `Mewren_ActivityCenter/common/media/lua/server/VCMClaimExpiry.lua` | `b8f60c5787ad` |
| `Mewren_ActivityCenter/common/media/lua/server/VCMStorage/Controller.lua` | `65829aedeced` |
| `WinterHomeGrowth/42/media/lua/client/WHG_R1Theme.lua` | `49777df2ad07` |
| `WinterHomeGrowth/42/media/lua/client/WinterHomeGrowth/WHG_Bayonet.lua` | `ba6d2e644fe8` |
| `WinterHomeGrowth/42/media/lua/client/WinterHomeGrowth/WHG_MuzzleSmoke.lua` | `2b8a94711461` |
| `WinterHomeGrowth/42/media/lua/client/WinterHomeGrowth/WHG_ThermalImaging.lua` | `1e469bbb233d` |
| `WinterHomeGrowth/42/media/lua/client/WinterHomeGrowth/WHG_UnderbarrelClient.lua` | `4219dc098354` |
| `WinterHomeGrowth/42/media/lua/client/WinterHomeGrowth/WHG_UnderbarrelFX.lua` | `047a4784f2e4` |
| `WinterHomeGrowth/42/media/lua/server/WHG_R1Service.lua` | `f775d548a486` |
| `WinterHomeGrowth/42/media/lua/shared/WHG_R1QualityRegistration.lua` | `4bed4412a082` |
