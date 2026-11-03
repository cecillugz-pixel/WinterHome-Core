if isServer() then return end
local KG=KnoxGamble
local function controls(win)
 if win.modeBtn then win.modeBtn:setVisible(false);win.modeBtn:setEnable(false) end
 if win.cashInBtn then win.cashInBtn:setVisible(false);win.cashInBtn:setEnable(false) end
 for _,b in ipairs(win.gameBtns or {}) do if b.internal=="practice" then b:setVisible(false);b:setEnable(false) end end
 for _,b in ipairs(win.oppBtns or {}) do if b.internal=="solo" then b:setVisible(false);b:setEnable(false) end end
end
local function fixedCash(class,refresh)
 assert(class,"game UI missing")
 local create,update=class.createChildren,class[refresh]
 function class:createChildren() create(self);controls(self) end
 class[refresh]=function(self,...) update(self,...);controls(self) end
end
fixedCash(KG.SlotWindow,"kgRefresh")
fixedCash(KG.RouletteWindow,"kgRefresh")
fixedCash(KG.DartWindow,"kgRefresh")
fixedCash(KG.CrapsWindow,"refresh")
