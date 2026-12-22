package winterhome.admin;

import java.lang.invoke.MethodHandle;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.regex.Pattern;

public final class Console {
    static final Pattern INPUT = Pattern.compile(
        "([a-z]+)[ \\t]+(?:\"([^\"\\p{Cntrl}]{1,128})\"|([^\"\\s\\p{Cntrl}]{1,128}))(?:[ \\t]+([^\\s\"]+))?(?:[ \\t]+([^\\s\"]+))?"
    );
    static final String HELP = "[Admin] balance \"name\" | money \"name\" coins|mew_coins +/-amount | car \"name\" Base.Model [1-10]";

    private static final String SCRIPT = loadScript();
    private static volatile Bridge bridge;
    private static Object cachedEnv;
    private static Object cachedChunk;

    private record Bridge(Field env, Field thread, Field caller, Method loadstring, Method pcall) {}

    private static String loadScript() {
        try (var in = Console.class.getResourceAsStream("/admin.lua")) {
            if (in == null) return null;
            return new String(in.readAllBytes(), StandardCharsets.UTF_8);
        } catch (Exception ex) {
            return null;
        }
    }

    private static Bridge resolveBridge() throws Exception {
        Bridge b = bridge;
        if (b != null) return b;
        String k = "se.krka.kahlua.";
        Class<?> lm = Class.forName("zombie.Lua.LuaManager");
        Class<?> tableCls = Class.forName(k + "vm.KahluaTable");
        Class<?> threadCls = Class.forName(k + "vm.KahluaThread");
        Class<?> callerCls = Class.forName(k + "integration.LuaCaller");
        Class<?> compilerCls = Class.forName(k + "luaj.compiler.LuaCompiler");
        b = new Bridge(
            lm.getField("env"),
            lm.getField("thread"),
            lm.getField("caller"),
            compilerCls.getMethod("loadstring", String.class, String.class, tableCls),
            callerCls.getMethod("pcall", threadCls, Object.class, Object[].class)
        );
        bridge = b;
        return b;
    }

    static String[] parse(String line) {
        if (line.length() > 512) return null;
        var m = INPUT.matcher(line.strip());
        if (!m.matches()) return null;
        String op = m.group(1), user = m.group(2) == null ? m.group(3) : m.group(2), id = m.group(4), amount = m.group(5);
        if (user.isBlank() || !user.equals(user.strip())) return null;
        switch (op) {
            case "balance" -> {
                if (id != null) return null;
            }
            case "money" -> {
                if (id == null || amount == null || !amount.matches("[+-]?[1-9][0-9]{0,9}") || Math.abs(Long.parseLong(amount)) > 2147483647L) {
                    return null;
                }
                id = switch (id) {
                    case "coins", "冬日币" -> "coins";
                    case "mew_coins", "喵喵币" -> "mew_coins";
                    default -> null;
                };
                if (id == null) return null;
                amount = Long.toString(Long.parseLong(amount));
            }
            case "car" -> {
                if (id == null || id.length() > 128 || !id.matches("[A-Za-z0-9_]+[.][A-Za-z0-9_-]+")) return null;
                if (amount == null) amount = "1";
                if (!amount.matches("[1-9]|10")) return null;
            }
            default -> {
                return null;
            }
        }
        return new String[]{op, user, id == null ? "" : id, amount == null ? "0" : amount};
    }

    public static String route(String line, Object conn, MethodHandle original) throws Throwable {
        if (conn != null || line == null) return (String) original.invoke(line, conn);
        String cmd = line.stripLeading().split("\\s+", 2)[0];
        if (!cmd.equals("money") && !cmd.equals("balance") && !cmd.equals("car")) {
            return (String) original.invoke(line, conn);
        }
        String[] args = parse(line);
        if (args == null) return HELP;
        String prefix = "[Admin] " + Arrays.toString(args) + " ";
        return prefix + execute(args);
    }

    static String execute(String[] args) {
        if (SCRIPT == null) return "FAIL script missing";
        Object env, thread, caller, chunk;
        Bridge b;
        try {
            b = resolveBridge();
            env = b.env().get(null);
            thread = b.thread().get(null);
            caller = b.caller().get(null);
            if (env == null || thread == null || caller == null) return "FAIL Lua unavailable";
            if (env != cachedEnv || cachedChunk == null) {
                cachedChunk = b.loadstring().invoke(null, SCRIPT, "WinterHomeAdmin", env);
                cachedEnv = env;
            }
            chunk = cachedChunk;
        } catch (Exception | LinkageError ex) {
            return "FAIL Lua bridge unavailable: " + ex;
        }

        try {
            Object[] result = (Object[]) b.pcall().invoke(caller, thread, chunk, Arrays.copyOf(args, 4, Object[].class));
            if (result == null || result.length < 2 || !Boolean.TRUE.equals(result[0]) || !(result[1] instanceof String)) {
                return "REVIEW do not retry: " + (result != null && result.length > 1 ? result[1] : "no response");
            }
            return (String) result[1];
        } catch (Exception | LinkageError ex) {
            return "REVIEW do not retry: " + ex;
        }
    }
}
