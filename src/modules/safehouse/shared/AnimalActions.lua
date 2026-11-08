-- Original action gate from uploaded JeevesClaims/JC_AccessGates.lua.
-- Only its animal resolvers and the existing safehouse permission adapter differ.
local A=require 'MewrenSafehouse/AnimalProtection'
local gate
gate=function(cls, where, rightFor)
    if not cls then return end
    local origValid, origComplete = cls.isValid, cls.complete
    local function blocked(self)
        if not A.active() then return false end
        local right = type(rightFor) == "function" and rightFor(self) or rightFor
        local ok, square = pcall(where, self)
        if not ok or not square then return false end
        if A.blockingHouse(self.character, square, right) then
            A.refuse(self.character, right)
            return true
        end
        return false
    end
    if origValid then
        cls.isValid = function(self, ...)
            if blocked(self) then return false end
            return origValid(self, ...)
        end
    end
    if origComplete then
        cls.complete = function(self, ...)
            if isServer() and blocked(self) then return false end
            return origComplete(self, ...)
        end
    end
end

local installed={}
local function install()
    for _,entry in ipairs({{'ISKillAnimal','TimedActions/Animals/ISKillAnimal'},
                           {'ISKillAnimalInInventory','TimedActions/Animals/ISKillAnimalInInventory'}})do
        require(entry[2])
        local cls=_G[entry[1]]
        if cls and not installed[cls] then
            local inventory=entry[1]=='ISKillAnimalInInventory'
            gate(cls,function(action)
                if inventory then return action.character and action.character:getCurrentSquare() end
                return action.animal and action.animal:getCurrentSquare()
            end,'animal')
            installed[cls]=true
        end
    end
end
Events.OnGameStart.Add(install)
Events.OnServerStarted.Add(install)
return {install=install}
