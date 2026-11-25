package winterhome.safehouse;

import java.lang.instrument.ClassFileTransformer;
import java.lang.instrument.Instrumentation;
import java.security.ProtectionDomain;

/**
 * JVM -javaagent entrypoint for WinterHome Safehouse Engine Patch v2 (B42.22.2).
 * Applies deterministic bytecode transforms in memory so the signed projectzomboid.jar
 * is never modified and never fails JAR signature verification.
 */
public final class SafehouseAgent {
    public static void premain(String agentArgs, Instrumentation inst) {
        System.out.println("[WinterHomeSafehouseAgent] v2.0.0 (B42.22.2) attached via -javaagent");
        inst.addTransformer(new ClassFileTransformer() {
            @Override
            public byte[] transform(
                ClassLoader loader,
                String className,
                Class<?> classBeingRedefined,
                ProtectionDomain protectionDomain,
                byte[] classfileBuffer
            ) {
                try {
                    byte[] patched = ClassTransforms.transform(className, classfileBuffer);
                    if (patched != null) {
                        System.out.println("[WinterHomeSafehouseAgent] transformed " + className);
                    }
                    return patched;
                } catch (Throwable t) {
                    System.err.println("[WinterHomeSafehouseAgent] FAILED transforming " + className + ": " + t);
                    t.printStackTrace(System.err);
                    throw new IllegalStateException("WinterHomeSafehouseAgent transform failed on " + className, t);
                }
            }
        }, false);
    }
}
