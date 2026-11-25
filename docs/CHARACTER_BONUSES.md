# 自研角色加成显示接口

当前版本0.9.12。核心模块均在`MewrenCharacterPanel/`：共享的`MCP_Bonuses`、服务端`MCP_BonusServer`、客户端`MCP_BonusClient`与`MCP_BonusPane`。

## 当前来源

公会后端公开`MewrenGuildServer.characterBonus(player)`，读取原生身份和声望，返回原算法的经验比例。称号适配器遍历`WinterHomeTitleEffects.forPlayer(player)`的全部数值字段；字段`xp`、`damage`、`endurance`对应现有效果，未维护任何称号ID列表。当前称号系统仍是一枚装备称号，发放和生效规则没有变更。

加成与原版职业/特质/技能/读书倍率完全分开。此接口不增加、重算或接管战斗/经验效果。

## 接入未来自研系统

在该玩法的服务端入口注册实际效果读取器。稳定provider ID重复注册会替换，避免重复计入。

```lua
local B = require 'MewrenCharacterPanel/MCP_Bonuses'
B.registerStat('specialization_melee', {
    labelKey = 'UI_MySystem_MeleeDamage',
    unit = 'percent', scope = 'melee', stack = 'sum'
})
B.registerProvider('my_specialization', function(player, now)
    local actual = MySpecialization.activeEffects(player)
    return {
        {stat='specialization_melee', value=actual.melee,
         sourceKey='UI_MySystem_Name', sourceName=actual.name,
         expiresAt=actual.expiresAt}
    }
end)
```

示例仅说明接口，不是当前游戏额外赠送的效果。读取器必须返回已经由该玩法实际生效的数值；不要把未实现的配置项当成生效结果。labelKey/sourceKey应在该玩法的翻译文件中登记。

`percent`的0.13显示为+13%；`points`的3表示3个百分点；`flat`的2表示平值+2。stack支持sum和multiply；不同stat、unit、scope、stack不合并。建议不同语义使用不同stat ID并提供明确名称；scopeKey可提供额外范围说明。负数允许，零、NaN、无穷值不显示。

新增称号的已有生效字段自动被标题适配器读取。新的称号效果类型可通过registerStat为其运行时字段登记展示名称/单位，无需修改面板；玩法效果本身必须已由称号系统实现。此版不扩大原称号发放目录或改写排行榜规则。

## 同步与资料

自己的读请求只使用服务器传入的已认证玩家，忽略客户端username和加成值。客户端仅在打开总览、实际称号或公会加成变化时请求；服务端2秒限流，客户端合并限流期间的待处理变更。请求ID、角色名、目标类型隔离迟到响应。字段仅包含可公开展示的属性、来源名称和到期时间。

现有角色资料快照新增可选bonuses字段，存档键不变。旧快照兼容；离线页面明确表示历史快照，不能视作该角色当前在线效果。来源读错只标记该来源不可用，不阻断其他来源；有错误时不把缺失当作完整零加成。客户端缓存聚合结果，仅在新快照或已知到期时间到达时重算。

## 复核

`tests/modules/character/bonus_verification/`保存模拟接口回归脚本及日志；直接从仓库根目录运行：

```sh
python tests/modules/character/bonus_verification/run.py tests/modules/character/bonus_verification/contracts.lua
python tests/modules/character/bonus_verification/run.py tests/modules/character/bonus_verification/ui.lua
```

运行器需要系统Lua5.4共享库。API模拟测试不能代替游戏内多人验收。
