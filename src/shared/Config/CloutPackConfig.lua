-- Robux-purchasable Clout packs. Bigger packs give a better Clout-per-Robux
-- rate, the standard premium-currency pack curve. robuxProductId is a
-- placeholder until the real Developer Products exist in the Creator
-- Dashboard -- CurrencyService skips registering a receipt handler for
-- any pack still at 0 so nothing collides on that placeholder id.

export type CloutPackDef = {
	id: string,
	name: string,
	cloutAmount: number,
	robuxProductId: number,
}

local CloutPackConfig: { [string]: CloutPackDef } = {
	small = {
		id = "small",
		name = "Small Clout Pack",
		cloutAmount = 100,
		robuxProductId = 0,
	},
	medium = {
		id = "medium",
		name = "Medium Clout Pack",
		cloutAmount = 550, -- +10% vs. buying 5.5x small
		robuxProductId = 0,
	},
	large = {
		id = "large",
		name = "Large Clout Pack",
		cloutAmount = 1200, -- +20%
		robuxProductId = 0,
	},
	mega = {
		id = "mega",
		name = "Mega Clout Pack",
		cloutAmount = 2500, -- +25%
		robuxProductId = 0,
	},
}

return CloutPackConfig
