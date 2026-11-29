-- WinterHome Appearance Design Center: bilingual localization (CN / EN only).
-- Checks vanilla Translator (getTextOrNull) first so IG_UI.json overrides work seamlessly.
local L = {}

L.CN = {
    IGUI_WHAppearance_ServiceLabel = "形象设计中心",
    IGUI_WHAppearance_Title = "冬日之家 · 形象设计中心",
    IGUI_WHAppearance_Subtitle = "自由预览各项外观，仅按实际改动项目计费",
    IGUI_WHAppearance_Field_hairModel = "发型",
    IGUI_WHAppearance_Field_hairColor = "发色",
    IGUI_WHAppearance_Field_beardModel = "胡须",
    IGUI_WHAppearance_Field_beardColor = "胡须颜色",
    IGUI_WHAppearance_Field_skinIndex = "肤色",
    IGUI_WHAppearance_Field_bodyHair = "体毛",
    IGUI_WHAppearance_Field_hairStubble = "发茬",
    IGUI_WHAppearance_Field_beardStubble = "胡茬",
    IGUI_WHAppearance_Field_voiceStyle = "声音类型",
    IGUI_WHAppearance_Field_voicePitch = "声音音调",
    IGUI_WHAppearance_Section_Hair = "发型与胡须",
    IGUI_WHAppearance_Section_Body = "肤色与细节",
    IGUI_WHAppearance_Section_Voice = "角色声音",
    IGUI_WHAppearance_None = "无",
    IGUI_WHAppearance_KeepCurrent = "当前样式（保留）",
    IGUI_WHAppearance_KeepCustomSkin = "当前皮肤（保留）",
    IGUI_WHAppearance_SkinTone = "肤色 %d",
    IGUI_WHAppearance_PickColor = "选择颜色",
    IGUI_WHAppearance_ColorDisabled = "需先选择胡须",
    IGUI_WHAppearance_Enabled = "有",
    IGUI_WHAppearance_Disabled = "无",
    IGUI_WHAppearance_PreviewVoice = "试听声音",
    IGUI_WHAppearance_FaceZoom = "面部特写",
    IGUI_WHAppearance_FullBody = "全身预览",
    IGUI_WHAppearance_Reset = "还原当前",
    IGUI_WHAppearance_Cancel = "取消",
    IGUI_WHAppearance_ConfirmPay = "确认修改并支付",
    IGUI_WHAppearance_ConfirmFree = "确认免费修改",
    IGUI_WHAppearance_Submitting = "正在提交修改…",
    IGUI_WHAppearance_AdminPricing = "管理定价",
    IGUI_WHAppearance_AdminSavePrices = "保存定价",
    IGUI_WHAppearance_AdminResetPrices = "恢复默认",
    IGUI_WHAppearance_AdminPriceSaved = "形象设计中心定价已保存并生效。",
    IGUI_WHAppearance_Balance = "冬日币余额",
    IGUI_WHAppearance_TotalCost = "本次费用",
    IGUI_WHAppearance_CoinsUnit = "冬日币",
    IGUI_WHAppearance_ChangedItems = "待修改项目",
    IGUI_WHAppearance_NoChangesYet = "尚未修改任何外观项目",
    IGUI_WHAppearance_GenderNotice = "注：为保护联机角色模型与装备数据，暂不支持修改性别。",
    IGUI_WHAppearance_SuccessPaid = "形象修改成功！已支付 %d 冬日币。",
    IGUI_WHAppearance_SuccessFree = "形象修改成功！",
    IGUI_WHAppearance_FlowLabel = "形象设计中心",
    IGUI_WHAppearance_Err_expired = "本次服务会话已过期，请重新与 NPC 交互。",
    IGUI_WHAppearance_Err_unauthorized = "请靠近提供服务的 NPC 后重新打开。",
    IGUI_WHAppearance_Err_appearance_changed = "检测到角色外观已发生变化，请重新打开。",
    IGUI_WHAppearance_Err_unavailable = "服务器未安装或不支持该外观选项。",
    IGUI_WHAppearance_Err_no_beard = "未选择胡须时无法单独修改胡须颜色。",
    IGUI_WHAppearance_Err_insufficient = "冬日币余额不足，无法完成修改。",
    IGUI_WHAppearance_Err_no_changes = "尚未对角色外观做出任何修改。",
    IGUI_WHAppearance_Err_price_changed = "服务价格刚刚更新，已刷新最新报价，请重新确认。",
    IGUI_WHAppearance_Err_busy = "正在处理上一次请求，请稍候。",
    IGUI_WHAppearance_Err_already_processed = "本次修改已完成，如需继续调整请重新与 NPC 交互。",
    IGUI_WHAppearance_Err_apply_failed = "外观应用失败，已自动恢复原外观且未扣费。",
    IGUI_WHAppearance_Err_economy_unavailable = "冬日币经济系统暂不可用，请稍后再试。",
    IGUI_WHAppearance_Err_player_dead = "角色已死亡，无法进行形象设计。",
    IGUI_WHAppearance_Err_admin_required = "仅管理员可修改服务定价。",
    IGUI_WHAppearance_Err_invalid_price = "价格必须为 0 至 1000000 之间的整数。",
    IGUI_WHAppearance_Err_service_error = "形象设计服务暂不可用，请稍后再试。",
}

L.EN = {
    IGUI_WHAppearance_ServiceLabel = "Appearance Center",
    IGUI_WHAppearance_Title = "WinterHome · Appearance Center",
    IGUI_WHAppearance_Subtitle = "Preview freely; charged only for actual changes",
    IGUI_WHAppearance_Field_hairModel = "Hairstyle",
    IGUI_WHAppearance_Field_hairColor = "Hair Color",
    IGUI_WHAppearance_Field_beardModel = "Beard",
    IGUI_WHAppearance_Field_beardColor = "Beard Color",
    IGUI_WHAppearance_Field_skinIndex = "Skin Tone",
    IGUI_WHAppearance_Field_bodyHair = "Body Hair",
    IGUI_WHAppearance_Field_hairStubble = "Hair Stubble",
    IGUI_WHAppearance_Field_beardStubble = "Beard Stubble",
    IGUI_WHAppearance_Field_voiceStyle = "Voice Type",
    IGUI_WHAppearance_Field_voicePitch = "Voice Pitch",
    IGUI_WHAppearance_Section_Hair = "Hair & Beard",
    IGUI_WHAppearance_Section_Body = "Skin & Details",
    IGUI_WHAppearance_Section_Voice = "Character Voice",
    IGUI_WHAppearance_None = "None",
    IGUI_WHAppearance_KeepCurrent = "Current Style (Keep)",
    IGUI_WHAppearance_KeepCustomSkin = "Current Skin (Keep)",
    IGUI_WHAppearance_SkinTone = "Skin Tone %d",
    IGUI_WHAppearance_PickColor = "Choose Color",
    IGUI_WHAppearance_ColorDisabled = "Select Beard First",
    IGUI_WHAppearance_Enabled = "On",
    IGUI_WHAppearance_Disabled = "Off",
    IGUI_WHAppearance_PreviewVoice = "Test Voice",
    IGUI_WHAppearance_FaceZoom = "Face Close-up",
    IGUI_WHAppearance_FullBody = "Full Body",
    IGUI_WHAppearance_Reset = "Reset",
    IGUI_WHAppearance_Cancel = "Cancel",
    IGUI_WHAppearance_ConfirmPay = "Confirm & Pay",
    IGUI_WHAppearance_ConfirmFree = "Confirm Changes",
    IGUI_WHAppearance_Submitting = "Applying changes...",
    IGUI_WHAppearance_AdminPricing = "Admin Pricing",
    IGUI_WHAppearance_AdminSavePrices = "Save Prices",
    IGUI_WHAppearance_AdminResetPrices = "Defaults",
    IGUI_WHAppearance_AdminPriceSaved = "Appearance Center prices saved.",
    IGUI_WHAppearance_Balance = "Winter Coins",
    IGUI_WHAppearance_TotalCost = "Total Cost",
    IGUI_WHAppearance_CoinsUnit = "Coins",
    IGUI_WHAppearance_ChangedItems = "Changed Items",
    IGUI_WHAppearance_NoChangesYet = "No appearance changes yet",
    IGUI_WHAppearance_GenderNotice = "Note: Gender change is disabled on live MP characters to protect models & gear.",
    IGUI_WHAppearance_SuccessPaid = "Appearance updated! Paid %d Winter Coins.",
    IGUI_WHAppearance_SuccessFree = "Appearance updated!",
    IGUI_WHAppearance_FlowLabel = "Appearance Center",
    IGUI_WHAppearance_Err_expired = "Session expired. Please talk to the NPC again.",
    IGUI_WHAppearance_Err_unauthorized = "Move closer to the NPC and reopen the service.",
    IGUI_WHAppearance_Err_appearance_changed = "Character appearance changed externally. Please reopen.",
    IGUI_WHAppearance_Err_unavailable = "This appearance option is not available on the server.",
    IGUI_WHAppearance_Err_no_beard = "Select a beard style before changing beard color.",
    IGUI_WHAppearance_Err_insufficient = "Not enough Winter Coins.",
    IGUI_WHAppearance_Err_no_changes = "No changes selected.",
    IGUI_WHAppearance_Err_price_changed = "Prices were updated. Please review the new total.",
    IGUI_WHAppearance_Err_busy = "Processing previous request, please wait.",
    IGUI_WHAppearance_Err_already_processed = "This session is already completed. Reopen to edit again.",
    IGUI_WHAppearance_Err_apply_failed = "Failed to apply appearance. Restored and refunded.",
    IGUI_WHAppearance_Err_economy_unavailable = "Winter Coin economy is currently unavailable.",
    IGUI_WHAppearance_Err_player_dead = "Cannot edit appearance while dead.",
    IGUI_WHAppearance_Err_admin_required = "Administrator privileges required.",
    IGUI_WHAppearance_Err_invalid_price = "Price must be an integer between 0 and 1,000,000.",
    IGUI_WHAppearance_Err_service_error = "Appearance service temporarily unavailable.",
}

local function isChinese()
    if Translator and Translator.getLanguage then
        local ok, lang = pcall(function()
            local l = Translator.getLanguage()
            return l and l:name() or ""
        end)
        if ok and type(lang) == "string" then
            return lang == "CN" or lang == "ZH"
        end
    end
    return true
end

function L.text(key, ...)
    local resolved = nil
    if getTextOrNull then
        local ok, value = pcall(getTextOrNull, key)
        if ok and type(value) == "string" and value ~= "" then
            resolved = value
        end
    end
    if not resolved then
        local dict = isChinese() and L.CN or L.EN
        resolved = dict[key] or L.CN[key] or L.EN[key] or tostring(key or "")
    end
    if select("#", ...) > 0 then
        local ok, formatted = pcall(string.format, resolved, ...)
        if ok and type(formatted) == "string" then
            return formatted
        end
    end
    return resolved
end

function L.errorText(code)
    return L.text("IGUI_WHAppearance_Err_" .. tostring(code or "service_error"))
end

return L
