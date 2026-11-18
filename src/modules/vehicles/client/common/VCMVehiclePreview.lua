require "Vehicles/ISUI/ISUI3DScene"

-- Adapted from the supplied Aegis vehicle stages. Each selection gets a fresh
-- native scene, using the full vehicle script and the same three-quarter view.
-- No Aegis installation is required. Shift-pan remains available for modded
-- vehicles with an offset origin; wheel zoom remains available for long rigs.
VCM.UI.VehiclePreview = ISUI3DScene:derive("VCM.UI.VehiclePreview")

local function fitZoom(width, height)
    if width < 20 or height < 20 then return 3 end
    local pixelsPerMetre = math.min(width / 6.5, height / 3.2)
    local multiplier = pixelsPerMetre * 1366 / width
    local zoom = math.log(math.max(0.01, multiplier * 1.82 / 160)) / 0.2
    return math.max(1, math.min(12, math.floor(zoom + 0.5)))
end

function VCM.UI.VehiclePreview:onMouseDown(x, y)
    ISUI3DScene.onMouseDown(self, x, y)
    self.rotating = not (isKeyDown(Keyboard.KEY_LSHIFT) or isKeyDown(Keyboard.KEY_RSHIFT))
end

function VCM.UI.VehiclePreview:onMouseMove(dx, dy)
    if self.mouseDown and self.rotating then
        local rotation = self.javaObject:fromLua0("getViewRotation")
        local x = math.max(-20, math.min(70, rotation:x() + dy / 4))
        self.javaObject:fromLua3("setViewRotation", x, rotation:y() + dx / 2, rotation:z())
        return
    end
    ISUI3DScene.onMouseMove(self, dx, dy)
end

function VCM.UI.VehiclePreview:onMouseUp(x, y)
    ISUI3DScene.onMouseUp(self, x, y)
    self.rotating = false
end

function VCM.UI.VehiclePreview:onMouseUpOutside(x, y)
    ISUI3DScene.onMouseUpOutside(self, x, y)
    self.rotating = false
end

function VCM.UI.VehiclePreview:onRightMouseDown(x, y)
    local panel = self.parent
    if panel then VCM.setVehiclePreviewModel(panel, panel.previewVehicleID, panel.previewScript, true) end
    return true
end

function VCM.createVehiclePreview(panel, x, y, width, height)
    local scene = VCM.UI.VehiclePreview:new(x, y, width, height)
    scene:initialise()
    scene:instantiate()
    scene.background = false
    scene:setVisible(false)
    panel:addChild(scene)
    return scene
end

function VCM.setVehiclePreviewModel(panel, vehicleID, script, force)
    if not panel.vehiclePreview then return end
    if not force and panel.previewVehicleID == vehicleID and panel.previewScript == script then return end
    local old = panel.vehiclePreview
    panel:removeChild(old)
    local scene = VCM.createVehiclePreview(panel, old.x, old.y, old.width, old.height)
    panel.vehiclePreview = scene
    panel.previewVehicleID, panel.previewScript = vehicleID, script
    panel.previewUnavailable = false
    if type(script) ~= "string" or script == "" then return end
    local ok, err = pcall(function()
        if not getScriptManager():getVehicle(script) then error("vehicle-script-not-loaded: " .. script) end
        local native = scene.javaObject
        native:fromLua1("setDrawGrid", false)
        native:fromLua1("setDrawGridAxes", false)
        native:fromLua1("setMaxZoom", 20)
        native:fromLua1("createVehicle", "previewVeh")
        native:fromLua2("setVehicleScript", "previewVeh", script)
        native:fromLua1("setView", "UserDefined")
        native:fromLua3("setViewRotation", 15, 45, 0)
        native:fromLua1("setZoom", fitZoom(scene.width, scene.height))
        native:fromLua2("dragView", 0, math.floor(scene.height * 0.12))
    end)
    scene:setVisible(ok)
    panel.previewUnavailable = not ok
    if not ok then print("[VCM] Vehicle preview unavailable: " .. tostring(err)) end
end
