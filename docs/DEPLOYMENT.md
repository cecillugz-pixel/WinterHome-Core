# Core 当前测试部署与验证说明（0.9.12 源码增量）

**main 包含称号外观及防抖恢复候选（离线测试通过），但未在 B42.22 正式服实机验收；不是已完成 Steam 上传或正式部署的声明。原 workshop-latest 分支未被改动。**

1. 运行 python tools/validate.py，要求当前 1,449 个工坊输出文件与 `docs/release-0.9.12-current-manifest.json` 的 SHA-256 全部一致（历史冻结清单保留，不覆盖）。
2. 运行 python tools/build.py，检查 dist/SHA256SUMS.txt。
3. 解压 dist/WinterHome_Workshop_v0.9.12.zip，选择其中的 WinterHome_Workshop_v0.9.12 文件夹：它应直接包含 Contents、preview.png 和 workshop.txt。
4. 在**干净的新目录**部署测试包，不要把它叠加在留有旧 Lua 的测试目录上。单机、多人测试应覆盖公会、每日任务、活动、主线、称号、经济、VCM、NPC 与登录。
5. 游戏使用原有 Workshop ID 3817841960、Mod ID Mewren_ActivityCenter。构建工具不会修改服务器现有配置与玩家存档。
6. config/server-examples/ 仅为示例，不能自动替换服务器实配；车辆原存档键 VCMClaimQuota、VCMByVehicleID 需要继续保持。

称号恢复候选还须在 B42.22 下进行黑金牌外观、镜头水平/垂直移动、缩放、多人互见和关闭清理检查；不可用 CI 模拟等同游戏实测。详见 [VALIDATION](VALIDATION.md)。
