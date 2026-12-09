# 公会商店账户货币兑换

- 同步安装最新 Core 与 Weapons，再将 `config/server-examples/MewrenGuild/MewrenGuildShop.txt` 覆盖服务端 Lua/MewrenGuild/MewrenGuildShop.txt。11项配置替代旧普通物资，红阶不上架。6列TSV保持原格式。保留既有每日限购和普通物品发放。
- `currency.recipePages`、`currency.researchData` 是保留商品类型；直接记入角色枪匠账户，不生成背包道具。分别复用原有页/研究图标。此版货币商品要求库存=-1，普通物品有限库存不变。未加载对应版本的Weapons时禁用货币购买。
- 角色级独立双槽流水保存当日购买计数、两项累计授权及最多一条待结算记录；扣费与证明在同一贡献账本记录中。武器账户在使用时按累计授权差额恢复，余额和已应用水位同存；不增加轮询、不保留无限兑换历史。不应单独回滚货币授权账本或贡献账本；恢复整套一致备份。
- 本次源码提交和静态校验不代表B42.22.2实机通过；尚未部署/发布Steam。
