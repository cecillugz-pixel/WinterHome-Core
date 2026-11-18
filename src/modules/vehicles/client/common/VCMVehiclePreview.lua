-- The B42 vehicle scene can abort the whole UI render when an animated
-- part model has no skin transforms. Keep the existing text fallback.
function VCM.createVehiclePreview(panel)
    panel.previewUnavailable = false
end

function VCM.setVehiclePreviewModel(panel, vehicleID, script)
    panel.previewVehicleID, panel.previewScript = vehicleID, script
    panel.previewUnavailable = type(script) == "string" and script ~= ""
end
