# 目录整理分支部署说明（0.9.12）

**本轮仓库结构整理经过字节一致性校验，但尚未经正式游戏环境验收，不是正式服更新指令。原 workshop-latest 发布分支未被本次源码重排修改。**

1. 运行 python tools/validate.py，要求逐文件 SHA-256 与 0.9.12 冻结清单一致。
2. 运行 python tools/build.py，检查 dist/SHA256SUMS.txt。
3. 解压 dist/WinterHome_Workshop_v0.9.12.zip，选择其中的 WinterHome_Workshop_v0.9.12 文件夹：它应直接包含 Contents、preview.png 和 workshop.txt。
4. 在**干净的新目录**部署测试包，不要把它叠加在留有旧 Lua 的测试目录上。单机、多人测试应覆盖公会、每日任务、活动、主线、称号、经济、VCM、NPC 与登录。
5. 游戏使用原有 Workshop ID 3817841960、Mod ID Mewren_ActivityCenter。构建工具不会修改服务器现有配置与玩家存档。
6. config/server-examples/ 仅为示例，不能自动替换服务器实配；车辆原存档键 VCMClaimQuota、VCMByVehicleID 需要继续保持。

这次仅调整 GitHub 目录和源码构建体系。未经 B42.21.0 原生游戏与多人验收，不声称所有功能已经验证。详见 [VALIDATION](VALIDATION.md)。
