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
    DataStore/       -- PlayerDataStore: load/save/autosave
    MogScore/        -- grind loop: task completion -> Mog Score
    AuraGacha/        -- capsule rolls, pity, Robux premium capsules
    AuraBattle/       -- stare-down duel (server-authoritative timing)
  client/            -> StarterPlayer.StarterPlayerScripts.Client
    BattleMinigame/   -- client side of Aura Battle duels
    UI/               -- programmatically-built GUI (HUD, tasks, gacha,
                          inventory, battle prompt) -- see client/UI/README.md
  shared/            -> ReplicatedStorage.Shared
    Config/           -- RarityConfig, AuraCatalog, TaskConfig, TierConfig
    Net.lua           -- RemoteEvent registry
```

## Status / next steps

- [x] Build the core GUI (HUD, task buttons, gacha, inventory, battle
      prompt) -- built programmatically in `client/UI`, not in Studio.
- [ ] Leaderboard UI.
- [ ] Avatar morph visuals tied to Mog Score tiers.
- [ ] Create real Developer Product IDs and fill in
      `AuraGachaService.ROBUX_PRODUCT_IDS`.
- [ ] Decide on the loss-debuff tone (humiliating/funny vs. softened) —
      affects PR risk, see project notes.
- [ ] FNF-style rhythm duel as a "ranked" mode alongside the stare-down.
- [ ] Aura trading between players (Robux cut per trade).
