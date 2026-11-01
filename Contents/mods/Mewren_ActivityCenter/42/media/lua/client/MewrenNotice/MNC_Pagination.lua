-- The native ISRichTextPanel paginator, with one overflow adapter.
-- Rendering, markup commands, styles, images and link indices keep the old path.
local K=require "MewrenNotice/MNC_Core"
local P={}
local function codePoint(text,at)
    local first=string.byte(text,at)
    if not K.UTF8 then
        local second=string.byte(text,at+1)
        if first>=55296 and first<=56319 and second and second>=56320 and second<=57343 then
            return (first-55296)*1024+second-56320+65536
        end
        return first
    end
    local last=K.charEnd(text,at)
    local count=last-at+1
    if count==1 then return first end
    local value=first-(count==2 and 192 or count==3 and 224 or 240)
    for index=at+1,last do value=value*64+(string.byte(text,index)-128) end
    return value
end
local function canSplit(panel,text,maxWidth)
    if getTextManager():MeasureStringX(panel.font,text)>math.max(1,maxWidth-panel.indent) then return true end
    local at=1
    while at<=#text do
        local code=codePoint(text,at)
        if (code>=11904 and code<=42191) or (code>=44032 and code<=55215)
            or (code>=63744 and code<=64255) or code>=65536 then return true end
        at=K.charEnd(text,at)+1
    end
    return false
end
local function wrapOverflow(panel,text,lines,x,y,imageHeight,maxWidth)
    local manager=getTextManager()
    local ends,at={},1
    while at<=#text do
        local last=K.charEnd(text,at);ends[#ends+1]=last;at=last+1
    end
    local first=1
    local function newLine()
        lines=lines+1
        local height=math.max(manager:getFontFromEnum(panel.font):getLineHeight(),imageHeight)
        y=y+height;imageHeight=0;x=panel.indent
        panel.lines[lines]="";panel.lineX[lines]=x;panel.lineY[lines]=y
    end
    while first<=#ends do
        local existing=panel.lines[lines] or ""
        local chunkX=panel.lineX[lines] or x
        if chunkX==0 and existing=="" then chunkX=panel.indent end
        local prefix=existing~="" and (existing.." ") or ""
        local from=first==1 and 1 or ends[first-1]+1
        local low,high,fit=first,#ends,first-1
        while low<=high do
            local middle=math.floor((low+high)/2)
            local width=manager:MeasureStringX(panel.font,prefix..text:sub(from,ends[middle]))
            if chunkX+width<=maxWidth then fit=middle;low=middle+1 else high=middle-1 end
        end
        if fit<first and (existing~="" or chunkX>panel.indent) then
            newLine()
        else
            -- A single glyph wider than the viewport must still make progress.
            fit=math.max(first,fit)
            local value=prefix..text:sub(from,ends[fit])
            panel.lines[lines]=value;panel.lineX[lines]=chunkX;panel.lineY[lines]=y
            x=chunkX+manager:MeasureStringX(panel.font,value)
            first=fit+1
            if first<=#ends then newLine() end
        end
    end
    return lines,x,y,imageHeight
end
function P.paginate(self)
	local lines = 1;
	self.textDirty = false;
	self.imageCount = 1;
	self.font = self.defaultFont;
	self.fonts = {};
	self.images = {}
	self.imageX = {}
	self.imageY = {}
	self.rgb = {};
	self.rgbCurrent = { r = 1, g = 1, b = 1 }
	self.rgbStack = {}
	self.orient = {}
	self.indent = 0

	self.imageW = {}
	self.imageH = {}

	self.lineY = {}
	self.lineX = {}
	self.lines = {}

	self.keybinds = {}

    self.videoCount = 1;
	self.videos = {}
	self.videoX = {}
    self.videoY = {}
    self.videoW = {}
    self.videoH = {}

	local bDone = false;
	local leftText = self:replaceKeyNames(self.text) .. ' ';
	local cur = 0;
	local y = 0;
	local x = 0;
	local lineImageHeight = 0;
	leftText = leftText:gsub("\n", " <LINE> ")
	if self.maxLines > 0 then
		local lines = leftText:split("<LINE>")
		for i=1,(#lines - self.maxLines) do
			table.remove(lines,1)
		end
		leftText = ' '
		for k,v in ipairs(lines) do
			leftText = leftText..v.." <LINE> "
		end
	end
	local maxLineWidth = self.maxLineWidth or (self.width - self.marginRight - self.marginLeft)
	-- Always go through at least once.
	while not bDone do
		cur = string.find(leftText, " ", cur+1);
		if cur ~= nil then
			local token = string.sub(leftText, 0, cur);
			if string.find(token, "<") and string.find(token, ">") then -- handle missing ' ' after '>'
				cur = string.find(token, ">") + 1;
				token = string.sub(leftText, 0, cur - 1);
			end
			leftText = string.sub(leftText, cur);
			cur = 1
			if string.find(token, "<") and string.find(token, ">") then
				if not self.lines[lines] then
					self.lines[lines] = ''
					self.lineX[lines] = x
					self.lineY[lines] = y
				end
				lines = lines + 1
				local st = string.find(token, "<");
				local en = string.find(token, ">");
				local escSeq = string.sub(token, st+1, en-1);
				local lineHeight = getTextManager():getFontFromEnum(self.font):getLineHeight();
				if lineHeight < 10 then
					lineHeight = 10;
				end
				if lineHeight < lineImageHeight then
					lineHeight = lineImageHeight;
				end
				self.currentLine = lines;
				x, y, lineImageHeight = self:processCommand(escSeq, x, y, lineImageHeight, lineHeight);
			else
				if token:contains("&lt;") then
					token = token:gsub("&lt;", "<")
				end
				if token:contains("&gt;") then
					token = token:gsub("&gt;", ">")
				end
				local chunkText = self.lines[lines] or ''
				local chunkX = self.lineX[lines] or x
				if chunkText == '' then
					chunkText = string.trim(token)
				elseif string.trim(token) ~= '' then
					chunkText = chunkText..' '..string.trim(token)
				end
				local pixLen = getTextManager():MeasureStringX(self.font, chunkText);
				if chunkX + pixLen > maxLineWidth then
                    -- Native word wrapping is retained for ordinary words.
                    -- CJK and words wider than a full line need character cuts.
                    if canSplit(self,string.trim(token),maxLineWidth) then
                        lines,x,y,lineImageHeight=wrapOverflow(self,string.trim(token),
                            lines,x,y,lineImageHeight,maxLineWidth)
                    else
					if self.lines[lines] and self.lines[lines] ~= '' then
						lines = lines + 1;
					end
					local lineHeight = getTextManager():getFontFromEnum(self.font):getLineHeight();
					if lineHeight < lineImageHeight then
						lineHeight = lineImageHeight;
					end
					lineImageHeight = 0;
					y = y + lineHeight;
					x = 0;
					self.lines[lines] = string.trim(token)
					if self.lines[lines] ~= "" then
						x = self.indent
					end
					self.lineX[lines] = x
					self.lineY[lines] = y
					x = x + getTextManager():MeasureStringX(self.font, self.lines[lines])
                    end
				else
					if not self.lines[lines] then
						self.lines[lines] = ''
						self.lineX[lines] = x
						self.lineY[lines] = y
					end
					self.lines[lines] = chunkText
					if self.lineX[lines] == 0 and self.lines[lines] ~= "" then
						self.lineX[lines] = self.indent
					end
					x = self.lineX[lines] + pixLen
				end
			end
		else
			if string.trim(leftText) ~= '' then
				local str = leftText
				if str:contains("&lt;") then
					str = str:gsub("&lt;", "<")
				end
				if str:contains("&gt;") then
					str = str:gsub("&gt;", ">")
				end
				self.lines[lines] = string.trim(str);
				if x == 0 and self.lines[lines] ~= "" then
					x = self.indent
				end
				self.lineX[lines] = x;
				self.lineY[lines] = y;
				local lineHeight = getTextManager():getFontFromEnum(self.font):getLineHeight();
				y = y + lineHeight
			elseif self.lines[lines] and self.lines[lines] ~= '' then
				local lineHeight = getTextManager():getFontFromEnum(self.font):getLineHeight();
				if lineHeight < lineImageHeight then
					lineHeight = lineImageHeight;
				end
				y = y + lineHeight
			end
			bDone = true;
		end
	end

	if self.autosetheight then
		self:setHeight(self.marginTop + y + self.marginBottom);
	end

	self:setScrollHeight(self.marginTop + y + self.marginBottom);
end

return P
