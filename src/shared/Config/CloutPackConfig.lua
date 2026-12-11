-- Robux-purchasable Clout packs. Bigger packs give a better Clout-per-Robux
-- rate, the standard premium-currency pack curve. robuxProductId is a
-- placeholder until the real Developer Products exist in the Creator
-- Dashboard -- CurrencyService skips registering a receipt handler for
-- any pack still at 0 so nothing collides on that placeholder id.
--
-- A pack pays max(cloutAmount, incomeSeconds of the buyer's current
-- income), so it stays worth buying at every stage of the game (flat
-- amounts were worthless after the first few minutes).

export type CloutPackDef = {
	id: string,
	name: string,
	cloutAmount: number, -- minimum payout
	incomeSeconds: number, -- pays this many seconds of current income
	robuxPrice: number, -- what the Developer Product was created at
	robuxProductId: number,
}

local CloutPackConfig: { [string]: CloutPackDef } = {
	small = {
		id = "small",
		name = "Small Clout Pack",
		cloutAmount = 100,
		incomeSeconds = 600,
		robuxPrice = 25,
		robuxProductId = 3743081601,
	},
	medium = {
		id = "medium",
		name = "Medium Clout Pack",
		cloutAmount = 550, -- +10% vs. buying 5.5x small
		incomeSeconds = 1980,
		robuxPrice = 75,
		robuxProductId = 3743081605,
	},
	large = {
		id = "large",
		name = "Large Clout Pack",
		cloutAmount = 1200, -- +20%
		incomeSeconds = 5760,
		robuxPrice = 199,
		robuxProductId = 3743081607,
	},
	mega = {
		id = "mega",
		name = "Mega Clout Pack",
		cloutAmount = 2500, -- +25%
		incomeSeconds = 15000,
		robuxPrice = 499,
		robuxProductId = 3743081663,
	},
}

return CloutPackConfig
