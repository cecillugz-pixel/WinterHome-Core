# 0.9.12 部署说明

1. 下载`workshop-latest`分支ZIP，解压到干净目录。解压根目录直接包含`Contents`、`preview.png`、`workshop.txt`；不要叠加旧包留下已删除的Lua。
2. 在游戏工坊上传器选择该根目录，沿用Workshop ID `3817841960`及Mod ID `Mewren_ActivityCenter`。完整项目中的同一目录是`01_Workshop_Upload_Mewren_ActivityCenter/`。
3. 服务器和客户端更新工坊后重新启动，按本次包的功能说明验收。不要把仓库历史版本文档当作当前Java参数或存档迁移指令。
4. 沙盒默认值见`02_Maintainer/VCM_沙盒配置参考.txt`。缺项/空白值有运行时兜底；已有显式配置不会被新默认值覆盖。仓库原有`03_Server_Config/`独立配置未被覆盖，不应自动替换实际配置。
5. 车位数据继续读取`VCMClaimQuota`，车辆归属继续读取`VCMByVehicleID`。新备份键`VCMClaimQuotaBackup`只能恢复有备份且主数据缺失的账户，不能恢复安装本版前已丢失且没有备份的数据，也不能替代服务器文件备份。
6. 启动日志`Quota loaded accounts=... purchased=... restored=...`可辅助核对。用一个已购车位的普通账户验证总车位，管理员无限车位显示不能用于核对付费记录。

GitHub同步、Steam工坊发布和正式服部署是不同步骤。本次只完成GitHub同步；游戏内验收尚未执行。

个人面板本轮验收与接入方式见[CHARACTER_BONUSES.md](CHARACTER_BONUSES.md)及根目录个人面板加成说明.txt。
