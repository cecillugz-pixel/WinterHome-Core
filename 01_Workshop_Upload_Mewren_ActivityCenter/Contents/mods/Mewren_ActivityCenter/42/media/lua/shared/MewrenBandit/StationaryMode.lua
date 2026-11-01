-- A fixed service is saved data plus a client-only human model, never a zombie.
-- Restart the game/server when changing versions; do not hot-load over old hooks.
return {enabled=true,protocol="winterhome-stationary-v1",radius=24,retryMS=60000,
    modelWidth=120,modelHeight=180,footFraction=0.85,modelZoom=-3}
