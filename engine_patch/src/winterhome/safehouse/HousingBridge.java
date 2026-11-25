package winterhome.safehouse;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import se.krka.kahlua.vm.KahluaTable;
import se.krka.kahlua.vm.KahluaTableIterator;
import zombie.Lua.LuaEventManager;
import zombie.characters.Capability;
import zombie.characters.IsoPlayer;
import zombie.chat.ChatManager;
import zombie.chat.defaultChats.SafehouseChat;
import zombie.core.raknet.UdpConnection;
import zombie.iso.IsoCell;
import zombie.iso.IsoGridSquare;
import zombie.iso.IsoWorld;
import zombie.iso.SpawnPoints;
import zombie.iso.areas.SafeHouse;
import zombie.network.GameClient;
import zombie.network.GameServer;
import zombie.network.IConnection;
import zombie.network.ServerOptions;
import zombie.network.chat.ChatServer;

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
    private static final Map<String, int[]> deaths = new ConcurrentHashMap<>();
    private static volatile boolean eventsReady;
    private static volatile int selectedChat = -1;

    public static int version() { return 2; }

    public static synchronized void init() {
        if (eventsReady) return;
        LuaEventManager.AddEvent("OnWinterHomePlayerLogin");
        LuaEventManager.AddEvent("OnWinterHomeSafehouseMutation");
        LuaEventManager.AddEvent("OnWinterHomeDeathProfile");
        LuaEventManager.AddEvent("OnWinterHomeRespawnResolved");
        eventsReady = true;
    }

    public static int chatId(String nativeHouseId) {
        try {
            Field field = ChatServer.class.getDeclaredField("safehouseChats");
            field.setAccessible(true);
            Object value = ((Map<?, ?>) field.get(null)).get(nativeHouseId);
            return value instanceof SafehouseChat ? ((SafehouseChat) value).getID() : -1;
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException(e);
        }
    }

    public static void selectChat(int id) { selectedChat = id; }

    public static SafehouseChat activeChat(ChatManager manager) {
        try {
            Field field = ChatManager.class.getDeclaredField("mpChats");
            field.setAccessible(true);
            Map<?, ?> chats = (Map<?, ?>) field.get(manager);
            Object requested = chats.get(selectedChat);
            if (requested instanceof SafehouseChat) return (SafehouseChat) requested;
            int best = Integer.MAX_VALUE;
            SafehouseChat fallback = null;
            for (Map.Entry<?, ?> e : chats.entrySet()) {
                if (e.getValue() instanceof SafehouseChat && ((Integer) e.getKey()) < best) {
                    best = (Integer) e.getKey();
                    fallback = (SafehouseChat) e.getValue();
                }
            }
            return fallback;
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException(e);
        }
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

    public static void setDeath(String username, int x, int y, int z) {
        if (username == null || username.isEmpty() || x < 0 || y < 0 || z < -32 || z > 31) {
            throw new IllegalArgumentException("invalid death location");
        }
        deaths.put(username, new int[]{x, y, z});
    }

    public static void clearDeath(String username) {
        if (username != null && !username.isEmpty()) deaths.remove(username);
    }

    public static String getDeath(String username) {
        if (username == null) return "";
        int[] p = deaths.get(username);
        return p == null ? "" : p[0] + "," + p[1] + "," + p[2];
    }

    public static void captureProfile(byte playerIndex, boolean exists, boolean dead, float x, float y, float z) {
        if (playerIndex != 0 || !GameClient.client) return;
        String user = GameClient.username;
        if (user == null || user.isEmpty()) return;
        if (!exists || !dead) {
            deaths.remove(user);
            return;
        }
        if (!Float.isFinite(x) || !Float.isFinite(y) || !Float.isFinite(z)) return;
        int ix = (int) Math.floor(x), iy = (int) Math.floor(y), iz = (int) Math.floor(z);
        if (ix >= 0 && iy >= 0 && iz >= -32 && iz <= 31) {
            setDeath(user, ix, iy, iz);
        }
    }

    public static void captureServerProfile(UdpConnection c, byte playerIndex, boolean exists, boolean dead, float x, float y, float z) {
        if (playerIndex != 0 || c == null) return;
        String user = c.getUserName();
        if (user == null || user.isEmpty()) return;
        init();
        if (!exists || !dead) {
            deaths.remove(user);
            LuaEventManager.triggerEvent("OnWinterHomeDeathProfile", user, Double.valueOf(0), Double.valueOf(0), Double.valueOf(0), Boolean.FALSE);
            return;
        }
        if (!Float.isFinite(x) || !Float.isFinite(y) || !Float.isFinite(z)) return;
        int ix = (int) Math.floor(x), iy = (int) Math.floor(y), iz = (int) Math.floor(z);
        if (ix >= 0 && iy >= 0 && iz >= -32 && iz <= 31) {
            setDeath(user, ix, iy, iz);
            LuaEventManager.triggerEvent("OnWinterHomeDeathProfile", user, Double.valueOf(ix), Double.valueOf(iy), Double.valueOf(iz), Boolean.TRUE);
        }
    }

    public static void login(IConnection c) {
        if (!GameServer.server || c == null) return;
        init();
        for (int i = 0; i < 4; i++) {
            IsoPlayer p = c.getPlayerAt(i);
            if (p != null && p.isAlive()) {
                deaths.remove(p.getUsername());
                LuaEventManager.triggerEvent("OnWinterHomePlayerLogin", p);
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
        boolean isExpired = h != null && duration > 0 && now > h.getLastVisited() + duration;
        if (isExpired) {
            try {
                if (ChatServer.isInited() && chatId(h.getId()) >= 0) {
                    ChatServer.getInstance().removeSafehouseChat(h.getId());
                }
            } catch (Throwable ignored) {}
            changed(h, true, "expired", "system");
        }
        return isExpired;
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

    private static boolean isPublicRegionName(String region) {
        if (region == null || region.isEmpty()) return false;
        try {
            KahluaTable regions = SpawnPoints.instance != null ? SpawnPoints.instance.getSpawnRegions() : null;
            if (regions == null) return false;
            KahluaTableIterator it = regions.iterator();
            while (it.advance()) {
                Object val = it.getValue();
                if (val instanceof KahluaTable row && region.equals(row.rawget("name"))) {
                    return true;
                }
            }
        } catch (Throwable ignored) {}
        return false;
    }

    private static SafeHouse findAuthorizedHouseByTitle(String username, String title) {
        if (username == null || username.isEmpty() || title == null || title.isEmpty()) return null;
        if (!ServerOptions.instance.safehouseAllowRespawn.getValue()) return null;
        for (SafeHouse h : SafeHouse.getSafehouseList()) {
            if (h != null && title.equals(h.getTitle()) && canRespawn(username, h.getX(), h.getY(), h.getW(), h.getH())) {
                return h;
            }
        }
        return null;
    }

    private static int[] findSafeSquareInHouse(int hx, int hy, int hw, int hh, StringBuilder noteOut) {
        int cx = hx + hw / 2;
        int cy = hy + hh / 2;
        IsoCell cell = IsoWorld.instance != null ? IsoWorld.instance.currentCell : null;
        if (cell == null) return new int[]{cx, cy, 0};
        IsoGridSquare center = cell.getGridSquare(cx, cy, 0);
        if (center == null || (center.getFloor() != null && center.isFree(false))) {
            return new int[]{cx, cy, 0};
        }
        int maxR = Math.max(hw, hh);
        for (int r = 1; r <= maxR; r++) {
            for (int dx = -r; dx <= r; dx++) {
                for (int dy = -r; dy <= r; dy++) {
                    if (Math.abs(dx) != r && Math.abs(dy) != r) continue;
                    int tx = cx + dx, ty = cy + dy;
                    if (tx < hx || tx >= hx + hw || ty < hy || ty >= hy + hh) continue;
                    IsoGridSquare sq = cell.getGridSquare(tx, ty, 0);
                    if (sq != null && sq.getFloor() != null && sq.isFree(false)) {
                        noteOut.append("center_blocked_shifted");
                        return new int[]{tx, ty, 0};
                    }
                }
            }
        }
        noteOut.append("house_center_blocked_no_free_loaded_tile");
        return new int[]{cx, cy, 0};
    }

    private static boolean hasFixedSpawnPoint() {
        String val = ServerOptions.instance.spawnPoint.getValue();
        String def = ServerOptions.instance.spawnPoint.getDefaultValue();
        return val != null && !val.isEmpty() && !val.equals(def);
    }

    private static void emitRespawnDiagnostic(String user, String region, String mode, int[] pos, String fallback) {
        if (GameServer.server && eventsReady) {
            LuaEventManager.triggerEvent(
                "OnWinterHomeRespawnResolved",
                user == null ? "" : user,
                region == null ? "" : region,
                mode,
                Double.valueOf(pos[0]),
                Double.valueOf(pos[1]),
                Double.valueOf(pos[2]),
                fallback == null ? "" : fallback
            );
        }
    }

    /**
     * Authoritative server spawn resolver inside CreatePlayerPacket.processServer.
     * Supports both full client+server agent and server-only agent (vanilla clients!).
     */
    public static int[] resolve(UdpConnection c, byte playerIndex, String region, int x, int y, int z) {
        String user = c != null ? c.getUserName() : "";
        int[] result = new int[]{x, y, z};
        String mode;
        String fallback = "";

        if (region != null && region.startsWith("WithPlayer") && region.length() > "WithPlayer".length()) {
            int targetIdx = region.charAt("WithPlayer".length()) - '1';
            boolean selfAllowed = ServerOptions.getInstance().playerRespawnWithSelf.getValue() && targetIdx == playerIndex;
            boolean otherAllowed = ServerOptions.getInstance().playerRespawnWithOther.getValue() && targetIdx != playerIndex;
            IsoPlayer existing = (c != null && targetIdx >= 0 && targetIdx < 4) ? c.getPlayerAt(targetIdx) : null;
            if ((selfAllowed || otherAllowed) && existing != null) {
                mode = "death_point";
                deaths.remove(user);
            } else if (selfAllowed && existing == null) {
                int[] saved = deaths.remove(user);
                if (saved != null && saved[0] >= 0 && saved[1] >= 0 && saved[2] >= -32 && saved[2] <= 31) {
                    result = saved.clone();
                    mode = "death_persisted";
                } else {
                    mode = "random_fallback";
                    fallback = "no_confirmed_death_location";
                }
            } else {
                deaths.remove(user);
                mode = "random_fallback";
                fallback = "with_player_not_allowed";
            }
        } else if ("WHSH:death".equals(region)) {
            if (ServerOptions.getInstance().playerRespawnWithSelf.getValue()) {
                int[] saved = deaths.remove(user);
                if (saved != null && saved[0] >= 0 && saved[1] >= 0 && saved[2] >= -32 && saved[2] <= 31) {
                    result = saved.clone();
                    mode = "death_persisted";
                } else {
                    mode = "random_fallback";
                    fallback = "no_confirmed_death_location";
                }
            } else {
                deaths.remove(user);
                mode = "random_fallback";
                fallback = "death_respawn_disabled";
            }
        } else if (region != null && region.startsWith("WHSH:area:")) {
            deaths.remove(user);
            String[] v = region.substring(10).split(":", -1);
            if (v.length != 4) {
                mode = "random_fallback";
                fallback = "invalid_house_token";
            } else {
                try {
                    int hx = Integer.parseInt(v[0]), hy = Integer.parseInt(v[1]);
                    int hw = Integer.parseInt(v[2]), hh = Integer.parseInt(v[3]);
                    if (!ServerOptions.instance.safehouseAllowRespawn.getValue()) {
                        mode = "random_fallback";
                        fallback = "safehouse_respawn_disabled";
                    } else if (!canRespawn(user, hx, hy, hw, hh)) {
                        mode = "random_fallback";
                        fallback = "house_respawn_not_authorized";
                    } else {
                        SafeHouse house = SafeHouse.getSafeHouse(hx, hy, hw, hh);
                        StringBuilder note = new StringBuilder();
                        result = findSafeSquareInHouse(hx, hy, hw, hh, note);
                        mode = (house != null && user.equals(house.getOwner())) ? "safehouse_owned" : "safehouse_joined";
                        fallback = note.toString();
                    }
                } catch (NumberFormatException e) {
                    mode = "random_fallback";
                    fallback = "invalid_house_token";
                }
            }
        } else {
            deaths.remove(user);
            // Support freshly-reconnected vanilla clients selecting their safehouse by title
            // before State has notified them of serverEngine=true.
            SafeHouse vanillaChoice = (!isPublicRegionName(region)) ? findAuthorizedHouseByTitle(user, region) : null;
            if (vanillaChoice != null) {
                StringBuilder note = new StringBuilder();
                result = findSafeSquareInHouse(vanillaChoice.getX(), vanillaChoice.getY(), vanillaChoice.getW(), vanillaChoice.getH(), note);
                mode = user.equals(vanillaChoice.getOwner()) ? "safehouse_owned" : "safehouse_joined";
                fallback = note.toString();
            } else if (hasFixedSpawnPoint()) {
                mode = "fixed_spawn";
            } else if (region != null && !region.isEmpty()) {
                mode = "town_region";
            } else {
                mode = "random_fallback";
            }
        }

        emitRespawnDiagnostic(user, region, mode, result, fallback);
        return result;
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

    /** Suppresses CreatePlayerPacket's unconditional safehouse override. */
    public static SafeHouse noForcedSafehouse(String user) { return null; }

    /** Suppresses IsoWorld.init()'s client-side swapped-W/H safehouse chunk preload override. */
    public static boolean allowClientSafehousePreload(SafeHouse h, String user) { return false; }
}
