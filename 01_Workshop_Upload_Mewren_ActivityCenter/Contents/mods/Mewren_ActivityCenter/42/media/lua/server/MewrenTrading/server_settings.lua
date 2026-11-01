require "MewrenTrading/settings"
require "MewrenTrading/catalog"

YeseMarketServer = YeseMarketServer or {}
if YeseMarketServer.ConfigLoaded then
    return
end
YeseMarketServer.ConfigLoaded = true

YeseMarketServer.Const = YeseMarket.Const
YeseMarketServer.SeasonFactors = YeseMarket.SeasonFactors
YeseMarketServer.Vehicles = YeseMarket.Vehicles
YeseMarketServer.FindById = YeseMarket.FindById
YeseMarketServer.GetScriptItem = YeseMarket.GetScriptItem
YeseMarketServer.ResolveItemType = YeseMarket.ResolveItemType
YeseMarketServer.IsBuyOrderCandidateFullType = YeseMarket.IsBuyOrderCandidateFullType
YeseMarketServer.BuildBuyOrderCandidateRows = YeseMarket.BuildBuyOrderCandidateRows
