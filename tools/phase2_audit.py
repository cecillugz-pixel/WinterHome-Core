#!/usr/bin/env python3
"""Stage-two static inventory: old Lua entrypoints and event ownership.

This is intentionally conservative. A missing textual require DOES NOT mean a PZ
client/server/shared file is safe to remove: auto-loading and external mods exist.
"""
import argparse
from collections import defaultdict, Counter
import json
from pathlib import Path
import re
from validate import ROOT, load_mapping

LITERAL_REQUIRE = re.compile(r'\brequire\s*(?:\(\s*)?["\']([\w./-]+)["\']')
EVENT_ADD = re.compile(r'\bEvents\.([A-Za-z_]\w*)\.Add\s*\(')
PURE_FORWARD = re.compile(r'^return\s+require\s*(?:\(\s*)?["\']([\w./-]+)["\']\s*\)?\s*;?\s*$')
LUA_CONTEXT = re.compile(r'/media/lua/(client|server|shared)/(.+)\.lua$')


def without_line_comments(source):
    """Simple conservative preprocessing for classification only.

    Don't rewrite Lua code; preserve content while ignoring standalone '--' lines.
    If a file uses block comments, it will be marked OTHER rather than risking
    an incorrect pure-forwarder classification.
    """
    return "\n".join(line for line in source.splitlines()
                     if not line.lstrip().startswith("--")).strip()


def classify(source):
    body = without_line_comments(source)
    m = PURE_FORWARD.fullmatch(body)
    if m:
        return "PURE_FORWARD", m.group(1)
    if body in ("return", "return;", ""):
        return "INERT_GUARD", None
    return "EXECUTABLE_OR_COMPLEX", None


def domain(source):
    parts = source.split("/")
    if len(parts) >= 3 and parts[0] == "src":
        if parts[1] in ("modules", "core", "integrations"):
            return parts[1] + "/" + parts[2]
    return "other"


def inspect(mapping, read_file):
    rows = [(s, d) for s, d in mapping if d.endswith(".lua")]
    output_by_module = defaultdict(list)
    for s, d in rows:
        m = LUA_CONTEXT.search(d)
        if m:
            output_by_module[m.group(2)].append(d)
    contents = {}
    for s, _ in rows:
        if s not in contents:
            contents[s] = read_file(s)
    all_requires = []
    event_sites = []
    wrappers = []
    for source, output in rows:
        code = contents[source]
        kind, target = classify(code)
        module_name = LUA_CONTEXT.search(output)
        module_name = module_name.group(2) if module_name else ""
        for match in LITERAL_REQUIRE.finditer(code):
            all_requires.append({"caller": output, "module": match.group(1)})
        for match in EVENT_ADD.finditer(code):
            event_sites.append({"event": match.group(1), "domain": domain(source),
                                "side": LUA_CONTEXT.search(output).group(1) if LUA_CONTEXT.search(output) else "unknown",
                                "source": source, "runtime_path": output})
        if source.startswith("src/integrations/legacy/") or kind in ("INERT_GUARD", "PURE_FORWARD"):
            wrappers.append({"source": source, "runtime_path": output, "runtime_module": module_name,
                             "classification": kind, "forward_to": target,
                             "target_bundled": bool(output_by_module.get(target)) if target else None,
                             "hint": "Even a pure forwarder may be auto-loaded or referenced by external mods."})
    inbound = Counter(item["module"] for item in all_requires)
    for w in wrappers:
        w["textual_inbound_calls"] = inbound[w["runtime_module"]]
        w["keep_for_runtime_review"] = True
    grouped = defaultdict(list)
    for event in event_sites:
        grouped[event["event"]].append(event)
    overlaps = []
    for event, sites in grouped.items():
        by_side = defaultdict(list)
        for site in sites:
            by_side[site["side"]].append(site)
        for side, parts in by_side.items():
            if len(parts) > 1:
                overlaps.append({"event": event, "side": side, "sites": len(parts),
                                 "domains": dict(sorted(Counter(x["domain"] for x in parts).items())),
                                 "runtime_paths": [x["runtime_path"] for x in parts]})
    overlaps.sort(key=lambda x: (-x["sites"], x["event"], x["side"]))
    interesting = ("OnTick", "OnZombieDead", "OnHitZombie", "OnWeaponHitCharacter",
                   "OnClientCommand", "OnServerStarted", "OnGameStart")
    summary = {
        "workshop_lua_paths": len(rows),
        "physical_lua_sources": len(contents),
        "literal_requires": len(all_requires),
        "legacy_path_entries": sum(w["source"].startswith("src/integrations/legacy/") for w in wrappers),
        "pure_forward_entrypoints": sum(w["classification"] == "PURE_FORWARD" for w in wrappers),
        "inert_guard_entrypoints": sum(w["classification"] == "INERT_GUARD" for w in wrappers),
        "event_add_match_count": len(event_sites),
        "highlighted_events": {e: len(grouped.get(e, [])) for e in interesting},
        "auto_delete_approved": 0
    }
    report = {
        "summary": summary, "legacy_entrypoints": sorted(wrappers, key=lambda x: x["runtime_path"]),
        "event_sites": event_sites, "overlaps_for_review": overlaps,
        "external_or_unresolved_modules": [
            {"name": name, "calls": count}
            for name, count in sorted(inbound.items(), key=lambda x: (-x[1], x[0]))
            if name not in output_by_module
        ],
        "warnings": [
            "Comment/string text can cause false positives in textual require/Event scans.",
            "Lua client/server/shared directories may be auto-loaded even without a literal require.",
            "Two handlers for one event do not imply duplicate work; inspect owners, predicates, rates and dedup.",
            "Do not remove a legacy file until the matching B42 hosted multiplayer and singleplayer tests pass."
        ]
    }
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "dist/phase2")
    args = parser.parse_args()
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    report = inspect(load_mapping(), lambda source: (ROOT / source).read_text(encoding="utf-8-sig", errors="replace"))
    (out / "entrypoints-and-events.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    s = report["summary"]
    lines = ["# 阶段二：旧入口、事件注册与风险清单", "",
             "## 实际统计（静态扫描，非游戏运行采样）", "",
             *(f"- {k}: {v}" for k, v in s.items()), "",
             "## 旧兼容入口样本（最多120项）"]
    for entry in report["legacy_entrypoints"][:120]:
        lines.append(f"- `{entry['runtime_path']}` — {entry['classification']}; "
                     f"inbound={entry['textual_inbound_calls']}; "
                     f"forward={entry['forward_to'] or '-'}; bundled={entry['target_bundled']}")
    lines.extend(["", "## 同事件多处注册（按匹配数量排序）"])
    for entry in report["overlaps_for_review"][:35]:
        domains = ", ".join(f"{k}: {v}" for k, v in entry["domains"].items())
        lines.append(f"- {entry['event']} / {entry['side']}: {entry['sites']} 处 ({domains})")
    lines.extend(["", "## 重要边界",
                  "这些仅为静态匹配，不会自动删除旧 Lua 或修改运行时事件。",
                  "无直接 require 不能证明 PZ 自动加载文件无用；双重注册也不能证明奖励被重复发放。",
                  "请参照 JSON 中的每个真实运行路径调查外部兼容与 B42 多人加载。"])
    (out / "entrypoints-and-events.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(json.dumps(s, ensure_ascii=False))


if __name__ == "__main__":
    main()
