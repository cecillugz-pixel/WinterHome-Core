"""v0.9.30: short intros, optional legacy rules, independent server tasks."""
import ctypes
import ctypes.util
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SPLIT = ROOT/'src/modules/activity/shared/MACE_Intro.lua'
DETAIL = (ROOT/'src/modules/activity/client/MACE_JournalPage.lua').read_text(encoding='utf-8')
SERVER = (ROOT/'src/modules/activity/server/MACE_Content.lua').read_text(encoding='utf-8')

class TestActivityIntro(unittest.TestCase):
    def test_data_contract_and_layout(self):
        self.assertIn('intro=intro and {CN=intro}', SERVER)
        self.assertIn('rules=rules and {CN=rules}', SERVER)
        self.assertIn('Intro.split(text.CN)', SERVER)
        self.assertIn('self.liveRowsData=V.rows(row.kind,row.id)', DETAIL)
        self.assertNotIn('self:compile(', DETAIL)
        self.assertIn('self:placeScroll(self.document,42,291,623,53,12)', DETAIL)
        self.assertIn('local infoH=self.hasLower and 102 or 342', DETAIL)
        self.assertIn('local lowerY,lowerH=363,239', DETAIL)
        self.assertIn('url=="detail://rules"', DETAIL)
        self.assertIn('url=="detail://intro"', DETAIL)
        self.assertIn('self.rewardVisible=#previews>0 or self.footerRow~=nil', DETAIL)
        self.assertNotIn('self.summaryProgress', DETAIL)

    def test_parser_on_legacy_and_short_txt(self):
        lib=ctypes.util.find_library('lua5.4') or ctypes.util.find_library('lua5.3')
        if not lib:
            self.skipTest('Lua interpreter unavailable')
        lua=ctypes.CDLL(lib)
        lua.luaL_newstate.restype=ctypes.c_void_p
        lua.luaL_openlibs.argtypes=[ctypes.c_void_p]
        lua.luaL_loadstring.argtypes=[ctypes.c_void_p,ctypes.c_char_p]
        lua.luaL_loadstring.restype=ctypes.c_int
        lua.lua_pcallk.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_longlong,ctypes.c_void_p]
        lua.lua_pcallk.restype=ctypes.c_int
        lua.lua_tolstring.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_void_p]
        lua.lua_tolstring.restype=ctypes.c_char_p
        lua.lua_close.argtypes=[ctypes.c_void_p]
        l=lua.luaL_newstate()
        try:
            lua.luaL_openlibs(l)
            code=f'''local M=dofile([==[{SPLIT.as_posix()}]==])
local input=[==[[[activity_id:halloween_candy_collection_2026]]
古斯塔夫准备了糖果交换活动。

还有一只古怪的猴子玩偶。

### 活动时间
[[event_time]]

### 活动规则
提交任意种类的糖果，累计20个。每日次数有限。

### 活动进度
[[campaign:halloween_candy_collection_2026]]
]==]
local intro,rules=M.split(input)
assert(intro=="古斯塔夫准备了糖果交换活动。\\n\\n还有一只古怪的猴子玩偶。", "legacy introduction "..intro)
assert(rules=="提交任意种类的糖果，累计20个。每日次数有限。", "legacy rules "..rules)
local a,b=M.split("这是一段简单的活动介绍，后端直接从活动ID展示任务和奖励。")
assert(a=="这是一段简单的活动介绍，后端直接从活动ID展示任务和奖励。" and b=="")
local c,d=M.split("# 旧标题\\n真正的简介。\\n### 活动规则\\n详细规则")
assert(c=="真正的简介。" and d=="详细规则")
'''
            err=lua.luaL_loadstring(l,code.encode('utf-8'))
            self.assertEqual(err,0, lua.lua_tolstring(l,-1,None).decode('utf-8','replace') if err else '')
            err=lua.lua_pcallk(l,0,0,0,0,None)
            self.assertEqual(err,0,lua.lua_tolstring(l,-1,None).decode('utf-8','replace') if err else '')
        finally:
            lua.lua_close(l)

if __name__=='__main__': unittest.main()
