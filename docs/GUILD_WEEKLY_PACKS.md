# 公会周活跃：枪械奖励

三档均按每名成员、每周、每档一次累计领取：

| 门槛 | 枪械 | 弹匣 | 弹药 |
|---|---|---|---|
| 1000 | 贝瑞塔M9A4手枪×1（Base.M9A4_cat） | Base.9mmClip×1 | Base.Bullets9mmBox×2 |
| 2500 | HK MP5冲锋枪×1（Base.mp5_cat） | Base.9mmClip25×1 | Base.Bullets9mmBox×2 |
| 5000 | HK416突击步枪×1（Base.HK416_cat） | Base.556Clip×1 | Base.556Box×2 |

弹匣为空，弹药为盒装，不承诺每盒具体发数。三把枪和弹匣/弹药ID已按用户提供的MFS v0.2.26-beta27 Source脚本、AmmoType、AmmoBox及MFSUnifiedMagazine映射核对，详见GUILD_FIREARM_REWARDS.json。不是从旧库存包猜测ID。

运行服热更新文件：Zomboid/Lua/WinterHome/config.json → packs，物品使用type/count；保存后约15秒生效。包内参考：ServerConfig/WinterHome/config.json。所有枪型、弹匣、弹药和数量均在配置中，不写死在领奖Lua中。

更新启动时，仅把旧默认1000/2000/3000迁移成1000/2500/5000；再为尚为空的奖励档位填入默认枪械组合。已有自定义门槛与非空奖励保留。配置先备份到WinterHome/migration-backups/，已领取的账号记录不重置，不会补发。

外部依赖：游戏服务端与客户端须安装相应ModernFirearmsSystem（Mod ID）。用户提供的是源码及本地构建器，缺少原工坊素材，不能直接当作完整枪械部署包。核心仓库只保存奖励配置和核对记录，不合入这份未完成重构。若缺少某个奖励脚本，服务端在发任何物品之前拒绝整档发放；不消耗领取资格。

已验证静态脚本对应关系、整档校验、枪/弹匣/弹药数量、防重复、空配置迁移及存档保留；尚未验证真实B42游戏中的装填、射击与同步。本次main配置更新未替换此前R11下载包。
