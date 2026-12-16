-- 冬日之家主线：车辆认领成功动作适配器（仅服务端）。
-- 不扫描现有所有权、不追踪车券对应车辆；只在 VCM.claimVehicle 校验并存档成功后触发。
-- 延迟绑定：车辆模组可能在主线模组之后加载，生命周期钩子中按需幂等安装。
local M={}
local unpackArgs=unpack or table.unpack
local function pack(...) return {n=select("#",...),...} end
local wrapped
function M.install(onConfirmed)
    if type(onConfirmed)~="function" or type(VCM)~="table" or type(VCM.claimVehicle)~="function" then return false end
    if VCM.claimVehicle==wrapped then return true end
    local upstream=VCM.claimVehicle
    local function adapter(player,...)
        local results=pack(upstream(player,...))
        if results[1]==true and player~=nil then
            -- VCM 已完成服务端校验、写入所有权并返回成功。任务回调不能破坏认领操作。
            local ok,err=pcall(onConfirmed,player)
            if not ok then print("[MewrenMainline] claim-event error: "..tostring(err)) end
        end
        return unpackArgs(results,1,results.n)
    end
    wrapped=adapter
    VCM.claimVehicle=adapter
    return true
end
function M.available()
    return type(VCM)=="table" and type(VCM.claimVehicle)=="function" and VCM.claimVehicle==wrapped
end
return M
