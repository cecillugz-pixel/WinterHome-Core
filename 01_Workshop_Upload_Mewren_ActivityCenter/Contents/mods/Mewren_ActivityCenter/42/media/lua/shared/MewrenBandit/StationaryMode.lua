-- Server services remain coordinate data; the client uses unsimulated world displays.
-- Restart game/server when upgrading; never hot-load over old render callbacks.
return {enabled=true,protocol="winterhome-stationary-v1",radius=24,retryMS=60000,
    turnRadiansPerSecond=math.pi}
