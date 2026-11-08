# 目录整理验证范围（2026-11-08）

## 静态等价性

- 以原 main 0.9.12 快照为冻结基线。迁移后 1,448 个工坊**输出路径各有唯一映射源**（共享素材允许一份源码输出多个原路径），按 Git blob SHA 对比全部一致，工坊源码旧目录不再保留第二份副本。
- config/build/path-map.json 使整理后的 src、assets、config 和 third_party 逐项还原到 B42 原发布路径。名字相同但原路径不同的文件不互相覆盖。
- python tools/validate.py 校验映射覆盖、原 0.9.12 SHA-256 发布清单、Mod/Workshop ID、JSON/XML、JAR CRC，Lua 语法在具备 5.3/5.4 解析器时检验。
- python tools/build.py 只有验证通过后才生成发布包，并输出 ZIP CRC 和 SHA-256 清单。
- 结构迁移不得更改现有 Lua require、事件挂接、存档键、纹理 ID、音效 ID 或原版游戏加载目录。

## 限制

已有 UI 和个人加成离线脚本移动进 tests/，部分脚本依赖原工作目录与模拟数据，不能声明已重新执行。单机与多人游戏内测试仍未进行，不能用 Git SHA 一致推断 B42 加载和多人行为全部已经过实测。未经测试不直接变更 Steam 工坊或正式服务器。
