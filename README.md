# WinterHome-Core 车辆整车拆解注销认领关系修复包（v8 收尾累计补丁）

## 基线信息
- 补丁基线：`e43ef1c46b1a27372e6655a6680e3412f488dd06` / 上传的 `WinterHome-Core.rar` 车辆模块基线（已通过 `git apply --check changes.patch` 校验）。

## 包含文件（共 7 个修改源码文件）
- `src/modules/vehicles/client/common/VCMClient.lua`
- `src/modules/vehicles/server/common/VCMClaimExpiry.lua`
- `src/modules/vehicles/server/common/VCMServer.lua`
- `src/modules/vehicles/server/common/VCMStorage/Controller.lua`
- `src/modules/vehicles/shared/common/VCMShared.lua`
- `src/modules/vehicles/shared/common/VCMSharedOverrideVanilla.lua`
- `src/modules/vehicles/shared/common/TimedActions/ISVehicleSalvage_VCM_Patch.lua`
- `changes.patch`（累计统一补丁）
- `tests/vehicle_claim_detach_test.lua`（27 组独立 Lua 5.1 自动化回归测试）

## 本地测试执行
```bash
lua5.1 tests/vehicle_claim_detach_test.lua src/modules/vehicles
```
