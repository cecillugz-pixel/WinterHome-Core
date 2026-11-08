#!/usr/bin/env python3
"""Generate evidence for duplicate assets, Lua requires and event hooks.

Important: this is a static advisory report, NOT an automatic dead-code remover.
"""
import argparse
from collections import defaultdict, Counter
import hashlib
import json
from pathlib import Path
import re
from validate import ROOT, MOD, load_mapping

REQUIRE = re.compile(r"\brequire\s*(?:\(\s*)?['\"]([A-Za-z0-9_./-]+)['\"]")
HOOK = re.compile(r"\bEvents\.([A-Za-z0-9_]+)\.Add\s*\(")
CANDIDATE_WORDS = re.compile(r"(legacy|retired|unused|debug|testcontext|deprecated)", re.I)

def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--output", type=Path, default=ROOT / "dist/audit")
    args = ap.parse_args()
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    mapping = load_mapping()
    by_output = {o: s for s, o in mapping}
    lua_files = [(s, o) for s, o in mapping if o.endswith(".lua")]
    duplicate_data = defaultdict(list)
    hooks = defaultdict(list)
    unresolved = defaultdict(list)
    requires = []
    names_used = set()
    for source, output in mapping:
        data = (ROOT / source).read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        duplicate_data[digest].append((source, output, len(data)))
    for source, output in lua_files:
        text = (ROOT / source).read_text(encoding="utf-8-sig", errors="replace")
        for item in REQUIRE.finditer(text):
            module = item.group(1)
            names_used.add(module)
            # Resolve against bundled Lua scopes, not just the caller's folder.
            candidates = [f"{MOD}/{edition}/media/lua/{scope}/{module}.lua"
                          for edition in ("42", "common")
                          for scope in ("shared", "client", "server")]
            resolved = [c for c in candidates if c in by_output]
            requires.append({"from": source, "module": module,
                             "internal": bool(resolved), "resolved_outputs": resolved})
            if not resolved:
                unresolved[module].append(source)
        for item in HOOK.finditer(text):
            hooks[item.group(1)].append(source)
    duplicates = [{"sha256": digest, "bytes": members[0][2],
                   "copies": [{"source": s, "output": o} for s, o, _ in members]}
                  for digest, members in duplicate_data.items() if len(members) > 1]
    duplicates.sort(key=lambda x: (len(x["copies"]) - 1) * x["bytes"], reverse=True)
    candidates = []
    for source, output in lua_files:
        path = output.rsplit("/", 1)[-1]
        if CANDIDATE_WORDS.search(path):
            stem = output.rsplit("/lua/", 1)[-1].split("/", 1)[-1].removesuffix(".lua")
            direct_require = sum(1 for r in requires if r["module"].endswith(stem))
            candidates.append({"source": source, "output": output,
                               "textual_require_count": direct_require,
                               "note": "Auto-loading and dynamic references can still keep this file active"})
    report = {
        "version": (ROOT / "VERSION").read_text(encoding="utf-8").strip(),
        "files": len(mapping), "lua_files": len(lua_files),
        "require_calls": len(requires), "internal_require_calls": sum(x["internal"] for x in requires),
        "external_or_unresolved_require_modules": [
            {"name": k, "call_sites": len(v), "source_example": v[0]}
            for k, v in sorted(unresolved.items(), key=lambda x: (-len(x[1]), x[0]))],
        "event_add_calls": [{"event": k, "sites": len(v), "sources": v}
                            for k, v in sorted(hooks.items(), key=lambda x: (-len(x[1]), x[0]))],
        "exact_duplicate_groups": duplicates,
        "legacy_named_candidates": candidates,
        "safe_to_delete": [],  # This report never confirms zero runtime references.
        "warnings": ["Lua auto-load, dynamic require, resource IDs and external mods make static dead-code inference incomplete."]
    }
    (out / "dependency-audit.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    lines = ["# WinterHome 静态依赖及重复资源审计", "",
             f"- 发布文件：{len(mapping)}；Lua：{len(lua_files)}",
             f"- require 调用：{len(requires)}，其中仓库路径能够静态解析：{report['internal_require_calls']}",
             f"- 精确重复文件组：{len(duplicates)}；不是可直接删除的名单。",
             f"- 事件 Add 静态匹配：{sum(len(v) for v in hooks.values())}。重复事件名称不等于重复注册缺陷。",
             "", "## 内容相同的文件（前20组）"]
    for item in duplicates[:20]:
        lines.append(f"- {item['bytes']} bytes × {len(item['copies'])} copies: " +
                     " | ".join(x["output"] for x in item["copies"]))
    lines.extend(["", "## 出现频繁的事件注册（前20项）"])
    for k, v in sorted(hooks.items(), key=lambda x: -len(x[1]))[:20]:
        lines.append(f"- {k}: {len(v)} text matches")
    lines.extend(["", "## 带历史/测试命名的源码（待核查）"])
    for item in candidates[:40]:
        lines.append(f"- {item['output']} （文本 require 约 {item['textual_require_count']} 处；不代表不使用）")
    lines.extend(["", "### 判定边界", "不解析动态 require、Lua 顶层自动加载、外部资源引用或运行时反射。",
                  "因此本脚本**绝不自动删除任何文件**。请结合单机/多人回归与真实日志后再清理。"])
    (out / "dependency-audit.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(json.dumps({"files": len(mapping), "lua": len(lua_files),
                      "require": len(requires), "duplicate_groups": len(duplicates),
                      "hook_sites": sum(len(v) for v in hooks.values()),
                      "output": str(out)}, ensure_ascii=False))

if __name__ == "__main__":
    main()
