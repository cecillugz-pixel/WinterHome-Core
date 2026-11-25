package winterhome.safehouse;

import org.objectweb.asm.*;
import org.objectweb.asm.tree.*;

/**
 * Single authoritative ASM bytecode transforms for Project Zomboid B42.22.2.
 * Used at runtime by SafehouseAgent (-javaagent) without ever modifying the signed projectzomboid.jar.
 */
public final class ClassTransforms implements Opcodes {
    static final String BR = "winterhome/safehouse/HousingBridge";
    static final String SH = "zombie/iso/areas/SafeHouse";

    private static MethodNode method(ClassNode c, String name, String desc) {
        for (MethodNode m : c.methods) {
            if (m.name.equals(name) && (desc == null || m.desc.equals(desc))) return m;
        }
        throw new IllegalStateException(c.name + " missing " + name + (desc != null ? desc : ""));
    }

    private static MethodNode delegate(ClassNode c, String name, String desc, String dest) {
        MethodNode m = new MethodNode(ACC_PUBLIC | ACC_STATIC, name, desc, null, null);
        int local = 0;
        for (Type t : Type.getArgumentTypes(desc)) {
            m.instructions.add(new VarInsnNode(t.getOpcode(ILOAD), local));
            local += t.getSize();
        }
        m.instructions.add(new MethodInsnNode(INVOKESTATIC, BR, dest, desc, false));
        m.instructions.add(new InsnNode(Type.getReturnType(desc).getOpcode(IRETURN)));
        c.methods.add(m);
        return m;
    }

    private static byte[] emit(ClassNode c) {
        ClassWriter w = new ClassWriter(ClassWriter.COMPUTE_MAXS);
        c.accept(w);
        return w.toByteArray();
    }

    private static ClassNode parse(byte[] raw) {
        ClassNode c = new ClassNode();
        new ClassReader(raw).accept(c, 0);
        return c;
    }

    public static byte[] transform(String internalName, byte[] raw) {
        if (internalName == null || raw == null) return null;
        return switch (internalName) {
            case SH -> transformSafeHouse(raw);
            case "zombie/network/packets/character/CreatePlayerPacket" -> transformCreatePlayer(raw);
            case "zombie/iso/IsoWorld" -> transformIsoWorld(raw);
            case "zombie/network/GameServer" -> transformGameServer(raw);
            case "zombie/chat/ChatManager" -> transformChatManager(raw);
            case "zombie/network/packets/connection/LoadPlayerProfilePacket" -> transformLoadProfile(raw);
            case "zombie/network/packets/safehouse/SafehouseChangeOwnerPacket" -> transformSafehousePacket(raw, true, false);
            case "zombie/network/packets/safehouse/SafehouseChangeRespawnPacket" -> transformSafehousePacket(raw, false, true);
            case "zombie/network/packets/safehouse/SafehouseAcceptPacket",
                 "zombie/network/packets/safehouse/SafehouseInvitePacket",
                 "zombie/network/packets/safehouse/SafehouseChangeMemberPacket",
                 "zombie/network/packets/safehouse/SafehouseChangeTitlePacket",
                 "zombie/network/packets/safehouse/SafehouseReleasePacket",
                 "zombie/network/packets/safehouse/SafehouseClaimPacket" -> transformSafehousePacket(raw, false, false);
            default -> null;
        };
    }

    private static byte[] transformSafeHouse(byte[] raw) {
        ClassNode c = parse(raw);
        String sq = "(Lzombie/iso/IsoGridSquare;Lzombie/characters/IsoPlayer;)Z";
        method(c, "isSafehouseAllowTrepass", sq).name = "whOriginalTrepass";
        delegate(c, "isSafehouseAllowTrepass", sq, "allowEnter");
        method(c, "isSafehouseAllowLoot", sq).name = "whOriginalLoot";
        delegate(c, "isSafehouseAllowLoot", sq, "allowLoot");

        MethodNode m = method(c, "isPlayerAllowedOnSquare", null);
        m.instructions.clear();
        m.tryCatchBlocks.clear();
        m.localVariables = null;
        m.instructions.add(new VarInsnNode(ALOAD, 1));
        m.instructions.add(new VarInsnNode(ALOAD, 0));
        m.instructions.add(new MethodInsnNode(INVOKESTATIC, BR, "allowEnter", sq, false));
        m.instructions.add(new InsnNode(IRETURN));

        delegate(c, "whVersion", "()I", "version");
        delegate(c, "whInit", "()V", "init");
        delegate(c, "whBind", "(Ljava/lang/String;IIIII)V", "bind");
        delegate(c, "whRemovePolicy", "(Ljava/lang/String;)V", "remove");
        delegate(c, "whSetDeath", "(Ljava/lang/String;III)V", "setDeath");
        delegate(c, "whClearDeath", "(Ljava/lang/String;)V", "clearDeath");
        delegate(c, "whGetDeath", "(Ljava/lang/String;)Ljava/lang/String;", "getDeath");
        delegate(c, "whChatId", "(Ljava/lang/String;)I", "chatId");
        delegate(c, "whSelectChat", "(I)V", "selectChat");
        delegate(c, "whCanRespawn", "(Ljava/lang/String;IIII)Z", "canRespawn");

        m = method(c, "addSafeHouse", "(IIIILjava/lang/String;)L" + SH + ";");
        for (AbstractInsnNode n : m.instructions.toArray()) {
            if (n.getOpcode() == ARETURN) {
                InsnList a = new InsnList();
                a.add(new InsnNode(DUP));
                a.add(new InsnNode(ICONST_0));
                a.add(new LdcInsnNode("created"));
                a.add(new InsnNode(ACONST_NULL));
                a.add(new MethodInsnNode(INVOKESTATIC, BR, "changed", "(L" + SH + ";ZLjava/lang/String;Ljava/lang/String;)V", false));
                m.instructions.insertBefore(n, a);
            }
        }

        for (String name : new String[]{"addPlayer", "removePlayer", "setOwner", "setTitle", "setX", "setY", "setW", "setH", "setPlayers"}) {
            m = method(c, name, null);
            for (AbstractInsnNode n : m.instructions.toArray()) {
                if (n.getOpcode() == RETURN) {
                    InsnList a = new InsnList();
                    a.add(new VarInsnNode(ALOAD, 0));
                    a.add(new InsnNode(ICONST_0));
                    a.add(new LdcInsnNode(name));
                    a.add(new InsnNode(ACONST_NULL));
                    a.add(new MethodInsnNode(INVOKESTATIC, BR, "changed", "(L" + SH + ";ZLjava/lang/String;Ljava/lang/String;)V", false));
                    m.instructions.insertBefore(n, a);
                }
            }
        }

        m = method(c, "removeSafeHouse", "(L" + SH + ";)V");
        for (AbstractInsnNode n : m.instructions.toArray()) {
            if (n.getOpcode() == RETURN) {
                InsnList a = new InsnList();
                a.add(new VarInsnNode(ALOAD, 0));
                a.add(new InsnNode(ICONST_1));
                a.add(new LdcInsnNode("removed"));
                a.add(new InsnNode(ACONST_NULL));
                a.add(new MethodInsnNode(INVOKESTATIC, BR, "changed", "(L" + SH + ";ZLjava/lang/String;Ljava/lang/String;)V", false));
                m.instructions.insertBefore(n, a);
            }
        }

        m = method(c, "isSafeHouseExpired", null);
        m.instructions.clear();
        m.tryCatchBlocks.clear();
        m.localVariables = null;
        m.instructions.add(new VarInsnNode(ALOAD, 0));
        m.instructions.add(new VarInsnNode(LLOAD, 1));
        m.instructions.add(new VarInsnNode(LLOAD, 3));
        m.instructions.add(new MethodInsnNode(INVOKESTATIC, BR, "expired", "(L" + SH + ";JJ)Z", false));
        m.instructions.add(new InsnNode(IRETURN));

        return emit(c);
    }

    private static byte[] transformCreatePlayer(byte[] raw) {
        ClassNode c = parse(raw);
        MethodNode m = method(c, "processServer", null);
        int forced = 0;
        FieldInsnNode xa = null, ya = null, za = null;
        for (AbstractInsnNode n : m.instructions.toArray()) {
            if (n instanceof MethodInsnNode call && call.owner.equals(SH) && call.name.equals("hasSafehouse")) {
                call.owner = BR;
                call.name = "noForcedSafehouse";
                forced++;
            }
            if (n instanceof FieldInsnNode f && f.getOpcode() == PUTSTATIC && f.owner.equals("zombie/iso/IsoChunkMap")) {
                if (f.name.equals("worldXa")) xa = f;
                if (f.name.equals("worldYa")) ya = f;
                if (f.name.equals("worldZa")) za = f;
            }
        }
        if (forced != 1 || xa == null || ya == null || za == null) {
            throw new IllegalStateException("unexpected CreatePlayerPacket bytecode: forced=" + forced);
        }
        VarInsnNode x = (VarInsnNode) xa.getPrevious();
        VarInsnNode y = (VarInsnNode) ya.getPrevious();
        VarInsnNode v = (VarInsnNode) za.getPrevious();
        int temp = m.maxLocals;
        m.maxLocals++;
        InsnList a = new InsnList();
        a.add(new VarInsnNode(ALOAD, 2));
        a.add(new VarInsnNode(ALOAD, 0));
        a.add(new FieldInsnNode(GETFIELD, c.name, "playerIndex", "B"));
        a.add(new VarInsnNode(ALOAD, 0));
        a.add(new FieldInsnNode(GETFIELD, c.name, "spawnRegionName", "Ljava/lang/String;"));
        a.add(new VarInsnNode(ILOAD, x.var));
        a.add(new VarInsnNode(ILOAD, y.var));
        a.add(new VarInsnNode(ILOAD, v.var));
        a.add(new MethodInsnNode(INVOKESTATIC, BR, "resolve", "(Lzombie/core/raknet/UdpConnection;BLjava/lang/String;III)[I", false));
        a.add(new VarInsnNode(ASTORE, temp));
        int i = 0;
        for (int index : new int[]{x.var, y.var, v.var}) {
            a.add(new VarInsnNode(ALOAD, temp));
            a.add(new InsnNode(ICONST_0 + i++));
            a.add(new InsnNode(IALOAD));
            a.add(new VarInsnNode(ISTORE, index));
        }
        m.instructions.insertBefore(x, a);
        return emit(c);
    }

    private static byte[] transformIsoWorld(byte[] raw) {
        ClassNode c = parse(raw);
        MethodNode m = method(c, "init", "()V");
        int count = 0;
        for (AbstractInsnNode n : m.instructions.toArray()) {
            if (n instanceof MethodInsnNode call && call.owner.equals(SH) && call.name.equals("isRespawnInSafehouse")) {
                call.setOpcode(INVOKESTATIC);
                call.owner = BR;
                call.name = "allowClientSafehousePreload";
                call.desc = "(L" + SH + ";Ljava/lang/String;)Z";
                call.itf = false;
                count++;
            }
        }
        if (count < 1) throw new IllegalStateException("unexpected IsoWorld.init bytecode");
        return emit(c);
    }

    private static byte[] transformGameServer(byte[] raw) {
        ClassNode c = parse(raw);
        MethodNode m = method(c, "receivePlayerConnect", null);
        int count = 0;
        for (AbstractInsnNode n : m.instructions.toArray()) {
            if (n instanceof MethodInsnNode call && call.name.equals("setFullyConnected")) {
                InsnList a = new InsnList();
                a.add(new VarInsnNode(ALOAD, 1));
                a.add(new MethodInsnNode(INVOKESTATIC, BR, "login", "(Lzombie/network/IConnection;)V", false));
                m.instructions.insert(n, a);
                count++;
            }
        }
        if (count != 1) throw new IllegalStateException("unexpected GameServer.receivePlayerConnect bytecode: count=" + count);
        return emit(c);
    }

    private static byte[] transformChatManager(byte[] raw) {
        ClassNode c = parse(raw);
        MethodNode m = method(c, "getChat", null);
        int count = 0;
        for (AbstractInsnNode n : m.instructions.toArray()) {
            if (n instanceof FieldInsnNode f && f.getOpcode() == GETFIELD && f.name.equals("safehouseChat")) {
                m.instructions.set(n, new MethodInsnNode(INVOKESTATIC, BR, "activeChat", "(Lzombie/chat/ChatManager;)Lzombie/chat/defaultChats/SafehouseChat;", false));
                count++;
            }
        }
        if (count != 1) throw new IllegalStateException("unexpected ChatManager.getChat bytecode: count=" + count);
        return emit(c);
    }

    private static byte[] transformLoadProfile(byte[] raw) {
        ClassNode c = parse(raw);
        MethodNode m = method(c, "processClient", null);
        InsnList a = new InsnList();
        a.add(new VarInsnNode(ALOAD, 0));
        a.add(new FieldInsnNode(GETFIELD, c.name, "playerIndex", "B"));
        for (String f : new String[]{"isExist", "isDead", "x", "y", "z"}) {
            a.add(new VarInsnNode(ALOAD, 0));
            a.add(new FieldInsnNode(GETFIELD, c.name, f, f.startsWith("is") ? "Z" : "F"));
        }
        a.add(new MethodInsnNode(INVOKESTATIC, BR, "captureProfile", "(BZZFFF)V", false));
        m.instructions.insert(a);

        m = method(c, "processServer", null);
        for (AbstractInsnNode n : m.instructions.toArray()) {
            if (n.getOpcode() == RETURN) {
                InsnList hook = new InsnList();
                hook.add(new VarInsnNode(ALOAD, 2));
                hook.add(new VarInsnNode(ALOAD, 0));
                hook.add(new FieldInsnNode(GETFIELD, c.name, "playerIndex", "B"));
                for (String f : new String[]{"isExist", "isDead", "x", "y", "z"}) {
                    hook.add(new VarInsnNode(ALOAD, 0));
                    hook.add(new FieldInsnNode(GETFIELD, c.name, f, f.startsWith("is") ? "Z" : "F"));
                }
                hook.add(new MethodInsnNode(INVOKESTATIC, BR, "captureServerProfile", "(Lzombie/core/raknet/UdpConnection;BZZFFF)V", false));
                m.instructions.insertBefore(n, hook);
            }
        }
        return emit(c);
    }

    private static byte[] transformSafehousePacket(byte[] raw, boolean ownerTransferHook, boolean allowSelfRespawn) {
        ClassNode c = parse(raw);
        MethodNode m = method(c, "processServer", null);
        InsnList a = new InsnList();
        if (allowSelfRespawn) {
            a.add(new VarInsnNode(ALOAD, 2));
            a.add(new VarInsnNode(ALOAD, 0));
            a.add(new MethodInsnNode(INVOKEVIRTUAL, c.name, "getSafehouse", "()L" + SH + ";", false));
            a.add(new VarInsnNode(ALOAD, 0));
            a.add(new MethodInsnNode(INVOKEVIRTUAL, c.name, "getUsername", "()Ljava/lang/String;", false));
            a.add(new MethodInsnNode(INVOKESTATIC, BR, "requireNativeAdminOrSelf", "(Lzombie/core/raknet/UdpConnection;L" + SH + ";Ljava/lang/String;)V", false));
        } else {
            a.add(new VarInsnNode(ALOAD, 2));
            a.add(new MethodInsnNode(INVOKESTATIC, BR, "requireNativeAdmin", "(Lzombie/core/raknet/UdpConnection;)V", false));
        }
        m.instructions.insert(a);

        if (ownerTransferHook) {
            for (AbstractInsnNode n : m.instructions.toArray()) {
                if (n.getOpcode() == RETURN) {
                    InsnList post = new InsnList();
                    post.add(new VarInsnNode(ALOAD, 0));
                    post.add(new MethodInsnNode(INVOKEVIRTUAL, c.name, "getSafehouse", "()L" + SH + ";", false));
                    post.add(new VarInsnNode(ALOAD, 2));
                    post.add(new MethodInsnNode(INVOKESTATIC, BR, "onAdminOwnerChanged", "(L" + SH + ";Lzombie/core/raknet/UdpConnection;)V", false));
                    m.instructions.insertBefore(n, post);
                }
            }
        }
        return emit(c);
    }
}
