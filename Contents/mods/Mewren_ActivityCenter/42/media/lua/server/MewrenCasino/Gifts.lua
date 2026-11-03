if isClient() then return end
local V=require "MewrenCasino/Services"
-- Service shop, authoritative server catalog; exactly four collectible plushies.
-- Stockless one-at-a-time redemption from redeemable chips (a.r).
-- The item mod Mewren_ItemCollection must be enabled on the server and clients.
V.Gifts={
    ["01_spongebob"]={label=MewrenCasino.text("IGUI_WinterHome0844_84611a32f550"),item="MorePlushies.SpongebobPlushie",price=500},
    ["02_patrick"]={label=MewrenCasino.text("IGUI_WinterHome0844_844e016ca169"),item="MorePlushies.PatrickStarPlushie",price=500},
    ["03_squidward"]={label=MewrenCasino.text("IGUI_WinterHome0844_9c9f4efed23d"),item="MorePlushies.SquidwardPlushie",price=500},
    ["04_mrkrabs"]={label=MewrenCasino.text("IGUI_WinterHome0844_a317b8d3d1f4"),item="MorePlushies.MrKrabsPlushie",price=500},
}
return V.Gifts
