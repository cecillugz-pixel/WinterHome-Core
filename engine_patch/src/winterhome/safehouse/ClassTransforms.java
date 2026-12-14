package winterhome.safehouse;

import org.objectweb.asm.ClassReader;
import org.objectweb.asm.ClassWriter;
import org.objectweb.asm.Opcodes;
import org.objectweb.asm.Type;
import org.objectweb.asm.tree.AbstractInsnNode;
import org.objectweb.asm.tree.ClassNode;
import org.objectweb.asm.tree.InsnList;
import org.objectweb.asm.tree.InsnNode;
import org.objectweb.asm.tree.LdcInsnNode;
import org.objectweb.asm.tree.MethodInsnNode;
import org.objectweb.asm.tree.MethodNode;
import org.objectweb.asm.tree.VarInsnNode;

/**
 * WinterHomeSafehouseAgent v2.1.1 (B42.22.2) — Safehouse Subtraction Refactor.
 * Owns ONLY safehouse area protection, asset mutation hooks, native packet anti-bypass,
 * login renewal trigger, and a narrow bridge (SafeHouse.whSyncVanillaChat) to invoke
 * vanilla ChatServer from Lua. Chat UI stays 100% vanilla; death/respawn ownership is
 * transferred to WinterHomeKeepGearAgent.
 */
public final class ClassTransforms implements Opcodes {
    static final String BR = "winterhome/safehouse/HousingBridge";
    static final String CHAT_BR = "winterhome/safehouse/VanillaChatBridge";
    static final String SH = "zombie/iso/areas/SafeHouse";

    private static MethodNode method(ClassNode cn, String name, String desc) {
        for (MethodNode m : cn.methods) {
            if (m.name.equals(name) && (desc == null || m.desc.equals(desc))) {
                return m;
            }
        }
        throw new IllegalStateException("Missing method " + cn.name + "." + name + (desc != null ? desc : ""));
    }

    private static MethodNode delegateTo(ClassNode cn, String name, String desc, String owner, String target) {
        MethodNode mn = new MethodNode(ACC_PUBLIC | ACC_STATIC, name, desc, null, null);
        int slot = 0;
        for (Type t : Type.getArgumentTypes(desc)) {
            mn.instructions.add(new VarInsnNode(t.getOpcode(ILOAD), slot));
            slot += t.getSize();
        }
        mn.instructions.add(new MethodInsnNode(INVOKESTATIC, owner, target, desc, false));
        mn.instructions.add(new InsnNode(Type.getReturnType(desc).getOpcode(IRETURN)));
        cn.methods.add(mn);
        return mn;
    }

    private static MethodNode delegate(ClassNode cn, String name, String desc, String target) {
        return delegateTo(cn, name, desc, BR, target);
    }

    private static byte[] emit(ClassNode cn) {
        ClassWriter cw = new ClassWriter(ClassWriter.COMPUTE_MAXS);
        cn.accept(cw);
        return cw.toByteArray();
    }

    private static ClassNode parse(byte[] bytes) {
        ClassNode cn = new ClassNode();
        new ClassReader(bytes).accept(cn, 0);
        return cn;
    }

    public static byte[] transform(String className, byte[] bytes) {
        if (className == null || bytes == null) {
            return null;
        }
        switch (className) {
            case "zombie/iso/areas/SafeHouse":
                return transformSafeHouse(bytes);
            case "zombie/network/GameServer":
                return transformGameServer(bytes);
            case "zombie/network/packets/safehouse/SafehouseChangeOwnerPacket":
                return transformSafehousePacket(bytes, true, false);
            case "zombie/network/packets/safehouse/SafehouseChangeRespawnPacket":
                return transformSafehousePacket(bytes, false, true);
            case "zombie/network/packets/safehouse/SafehouseAcceptPacket":
            case "zombie/network/packets/safehouse/SafehouseInvitePacket":
            case "zombie/network/packets/safehouse/SafehouseChangeMemberPacket":
            case "zombie/network/packets/safehouse/SafehouseChangeTitlePacket":
            case "zombie/network/packets/safehouse/SafehouseReleasePacket":
            case "zombie/network/packets/safehouse/SafehouseClaimPacket":
                return transformSafehousePacket(bytes, false, false);
            default:
                return null;
        }
    }

    private static byte[] transformSafeHouse(byte[] bytes) {
        ClassNode cn = parse(bytes);
        String policyDesc = "(Lzombie/iso/IsoGridSquare;Lzombie/characters/IsoPlayer;)Z";

        method(cn, "isSafehouseAllowTrepass", policyDesc).name = "whOriginalTrepass";
        delegate(cn, "isSafehouseAllowTrepass", policyDesc, "allowEnter");

        method(cn, "isSafehouseAllowLoot", policyDesc).name = "whOriginalLoot";
        delegate(cn, "isSafehouseAllowLoot", policyDesc, "allowLoot");

        MethodNode allowed = method(cn, "isPlayerAllowedOnSquare", null);
        allowed.instructions.clear();
        allowed.tryCatchBlocks.clear();
        allowed.localVariables = null;
        allowed.instructions.add(new VarInsnNode(ALOAD, 1));
        allowed.instructions.add(new VarInsnNode(ALOAD, 0));
        allowed.instructions.add(new MethodInsnNode(INVOKESTATIC, BR, "allowEnter", policyDesc, false));
        allowed.instructions.add(new InsnNode(IRETURN));

        delegate(cn, "whVersion", "()I", "version");
        delegate(cn, "whInit", "()V", "init");
        delegate(cn, "whBind", "(Ljava/lang/String;IIIII)V", "bind");
        delegate(cn, "whRemovePolicy", "(Ljava/lang/String;)V", "remove");
        delegate(cn, "whCanRespawn", "(Ljava/lang/String;IIII)Z", "canRespawn");
        delegateTo(cn, "whSyncVanillaChat", "(Lzombie/iso/areas/SafeHouse;Z)V", CHAT_BR, "syncVanillaChat");

        MethodNode add = method(cn, "addSafeHouse", "(IIIILjava/lang/String;)Lzombie/iso/areas/SafeHouse;");
        for (AbstractInsnNode insn : add.instructions.toArray()) {
            if (insn.getOpcode() == ARETURN) {
                InsnList il = new InsnList();
                il.add(new InsnNode(DUP));
                il.add(new InsnNode(ICONST_0));
                il.add(new LdcInsnNode("created"));
                il.add(new InsnNode(ACONST_NULL));
                il.add(new MethodInsnNode(INVOKESTATIC, BR, "changed",
                        "(Lzombie/iso/areas/SafeHouse;ZLjava/lang/String;Ljava/lang/String;)V", false));
                add.instructions.insertBefore(insn, il);
            }
        }

        String[] mutators = {
            "addPlayer", "removePlayer", "setOwner", "setTitle",
            "setX", "setY", "setW", "setH", "setPlayers"
        };
        for (String name : mutators) {
            MethodNode m = method(cn, name, null);
            for (AbstractInsnNode insn : m.instructions.toArray()) {
                if (insn.getOpcode() == RETURN) {
                    InsnList il = new InsnList();
                    il.add(new VarInsnNode(ALOAD, 0));
                    il.add(new InsnNode(ICONST_0));
                    il.add(new LdcInsnNode(name));
                    il.add(new InsnNode(ACONST_NULL));
                    il.add(new MethodInsnNode(INVOKESTATIC, BR, "changed",
                            "(Lzombie/iso/areas/SafeHouse;ZLjava/lang/String;Ljava/lang/String;)V", false));
                    m.instructions.insertBefore(insn, il);
                }
            }
        }

        MethodNode remove = method(cn, "removeSafeHouse", "(Lzombie/iso/areas/SafeHouse;)V");
        for (AbstractInsnNode insn : remove.instructions.toArray()) {
            if (insn.getOpcode() == RETURN) {
                InsnList il = new InsnList();
                il.add(new VarInsnNode(ALOAD, 0));
                il.add(new InsnNode(ICONST_1));
                il.add(new LdcInsnNode("removed"));
                il.add(new InsnNode(ACONST_NULL));
                il.add(new MethodInsnNode(INVOKESTATIC, BR, "changed",
                        "(Lzombie/iso/areas/SafeHouse;ZLjava/lang/String;Ljava/lang/String;)V", false));
                remove.instructions.insertBefore(insn, il);
            }
        }

        MethodNode expired = method(cn, "isSafeHouseExpired", null);
        expired.instructions.clear();
        expired.tryCatchBlocks.clear();
        expired.localVariables = null;
        expired.instructions.add(new VarInsnNode(ALOAD, 0));
        expired.instructions.add(new VarInsnNode(LLOAD, 1));
        expired.instructions.add(new VarInsnNode(LLOAD, 3));
        expired.instructions.add(new MethodInsnNode(INVOKESTATIC, BR, "expired",
                "(Lzombie/iso/areas/SafeHouse;JJ)Z", false));
        expired.instructions.add(new InsnNode(IRETURN));

        return emit(cn);
    }

    private static byte[] transformGameServer(byte[] bytes) {
        ClassNode cn = parse(bytes);
        MethodNode m = method(cn, "receivePlayerConnect", null);
        int count = 0;
        for (AbstractInsnNode insn : m.instructions.toArray()) {
            if (insn instanceof MethodInsnNode) {
                MethodInsnNode mi = (MethodInsnNode) insn;
                if ("setFullyConnected".equals(mi.name)) {
                    InsnList il = new InsnList();
                    il.add(new VarInsnNode(ALOAD, 1));
                    il.add(new MethodInsnNode(INVOKESTATIC, BR, "login",
                            "(Lzombie/network/IConnection;)V", false));
                    m.instructions.insert(insn, il);
                    count++;
                }
            }
        }
        if (count != 1) {
            throw new IllegalStateException("Expected 1 setFullyConnected call in GameServer.receivePlayerConnect, found " + count);
        }
        return emit(cn);
    }

    private static byte[] transformSafehousePacket(byte[] bytes, boolean ownerPacket, boolean allowSelf) {
        ClassNode cn = parse(bytes);
        MethodNode m = method(cn, "processServer", null);
        InsnList guard = new InsnList();
        if (allowSelf) {
            guard.add(new VarInsnNode(ALOAD, 2));
            guard.add(new VarInsnNode(ALOAD, 0));
            guard.add(new MethodInsnNode(INVOKEVIRTUAL, cn.name, "getSafehouse",
                    "()Lzombie/iso/areas/SafeHouse;", false));
            guard.add(new VarInsnNode(ALOAD, 0));
            guard.add(new MethodInsnNode(INVOKEVIRTUAL, cn.name, "getUsername",
                    "()Ljava/lang/String;", false));
            guard.add(new MethodInsnNode(INVOKESTATIC, BR, "requireNativeAdminOrSelf",
                    "(Lzombie/core/raknet/UdpConnection;Lzombie/iso/areas/SafeHouse;Ljava/lang/String;)V", false));
        } else {
            guard.add(new VarInsnNode(ALOAD, 2));
            guard.add(new MethodInsnNode(INVOKESTATIC, BR, "requireNativeAdmin",
                    "(Lzombie/core/raknet/UdpConnection;)V", false));
        }
        m.instructions.insert(guard);

        if (ownerPacket) {
            for (AbstractInsnNode insn : m.instructions.toArray()) {
                if (insn.getOpcode() == RETURN) {
                    InsnList post = new InsnList();
                    post.add(new VarInsnNode(ALOAD, 0));
                    post.add(new MethodInsnNode(INVOKEVIRTUAL, cn.name, "getSafehouse",
                            "()Lzombie/iso/areas/SafeHouse;", false));
                    post.add(new VarInsnNode(ALOAD, 2));
                    post.add(new MethodInsnNode(INVOKESTATIC, BR, "onAdminOwnerChanged",
                            "(Lzombie/iso/areas/SafeHouse;Lzombie/core/raknet/UdpConnection;)V", false));
                    m.instructions.insertBefore(insn, post);
                }
            }
        }
        return emit(cn);
    }
}
