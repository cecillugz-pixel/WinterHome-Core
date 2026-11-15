# v0.9.34 活动中心导航按钮绘制统一

## 问题与原因

首页「全部活动」由父面板绘制，而列表及详情「返回」以前由子 `ISButton` 自己绘制，虽然都用 `Style.quietButton`，但图标、字体、描边和悬停叠加不一致。

## 修复

- 三个入口都调用 `src/modules/activity/client/MAC_Client.lua` 的 `drawActivityNavButton`。使用相同 `Style.quietButton` 九宫格贴图、悬停半透明叠加、金色字体、尺寸和居中算法；图标均以同一画笔绘制，首页三横线、返回左箭头。
- 首页仍在父面板 `drawLobby` 绘制；列表与详情返回仍在原 `backButton.prerender` 绘制，区别仅为 UI 绘制容器，不再各实现一套视觉规则。
- 高度统一为 45 设计像素，列表返回按钮宽度 188，详情返回按钮宽度 160，首页全部活动按钮宽度 181。各自原有位置及动作不变。
- 未改变服务端 JSON 标签、活动时间调度、公告、奖励、活动海报尺寸与任何存档协议。

## 验证

`tests/architecture/test_activity_nav_unified_034.py` 检查共享函数、图标和字体路径，及导航事件与几何。发布执行 `python tools/freeze_release.py --reason ...`、`python tools/check.py`。离线检查不替代游戏内实际视觉验收。
