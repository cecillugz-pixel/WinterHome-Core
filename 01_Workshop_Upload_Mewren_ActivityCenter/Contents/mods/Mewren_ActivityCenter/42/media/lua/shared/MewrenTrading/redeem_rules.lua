-- Pure helpers shared by the admin form and authoritative service.
YeseMarket = YeseMarket or {}
local R = {}
YeseMarket.RedeemRules = R
function R.Integer(v, lo, hi)
    return type(v) == "number" and v == v and v % 1 == 0 and v >= lo and v <= hi
end
function R.CodeKey(s)
    if type(s) ~= "string" or #s > 48 then return nil end
    s = s:upper():gsub("%s+", ""):gsub("%-", "")
    if #s < 5 or #s > 32 or s:find("[^A-Z0-9]") then return nil end
    return s
end
function R.FormattedCode(k)
    -- Lua patterns do not support the {5} regex quantifier.
    return tostring(k):gsub("(.....)", "%1-"):gsub("%-$", "")
end
function R.ParseCST(s)
    if s == nil or s == "" then return 0 end
    if type(s) ~= "string" then return nil end
    local y,m,d,h,n = s:match("^(%d%d%d%d)%-(%d%d)%-(%d%d) (%d%d):(%d%d)$")
    y,m,d,h,n = tonumber(y),tonumber(m),tonumber(d),tonumber(h),tonumber(n)
    if not y or y < 2020 or y > 2099 or m < 1 or m > 12 or h > 23 or n > 59 then return nil end
    local leap = y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)
    local months = {31,leap and 29 or 28,31,30,31,30,31,31,30,31,30,31}
    if d < 1 or d > months[m] then return nil end
    -- Gregorian days since 1970; independent of OS timezone, DST and os.time.
    local days = (y-1970)*365 + math.floor((y-1)/4)-math.floor(1969/4)
        - math.floor((y-1)/100)+math.floor(1969/100)
        + math.floor((y-1)/400)-math.floor(1969/400)
    for i=1,m-1 do days=days+months[i] end
    return (days+d-1)*86400+h*3600+n*60-28800
end
function R.ClockText(t)
    if not t or t <= 0 then return "" end
    -- Inverse civil date calculation; also works in Kahlua without os.date.
    local seconds = math.floor(t)+28800
    local days = math.floor(seconds/86400)
    local daySeconds = seconds-days*86400
    local z = days+719468
    local era = math.floor(z/146097)
    local doe = z-era*146097
    local yoe = math.floor((doe-math.floor(doe/1460)+math.floor(doe/36524)-math.floor(doe/146096))/365)
    local y = yoe+era*400
    local doy = doe-(365*yoe+math.floor(yoe/4)-math.floor(yoe/100))
    local mp = math.floor((5*doy+2)/153)
    local d = doy-math.floor((153*mp+2)/5)+1
    local m = mp+(mp<10 and 3 or -9)
    if m <= 2 then y=y+1 end
    return string.format("%04d-%02d-%02d %02d:%02d",y,m,d,math.floor(daySeconds/3600),math.floor(daySeconds%3600/60))
end
return R
