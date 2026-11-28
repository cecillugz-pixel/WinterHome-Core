-- Reused from the user-supplied MinidoracatNoticeBoardFor42 42.21.0-0.10.0.
-- Source and adapter changes are recorded in 02_Maintainer/旧公告栏代码复用说明.txt.
require "ISUI/ISRichTextPanel"
local Core=require "MewrenNotice/Legacy/MNC_LegacyCore"
local Parser=require "MewrenNotice/Legacy/MNC_LegacyParser"
local ImageCache=require "MewrenNotice/MNC_ImageAdapter"
local Pagination=require "MewrenNotice/MNC_Pagination"
MNC_RichDocument=MNC_RichDocument or {}
local Document=MNC_RichDocument
if Document.loaded then return Document end
Document.loaded=true
Document.__index=Document
-- These are the original NBSkin text colors; the existing window theme is separate.
local LINK_TOOLTIP_PAD=6
local Skin={fill=function(p,x,y,w,h,c) p:drawRect(x,y,w,h,c.a,c.r,c.g,c.b) end,
    border=function(p,x,y,w,h,c) p:drawRectBorder(x,y,w,h,c.a,c.r,c.g,c.b) end}
local COLORS={TOAST_BG={r=0,g=0,b=0,a=.85},TOAST_BORDER={r=1,g=.85,b=.4,a=.9},
    TITLE_TEXT={r=1,g=1,b=1,a=1},LINK={r=.81,g=.70,b=.51,a=1},LINK_HOVER={r=.96,g=.84,b=.60,a=1},
    PLACEHOLDER_TEXT={r=.55,g=.55,b=.55,a=1}}
local function dropLastCharacter(text, usesUtf8Bytes)
    local index = string.len(text)
    if index <= 0 then
        return ""
    end
    if usesUtf8Bytes then
        while index > 1 do
            local byte = string.byte(text, index)
            if byte < 128 or byte >= 192 then
                break
            end
            index = index - 1
        end
    else
        local lastUnit = string.byte(text, index)
        local previousUnit = index > 1 and string.byte(text, index - 1) or nil
        if lastUnit and previousUnit
            and lastUnit >= 56320 and lastUnit <= 57343
            and previousUnit >= 55296 and previousUnit <= 56319 then
            index = index - 1
        end
    end
    return string.sub(text, 1, index - 1)
end

local function truncateToWidth(text, font, maxWidth)
    if maxWidth <= 0 then
        return ""
    end
    local textManager = getTextManager()
    if textManager:MeasureStringX(font, text) <= maxWidth then
        return text
    end
    -- 從尾端砍：前面的字（網域、標題開頭）才是玩家最該看清的部分。
    local usesUtf8Bytes = Core.utf16Length(text) ~= string.len(text)
    local result = text
    while result ~= ""
        and textManager:MeasureStringX(font, result .. "...") > maxWidth do
        result = dropLastCharacter(result, usesUtf8Bytes)
    end
    return result .. "..."
end


local function richTextColorPush(color)
    -- 前後補空白：這個字串會取代 Parser.LINK_PREFIX，若不補會把 tag 黏回前面的文字，
    -- 導致該段文字被 ISRichTextPanel tokenizer 當成 command 丟棄（:468-486）。
    return " <PUSHRGB:" .. tostring(color.r) .. ","
        .. tostring(color.g) .. "," .. tostring(color.b) .. "> "
end

local function replaceAllLiteral(text, needle, replacement)
    local result = {}
    local position = 1
    while true do
        local first, last = string.find(text, needle, position, true)
        if not first then
            result[#result + 1] = string.sub(text, position)
            break
        end
        result[#result + 1] = string.sub(text, position, first - 1)
        result[#result + 1] = replacement
        position = last + 1
    end
    return table.concat(result)
end

local MNC_NativeRichText = ISRichTextPanel:derive("MNC_NativeRichText")

function MNC_NativeRichText:paginate()
    -- 連結的 chunk 索引範圍由 processCommand 在這一輪 paginate 內填入，每輪重來
    self.linkChunkStart = {}
    self.linkChunkStop = {}
    local ok, pageError = pcall(function()
        Pagination.paginate(self)
    end)
    if not ok then
        self.textDirty = false
        self.lines = {}
        self.lineX = {}
        self.lineY = {}
        self.images = {}
        self.videos = {}
        if self.owner then
            self.owner:onRichTextFailure(pageError)
        end
        return false, pageError
    end

    -- 公告以 command 收尾時，最後一行不會進捲動範圍，這裡補回去。
    -- 引擎的 paginate 結束時只在「最後一個 chunk 有字」時才把末行的行高（含 lineImageHeight）
    -- 累進 y（ISRichTextPanel.lua:550-556 的 `elseif self.lines[lines] and self.lines[lines] ~= ''`），
    -- 接著 setScrollHeight(marginTop + y + marginBottom)（:566）。最後一個 token 是 command 時，
    -- 它開的新 chunk 是空的，末行整行被丟掉：
    --   `![圖](路徑)` 單獨成行收尾——圖比內容區高時完全捲不動，圖下面的公告等於看不到；
    --   粗體／斜體／行內程式碼／連結收尾（最後是 <POPRGB>）——末行文字不在範圍內，而 marginBottom
    --   是 0（createChildren 的 setMargins），捲到底整行看不到（2026-10-09 Workshop 回報）。
    -- 修法不動引擎：paginate 已經把每段文字與每張圖的落點記在 lineY／imageY（render 用同一組
    -- 座標畫），拿它們算出真正的內容底部，比引擎算的高就補上。只加不減：引擎算對時維持原樣。
    self:extendScrollHeightToContent()

    if self.owner then
        self.owner:rebuildLinkHitRegions()
        self.owner:rebuildUnderlines()
        -- 搜尋命中的座標同樣是排版的產物：每次 paginate（換公告、換寬度、onResize）都重算
        self.owner:rebuildSearchHits()
    end
    return true, nil
end

-- 內容底部 = max(最後一段文字的底, 每張圖的底) + 上下 margin。imageY 可能是負的
-- （:172 的 y+(lineHeight-lineImageHeight)/2 在圖比行高時為負），加上 imageH 之後仍是
-- 該圖底部的相對位置，所以直接取最大值即可。
function MNC_NativeRichText:extendScrollHeightToContent()
    local bottom = 0
    -- 最後一段文字的行高要用它當下的字型：換字型的 command 只把字型記在它開的那個 chunk
    -- （processCommand :36、:45、:55、:143），render 往後沿用（:603、:623-625），所以往回找最近的一筆。
    local last = #self.lines
    while last > 0 and self.lines[last] == "" do
        last = last - 1
    end
    if last > 0 then
        local fontIndex = last
        while fontIndex > 0 and self.fonts[fontIndex] == nil do
            fontIndex = fontIndex - 1
        end
        local font = self.fonts[fontIndex] or self.defaultFont
        bottom = self.lineY[last] + getTextManager():getFontFromEnum(font):getLineHeight()
    end

    local images = self.images or {}
    local index
    for index = 1, #images do
        local imageY = self.imageY and self.imageY[index] or nil
        local imageH = self.imageH and self.imageH[index] or nil
        if type(imageY) == "number" and type(imageH) == "number" and imageY + imageH > bottom then
            bottom = imageY + imageH
        end
    end
    if bottom <= 0 then
        return
    end

    local needed = self.marginTop + bottom + self.marginBottom
    -- getScrollHeight 走 javaObject，測試 harness 沒有那層時回 0；取 max 後照樣安全。
    local ok, current = pcall(function()
        return self:getScrollHeight()
    end)
    if ok and type(current) == "number" and current >= needed then
        return
    end
    pcall(function()
        self:setScrollHeight(needed)
    end)
end

function MNC_NativeRichText:render()
    if self.textDirty then
        local paginated = self:paginate()
        if not paginated then
            return
        end
    end

    local hovered = nil
    if self.owner then
        hovered = self.owner:getHoveredLink()
    end

    local previousColors = {}
    if hovered and self.rgb then
        local index
        for index = 1, #hovered.indices do
            local lineIndex = hovered.indices[index]
            previousColors[#previousColors + 1] = {
                index = lineIndex,
                color = self.rgb[lineIndex],
            }
            self.rgb[lineIndex] = COLORS.LINK_HOVER
        end
    end

    -- 搜尋命中底色畫在字的下面：引擎接著才畫文字（ISRichTextPanel.lua:603-677）。
    if self.owner then
        self.owner:drawSearchHits()
    end

    local ok, renderError = pcall(function()
        ISRichTextPanel.render(self)
    end)

    local restoreIndex
    for restoreIndex = 1, #previousColors do
        local previous = previousColors[restoreIndex]
        self.rgb[previous.index] = previous.color
    end

    if not ok then
        pcall(function()
            self:clearStencilRect()
        end)
        if self.owner then
            self.owner:onRichTextFailure(renderError)
        end
        return
    end

    if self.owner then self.owner:drawUnderlines() end

    if hovered then
        local scrollY = self:getYScroll()
        local index
        for index = 1, #hovered.segments do
            local segment = hovered.segments[index]
            if segment.y2 + scrollY >= 0 and segment.y1 + scrollY <= self.height then
                self:drawRect(segment.x1, segment.y2 - 1,
                    math.max(1, segment.x2 - segment.x1), 1,
                    COLORS.LINK_HOVER.a,
                    COLORS.LINK_HOVER.r, COLORS.LINK_HOVER.g, COLORS.LINK_HOVER.b)
            end
        end
    end
end

-- 新 chunk 要接在前一段文字最後一個字元的 xadvance 之後，排法才和同一段連續文字一樣。
-- 引擎在文字 token 之後把筆位設成 lineX + MeasureStringX(整段)（ISRichTextPanel.lua:501、:530），
-- 下一個 command 開的新 chunk 就從這裡起算（:495）。但 MeasureStringX 走 AngelCodeFont.getWidth，
-- 最後一個字元只算字形寬 width、不算 xadvance（TextManager.java:322、AngelCodeFont.java:300-301），
-- 所以每個樣式邊界都少一截：MDParser 補在邊界的 NBSP 只剩字形寬（一般字型 2px、Dyslexic 3px，
-- xadvance 卻是 3–8／10–27），粗體／斜體／連結前面的空白只剩一般空白的一半左右，`**甲** **乙**` 幾乎黏在一起
-- （2026-10-09 Workshop 回報）。
-- 回傳要補的寬度：最後一個字元後面接上 NBSP 再量，它就不是最後一個字元、量到的是 xadvance
-- （各字型都沒有含 NBSP 的 kerning）。
local function trailingAdvanceGap(font, text)
    local last = string.sub(text, string.len(text))
    local textManager = getTextManager()
    return textManager:MeasureStringX(font, last .. Parser.NBSP)
        - textManager:MeasureStringX(font, Parser.NBSP)
        - textManager:MeasureStringX(font, last)
end

-- 伺服器同步來的圖以 <IMAGE:NBCACHE_<hash>> 進 RichText，真正的絕對路徑在這裡才換回去。
-- 原因：paginate 以空白切 token（ISRichTextPanel.lua:459），玩家家目錄含空白時
-- 直接把絕對路徑寫進標記會被切斷；到了 processCommand 這層已經不再經過 tokenizer，換路徑才安全。
function MNC_NativeRichText:processCommand(command, x, y, lineImageHeight, lineHeight)
    -- 前一個 chunk 是剛排完的文字時，先把筆位補到它最後一個字元的 xadvance（見 trailingAdvanceGap）。
    -- 前一個 chunk 是空的（連續兩個 command）就不動：前一個 command 已經補過，或自己改過筆位。
    -- 字型用 self.font：會換字型的是這個 command 本身，原生實作還沒跑。
    local previous = self.lines[self.currentLine - 1]
    if previous and previous ~= "" then
        x = x + trailingAdvanceGap(self.font, previous)
    end

    -- 連結標記 <NBLINK:n>／<NBLINKEND:n>（MDParser 的 link 分支產生）：引擎剛為這個
    -- command 開了新 chunk、self.currentLine 就是它的索引（ISRichTextPanel.lua:469-486）。
    -- 連結文字落在 (start, stop) 開區間內的非空 chunk——自動折行會拆成多個 chunk，
    -- 每一個都在區間內。原生實作對這兩個 tag 沒有任何分支，不必再往下呼叫。
    local openIndex = string.match(command, "^NBLINK:(%d+)$")
    if openIndex then
        self.linkChunkStart[tonumber(openIndex)] = self.currentLine
        return x, y, lineImageHeight
    end
    local closeIndex = string.match(command, "^NBLINKEND:(%d+)$")
    if closeIndex then
        self.linkChunkStop[tonumber(closeIndex)] = self.currentLine
        return x, y, lineImageHeight
    end

    -- rest 是預檢算好的 ",寬,高"（縮放用），原樣保留交給原生實作。
    -- 兩種標記都要接，但**主要路徑是 IMAGE**：markdown 的 `![]()` 由 preflightImages 換成
    -- <IMAGE:>（靠左的行內元素，不用會強制水平置中的 IMAGECENTRE——見 MDParser 的 NBIMG 註解）；
    -- IMAGECENTRE 則是服主自己在公告裡手寫的原生標記。這兩條路在引擎裡是不同分支、
    -- imageY 與高度的算法都不一樣（ISRichTextPanel.lua:155-175 vs :320-336），
    -- 所以改動圖片相關行為時**兩條都要各自驗過**，不能拿其中一條的結果當另一條的保證。
    -- 引擎是用子字串比對，而 "IMAGECENTRE:" 不含 "IMAGE:"（中間隔了 C），兩者不會互相誤判。
    local kind, hash, rest = string.match(command,
        "^(IMAGECENTRE:)" .. ImageCache.TOKEN_PREFIX .. "([0-9a-f]+)(.*)$")
    if not kind then
        kind, hash, rest = string.match(command,
            "^(IMAGE:)" .. ImageCache.TOKEN_PREFIX .. "([0-9a-f]+)(.*)$")
    end
    if hash then
        local path = ImageCache.pathForHash(hash)
        if not path then
            -- 預檢通過後才會產生這個 token，理論上到不了；真的到了就當作沒有這張圖，不畫也不崩。
            return x, y, lineImageHeight
        end
        command = kind .. path .. rest
    end

    -- 原生 <IMAGE:> 把圖片垂直置中對齊「一行文字」：
    --   imageY = y + (lineHeight - lineImageHeight) / 2        （ISRichTextPanel.lua:172）
    -- lineHeight 是呼叫前算好的字型行高（約 20px），lineImageHeight 卻是圖片高度（可達數百 px），
    -- 於是算出大負數，圖片被畫到自己那一行的上方、直接蓋住前面的文字。
    -- 改用 <IMAGECENTRE:> 可以繞開，但它會強制水平置中，而 markdown 的 ![]() 是靠左的。
    -- 所以維持 <IMAGE:>（水平位置本來就對），只在原生實作跑完後把 Y 拉回該行頂端。
    -- 垂直空間不必自己算：原生實作已把 lineImageHeight 設成圖高，paginate 對下一個 token
    -- 取 lineHeight = max(字型行高, lineImageHeight)，接著的 <LINE> 就會推進整個圖高。
    -- 用回傳的 nextY 而不是入參 y：原生實作在 `x + w >= width - (marginLeft+marginRight)` 時會
    -- 先 `x = 0; y = y + lineHeight` 換行才寫 imageY（ISRichTextPanel.lua:161-164），而且
    -- 之後就是 `return x, y, lineImageHeight`（:353）。拿舊的 y 覆寫等於把換行後那張圖拉回上一行，
    -- 一列排兩張縮圖時會直接疊在一起。沒換行時 nextY == y，行為與原本一致。
    local isImageCommand = string.find(command, "IMAGE:", 1, true) == 1
    local beforeCount = self.imageCount
    local nextX, nextY, nextLineImageHeight =
        ISRichTextPanel.processCommand(self, command, x, y, lineImageHeight, lineHeight)
    if isImageCommand and self.imageCount > beforeCount then
        self.imageY[self.imageCount - 1] = nextY
        -- 換了行（原生實作只在 x + w 超出可用寬度時動 y，ISRichTextPanel.lua:162-165）：
        -- 新的一行目前只有這一張圖，但原生實作沒有在換行時重設 lineImageHeight——
        -- 它只在「比現值大」時抬高（:167-169），所以上一行那張 200px 圖的高度會被這一行的
        -- 50px 圖繼承下去。paginate 對下一個 token 取 lineHeight = max(字型行高, lineImageHeight)
        -- （:482-484），接著的 <LINE> 就多推進 150px，下一行憑空多出一大段空白。
        -- 這是原版既有行為（paginate 自己的文字換行路徑倒是有重設，:510），只是原版幾乎踩不到；
        -- 「一列排兩張縮圖」正是尺寸語法帶來的新版型，所以在這裡一併修掉。
        if nextY ~= y then
            nextLineImageHeight = self.imageH[self.imageCount - 1] or nextLineImageHeight
        end
    end
    return nextX, nextY, nextLineImageHeight
end

function MNC_NativeRichText:onMouseDown(x, y)
    return true
end

function MNC_NativeRichText:onMouseUp(x, y)
    if self.owner then
        return self.owner:onRichTextMouseUp(x, y)
    end
    return false
end

function MNC_NativeRichText:new(x, y, width, height, owner)
    local o = ISRichTextPanel.new(self, x, y, width, height)
    o.owner = owner
    return o
end

function MNC_RichDocument:imageFitSize(texture, requestedWidth, requestedHeight)
    local ok, width, height = pcall(function()
        return texture:getWidth(), texture:getHeight()
    end)
    if not ok then
        return nil
    end

    -- 再扣 12px：原生實作在 x + w >= 可用寬度時會先換行，且每張圖左右各補 IMAGE_PAD(5)，
    -- 剛好等寬會多換一行並貼齊邊界。
    local maximum = (self.richText.width or 0)
        - (self.richText.marginLeft or 0) - (self.richText.marginRight or 0) - 12
    -- 高度上限取內容高度的 3 倍：比面板高一點還能捲著看，但一張圖不該吃掉整個捲動區。
    local maximumHeight = math.max(64, math.floor((self.options.viewportHeight or self.richText.height or 0) * 3))
    return Core.fitImageSize(width, height, requestedWidth, requestedHeight,
        maximum, maximumHeight)
end

function MNC_RichDocument:preflightImages(parsed)
    local rendered = replaceAllLiteral(
        parsed.richText,
        Parser.LINK_PREFIX,
        richTextColorPush(COLORS.LINK)
    )
    local placeholderPrefix = richTextColorPush(COLORS.PLACEHOLDER_TEXT)

    local function imagePlaceholder(alt)
        local text
        if type(alt) == "string" and alt ~= "" then
            text = "[" .. alt .. "]"
        else
            text = MNC_Core.text("Image")
        end
        return placeholderPrefix .. Core.escapeRichText(text) .. Parser.LINK_SUFFIX
    end

    -- 第一圈：把 MDParser 放的唯一佔位 token（<NBIMG:n>）換成真正的 <IMAGE:...> 或占位文字。
    -- token 唯一，所以不會與服主手寫的同路徑 tag 混淆；游標只是為了讓整輪維持線性。
    local searchAt = 1
    local index
    for index = 1, #parsed.images do
        local image = parsed.images[index]
        -- `images/<檔名>` 走伺服器同步的本機快取；其他路徑（media/... 的 MOD 貼圖）行為完全不變。
        local cacheHash = ImageCache.hashForPath(image.path,self.options.imageScope)
        local replacement = nil
        if cacheHash then
            -- 先確認貼圖真的載得起來：<IMAGE:> 遇 nil texture 會直接拋錯
            -- （ISRichTextPanel.lua:157-160）。快取檔尚未寫完時 resolved 為 nil，
            -- 不會走到這裡，也就不會把檔名寫進 Texture 的 nullTextures 永久黑名單。
            local resolved = ImageCache.pathForHash(cacheHash)
            if resolved then
                local textureOk, texture = pcall(function()
                    return getTexture(resolved)
                end)
                if textureOk and texture ~= nil then
                    local width, height = self:imageFitSize(texture, image.width, image.height)
                    replacement = Core.imageTag("<IMAGE:",
                        ImageCache.TOKEN_PREFIX .. cacheHash, width, height)
                end
            end
        elseif string.find(image.path, ",", 1, true) == nil then
            -- 檔名含逗號的貼圖沒辦法寫成原生 tag：引擎只要在 command 內看到逗號就把它當成
            -- 「路徑,寬,高」去拆（ISRichTextPanel.lua:149-154），高度那段是 nil 就整份公告死掉。
            -- 第二圈本來就會把這種 tag 換成占位，但那時已經對不回 alt 了；在這裡擋下才留得住
            -- 替代文字，服主看得出是哪一張圖。
            local textureOk, texture = pcall(function()
                return getTexture(image.path)
            end)
            if textureOk and texture ~= nil then
                -- 圖包 MOD 的貼圖也走同一份夾限：沒寫尺寸的圖以前是原樣交給引擎，
                -- 一張 4000x3000 會直接畫爆版面。塞得下的圖 fitImageSize 回 nil ->
                -- 產出仍是不帶逗號的 <IMAGE:路徑>，既有公告一個位元組都不會變。
                -- 顏色護欄不在這裡加：第二圈本來就會重建**每一個**存活的圖片 tag
                -- （含服主手寫的），在那個唯一的收口處包一次就好，否則會包兩層。
                local width, height = self:imageFitSize(texture, image.width, image.height)
                replacement = Core.imageTag("<IMAGE:", image.path, width, height)
            end
        end

        if replacement == nil then
            replacement = imagePlaceholder(image.alt)
        end
        rendered, searchAt = Core.replaceNextLiteral(rendered, searchAt, image.tag, replacement)
    end

    -- 第二圈：所有存活下來的原生圖片 tag（含服主直接手寫在公告裡的）都得重建一次。
    -- 只驗路徑是不夠的——手寫 <IMAGE:path,100000,100000> 的尺寸會被引擎原樣採用
    -- （:149-154 取 vs[2]/vs[3]，:173-174 直接寫進 imageW/imageH），完全繞過夾限；
    -- 而 <IMAGE:path,600>（只給一個逗號參數）會讓引擎對 nil 呼叫 string.trim 而拋錯，
    -- 由 paginate 的 pcall 接住 -> 整份公告變成錯誤占位。形狀不合法一律換成占位，
    -- 讓服主看得出是哪一張圖壞掉。
    local searchPosition = 1
    while true do
        local imageStart = string.find(rendered, "<IMAGE:", searchPosition, true)
        local centredStart = string.find(rendered, "<IMAGECENTRE:", searchPosition, true)
        local tagStart = imageStart
        local tagPrefix = "<IMAGE:"
        if centredStart and (not tagStart or centredStart < tagStart) then
            tagStart = centredStart
            tagPrefix = "<IMAGECENTRE:"
        end
        if not tagStart then
            break
        end

        local pathOffset = string.len(tagPrefix)
        local tagEnd = string.find(rendered, ">", tagStart + pathOffset, true)
        if not tagEnd then
            break
        end
        local path, requestedWidth, requestedHeight, shapeOk = Core.parseImageTagArguments(
            string.sub(rendered, tagStart + pathOffset, tagEnd - 1))

        local replacement = nil
        if not shapeOk or path == "" then
            replacement = imagePlaceholder(nil)
        else
            -- 第一圈放進去的快取替身 token 不是真的貼圖路徑，要換回實際檔案才驗得動
            -- （直接 getTexture(token) 會把它寫進 Texture 的 nullTextures 永久黑名單）。
            local texturePath = path
            local synchronizedHash = ImageCache.hashForPath(path,self.options.imageScope)
            if synchronizedHash then
                path = ImageCache.TOKEN_PREFIX .. synchronizedHash
                texturePath = ImageCache.pathForHash(synchronizedHash)
            end
            local prefixLength = string.len(ImageCache.TOKEN_PREFIX)
            if string.sub(path, 1, prefixLength) == ImageCache.TOKEN_PREFIX then
                texturePath = ImageCache.pathForHash(string.sub(path, prefixLength + 1))
            end
            local texture = nil
            if texturePath then
                local textureOk, loaded = pcall(function()
                    return getTexture(texturePath)
                end)
                if textureOk then
                    texture = loaded
                end
            end

            if texture == nil then
                replacement = imagePlaceholder(nil)
            else
                -- 無條件重建（不只在有尺寸參數時）：不帶尺寸的 <IMAGE:路徑> 以前是原樣放行的，
                -- 引擎就會按貼圖原始像素畫。夾限是冪等的——第一圈已經夾好的 tag 再走一次會得到
                -- 同一個字串，塞得下的圖兩次都拿到 nil，產出仍是不帶逗號的 <IMAGE:路徑>。
                local width, height =
                    self:imageFitSize(texture, requestedWidth, requestedHeight)
                -- 路徑含指令觸發字樣時包上顏色護欄（NBCore.IMAGE_GUARD_PREFIX 的註解有引擎出處）。
                -- 這裡是所有圖片 tag 的唯一收口：第一圈放進來的、服主手寫的，都會經過這一趟，
                -- 且每個 tag 只會被走訪一次（searchPosition 跳過整段替換內容），不會疊層。
                -- 判危險字樣要看 texturePath 而不是 path：同步圖的 path 是 NBCACHE_<hash>
                -- 替身（恆為乾淨十六進位），引擎真正看到的是換回去之後的絕對路徑。
                replacement = Core.imageTagGuarded(tagPrefix, path, width, height, texturePath)
            end
        end

        if replacement == nil then
            searchPosition = tagEnd + 1
        else
            rendered = string.sub(rendered, 1, tagStart - 1)
                .. replacement
                .. string.sub(rendered, tagEnd + 1)
            searchPosition = tagStart + string.len(replacement)
        end
    end
    return rendered
end

function MNC_RichDocument:collectChunkBoxes()
    local richText = self.richText
    local parts = {}
    local rowWidth = {}
    local font = richText.defaultFont
    local orientation = "left"
    local index
    for index = 1, #(richText.lines or {}) do
        if richText.fonts and richText.fonts[index] then
            font = richText.fonts[index]
        end
        if richText.orient and richText.orient[index] then
            orientation = richText.orient[index]
        end

        local text = richText.lines[index] or ""
        if text ~= "" then
            local y = richText.lineY[index] or 0
            local width = getTextManager():MeasureStringX(font, text)
            rowWidth[y] = (rowWidth[y] or 0) + width
            parts[#parts + 1] = {
                index = index,
                y = y,
                width = width,
                lineX = richText.lineX[index] or 0,
                height = getTextManager():getFontHeight(font),
                orientation = orientation,
                font = font,
            }
        end
    end

    local boxes = {}
    local partIndex
    for partIndex = 1, #parts do
        local part = parts[partIndex]
        local x1
        if part.orientation == "centre" then
            x1 = richText.marginLeft + part.lineX
                + (richText.width - richText.marginLeft - richText.marginRight - rowWidth[part.y]) / 2
        elseif part.orientation == "right" then
            x1 = richText.marginLeft + part.lineX - part.width
        else
            x1 = richText.marginLeft + part.lineX
        end
        boxes[part.index] = {
            x1 = x1,
            x2 = x1 + part.width,
            y1 = part.y + richText.marginTop,
            y2 = part.y + richText.marginTop + part.height,
            font = part.font,
        }
    end
    return boxes
end

-- 連結 n 的 chunk 範圍由 NBLinkRichTextPanel:processCommand 在 paginate 時記下
-- （<NBLINK:n> 與 <NBLINKEND:n> 各自佔的空 chunk 索引），連結文字就是開區間內的非空 chunk。
-- 不再靠可見文字比對：連結現在是行內元素，同一視覺行上會有其他文字。
function MNC_RichDocument:rebuildLinkHitRegions()
    self.linkHitRegions = {}
    if not self.currentParsed then
        return
    end

    local richText = self.richText
    local boxes = self:collectChunkBoxes()
    local linkIndex
    for linkIndex = 1, #self.currentParsed.links do
        local first = richText.linkChunkStart[linkIndex]
        local last = richText.linkChunkStop[linkIndex]
        if first and last then
            local region = {
                url = self.currentParsed.links[linkIndex].url,
                segments = {},
                indices = {},
            }
            local index
            for index = first + 1, last - 1 do
                if boxes[index] then
                    region.segments[#region.segments + 1] = boxes[index]
                    region.indices[#region.indices + 1] = index
                end
            end
            self.linkHitRegions[#self.linkHitRegions + 1] = region
        end
    end
end

-- x, y 必須是**內容座標**（paginate 座標系，不含捲動）。兩個呼叫端給的都已經是：
--   getMouseX/getMouseY = 螢幕座標 - absXY - javaObject 的 scroll（ISUIElement.lua:339-350）
--   onMouseUp 的參數    = 引擎派發時已 `y - this.yScroll`（UIElement.java:1311-1321）
-- segment.x/y 是 paginate 產物（內容座標），所以直接比對即可。
-- 【踩過】這裡曾再加一次 getYScroll() 補償——沒捲動時 scrollY=0 等價所以看不出來，
-- 捲動後判定區整體上移 |scrollY|，症狀是「滑鼠要移到連結上方才觸發 hover」時好時壞。
function MNC_RichDocument:findLinkAt(x, y)
    local linkIndex
    for linkIndex = 1, #(self.linkHitRegions or {}) do
        local region = self.linkHitRegions[linkIndex]
        local segmentIndex
        for segmentIndex = 1, #region.segments do
            local segment = region.segments[segmentIndex]
            if x >= segment.x1 and x <= segment.x2
                and y >= segment.y1 and y <= segment.y2 then
                return region
            end
        end
    end
    return nil
end

function MNC_RichDocument:getHoveredLink()
    if self.contentState ~= "ready" or not self.richText:getIsVisible() or not self.richText:isMouseOver() then
        return nil
    end
    return self:findLinkAt(self.richText:getMouseX(), self.richText:getMouseY())
end


-- Adapters below host the original parser and renderer inside either existing page.
function Document:new(parent,x,y,width,height,options)
    local o=setmetatable({parent=parent,options=options or {},contentState="empty",linkHitRegions={}},self)
    local p=MNC_NativeRichText:new(x,y,width,height,o)
    o.richText=p
    p:initialise();p:instantiate()
    p.background=false;p.border=false;p.autosetheight=false;p.clip=true;p.doRepaintStencil=true
    local inset=o.options.inset
    if inset==nil then inset=23 end
    p:setMargins(inset,o.options.topMargin or 10,inset,0)
    p:setWantMouseEvents(true)
    p.onMouseWheel=function(_,delta)
        if parent.onMouseWheel then return parent:onMouseWheel(delta) end
        return false
    end
    parent:addChild(p)
    return o
end
function Document:onRichTextFailure(err)
    self.contentState="error";self.contentError=tostring(err or "")
    self.linkHitRegions={};self.richText:setVisible(false)
    print("[MewrenNotice] Rich text failed: "..self.contentError)
    if self.options.feedback then self.options.feedback(MNC_Core.text("RenderFailed")) end
end
function Document:rebuildSearchHits() end
function Document:drawSearchHits() end
-- Optional, non-interactive emphasis for generated event times. Measure the
-- actual native chunks after pagination; never change the text or its spacing.
function Document:rebuildUnderlines()
    self.underlineSegments={}
    local targets=self.options.underlines or {}
    if #targets==0 then return end
    local p=self.richText
    local boxes=self:collectChunkBoxes()
    local characters,positions={},{}
    local color={r=1,g=1,b=1}
    for index,text in ipairs(p.lines or {}) do
        color=p.rgb[index] or color
        if boxes[index] then
            for at=1,#text do
                local character=text:sub(at,at)
                if not character:match("%s") then
                    characters[#characters+1]=character
                    positions[#positions+1]={chunk=index,at=at,color=color}
                end
            end
        end
    end
    local visible=table.concat(characters)
    local seen={}
    for _,target in ipairs(targets) do
        target=target:gsub("%s","")
        if target~="" and not seen[target] then
            seen[target]=true
            local searchAt=1
            while true do
                local first,last=visible:find(target,searchAt,true)
                if not first then break end
                local at=first
                while at<=last do
                    local start=positions[at]
                    local finish=at
                    while finish<last and positions[finish+1].chunk==start.chunk do finish=finish+1 end
                    local stop=positions[finish]
                    local box=boxes[start.chunk]
                    local text=p.lines[start.chunk]
                    local manager=getTextManager()
                    local prefix=manager:MeasureStringX(box.font,text:sub(1,start.at-1))
                    local width=manager:MeasureStringX(box.font,text:sub(1,stop.at))-prefix
                    self.underlineSegments[#self.underlineSegments+1]={x=box.x1+prefix,
                        y=box.y2-1,width=width,color=start.color,
                        text=text:sub(start.at,stop.at)}
                    at=finish+1
                end
                searchAt=last+1
            end
        end
    end
end
function Document:drawUnderlines()
    local p=self.richText
    local scrollY=p:getYScroll()
    local scrollX=p:getXScroll()
    for _,segment in ipairs(self.underlineSegments or {}) do
        local y=segment.y+scrollY
        local left=math.max(0,segment.x+scrollX)
        local right=math.min(p.width,segment.x+scrollX+segment.width)
        if y>=0 and y<p.height and right>left then
            local c=segment.color
            -- ISUIElement.drawRect already adds the element's scroll offset.
            -- Clip in viewport coordinates, then pass content coordinates once.
            p:drawRect(left-scrollX,segment.y,right-left,math.min(1,p.height-y),1,c.r,c.g,c.b)
        end
    end
end
function Document:setText(text)
    self.text=tostring(text or "")
    local ok,err=pcall(function()
        self.currentParsed=Parser.parse(self.text)
        self.richText.text=self:preflightImages(self.currentParsed)
        self.richText.textDirty=true;self.contentState="ready"
        self.richText:setVisible(true)
        local paginated,pageError=self.richText:paginate()
        if not paginated then error(pageError) end
        self.height=math.max(1,self.richText:getScrollHeight())
    end)
    if not ok then self:onRichTextFailure(err);self.height=24 end
    self.imageVersion=ImageCache.version()
    return self.height
end
function Document:onRichTextMouseUp(x,y)
    local region=self:findLinkAt(x,y)
    if not region then return false end
    if self.options.activate and self.options.activate(region.url) then return true end
    local url=region.url
    local valid=type(url)=="string" and #url<=2048
        and url:match("^https?://[%w%-%.]+[%w%-%./%?&=#%%~%+:@_,;!%$%*'%(%)%[%]{}|]*$")~=nil
    local copied=valid and Clipboard and pcall(function()Clipboard.setClipboard(url)end)
    if self.options.feedback then
        local K=MNC_Core
        self.options.feedback(K.text(copied and "LinkCopied" or "LinkUnavailable")
            ..(copied and (" "..(url:match("^https?://([^/]+)") or "")) or ""))
    end
    return true
end
function Document:place(y,height,scroll)
    self.richText:setY(y);self.richText:setHeight(math.max(1,height))
    self.richText:setYScroll(scroll or 0)
    self.richText:setVisible(height>0 and self.contentState=="ready")
end
function Document:dispose()
    self.parent:removeChild(self.richText)
end
function Document:renderLinkTooltip(target)
    if self.isCollapsed then
        -- Skin.fill/border 沒有 isCollapsed 守衛（drawRect／drawText 有，
        -- ISUIElement.lua:1191-1197,:1295-1296），摺疊時要自己跳過
        return
    end
    local region = self:getHoveredLink()
    local self = target
    if not region then
        return
    end

    local textManager = getTextManager()
    local font = UIFont.Small
    local maxWidth = self.width - LINK_TOOLTIP_PAD * 2 - 8
    -- 截斷結果快取：量測是 render 內的呼叫，同一個網址不重算（per-frame 不配置新 table）
    local cache = self.linkTooltipCache
    if not cache or cache.url ~= region.url or cache.maxWidth ~= maxWidth then
        local text = truncateToWidth(region.url, font, maxWidth)
        cache = {
            url = region.url,
            maxWidth = maxWidth,
            text = text,
            width = textManager:MeasureStringX(font, text),
        }
        self.linkTooltipCache = cache
    end

    local boxWidth = cache.width + LINK_TOOLTIP_PAD * 2
    local boxHeight = textManager:getFontHeight(font) + LINK_TOOLTIP_PAD
    local x = self:getMouseX() + 12
    local y = self:getMouseY() + 18
    if x + boxWidth > self.width - 4 then
        x = self.width - 4 - boxWidth
    end
    if x < 4 then
        x = 4
    end
    if y + boxHeight > self.height - 4 then
        y = self:getMouseY() - boxHeight - 6 -- 下方不夠就翻到游標上方
    end
    x = math.floor(x)
    y = math.floor(y)

    Skin.fill(self, x, y, boxWidth, boxHeight, COLORS.TOAST_BG)
    Skin.border(self, x, y, boxWidth, boxHeight, COLORS.TOAST_BORDER)
    local textColor = COLORS.TITLE_TEXT
    self:drawText(cache.text, x + LINK_TOOLTIP_PAD, y + math.floor(LINK_TOOLTIP_PAD / 2),
        textColor.r, textColor.g, textColor.b, textColor.a, font)
end


Document.Parser=Parser
Document.Core=Core
Document.Native=MNC_NativeRichText
return Document
