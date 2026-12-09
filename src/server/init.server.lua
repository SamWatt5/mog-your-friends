-- Entry point. Requiring each service module runs its top-level
-- RemoteEvent connections and kicks off any background loops.

require(script.DataStore.PlayerDataStore)
require(script.Monetization.ReceiptService)
require(script.Currency.CurrencyService)
require(script.Currency.BoostService)
require(script.MogScore.MogScoreService)
require(script.AuraGacha.AuraGachaService)
require(script.AuraGacha.InventoryService)
require(script.AuraBattle.AuraBattleService)
require(script.AuraBattle.RhythmBattleService)
require(script.Trading.TradingService)
require(script.AvatarMorph.AvatarMorphService)
require(script.Leaderboard.LeaderboardService)
require(script.NearbyInteraction.NearbyInteractionService)
