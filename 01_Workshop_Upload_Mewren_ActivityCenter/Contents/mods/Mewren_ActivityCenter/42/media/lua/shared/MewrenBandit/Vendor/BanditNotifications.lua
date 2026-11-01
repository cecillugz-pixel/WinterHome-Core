-- Bandits B42.21: source supplied by user. See THIRD_PARTY_BANDITS.md.
MCBanditNotifications = MCBanditNotifications or {}

MCBanditNotifications.EVENT_TOGGLE_DOOR = "OnBanditDoorToggled"
LuaEventManager.AddEvent(MCBanditNotifications.EVENT_TOGGLE_DOOR)

MCBanditNotifications.DoorToggled = function(bandit, object, open)
    if not bandit or not object then return end

    local square = object:getSquare()
    if not square then return end

    local info = {
        x = square:getX(),
        y = square:getY(),
        z = square:getZ(),
        idx = object:getObjectIndex(),
        open = open == true,
    }

    LuaEventManager.triggerEvent(MCBanditNotifications.EVENT_TOGGLE_DOOR, bandit, object, info)
end