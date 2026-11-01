-- LuaTeX can return zero for an uncaught Lua error. Preserve real test failure.
local script=assert(table.remove(arg,1),"test script required")
local ok,why=pcall(dofile,script)
if not ok then io.stderr:write(tostring(why).."\n");os.exit(1) end
