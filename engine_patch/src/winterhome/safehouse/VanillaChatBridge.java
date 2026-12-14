package winterhome.safehouse;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.Map;
import zombie.iso.areas.SafeHouse;

/**
 * Narrow server-only bridge allowing WinterHome-Core Lua safehouse lifecycle operations
 * to invoke vanilla ChatServer create/sync/remove without exposing ChatServer globally
 * or restoring any custom chat UI / ChatManager hooks.
 */
public final class VanillaChatBridge {
    private VanillaChatBridge() {}

    @SuppressWarnings("unchecked")
    public static void syncVanillaChat(SafeHouse h, boolean removed) {
        if (h == null) {
            return;
        }
        try {
            Class<?> cs = Class.forName("zombie.network.chat.ChatServer");
            Method isInited = cs.getMethod("isInited");
            Object initObj = isInited.invoke(null);
            if (!(initObj instanceof Boolean) || !((Boolean) initObj).booleanValue()) {
                return;
            }
            Object srv = cs.getMethod("getInstance").invoke(null);
            if (srv == null) {
                return;
            }
            String id = h.getId();
            if (id == null || id.isEmpty()) {
                return;
            }

            Map<String, ?> safehouseChats = null;
            try {
                Field f = cs.getDeclaredField("safehouseChats");
                f.setAccessible(true);
                Object mapObj = f.get(null);
                if (mapObj instanceof Map) {
                    safehouseChats = (Map<String, ?>) mapObj;
                }
            } catch (Throwable ignored) {}

            if (removed) {
                if (safehouseChats == null || safehouseChats.containsKey(id)) {
                    try {
                        cs.getMethod("removeSafehouseChat", String.class).invoke(srv, id);
                    } catch (Throwable ignored) {}
                }
                return;
            }

            if (safehouseChats == null || !safehouseChats.containsKey(id)) {
                cs.getMethod("createSafehouseChat", String.class).invoke(srv, id);
            }
            String owner = h.getOwner();
            ArrayList<String> players = h.getPlayers();
            if (owner != null && players != null) {
                cs.getMethod("syncSafehouseChatMembers", String.class, String.class, ArrayList.class)
                        .invoke(srv, id, owner, players);
            }
        } catch (Throwable t) {
            System.err.println("[WinterHomeSafehouseAgent] syncVanillaChat failed: " + t);
        }
    }
}
