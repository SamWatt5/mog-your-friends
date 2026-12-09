# Mog Your Friends

Roblox game. Grind menial "looksmaxxing" tasks to raise your Mog Score,
collect gacha "Auras" that passively buff your stats, and challenge other
players to Aura Battles to drain their aura in front of a crowd.

## Stack

- **Luau** — game scripting language (Roblox-native)
- **Rojo** — syncs this repo's plain-text `src/` into Roblox Studio
- **DataStoreService** — persistence (no external DB)

## Setup

1. Install Rojo: https://rojo.space/docs/v7/getting-started/installation/
   (wherever Roblox Studio actually runs — Wine/VM/Windows box)
2. Install the matching Rojo Studio plugin.
3. Open Studio, create/open the place file, run the Rojo plugin, connect
   to `rojo serve` run from this repo's root.
4. `rojo serve` from the repo root to start syncing.

## Layout

```
src/
  server/            -> ServerScriptService.Server
    DataStore/        -- PlayerDataStore: load/save/autosave
    Monetization/      -- ReceiptService: single ProcessReceipt dispatcher
    Currency/          -- CurrencyService (Clout), BoostService (timed buffs)
    MogScore/          -- grind loop: task completion -> Mog Score + Clout
    AuraGacha/         -- capsule rolls, pity, inventory/equip
    AuraBattle/         -- stare-down duel + FNF-style rhythm duel
    AvatarMorph/       -- scales/glows the character per Mog Score tier
    Leaderboard/       -- global top-20 Mog Score (OrderedDataStore)
    NearbyInteraction/ -- ProximityPrompt menu to battle/trade a nearby player
    Trading/           -- p2p Aura trading
  client/            -> StarterPlayer.StarterPlayerScripts.Client
    BattleMinigame/    -- stare-down + rhythm battle client/visuals
    NearbyInteraction/ -- client-side menu for the ProximityPrompt above
    UI/                -- programmatically-built GUI (HUD, tasks, gacha,
                          inventory, leaderboard, trading, shop, battle
                          prompt) -- see client/UI/README.md
  shared/            -> ReplicatedStorage.Shared
    Config/            -- Rarity/Aura/Task/Tier/Boost/CloutPack configs
    Net.lua            -- RemoteEvent registry
```

## Status / next steps

- [x] Core GUI (HUD, tasks, gacha, inventory, battle prompt).
- [x] Leaderboard (backend + UI).
- [x] Avatar morph visuals tied to Mog Score tiers.
- [x] FNF-style rhythm duel alongside the stare-down.
- [x] Aura trading between players (daily cap, Robux gamepass bypass --
      no literal "cut" since Roblox can't tax a free p2p swap).
- [x] Clout currency: earned from tasks, spent on gacha + boosts, buyable
      with Robux via `CloutPackConfig`.
- [ ] Create real Developer Product/Gamepass IDs and fill in the `0`
      placeholders: `AuraGachaService.ROBUX_PRODUCT_IDS`,
      `CloutPackConfig`, `BoostConfig`, `TradingService`'s gamepass id.
- [ ] Decide on the loss-debuff tone (humiliating/funny vs. softened) —
      affects PR risk, see project notes.
- [ ] Nothing has run in actual Studio yet -- everything above is
      untested beyond reading the code.
