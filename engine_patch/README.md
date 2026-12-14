# WinterHome Safehouse Agent v2.1.1

适用于 Project Zomboid B42.22.2 专用服（revision `3d39148846`）。Agent 通过运行时转换提供安全屋权限、登录和安全屋变更事件，并调用原版安全屋聊天服务。玩家使用原版客户端和工坊 Lua。

## 安装

使用本目录的 `WinterHomeSafehouseAgent.jar` 替换服务器现有同名 JAR。与本版 Core、WinterHome-Optimizer、WinterHome-AnimalHusbandry 及服务端 `WinterHomeKeepGearAgent.jar` v2.1.5 同步更新。上线前备份两个原 Agent JAR、三个模组目录、`map_meta.bin` 和 `Zomboid/Lua/WinterHome/`。联机与真实旧档仍待专服验收。

## 构建

用可以读取 Java 25 游戏类的 JDK 及兼容原版 classfile 的 ASM 执行。

```sh
python3 engine_patch/build_agent.py \
  --game-jar /path/to/B42.22.2/projectzomboid.jar \
  --asm-jar /path/to/asm.jar \
  --asm-tree-jar /path/to/asm-tree.jar \
  --output dist/WinterHomeSafehouseAgent.jar
```
