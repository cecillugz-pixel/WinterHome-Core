# 完整包部署

## 交付物

`WinterHome_Workshop_v0.9.7.zip` 是完整工坊项目，不需要叠加之前的 NPC 补丁。解压后项目文件夹应直接包含 `Contents`、`preview.png` 和 `workshop.txt`。

`WinterHome_Integrated_v0.9.7.zip` 包含完整项目与维护资料，其中 `01_Workshop_Upload_Mewren_ActivityCenter` 也是同一份完整工坊目录。

## 替换与上传

1. 停服，备份实际游戏存档、外部配置、模组目录与启动参数。源码回退不等于游戏存档回退。
2. 解压到干净目录。若沿用旧路径，先将旧目录整体移出有效的 Workshop/Mods 搜索路径，再放入新目录。**不要覆盖解压**，否则已删除的旧 NPC 文件仍可能自动加载。
3. 在游戏内工坊上传器选择完整项目，沿用原 Workshop ID `3817841960` 和 Mod ID `Mewren_ActivityCenter`，检查预览、标题、可见性后自行上传。本次构建不调用发布接口。
4. 服务器更新工坊内容，仅移除指向 `WinterHome_NPCGuard.jar` 的旧 NPC `-javaagent:` 参数。**保留原 SteamBridge、Steam 身份、SaveGuard、Satou 等其他组件和参数。** 原包 SteamBridge JAR 未改变。
5. 完整重启服务器与客户端。不要热重载旧 Lua 回调，不要同时启用独立旧 `Mewren_NPC` 或另一份本地整合包。玩家只需工坊，不安装 NPC Agent。

不要覆盖你在 `Zomboid/Lua` 中实际使用的外部配置，不要清空账户、任务、赌场、交易站、公会、Steam 身份和 NPC 剧本存档。本次没有改动这些存档键或提供清档脚本。

## 迁移

原定义、名字、服装、服务分配、剧情键、进度和坐标继续使用。服务身份仍是原保存定义，不绑定僵尸或网络玩家 ID。客户端只创建 UI 人物模型；不可见时隐藏，返回后复用，初始化失败每分钟重试。

旧载体仅通过自身创建/更新通知，凭专属登记身份或“精确旧标签＋保存身份”退役；不遍历全图，不按外观清怪，不全局写普通僵尸保护标志。极早期人台只在已保存岗位的格子加载时凭精确服务标签退役；启动时仅检查已知岗位一次。普通人台保持不变。

无法确认身份、丢失位置或未知旧尸体，不猜测清场。发现残留请记录对象和日志后人工核查。

`common/media/clothing/clothing.xml` 保留旧服装登记以维持原生身份映射，不是旧 NPC 生成器。旧 Vendor、AI、受击保护、血量同步、动画覆盖与全局 Hook 已退出当前目录。

## 首轮游戏验收

1. 检查 `PACKAGE=v0.9.7-integrated`、`STATIONARY_SERVER_LOADED`、`STATIONARY_CLIENT_LOADED renderer=ui-overlay`。`UI_MODEL_READY` 只表示 UI 模型初始化完成，不能代替目视确认。
2. 到原 NPC 坐标核对性别、衣服、名字、无血污、待机、转向、对话与至少一个真实服务。
3. 对普通僵尸测试近战、推搡和枪械实际伤害；展示 NPC 只是 UI，不进入人物攻击目标。
4. 测试卸载区块再返回、重登、重启及多个观察者，核对身份、剧情进度、账户与配置保留。
5. 测试改名、换装、创建、删除，以及家具、墙、玻璃、夜间、缩放和分屏的显示取舍。

失败时将同一次客户端 `console.txt` 与对应服务端日志配对。历史 Hotfix 资料在 `02_Maintainer/history/v0.8.57`，不作为新版部署指令。

## 0.9.7 UI 人物模型验收

按 [WORLD_DISPLAY.md](WORLD_DISPLAY.md) 的步骤验收，同时复查单机非管理员右键“NPC 管理”、换装、原有对话和服务。原生效果未在此云环境完成实测，不以离线检查代替。
