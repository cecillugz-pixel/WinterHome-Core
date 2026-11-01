-- Server services remain coordinate data; the client uses a non-interactive UI model.
-- Restart game/server when upgrading; never hot-load over old render callbacks.
return {enabled=true,protocol="winterhome-stationary-v1",radius=24,retryMS=60000,
    modelWidth=96,modelHeight=144,footFraction=0.85,modelZoom=-3}
