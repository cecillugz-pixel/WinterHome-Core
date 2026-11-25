# NPC 姿势选择 v0.9.42
- Core 独立提供 10 项原版姿势；34 项 Fuu 姿势复用启用的 FuusRoleplayPosesB42 骨骼动作（Core 自建独立命名的人台 AnimNode 和脚本）；10 项 IZ 姿势复用启用的 IZHumanMannequin 已注册 DL 脚本。合计最多 54 项。
- 参考附件 Fuu README_EN.txt 只确认 B42 compatibility release 得到原作者授权；并无并入 Core 再分发授权。故不复制 FBX/X/其他第三方资源，不添加强制前置。两个可选模组若已在服务端及客户端启用才显示相应姿势。持枪只是静态姿态，不生成武器或战斗逻辑；舞蹈/表情也是定格，非连续动画。
- 现有管理员面板增加中文/英文姿势下拉框；创建与编辑共用服务端白名单；保存 pose，姿势变更沿用 appearanceRevision 和世界载体更新；旧存档默认 pose01，缺少可选资源保留配置并回退默认。无每帧动作任务，不改交互 UI。
- 不覆盖 player AnimSets 或第三方人台节点。原版 clip 名称来自附件 XML，Fuu clip 名称同时核对 FBX 文件名；IZ 外部脚本名称来自 mannequin 脚本。目标版本实际模型加载、摆姿和联机持久化仍未验收；椅子姿势需管理员按实际家具位置放置，不自动附着家具。
