package winterhome.safehouse;

import java.lang.reflect.Method;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import zombie.Lua.LuaEventManager;
import zombie.characters.Capability;
import zombie.characters.IsoPlayer;
import zombie.core.raknet.UdpConnection;
import zombie.iso.IsoGridSquare;
import zombie.iso.areas.SafeHouse;
import zombie.network.GameServer;
import zombie.network.IConnection;
import zombie.network.ServerOptions;

/**
 * WinterHome Safehouse Engine Bridge v2 (Project Zomboid B42.22.2).
 * Identity is strictly the authenticated game character username (never SteamID).
 */
public final class HousingBridge {
    private static final class Binding {
        final int x, y, w, h, flags;
        Binding(String id, int x, int y, int w, int h, int flags) {
            this.x = x; this.y = y; this.w = w; this.h = h; this.flags = flags;
        }
        String key() { return x + ":" + y + ":" + w + ":" + h; }
    }

    private static final Map<String, Binding> byId = new ConcurrentHashMap<>();
    private static final Map<String, Binding> byBounds = new ConcurrentHashMap<>();
    private static volatile boolean eventsReady;

    public static int version() { return 2; }

    public static synchronized void init() {
        if (eventsReady) return;
        LuaEventManager.AddEvent("OnWinterHomePlayerLogin");
        LuaEventManager.AddEvent("OnWinterHomeSafehouseMutation");
        eventsReady = true;
    }

    public static void bind(String id, int x, int y, int w, int h, int flags) {
        if (id == null || id.isEmpty() || w <= 0 || h <= 0) {
            throw new IllegalArgumentException("invalid house binding");
        }
        Binding b = new Binding(id, x, y, w, h, flags);
        Binding old = byId.put(id, b);
        if (old != null) byBounds.remove(old.key(), old);
        byBounds.put(b.key(), b);
    }

    public static void remove(String id) {
        Binding b = byId.remove(id);
        if (b != null) byBounds.remove(b.key(), b);
    }

    private static Binding policy(SafeHouse h) {
        return h == null ? null : byBounds.get(h.getX() + ":" + h.getY() + ":" + h.getW() + ":" + h.getH());
    }

    public static void login(IConnection c) {
        if (GameServer.server && c != null) {
            init();
            for (int i = 0; i < 4; i++) {
                IsoPlayer p = c.getPlayerAt(i);
                if (p != null && p.isAlive()) {
                    LuaEventManager.triggerEvent("OnWinterHomePlayerLogin", p);
                }
            }
        }
    }

    public static void changed(SafeHouse h, boolean removed, String reason, String actor) {
        if (!GameServer.server || !eventsReady || h == null) return;
        if (!removed && !"created".equals(reason) && !SafeHouse.getSafehouseList().contains(h)) return;
        LuaEventManager.triggerEvent("OnWinterHomeSafehouseMutation", h, Boolean.valueOf(removed), reason == null ? "" : reason, actor == null ? "" : actor);
    }

    public static void onAdminOwnerChanged(SafeHouse h, UdpConnection c) {
        if (!GameServer.server || h == null) return;
        h.setLastVisited(System.currentTimeMillis());
        changed(h, false, "admin_owner_change", c != null ? c.getUserName() : "");
    }

    public static boolean expired(SafeHouse h, long now, long duration) {
        if (h != null && duration > 0 && now > h.getLastVisited() + duration) {
            changed(h, true, "expired", "system");
            return true;
        }
        return false;
    }

    private static boolean privileged(IsoPlayer p) {
        return p != null && p.getRole() != null && p.getRole().hasCapability(Capability.CanGoInsideSafehouses);
    }

    private static boolean original(String method, IsoGridSquare sq, IsoPlayer p) {
        try {
            Method m = SafeHouse.class.getMethod(method, IsoGridSquare.class, IsoPlayer.class);
            return (Boolean) m.invoke(null, sq, p);
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException("incomplete WinterHome engine patch", e);
        }
    }

    public static boolean allowEnter(IsoGridSquare sq, IsoPlayer p) {
        if (sq == null || p == null) return true;
        SafeHouse h = SafeHouse.getSafeHouse(sq);
        if (h == null) return true;
        Binding b = policy(h);
        if (b == null) return original("whOriginalTrepass", sq, p);
        return privileged(p) || h.playerAllowed(p.getUsername()) || (b.flags & 1) != 0;
    }

    public static boolean allowLoot(IsoGridSquare sq, IsoPlayer p) {
        if (sq == null || p == null) return true;
        SafeHouse h = SafeHouse.getSafeHouse(sq);
        if (h == null) return true;
        Binding b = policy(h);
        if (b == null) return original("whOriginalLoot", sq, p);
        return privileged(p) || h.playerAllowed(p.getUsername()) || (b.flags & 2) != 0;
    }

    /**
     * Authoritative safehouse respawn eligibility check (consistent between client UI and server).
     */
    public static boolean canRespawn(String username, int x, int y, int w, int h) {
        if (username == null || username.isEmpty()) return false;
        if (!ServerOptions.instance.safehouseAllowRespawn.getValue()) return false;
        SafeHouse house = SafeHouse.getSafeHouse(x, y, w, h);
        if (house == null) return false;
        boolean isOwner = username.equals(house.getOwner());
        if (!isOwner && !house.getPlayers().contains(username)) return false;
        if (!house.isRespawnInSafehouse(username)) return false;
        if (isOwner) return true;
        Binding b = policy(house);
        return b == null || (b.flags & 4) != 0;
    }

    public static void requireNativeAdmin(UdpConnection c) {
        if (c == null || c.getRole() == null || !c.getRole().hasCapability(Capability.CanSetupSafehouses)) {
            throw new IllegalArgumentException("Use MewrenSafehouse's authoritative invitation and membership endpoint");
        }
    }

    /** Allow players to toggle their own safehouse respawn preference, or admins for anyone. */
    public static void requireNativeAdminOrSelf(UdpConnection c, SafeHouse h, String targetUsername) {
        if (c != null && c.getRole() != null && c.getRole().hasCapability(Capability.CanSetupSafehouses)) {
            return;
        }
        if (c != null && h != null && targetUsername != null
            && targetUsername.equals(c.getUserName()) && h.playerAllowed(targetUsername)) {
            return;
        }
        throw new IllegalArgumentException("Not authorized to change safehouse respawn preference");
    }
}
