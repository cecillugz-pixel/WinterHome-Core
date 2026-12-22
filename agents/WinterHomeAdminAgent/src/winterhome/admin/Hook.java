package winterhome.admin;

import java.io.IOException;
import java.lang.classfile.ClassFile;
import java.lang.classfile.ClassHierarchyResolver;
import java.lang.classfile.ClassModel;
import java.lang.classfile.ClassTransform;
import java.lang.classfile.CodeElement;
import java.lang.classfile.CodeModel;
import java.lang.classfile.Instruction;
import java.lang.classfile.MethodModel;
import java.lang.classfile.Opcode;
import java.lang.classfile.TypeKind;
import java.lang.classfile.instruction.FieldInstruction;
import java.lang.classfile.instruction.InvokeInstruction;
import java.lang.classfile.instruction.LoadInstruction;
import java.lang.classfile.instruction.StoreInstruction;
import java.lang.classfile.instruction.TypeCheckInstruction;
import java.lang.constant.ClassDesc;
import java.lang.constant.DirectMethodHandleDesc;
import java.lang.constant.MethodHandleDesc;
import java.lang.constant.MethodTypeDesc;
import java.lang.reflect.AccessFlag;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.jar.JarFile;

final class Hook {
    static final String DESC = "(Ljava/lang/String;Lzombie/core/raknet/UdpConnection;)Ljava/lang/String;";
    static final String ROUTE_DESC = "(Ljava/lang/String;Ljava/lang/Object;Ljava/lang/invoke/MethodHandle;)Ljava/lang/String;";

    static byte[] patch(byte[] input, ClassLoader loader) {
        ClassHierarchyResolver resolver = loader == null
            ? ClassHierarchyResolver.defaultResolver()
            : ClassHierarchyResolver.ofResourceParsing(loader).orElse(ClassHierarchyResolver.defaultResolver());
        return patch(input, resolver);
    }

    static byte[] patch(byte[] input, ClassHierarchyResolver resolver) {
        ClassFile cf = ClassFile.of(ClassFile.ClassHierarchyResolverOption.of(resolver));
        ClassModel cm = cf.parse(input);
        int matches = 0;
        int targetElemIdx = -1;

        for (MethodModel m : cm.methods()) {
            if (!isServerMain(m)) continue;
            CodeModel code = m.code().orElse(null);
            if (code == null) continue;
            List<CodeElement> elements = code.elementList();
            List<Instruction> insns = new ArrayList<>(elements.size());
            List<Integer> elemIdx = new ArrayList<>(elements.size());
            for (int i = 0; i < elements.size(); i++) {
                if (elements.get(i) instanceof Instruction insn) {
                    insns.add(insn);
                    elemIdx.add(i);
                }
            }
            for (int i = 0; i < insns.size(); i++) {
                if (!(insns.get(i) instanceof InvokeInstruction call)
                    || call.opcode() != Opcode.INVOKESTATIC
                    || !call.owner().asInternalName().equals(Agent.SERVER)
                    || !call.name().equalsString("handleServerCommand")
                    || !call.type().equalsString(DESC)) {
                    continue;
                }
                if (i < 2) continue;
                if (insns.get(i - 1).opcode() != Opcode.ACONST_NULL) continue;
                if (!(insns.get(i - 2) instanceof LoadInstruction load) || load.typeKind() != TypeKind.REFERENCE) continue;

                // Require the command local to come from consoleCommands.get(i) in this block.
                int p = i - 3;
                int limit = 32;
                while (p >= 0 && limit-- > 0) {
                    if (insns.get(p) instanceof StoreInstruction st
                        && st.typeKind() == TypeKind.REFERENCE
                        && st.slot() == load.slot()) {
                        break;
                    }
                    p--;
                }
                if (p < 4 || limit < 0) continue;
                if (!(insns.get(p - 1) instanceof TypeCheckInstruction cast)
                    || cast.opcode() != Opcode.CHECKCAST
                    || !cast.type().asInternalName().equals("java/lang/String")) {
                    continue;
                }
                if (!(insns.get(p - 2) instanceof InvokeInstruction get)
                    || !get.name().equalsString("get")
                    || !get.type().equalsString("(I)Ljava/lang/Object;")) {
                    continue;
                }
                if (!(insns.get(p - 3) instanceof LoadInstruction idx) || idx.typeKind() != TypeKind.INT) continue;
                if (!(insns.get(p - 4) instanceof FieldInstruction f)
                    || f.opcode() != Opcode.GETSTATIC
                    || !f.owner().asInternalName().equals(Agent.SERVER)
                    || !f.name().equalsString("consoleCommands")) {
                    continue;
                }
                targetElemIdx = elemIdx.get(i);
                matches++;
            }
        }

        if (matches != 1) {
            throw new IllegalStateException("console sites=" + matches);
        }

        final int replaceAt = targetElemIdx;
        final DirectMethodHandleDesc originalHandle = MethodHandleDesc.ofMethod(
            DirectMethodHandleDesc.Kind.STATIC,
            ClassDesc.ofInternalName(Agent.SERVER),
            "handleServerCommand",
            MethodTypeDesc.ofDescriptor(DESC)
        );
        final ClassDesc consoleDesc = ClassDesc.ofInternalName("winterhome/admin/Console");
        final MethodTypeDesc routeType = MethodTypeDesc.ofDescriptor(ROUTE_DESC);

        byte[] out = cf.transformClass(cm, ClassTransform.transformingMethods(Hook::isServerMain, (mb, me) -> {
            if (me instanceof CodeModel code) {
                mb.withCode(cb -> {
                    List<CodeElement> elements = code.elementList();
                    for (int i = 0; i < elements.size(); i++) {
                        if (i == replaceAt) {
                            cb.ldc(originalHandle);
                            cb.invokestatic(consoleDesc, "route", routeType);
                        } else {
                            cb.with(elements.get(i));
                        }
                    }
                });
            } else {
                mb.with(me);
            }
        }));

        List<VerifyError> errors = cf.verify(out);
        if (!errors.isEmpty()) {
            throw new IllegalStateException("verify: " + errors.getFirst());
        }
        return out;
    }

    private static boolean isServerMain(MethodModel m) {
        return m.methodName().equalsString("main")
            && m.methodType().equalsString("([Ljava/lang/String;)V")
            && m.flags().has(AccessFlag.STATIC);
    }

    static ClassModel read(JarFile jar, String name, ClassHierarchyResolver resolver) throws Exception {
        var entry = jar.getJarEntry(name + ".class");
        if (entry == null) throw new IOException("missing class: " + name);
        byte[] bytes;
        try (var s = jar.getInputStream(entry)) {
            bytes = s.readAllBytes();
        }
        if (name.equals(Agent.SERVER)) {
            bytes = patch(bytes, resolver);
        }
        return ClassFile.of().parse(bytes);
    }

    static void check(JarFile jar) throws Exception {
        ClassHierarchyResolver jarResolver = ClassHierarchyResolver.ofResourceParsing(cd -> {
            if (!cd.isClassOrInterface()) return null;
            String d = cd.descriptorString();
            var entry = jar.getJarEntry(d.substring(1, d.length() - 1) + ".class");
            if (entry == null) return null;
            try {
                return jar.getInputStream(entry);
            } catch (IOException e) {
                return null;
            }
        }).orElse(ClassHierarchyResolver.defaultResolver());

        read(jar, Agent.SERVER, jarResolver);
        String k = "se/krka/kahlua/";
        String vm = k + "vm/";
        var lm = read(jar, "zombie/Lua/LuaManager", jarResolver);
        for (String field : Arrays.asList("env", "caller", "thread")) {
            String type = field.equals("env") ? vm + "KahluaTable"
                : field.equals("caller") ? k + "integration/LuaCaller"
                : vm + "KahluaThread";
            String desc = "L" + type + ";";
            boolean ok = lm.fields().stream().anyMatch(f ->
                f.fieldName().equalsString(field)
                    && f.fieldType().equalsString(desc)
                    && f.flags().has(AccessFlag.PUBLIC)
                    && f.flags().has(AccessFlag.STATIC));
            if (!ok) throw new Exception("LuaManager." + field);
        }
        var compiler = read(jar, k + "luaj/compiler/LuaCompiler", jarResolver);
        String loadDesc = "(Ljava/lang/String;Ljava/lang/String;L" + vm + "KahluaTable;)L" + vm + "LuaClosure;";
        if (compiler.methods().stream().noneMatch(m ->
            m.methodName().equalsString("loadstring")
                && m.methodType().equalsString(loadDesc)
                && m.flags().has(AccessFlag.PUBLIC)
                && m.flags().has(AccessFlag.STATIC))) {
            throw new Exception("LuaCompiler.loadstring");
        }
        var caller = read(jar, k + "integration/LuaCaller", jarResolver);
        String pcallDesc = "(L" + vm + "KahluaThread;Ljava/lang/Object;[Ljava/lang/Object;)[Ljava/lang/Object;";
        if (caller.methods().stream().noneMatch(m ->
            m.methodName().equalsString("pcall")
                && m.methodType().equalsString(pcallDesc)
                && m.flags().has(AccessFlag.PUBLIC))) {
            throw new Exception("LuaCaller.pcall");
        }
    }
}
