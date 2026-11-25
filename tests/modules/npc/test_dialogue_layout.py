"""NPC dialogue layout and existing dispatch contract (Lua mocks, not game rendering)."""
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(ROOT/'tests/modules/titles'))
from test_title_align import run_lua
run_lua('ROOT = '+repr(str(ROOT))+'\n'+Path(__file__).with_name('dialogue_layout.lua').read_text(encoding='utf-8'))
