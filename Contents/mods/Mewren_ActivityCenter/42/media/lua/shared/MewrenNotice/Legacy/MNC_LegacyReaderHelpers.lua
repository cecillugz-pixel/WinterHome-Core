-- Reused from NBReader.lua in the user-supplied old notice board.
local Core=require "MewrenNotice/Legacy/MNC_LegacyCore"
local wideCharacter=pcall(string.char,256)
local UTF8=not wideCharacter
local TITLE_UTF16_LIMIT=150 -- adapter: current manifest's existing title limit
local function trim(value) return (value:gsub("^%s+",""):gsub("%s+$","")) end
local function numericPrefix(fileName)
    local prefix = string.match(fileName, "^(%d+)")
    if prefix then
        return tonumber(prefix)
    end
    return 2147483647
end

local function fileNameLess(left, right)
    local leftPrefix = numericPrefix(left)
    local rightPrefix = numericPrefix(right)
    if leftPrefix ~= rightPrefix then
        return leftPrefix < rightPrefix
    end

    local leftLower = string.lower(left)
    local rightLower = string.lower(right)
    if leftLower ~= rightLower then
        return leftLower < rightLower
    end
    return left < right
end

local function truncateTitle(title)
    if UTF8 then return Core.chunkText(title,TITLE_UTF16_LIMIT)[1] end
    if string.len(title) <= TITLE_UTF16_LIMIT then
        return title
    end
    local endIndex = TITLE_UTF16_LIMIT
    local lastUnit = string.byte(title, endIndex)
    local nextUnit = string.byte(title, endIndex + 1)
    if lastUnit and nextUnit
        and lastUnit >= 55296 and lastUnit <= 56319
        and nextUnit >= 56320 and nextUnit <= 57343 then
        endIndex = endIndex - 1
    end
    return string.sub(title, 1, endIndex)
end

-- 標題行的圖片標記不能原樣當側欄名稱：第一個 H1 同時是側欄公告名稱與新內容 toast 文案，
-- 路徑原樣留下會露出實體位置並把文件樹文字撐到幾乎全被截斷。markdown 的
-- `![替代文字](路徑)` 留下替代文字（那正是「這張圖在說什麼」）；原生
-- `<IMAGE:>` / `<IMAGECENTRE:>` 沒有替代文字可留，整段拿掉。
-- 只處理圖片：`**粗體**`／`` `程式碼` ``／`[連結](url)` 的記號留著仍讀得出標題文字，
-- 而且要剝乾淨就得把 MDParser 的行內解析整套搬進 NBReader（server 端也跑），不划算。
local function stripImageMarkup(title)
    title = string.gsub(title, "!%[([^%]]-)%]%(([^%)]-)%)", "%1")
    title = string.gsub(title, "<IMAGECENTRE:[^>]->", "")
    return (string.gsub(title, "<IMAGE:[^>]->", ""))
end

local function extractTitle(content, fileName)
    local position = 1
    while position <= string.len(content) do
        local lineEnd = string.find(content, "\n", position, true)
        local line
        if lineEnd then
            line = string.sub(content, position, lineEnd - 1)
            position = lineEnd + 1
        else
            line = string.sub(content, position)
            position = string.len(content) + 1
        end

        local title = string.match(line, "^%s*#%s+(.+)$")
        if title then
            title = trim(stripImageMarkup(title))
            if title ~= "" then
                return truncateTitle(title)
            end
        end
    end
    return fileName
end

return {title=extractTitle,less=fileNameLess}
