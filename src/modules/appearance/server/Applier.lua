-- WinterHome Appearance Design Center: narrow live-player appearance applier
-- with complete pre-mutation snapshot, post-apply verification, and rollback.
-- Never replaces SurvivorDesc, inventory, worn items, profession, traits, XP, health, or modData.
local M = require "WinterHomeAppearance/Appearance"

local Applier = {}

local function cloneColor(c)
    if not c then return nil end
    return ImmutableColor.new(c:getRedFloat(), c:getGreenFloat(), c:getBlueFloat(), 1)
end

local function toImmutable(c)
    return ImmutableColor.new(c.r, c.g, c.b, 1)
end

local function findHairStyle(female, name)
    if not getHairStylesInstance or type(name) ~= "string" then return nil end
    local ok, inst = pcall(getHairStylesInstance)
    if not ok or not inst then return nil end
    if female then
        return inst:FindFemaleStyle(name)
    end
    return inst:FindMaleStyle(name)
end

local function detectCustomSkinTexture(hv)
    if not hv or not hv.getSkinTexture then return nil end
    local ok, tex = pcall(hv.getSkinTexture, hv)
    if ok and type(tex) == "string" and tex ~= "" and not M.isStandardSkinTexture(tex) then
        return tex
    end
    return nil
end

-- Capture exact pre-mutation fields for compensating rollback on any error.
function Applier.snapshot(player)
    local hv = player:getHumanVisual()
    local desc = player:getDescriptor()
    local female = player:isFemale() == true
    local hairStubbleId = M.hairStubbleItem(female)
    return {
        female = female,
        hairModel = hv:getHairModel(),
        nonAttachedHair = hv.getNonAttachedHair and hv:getNonAttachedHair() or nil,
        hairColor = cloneColor(hv:getHairColor()),
        naturalHairColor = hv.getNaturalHairColor and cloneColor(hv:getNaturalHairColor()) or nil,
        beardModel = female and nil or hv:getBeardModel(),
        beardColor = cloneColor(hv:getBeardColor()),
        naturalBeardColor = hv.getNaturalBeardColor and cloneColor(hv:getNaturalBeardColor()) or nil,
        skinTextureIndex = hv.getSkinTextureIndex and hv:getSkinTextureIndex() or 0,
        customSkinTextureName = detectCustomSkinTexture(hv),
        bodyHairIndex = hv.getBodyHairIndex and hv:getBodyHairIndex() or -1,
        hairStubble = hv.hasBodyVisualFromItemType and (hv:hasBodyVisualFromItemType(hairStubbleId) == true) or false,
        beardStubble = (not female) and hv.hasBodyVisualFromItemType
            and (hv:hasBodyVisualFromItemType(M.STUBBLE_ITEMS.maleBeard) == true) or false,
        voicePrefix = desc and desc.getVoicePrefix and desc:getVoicePrefix() or nil,
        voiceType = desc and desc.getVoiceType and desc:getVoiceType() or nil,
        voicePitch = desc and desc.getVoicePitch and desc:getVoicePitch() or nil,
    }
end

local function setStubble(hv, itemType, enabled)
    if not hv.removeBodyVisualFromItemType or not hv.addBodyVisualFromItemType or not hv.hasBodyVisualFromItemType then
        error("stubble_api_unavailable")
    end
    hv:removeBodyVisualFromItemType(itemType)
    if enabled then
        local added = hv:addBodyVisualFromItemType(itemType)
        if not added and not hv:hasBodyVisualFromItemType(itemType) then
            error("stubble_apply_failed:" .. tostring(itemType))
        end
    end
end

-- Apply ONLY the changed fields in `changes` onto the live IsoPlayer and verify
-- that the live state matches `target`. Does NOT broadcast or reset growth timers
-- until `Applier.finalize()` is called after payment succeeds.
function Applier.apply(player, target, changes)
    local hv = player:getHumanVisual()
    local desc = player:getDescriptor()
    local female = player:isFemale() == true
    local visualChanged = false
    local voiceChanged = false

    -- Preserve current beardColor explicitly before any setHairColor call
    -- (HumanVisual.setHairColor copies hairColor into beardColor only if beardColor is null).
    local preservedBeardColor = hv:getBeardColor()

    if changes.hairModel ~= nil then
        local newStyle = findHairStyle(female, target.hairModel)
        if newStyle and newStyle.isAttachedHair and hv.getNonAttachedHair and hv.setNonAttachedHair then
            if newStyle:isAttachedHair() and not hv:getNonAttachedHair() then
                hv:setNonAttachedHair(hv:getHairModel())
            elseif hv:getNonAttachedHair() and not newStyle:isAttachedHair() then
                hv:setNonAttachedHair(nil)
            end
        end
        hv:setHairModel(target.hairModel)
        visualChanged = true
    end

    if changes.hairColor ~= nil then
        local ic = toImmutable(target.hairColor)
        hv:setHairColor(ic)
        if hv.setNaturalHairColor then
            hv:setNaturalHairColor(ic)
        end
        if changes.beardColor == nil and preservedBeardColor then
            hv:setBeardColor(preservedBeardColor)
        end
        visualChanged = true
    end

    if not female and changes.beardModel ~= nil then
        hv:setBeardModel(target.beardModel)
        visualChanged = true
    end

    if not female and changes.beardColor ~= nil then
        local ic = toImmutable(target.beardColor)
        hv:setBeardColor(ic)
        if hv.setNaturalBeardColor then
            hv:setNaturalBeardColor(ic)
        end
        visualChanged = true
    end

    if changes.skinIndex ~= nil then
        if hv.setSkinTextureName then
            hv:setSkinTextureName(nil)
        end
        hv:setSkinTextureIndex(target.skinIndex)
        visualChanged = true
    end

    if not female and changes.bodyHair ~= nil then
        -- Never wipe an unrelated third-party skinTextureName when only bodyHair changed.
        hv:setBodyHairIndex(target.bodyHair)
        visualChanged = true
    end

    if changes.hairStubble ~= nil then
        setStubble(hv, M.hairStubbleItem(female), target.hairStubble == true)
        visualChanged = true
    end

    if not female and changes.beardStubble ~= nil then
        setStubble(hv, M.STUBBLE_ITEMS.maleBeard, target.beardStubble == true)
        visualChanged = true
    end

    if changes.voiceStyle ~= nil then
        if desc and desc.setVoicePrefix then
            desc:setVoicePrefix(target.voiceStyle.prefix)
        end
        if player.setVoiceType then
            player:setVoiceType(target.voiceStyle.type)
        elseif desc and desc.setVoiceType then
            desc:setVoiceType(target.voiceStyle.type)
        end
        voiceChanged = true
    end

    if changes.voicePitch ~= nil then
        if player.setVoicePitch then
            player:setVoicePitch(target.voicePitch)
        elseif desc and desc.setVoicePitch then
            desc:setVoicePitch(target.voicePitch)
        end
        voiceChanged = true
    end

    -- Verify every paid field actually took effect (prevents silent-failure charging).
    local verified = M.read(player)
    if not M.equal(verified, target) then
        error("appearance_verify_mismatch")
    end

    return {
        visualChanged = visualChanged,
        voiceChanged = voiceChanged,
        hairModelChanged = changes.hairModel ~= nil,
        beardModelChanged = (not female) and changes.beardModel ~= nil or false,
        applied = verified,
        voice = voiceChanged and {
            prefix = desc and desc.getVoicePrefix and desc:getVoicePrefix() or target.voiceStyle.prefix,
            type = desc and desc.getVoiceType and desc:getVoiceType() or target.voiceStyle.type,
            pitch = desc and desc.getVoicePitch and desc:getVoicePitch() or target.voicePitch,
        } or nil,
    }
end

-- Post-payment finalization: reset growth timers, rebuild model, and broadcast HumanVisual.
-- Called ONLY after both appearance verification and Winter Coin payment succeed.
function Applier.finalize(player, applyResult)
    if not player or type(applyResult) ~= "table" then return end
    if applyResult.hairModelChanged and player.resetHairGrowingTime then
        pcall(player.resetHairGrowingTime, player)
    end
    if applyResult.beardModelChanged and player.resetBeardGrowingTime then
        pcall(player.resetBeardGrowingTime, player)
    end
    if applyResult.visualChanged then
        if player.resetModel then
            pcall(player.resetModel, player)
        end
        if isServer and isServer() and sendHumanVisual then
            pcall(sendHumanVisual, player)
        elseif triggerEvent then
            pcall(triggerEvent, "OnClothingUpdated", player)
        end
    end
end

-- Compensating rollback: restore every field that was modified, including customSkinTextureName.
function Applier.restore(player, backup, changes)
    if not player or type(backup) ~= "table" or type(changes) ~= "table" then return false end
    local hv = player:getHumanVisual()
    local desc = player:getDescriptor()
    local female = backup.female == true

    if changes.hairModel ~= nil then
        hv:setHairModel(backup.hairModel)
        if hv.setNonAttachedHair then hv:setNonAttachedHair(backup.nonAttachedHair) end
    end
    if changes.hairColor ~= nil then
        if backup.hairColor then hv:setHairColor(backup.hairColor) end
        if backup.naturalHairColor and hv.setNaturalHairColor then hv:setNaturalHairColor(backup.naturalHairColor) end
    end
    if not female and changes.beardModel ~= nil then
        hv:setBeardModel(backup.beardModel)
    end
    if not female and changes.beardColor ~= nil then
        if backup.beardColor then hv:setBeardColor(backup.beardColor) end
        if backup.naturalBeardColor and hv.setNaturalBeardColor then hv:setNaturalBeardColor(backup.naturalBeardColor) end
    end
    local allOk = true
    if changes.skinIndex ~= nil then
        if hv.setSkinTextureName then
            hv:setSkinTextureName(backup.customSkinTextureName)
        end
        hv:setSkinTextureIndex(backup.skinTextureIndex)
    end
    if not female and changes.bodyHair ~= nil then
        hv:setBodyHairIndex(backup.bodyHairIndex)
    end
    if changes.hairStubble ~= nil then
        if not pcall(setStubble, hv, M.hairStubbleItem(female), backup.hairStubble == true) then
            allOk = false
        end
    end
    if not female and changes.beardStubble ~= nil then
        if not pcall(setStubble, hv, M.STUBBLE_ITEMS.maleBeard, backup.beardStubble == true) then
            allOk = false
        end
    end
    if changes.voiceStyle ~= nil then
        if desc and desc.setVoicePrefix and backup.voicePrefix ~= nil then desc:setVoicePrefix(backup.voicePrefix) end
        if backup.voiceType ~= nil then
            if player.setVoiceType then player:setVoiceType(backup.voiceType)
            elseif desc and desc.setVoiceType then desc:setVoiceType(backup.voiceType) end
        end
    end
    if changes.voicePitch ~= nil and backup.voicePitch ~= nil then
        if player.setVoicePitch then player:setVoicePitch(backup.voicePitch)
        elseif desc and desc.setVoicePitch then desc:setVoicePitch(backup.voicePitch) end
    end
    return allOk
end

return Applier
