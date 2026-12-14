#!/usr/bin/env python3
"""Build self-contained WinterHomeSafehouseAgent.jar (-javaagent) for PZ B42.22.2."""
import argparse
import hashlib
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent

MANIFEST = (
    "Manifest-Version: 1.0\r\n"
    "Premain-Class: winterhome.safehouse.SafehouseAgent\r\n"
    "Can-Retransform-Classes: true\r\n"
    "Implementation-Title: WinterHome Safehouse Engine Agent\r\n"
    "Implementation-Version: 2.1.1-B42.22.2\r\n"
    "\r\n"
).encode("utf-8")

def build_agent(game_jar: Path, asm_jar: Path, asm_tree_jar: Path, javac: str, output_jar: Path):
    with tempfile.TemporaryDirectory(prefix="wh-agent-build-") as tmp:
        classes_dir = Path(tmp) / "classes"
        classes_dir.mkdir(parents=True, exist_ok=True)
        cp = str(game_jar) + (";" if shutil.which("cmd") else ":") + str(asm_jar) + (";" if shutil.which("cmd") else ":") + str(asm_tree_jar)
        sources = [
            str(ROOT / "src/winterhome/safehouse/HousingBridge.java"),
            str(ROOT / "src/winterhome/safehouse/ClassTransforms.java"),
            str(ROOT / "src/winterhome/safehouse/SafehouseAgent.java"),
            str(ROOT / "src/winterhome/safehouse/VanillaChatBridge.java"),
        ]
        subprocess.run([javac, "--release", "17", "-encoding", "UTF-8", "-cp", cp, "-d", str(classes_dir), *sources], check=True)

        output_jar.parent.mkdir(parents=True, exist_ok=True)
        seen = set()
        with zipfile.ZipFile(output_jar, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as out:
            out.writestr("META-INF/MANIFEST.MF", MANIFEST)
            seen.add("META-INF/MANIFEST.MF")
            # Bundle compiled WinterHome classes
            for p in sorted(classes_dir.rglob("*.class")):
                rel = p.relative_to(classes_dir).as_posix()
                out.writestr(rel, p.read_bytes())
                seen.add(rel)
            # Shade ASM runtime classes (without META-INF signatures/module-info)
            for dep in (asm_jar, asm_tree_jar):
                with zipfile.ZipFile(dep) as z:
                    for name in sorted(z.namelist()):
                        if not name.endswith(".class") or name == "module-info.class" or name in seen:
                            continue
                        out.writestr(name, z.read(name))
                        seen.add(name)
        with zipfile.ZipFile(output_jar) as z:
            if z.testzip() is not None:
                raise RuntimeError("Agent JAR CRC check failed")
        digest = hashlib.sha256(output_jar.read_bytes()).hexdigest()
        print(f"Built {output_jar} ({output_jar.stat().st_size} bytes) sha256={digest}")

if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--game-jar", type=Path, required=True)
    ap.add_argument("--asm-jar", type=Path, required=True)
    ap.add_argument("--asm-tree-jar", type=Path, required=True)
    ap.add_argument("--javac", default="javac")
    ap.add_argument("--output", type=Path, default=ROOT / "dist/WinterHomeSafehouseAgent.jar")
    args = ap.parse_args()
    build_agent(args.game_jar, args.asm_jar, args.asm_tree_jar, args.javac, args.output)
