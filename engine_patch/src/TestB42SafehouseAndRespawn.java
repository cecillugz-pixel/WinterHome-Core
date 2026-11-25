import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.KahluaTable;
import se.krka.kahlua.vm.KahluaThread;
import se.krka.kahlua.vm.LuaClosure;
import sun.misc.Unsafe;
import winterhome.safehouse.HousingBridge;
import zombie.core.raknet.UdpConnection;
import zombie.iso.areas.SafeHouse;
import zombie.network.ServerOptions;

/**
 * Real B42.22.2 JVM + -javaagent + Kahlua verification harness:
 * 1. Verifies runtime -javaagent bytecode transformation & JVM linkage of all 14 target classes
 *    against the unmodified signed B42.22.2 projectzomboid.jar.
 * 2. Exercises SafeHouse injected wh* methods + HousingBridge v2 (expiry, canRespawn, death clear,
 *    W/H center math, WHSH:area, WHSH:death, WithPlayer1, vanilla title match, town, fixed SpawnPoint,
 *    requireNativeAdminOrSelf).
 * 3. Compiles all modified WinterHome safehouse Lua files with B42.22.2's real LuaCompiler
 *    and runs full behavioral test suites inside B42.22.2's real Kahlua VM (no global next()!).
 */
public final class TestB42SafehouseAndRespawn {
    private static void check(boolean cond, String msg) {
        if (!cond) throw new AssertionError("FAILED: " + msg);
    }

    private static Object invokeStatic(Class<?> cls, String name, Class<?>[] types, Object... args) throws Exception {
        Method m = cls.getMethod(name, types);
        return m.invoke(null, args);
    }

    private static UdpConnection fakeConnection(String username) throws Exception {
        Field f = Unsafe.class.getDeclaredField("theUnsafe");
        f.setAccessible(true);
        Unsafe u = (Unsafe) f.get(null);
        UdpConnection conn = (UdpConnection) u.allocateInstance(UdpConnection.class);
        conn.setUserName(username);
        conn.players = new zombie.characters.IsoPlayer[4];
        return conn;
    }

    private static void verifyLinkage() throws Exception {
        String[] classes = {
            "winterhome.safehouse.HousingBridge",
            "zombie.iso.areas.SafeHouse",
            "zombie.network.packets.character.CreatePlayerPacket",
            "zombie.iso.IsoWorld",
            "zombie.network.GameServer",
            "zombie.chat.ChatManager",
            "zombie.network.packets.connection.LoadPlayerProfilePacket",
            "zombie.network.packets.safehouse.SafehouseAcceptPacket",
            "zombie.network.packets.safehouse.SafehouseInvitePacket",
            "zombie.network.packets.safehouse.SafehouseChangeMemberPacket",
            "zombie.network.packets.safehouse.SafehouseChangeOwnerPacket",
            "zombie.network.packets.safehouse.SafehouseChangeRespawnPacket",
            "zombie.network.packets.safehouse.SafehouseChangeTitlePacket",
            "zombie.network.packets.safehouse.SafehouseReleasePacket",
            "zombie.network.packets.safehouse.SafehouseClaimPacket",
        };
        ClassLoader cl = TestB42SafehouseAndRespawn.class.getClassLoader();
        for (String name : classes) {
            Class<?> cls = Class.forName(name, false, cl);
            cls.getDeclaredMethods();
            cls.getDeclaredFields();
        }
        int ver = (Integer) invokeStatic(SafeHouse.class, "whVersion", new Class<?>[0]);
        check(ver == 2, "SafeHouse.whVersion() must be 2, got " + ver);
        // Verify original renamed methods exist on transformed SafeHouse
        SafeHouse.class.getMethod("whOriginalTrepass", zombie.iso.IsoGridSquare.class, zombie.characters.IsoPlayer.class);
        SafeHouse.class.getMethod("whOriginalLoot", zombie.iso.IsoGridSquare.class, zombie.characters.IsoPlayer.class);
        System.out.println("PASS [Java Linkage] All " + classes.length + " B42.22.2 classes transformed & linked cleanly via -javaagent.");
    }

    private static void verifyNativeBridgeBehavior() throws Exception {
        zombie.core.random.RandStandard.INSTANCE.init();
        ServerOptions.instance.safehouseAllowRespawn.setValue(true);
        ServerOptions.instance.playerRespawnWithSelf.setValue(true);
        ServerOptions.instance.spawnPoint.setValue("0,0,0");

        SafeHouse.clearSafehouseList();
        SafeHouse h1 = SafeHouse.addSafeHouse(3500, 10900, 40, 20, "8号");
        h1.setTitle("8号的安全屋");
        h1.addPlayer("MemberA");
        h1.setRespawnInSafehouse(true, "8号");
        h1.setRespawnInSafehouse(true, "MemberA");
        invokeStatic(SafeHouse.class, "whBind",
            new Class<?>[]{String.class, int.class, int.class, int.class, int.class, int.class},
            "whsh_1", 3500, 10900, 40, 20, 1 | 4);

        // 1. canRespawn checks owner, member, opt-in, server option, and policy consistently
        Class<?>[] canTypes = {String.class, int.class, int.class, int.class, int.class};
        check((Boolean) invokeStatic(SafeHouse.class, "whCanRespawn", canTypes, "8号", 3500, 10900, 40, 20),
            "owner with opt-in can respawn");
        check((Boolean) invokeStatic(SafeHouse.class, "whCanRespawn", canTypes, "MemberA", 3500, 10900, 40, 20),
            "member with opt-in and allowRespawn can respawn");
        check(!(Boolean) invokeStatic(SafeHouse.class, "whCanRespawn", canTypes, "6号", 3500, 10900, 40, 20),
            "non-member 6号 cannot respawn in 8号 house");

        h1.setRespawnInSafehouse(false, "8号");
        check(!(Boolean) invokeStatic(SafeHouse.class, "whCanRespawn", canTypes, "8号", 3500, 10900, 40, 20),
            "owner who disabled opt-in must NOT pass canRespawn");
        h1.setRespawnInSafehouse(true, "8号");

        ServerOptions.instance.safehouseAllowRespawn.setValue(false);
        check(!(Boolean) invokeStatic(SafeHouse.class, "whCanRespawn", canTypes, "8号", 3500, 10900, 40, 20),
            "owner blocked when SafehouseAllowRespawn=false");
        ServerOptions.instance.safehouseAllowRespawn.setValue(true);

        // 2. Policy flag blocks member but still allows owner
        invokeStatic(SafeHouse.class, "whBind",
            new Class<?>[]{String.class, int.class, int.class, int.class, int.class, int.class},
            "whsh_1", 3500, 10900, 40, 20, 1);
        check(!(Boolean) invokeStatic(SafeHouse.class, "whCanRespawn", canTypes, "MemberA", 3500, 10900, 40, 20),
            "member blocked when policy allowRespawn=false");
        check((Boolean) invokeStatic(SafeHouse.class, "whCanRespawn", canTypes, "8号", 3500, 10900, 40, 20),
            "owner still allowed when opt-in true");
        invokeStatic(SafeHouse.class, "whBind",
            new Class<?>[]{String.class, int.class, int.class, int.class, int.class, int.class},
            "whsh_1", 3500, 10900, 40, 20, 1 | 4);

        // 3. Death set / get / clear isolated by exact character username
        invokeStatic(SafeHouse.class, "whSetDeath", new Class<?>[]{String.class, int.class, int.class, int.class}, "8号", 4123, 11055, -1);
        invokeStatic(SafeHouse.class, "whSetDeath", new Class<?>[]{String.class, int.class, int.class, int.class}, "6号", 7446, 8328, 0);
        check("4123,11055,-1".equals(invokeStatic(SafeHouse.class, "whGetDeath", new Class<?>[]{String.class}, "8号")),
            "8号 death stored with basement Z");
        check("7446,8328,0".equals(invokeStatic(SafeHouse.class, "whGetDeath", new Class<?>[]{String.class}, "6号")),
            "6号 death independent from 8号");
        invokeStatic(SafeHouse.class, "whClearDeath", new Class<?>[]{String.class}, "8号");
        check("".equals(invokeStatic(SafeHouse.class, "whGetDeath", new Class<?>[]{String.class}, "8号")),
            "8号 death cleared");
        check("7446,8328,0".equals(invokeStatic(SafeHouse.class, "whGetDeath", new Class<?>[]{String.class}, "6号")),
            "clearing 8号 must not clear 6号");

        // 4. Expiry check delegates accurately
        long now = System.currentTimeMillis();
        h1.setLastVisited(now - 10_000L);
        check(!HousingBridge.expired(h1, now, 3600_000L), "valid house must not be expired");
        check(HousingBridge.expired(h1, now + 7200_000L, 3600_000L), "past-deadline house must be expired");

        // 5. noForcedSafehouse & allowClientSafehousePreload suppress vanilla hijacks
        check(HousingBridge.noForcedSafehouse("8号") == null, "noForcedSafehouse suppresses CreatePlayer hijack");
        check(!HousingBridge.allowClientSafehousePreload(h1, "8号"), "allowClientSafehousePreload suppresses IsoWorld hijack");

        // 6. Full resolve() matrix with real UdpConnection
        UdpConnection conn8 = fakeConnection("8号");
        UdpConnection conn6 = fakeConnection("6号");
        UdpConnection connMem = fakeConnection("MemberA");

        // 6a. WHSH:area:x:y:w:h uses CORRECT W/H center (3500+40/2=3520, 10900+20/2=10910), NOT swapped!
        int[] houseRes = HousingBridge.resolve(conn8, (byte) 0, "WHSH:area:3500:10900:40:20", 6300, 5300, 0);
        check(houseRes[0] == 3520 && houseRes[1] == 10910 && houseRes[2] == 0,
            "WHSH:area must compute (x+w/2, y+h/2)=(3520,10910,0), got " + houseRes[0] + "," + houseRes[1] + "," + houseRes[2]);

        // 6b. Joined member choosing WHSH:area succeeds
        int[] memRes = HousingBridge.resolve(connMem, (byte) 0, "WHSH:area:3500:10900:40:20", 6300, 5300, 0);
        check(memRes[0] == 3520 && memRes[1] == 10910 && memRes[2] == 0, "joined member WHSH:area succeeds");

        // 6c. Unauthorized player 6号 choosing 8号's house falls back cleanly to vanilla coords (no kick!)
        int[] unauthRes = HousingBridge.resolve(conn6, (byte) 0, "WHSH:area:3500:10900:40:20", 6300, 5300, 0);
        check(unauthRes[0] == 6300 && unauthRes[1] == 5300 && unauthRes[2] == 0, "unauthorized WHSH:area falls back cleanly");

        // 6d. WHSH:death resolves persisted death coords and clears them afterward
        HousingBridge.setDeath("8号", 4123, 11055, -1);
        int[] deathRes = HousingBridge.resolve(conn8, (byte) 0, "WHSH:death", 6300, 5300, 0);
        check(deathRes[0] == 4123 && deathRes[1] == 11055 && deathRes[2] == -1, "WHSH:death returns persisted death coords");
        check("".equals(HousingBridge.getDeath("8号")), "WHSH:death consumes stored death");

        // 6e. WithPlayer1 uses persisted death when existing == null (reconnect-while-dead)
        HousingBridge.setDeath("8号", 4500, 11200, 1);
        int[] wpRes = HousingBridge.resolve(conn8, (byte) 0, "WithPlayer1", 6300, 5300, 0);
        check(wpRes[0] == 4500 && wpRes[1] == 11200 && wpRes[2] == 1, "WithPlayer1 resolves persisted death");

        // 6f. Ordinary town preserves vanilla coordinates (NEVER hijacked to safehouse even though opt-in is true!)
        int[] townRes = HousingBridge.resolve(conn8, (byte) 0, "Riverside, KY", 6300, 5300, 0);
        check(townRes[0] == 6300 && townRes[1] == 5300 && townRes[2] == 0, "town coords preserved untouched");

        // 6g. Vanilla client choosing safehouse by title resolves to safehouse center
        int[] vanillaTitleRes = HousingBridge.resolve(conn8, (byte) 0, "8号的安全屋", 6300, 5300, 0);
        check(vanillaTitleRes[0] == 3520 && vanillaTitleRes[1] == 10910 && vanillaTitleRes[2] == 0,
            "vanilla client selecting safehouse title resolves to safehouse");

        // 6h. requireNativeAdminOrSelf allows self, blocks others
        HousingBridge.requireNativeAdminOrSelf(conn8, h1, "8号");
        HousingBridge.requireNativeAdminOrSelf(connMem, h1, "MemberA");
        boolean blockedOther = false;
        try {
            HousingBridge.requireNativeAdminOrSelf(conn6, h1, "8号");
        } catch (IllegalArgumentException expected) {
            blockedOther = true;
        }
        check(blockedOther, "requireNativeAdminOrSelf must reject non-self non-admin");

        SafeHouse.clearSafehouseList();
        System.out.println("PASS [Java Bridge] SafeHouse + HousingBridge v2 native B42.22.2 behavioral checks passed.");
    }

    private static KahluaTable newB42KahluaEnv(J2SEPlatform platform) throws Exception {
        KahluaTable env = platform.newTable();
        env.rawset("_G", env);
        se.krka.kahlua.j2se.MathLib.register(platform, env);
        se.krka.kahlua.stdlib.BaseLib.register(env);
        se.krka.kahlua.stdlib.RandomLib.register(platform, env);
        se.krka.kahlua.stdlib.StringLib.register(platform, env);
        se.krka.kahlua.stdlib.CoroutineLib.register(platform, env);
        se.krka.kahlua.stdlib.OsLib.register(platform, env);
        se.krka.kahlua.stdlib.TableLib.register(platform, env);
        LuaCompiler.register(env);
        KahluaThread t = new KahluaThread(platform, env);
        t.debugOwnerThread = Thread.currentThread();
        String stdlib =
            "pairs = table.pairs\n" +
            "ipairs = table.ipairs\n" +
            "function assert(c, ...) if c then return c, ... end if select('#', ...) == 0 then error('assertion failed!') end error(...) end\n" +
            "function math.min(a, ...) local m = a; for i = 1, select('#', ...) do local v = select(i, ...); if v < m then m = v end end; return m end\n" +
            "function math.max(a, ...) local m = a; for i = 1, select('#', ...) do local v = select(i, ...); if v > m then m = v end end; return m end\n" +
            "function table.sort(t, cmp)\n" +
            "  cmp = cmp or function(a, b) return a < b end\n" +
            "  for i = 2, #t do\n" +
            "    local v = t[i]; local j = i - 1\n" +
            "    while j >= 1 and cmp(v, t[j]) do t[j + 1] = t[j]; j = j - 1 end\n" +
            "    t[j + 1] = v\n" +
            "  end\n" +
            "end\n";
        Object[] r = t.pcall(LuaCompiler.loadstring(stdlib, "stdlib.lua", env), new Object[0]);
        check(Boolean.TRUE.equals(r[0]), "stdlib init failed: " + (r.length > 1 ? r[1] : ""));
        return env;
    }

    private static void verifyLuaSyntax(List<Path> luaFiles) throws Exception {
        J2SEPlatform platform = new J2SEPlatform();
        KahluaTable env = newB42KahluaEnv(platform);
        for (Path p : luaFiles) {
            try (var in = Files.newInputStream(p)) {
                LuaCompiler.loadis(in, p.getFileName().toString(), env);
            }
        }
        System.out.println("PASS [Real B42.22.2 LuaCompiler] Compiled " + luaFiles.size() + " Lua source files with zero syntax errors.");
    }

    private static void runKahluaScript(String label, String luaSource, java.util.Map<String, Path> fileMap) throws Exception {
        J2SEPlatform platform = new J2SEPlatform();
        KahluaTable env = newB42KahluaEnv(platform);
        KahluaThread thread = new KahluaThread(platform, env);
        thread.debugOwnerThread = Thread.currentThread();
        // Verify global next really is nil in B42 Kahlua!
        check(env.rawget("next") == null, "B42 Kahlua environment must not have global next()");
        // Real UTF-8 InputStream loadfile matching PZ B42.22.2 LuaManager
        env.rawset("loadfile", (se.krka.kahlua.vm.JavaFunction) (callFrame, nArgs) -> {
            String key = String.valueOf(callFrame.get(0));
            Path p = fileMap.get(key);
            if (p == null) throw new RuntimeException("missing registered lua file: " + key);
            try (var in = Files.newInputStream(p)) {
                LuaClosure c = LuaCompiler.loadis(in, p.getFileName().toString(), env);
                callFrame.push(c);
                return 1;
            } catch (Exception e) {
                throw new RuntimeException(e);
            }
        });
        LuaClosure closure = LuaCompiler.loadis(
            new java.io.ByteArrayInputStream(luaSource.getBytes(java.nio.charset.StandardCharsets.UTF_8)),
            label,
            env
        );
        Object[] result = thread.pcall(closure, new Object[0]);
        if (!Boolean.TRUE.equals(result[0])) {
            throw new AssertionError("Kahlua failed in " + label + ": " + result[1] + "\n" + (result.length > 2 ? result[2] : ""));
        }
        System.out.println("PASS [Real B42.22.2 Kahlua] " + label);
    }

    private static String extractLuaBlock(Path pyFile, String varName) throws Exception {
        String content = Files.readString(pyFile);
        String marker = varName + " = r\"\"\"";
        int start = content.indexOf(marker);
        if (start < 0) throw new IllegalStateException("Missing " + marker + " in " + pyFile);
        start += marker.length();
        int end = content.indexOf("\n\"\"\"", start);
        if (end < 0) throw new IllegalStateException("Unterminated " + marker);
        return content.substring(start, end);
    }

    private static String luaQuote(Path p) {
        return "\"" + p.toAbsolutePath().toString().replace("\\", "/") + "\"";
    }

    public static void main(String[] args) throws Exception {
        Path repoRoot = Path.of(args[0]);
        verifyLinkage();
        verifyNativeBridgeBehavior();

        Path shared = repoRoot.resolve("src/modules/safehouse/shared/Shared.lua");
        Path loc = repoRoot.resolve("src/modules/safehouse/shared/Localization.lua");
        Path spawn = repoRoot.resolve("src/modules/safehouse/client/Spawn.lua");
        Path client = repoRoot.resolve("src/modules/safehouse/client/Client.lua");
        Path audit = repoRoot.resolve("src/modules/safehouse/server/Audit.lua");
        Path core = repoRoot.resolve("src/modules/safehouse/server/ServerCore.lua");
        Path server = repoRoot.resolve("src/modules/safehouse/server/Server.lua");
        Path trans = repoRoot.resolve("src/modules/safehouse/server/Transactions.lua");

        verifyLuaSyntax(List.of(shared, loc, spawn, client, audit, core, server, trans));

        // Provide PZ-compatible require() + clean ASCII keys mapped to UTF-8 InputStreams
        String helper =
            "package = { loaded = {} }\n" +
            "function require(name) return package.loaded[name] end\n";
        java.util.Map<String, Path> fileMap = java.util.Map.of(
            "SHARED", shared,
            "LOC", loc,
            "SPAWN", spawn,
            "AUDIT", audit,
            "CORE", core,
            "SERVER", server,
            "TRANS", trans
        );

        // Run Spawn Selection Suite under REAL B42.22.2 Kahlua!
        String spawnTest = helper
            + "SHARED_PATH = 'SHARED'\n"
            + "LOC_PATH = 'LOC'\n"
            + "SPAWN_PATH = 'SPAWN'\n"
            + extractLuaBlock(repoRoot.resolve("tests/modules/safehouse/test_spawn_selection.py"), "LUA_BEHAVIOR_TEST");
        runKahluaScript("SpawnSelectionMatrix", spawnTest, fileMap);

        // Run Lifecycle + Renewal + Transfer + Audit Suite under REAL B42.22.2 Kahlua!
        String lifeTest = helper
            + "SHARED_PATH = 'SHARED'\n"
            + "AUDIT_PATH = 'AUDIT'\n"
            + "CORE_PATH = 'CORE'\n"
            + "SERVER_PATH = 'SERVER'\n"
            + "TRANS_PATH = 'TRANS'\n"
            + extractLuaBlock(repoRoot.resolve("tests/modules/safehouse/test_safehouse_lifecycle.py"), "LUA_LIFECYCLE_TEST");
        runKahluaScript("SafehouseLifecycleMatrix", lifeTest, fileMap);

        System.out.println("ALL B42.22.2 JAVA + -javaagent + KAHLUA VERIFICATION CHECKS PASSED!");
    }
}
