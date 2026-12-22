package winterhome.admin;

import java.io.PrintStream;
import java.lang.instrument.ClassFileTransformer;
import java.lang.instrument.Instrumentation;
import java.security.ProtectionDomain;
import java.util.jar.JarFile;

public final class Agent {
    static final String SERVER = "zombie/network/GameServer";

    private static void log(PrintStream ps, String msg) {
        try {
            if (ps != null) ps.println(msg);
        } catch (Throwable ignored) {
        }
    }

    public static void premain(String args, Instrumentation inst) {
        final PrintStream origOut = System.out;
        final PrintStream origErr = System.err;
        try {
            inst.addTransformer(new ClassFileTransformer() {
                @Override
                public byte[] transform(ClassLoader loader, String name, Class<?> c, ProtectionDomain d, byte[] b) {
                    if (!SERVER.equals(name)) return null;
                    try {
                        if (Class.forName(Console.class.getName(), false, loader) != Console.class) {
                            throw new IllegalStateException("loader");
                        }
                        byte[] out = Hook.patch(b, loader);
                        log(origOut, "[Admin] console hook installed");
                        return out;
                    } catch (Throwable ex) {
                        log(origErr, "[Admin] disabled: " + ex);
                        return null;
                    }
                }
            });
        } catch (Throwable ex) {
            log(origErr, "[Admin] disabled: " + ex);
        }
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 1) {
            throw new IllegalArgumentException("Usage: java -jar WinterHomeAdminAgent.jar <projectzomboid.jar>");
        }
        try (var jar = new JarFile(args[0])) {
            Hook.check(jar);
            System.out.println("[Admin] PASS: console call site + Lua bridge signatures (offline only)");
        }
    }
}
