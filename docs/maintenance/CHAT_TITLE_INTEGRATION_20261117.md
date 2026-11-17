# 世界聊天称号卡片接入（2026-11-17）

## 起点与根因

Core 起点为远端 main `bb3c1154497a998cad5c29b1d58347aa28f95371`。本地起点的 1,616 个 Git blob 与该提交逐项一致，并复原、核对了原始 Git tree/commit 身份。聊天以用户提供的 MMORPGChat v1.2.7 交付包为准。

MMORPGChat 已有 `registerInlineProvider()`，但没有 Core 的称号 provider。Core 的 `WH_Display.lua` 响应为头顶显示裁剪至本人/附近约 20 格，不能作为世界聊天的全服数据源。聊天作者来自原生 ChatMessage.getAuthor；实际 JAR 的 ChatManager 以 IsoPlayer.getUsername 构造普通玩家消息，不能用显示名或客户端附近人物反推账号。

## 选择与服务端成本

用户最终原则是减少服务端计算，允许客户端承担更多工作。采用一次初始快照与事件增量；放弃每 2.5 秒在显示响应中附带全服称号。也不改原生聊天消息协议，不为每条发言查询称号。

- 首次现有 displays 请求附带 bootstrap 标志，收到初始快照后普通请求不再携带。未收到快照时仅借助原有请求恢复初始化，没有新定时器或请求通道。
- 在现有 W.bind 成功时登记玩家一次，复用原有账号归属。后续 bind 对聊天只执行内存记录比较，不重读账本、不遍历玩家、不发送包。身份尚未就绪时不建立错误关联，后续原有 bind 成功即可通知。
- 服务端用弱玩家键保存已公布的公开称号。初始快照枚举一次当前在线名单，复用这些记录；不为每位新接收者重新读取每名玩家的称号账本。
- 装备/切换、管理员撤销在原有写入成功后通知。一次真实变更才遍历在线名单，将同账号的在线角色一并更新；不对每条聊天消息或每次头顶请求执行该遍历。重复装备已装备称号不再写盘或发送通知。
- 配置实际变更时仅发送九项公开定义的名称和启用状态，由客户端应用；不重新遍历玩家/账本。保留原有配置热更新节奏，本次不增加读盘。
- 到期判断、卡片布局、文本宽度、缓存查询均在客户端。离线清理使用客户端已有的原生 OnMiniScoreboardUpdate 通知及原生在线 ID 名单，不请求服务器名单，不按地图位置裁剪。
- 无称号用 false 删除客户端条目。公开数据不携带 Steam ID、奖励账本、钱包或坐标。客户端按精确登录用户名对应聊天作者，沿用服务端现有账号所有权规则。

服务端新增开销并非绝对零：连接初始化、实际变更和少量内存状态比较仍有成本。这里没有为聊天新增服务端定时任务、周期扫描、校验认证层或按消息通信。原有头顶显示的 2.5 秒请求仍然存在，其既有开销没有在本次消除。

## 文件范围

| 文件 | 原因 |
| --- | --- |
| titles/server/WH_ChatTitlesServer.lua（新增） | 初始快照、公开状态记录、变更广播 |
| titles/client/WH_ChatTitles.lua（新增） | 读取客户端缓存，注册通用 inline provider，黑底等级色卡片、长文本处理及本地离线清理 |
| progression/server/WH_Progress.lua | 成功绑定、装备及撤销操作通知；重复装备不再写盘 |
| progression/server/WH_Config.lua | 配置实际变更后公布公开定义 |
| progression/server/WH_Rewards.lua | 仅初始化请求附带快照 |
| progression/client/WH_HonorClient.lua | 独立于附近显示表的聊天缓存、初始请求标志及增量接收 |
| config/build/path-map.json | 两个新增 Lua 的游戏加载映射 |
| docs/release-0.9.40-current-manifest.json | 显式冻结已审查的运行文件差异 |

`WH_Display.lua`、`WH_Overhead.lua`、MCP_ChatBridge.lua 及 MMORPGChat v1.2.7 均不修改。没有把聊天室功能并入武器、修复包或其他独立模组。Core 的角色面板昵称点击联动仍使用原实现。

## 验证与实际限制

- `tests/modules/titles/test_chat_titles.py`：事件服务端缓存、重复 bind 的无重读/无遍历/无通信、同账号多角色、首次快照、撤销、过期、配置变更、精确用户名、离线、加载顺序；同时运行真实 WH_Progress.lua 验证装备/切换/撤销操作的通知入口。
- `tests/modules/titles/verify_mmorpgchat_integration.py <用户交付包中的 MMORPGChat.lua>`：直接加载未修改的 v1.2.7、实际 Core provider 与 MCP_ChatBridge，在模拟面板的 180/320/600px 宽度验证卡片位于昵称前、昵称点击区域不覆盖卡片、撤销后的重建移除组件。模拟面板不能证明原生 UI 已验收。
- `python tools/check.py`：完整既有检查入口，包含新回归；没有用本次较窄测试代替旧检查。
- `docs/audits/chat-title-engine-api-20261117.json`：实际游戏 JAR 的相关公开接口、事件及类哈希。借助 ASM 检查了原生作者来源、广播重载与客户端退出事件路径。游戏 JAR 不进入仓库。

待真实 B42.22.2 双客户端验证：相距很远的世界聊天卡片、刚进服且已有聊天记录、装备切换/管理员撤销、同 Steam 账号多角色、到期及配置开关、离线重连、滚动/换行/缩放后的卡片及昵称点击。客户端历史消息按当前公开称号重绘，不冻结为发言当时的称号。有效期到时停止绘制，不为收回空白占位另加周期重排任务。

本轮没有运行原生多人客户端、部署正式服或上传 Steam，不能声称游戏内验收完成。
