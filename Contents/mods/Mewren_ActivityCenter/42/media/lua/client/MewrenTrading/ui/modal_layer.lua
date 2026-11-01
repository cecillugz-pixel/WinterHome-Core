YeseMarket = YeseMarket or {}
if YeseMarket.UIModalLayerLoaded then
    return YeseMarket.UIModalLayer
end
YeseMarket.UIModalLayerLoaded = true

local Layer = {
    entries = {},
}
YeseMarket.UIModalLayer = Layer

local function releaseCapture(modal)
    if modal and modal.setCapture then
        pcall(function() modal:setCapture(false) end)
    end
    if modal ~= nil then
        modal._yeseModalCaptureActive = false
    end
end

local function visitModalTree(element, visitor)
    if element == nil then
        return
    end
    visitor(element)
    for _, child in ipairs(element.childrenInOrder or {}) do
        visitModalTree(child, visitor)
    end
end

local function bindManagedRoot(modal)
    visitModalTree(modal, function(element)
        if element.dragRoot ~= nil and element.clampDragRoot ~= nil then
            element._yeseModalManagedRoot = modal
        end
    end)
end

local function cancelManagedDrag(modal)
    visitModalTree(modal, function(element)
        element.ymDragging = false
    end)
end

local function clearManagedRoot(modal)
    visitModalTree(modal, function(element)
        if element._yeseModalManagedRoot == modal then
            element.ymDragging = false
            element._yeseModalManagedRoot = nil
        end
    end)
end

local function restoreTop()
    local entry = Layer.entries[#Layer.entries]
    local modal = entry and entry.modal or nil
    if modal == nil then
        return
    end
    if modal.setCapture then
        pcall(function() modal:setCapture(true) end)
    end
    modal._yeseModalCaptureActive = true
    if modal.bringToTop then
        pcall(function() modal:bringToTop() end)
    end
end

local function removeModal(modal)
    if not modal then
        return
    end
    releaseCapture(modal)
    clearManagedRoot(modal)
    if modal.setVisible then
        pcall(function() modal:setVisible(false) end)
    end
    if modal.removeFromUIManager then
        pcall(function() modal:removeFromUIManager() end)
    end
end

local function installCloseAdapter(modal)
    if not modal or modal._yeseModalCloseWrapped == true then
        return
    end
    local originalClose = modal.close
    modal._yeseModalCloseWrapped = true
    modal.close = function(target, ...)
        if target._yeseModalCloseRunning == true then
            return
        end
        target._yeseModalCloseRunning = true
        if originalClose then
            pcall(originalClose, target, ...)
        end
        target._yeseModalCloseRunning = false
        Layer.Close(target)
    end
end

function Layer.Open(modal, ownerPage)
    if not modal then
        return false
    end
    Layer.Close(modal)
    local previous = Layer.entries[#Layer.entries]
    if previous ~= nil then
        cancelManagedDrag(previous.modal)
        releaseCapture(previous.modal)
    end
    installCloseAdapter(modal)
    table.insert(Layer.entries, { modal = modal, owner = ownerPage })
    bindManagedRoot(modal)
    if modal.setAlwaysOnTop then
        pcall(function() modal:setAlwaysOnTop(true) end)
    end
    if modal.addToUIManager then
        modal:addToUIManager()
    end
    if modal.setCapture then
        pcall(function() modal:setCapture(true) end)
    end
    modal._yeseModalCaptureActive = true
    if modal.bringToTop then
        modal:bringToTop()
    end
    return true
end

function Layer.Close(modal)
    local removed = false
    for index = #Layer.entries, 1, -1 do
        local entry = Layer.entries[index]
        if entry.modal == modal then
            table.remove(Layer.entries, index)
            removeModal(entry.modal)
            removed = true
        end
    end
    if removed then
        restoreTop()
    end
end

function Layer.CloseOwner(ownerPage)
    local removed = false
    for index = #Layer.entries, 1, -1 do
        local entry = Layer.entries[index]
        if entry.owner == ownerPage then
            table.remove(Layer.entries, index)
            removeModal(entry.modal)
            removed = true
        end
    end
    if removed then
        restoreTop()
    end
end

function Layer.CloseAll()
    for index = #Layer.entries, 1, -1 do
        local entry = table.remove(Layer.entries, index)
        removeModal(entry and entry.modal or nil)
    end
end

return Layer
