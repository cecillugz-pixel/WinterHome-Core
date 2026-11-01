require "MewrenCasino/Config"
require "KnoxGamble/KG_Core"
local RW={ITEM="KnoxGamble.RewardsCard",enabled=true,TIERS=MewrenCasino.Config.tiers}
KnoxGamble.Rewards=RW
function RW.tierFor(points) return MewrenCasino.tier(points) end
function RW.nextTier(t) for i,v in ipairs(RW.TIERS) do if v==t then return RW.TIERS[i+1] end end end
function RW.priceOf(kind) return MewrenCasino.Config.ticketPrices[kind] end
function RW.secondChanceFor(t) return t.second end
function RW.needFor() return MewrenCasino.Config.tiers[1].second end
function RW.apply() end
