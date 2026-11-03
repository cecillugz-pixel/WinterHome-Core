# 公会周活跃资源包（奖励讨论中）

当前三档门槛：1000、2500、5000，奖励物品暂为空。所有档位累计解锁，每位成员每档每周一次，使用既有SteamID领取记录。界面及服务端领取使用运行服外配 WinterHome/config.json 的 packs 阈值；客户端等待数据时显示同步提示，不猜测档位。

默认外配及包内首次安装缺省值已同步修改。更新启动时，仅将原默认1000/2000/3000迁移为1000/2500/5000，保留物品、币数、存档及领取记录；已有自定义门槛不覆盖。迁移一次，原配置备份到 WinterHome/migration-backups/guild-pack-thresholds-pre-v2.json。运行服若需立即热更，直接编辑 Zomboid/Lua/WinterHome/config.json 的 packs[2/3].threshold，约15秒生效。

奖励方向和数量尚未定稿，未写入物品配置。本次变更提交到main，暂不制作新交付包；旧R11包仍是旧门槛。
