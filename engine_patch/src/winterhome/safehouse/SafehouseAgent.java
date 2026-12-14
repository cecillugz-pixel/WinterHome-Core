package winterhome.safehouse;

import java.lang.instrument.ClassFileTransformer;
import java.lang.instrument.Instrumentation;
import java.security.ProtectionDomain;

public final class SafehouseAgent {
    public SafehouseAgent() {}

    public static void premain(String args, Instrumentation inst) {
        System.out.println("[WinterHomeSafehouseAgent] v2.1.1 (B42.22.2, Safehouse Subtraction + VanillaChatBridge) attached via -javaagent");
        inst.addTransformer(new ClassFileTransformer() {
            @Override
            public byte[] transform(
                    ClassLoader loader,
                    String className,
                    Class<?> classBeingRedefined,
                    ProtectionDomain protectionDomain,
                    byte[] classfileBuffer) {
                try {
                    byte[] out = ClassTransforms.transform(className, classfileBuffer);
                    if (out != null) {
                        System.out.println("[WinterHomeSafehouseAgent] transformed " + className);
                    }
                    return out;
                } catch (Throwable t) {
                    System.err.println("[WinterHomeSafehouseAgent] FAILED transforming " + className + ": " + t);
                    t.printStackTrace(System.err);
                    throw new IllegalStateException("Failed transforming " + className, t);
                }
            }
        }, false);
    }
}
