# UI

GUI here is built programmatically from plain Luau modules instead of
hand-painted in Studio, so it stays fully Rojo-syncable as text. `init.lua`
builds the one shared ScreenGui and calls each piece's `.init(screenGui)`;
it's named `init.lua` (not `init.client.lua`) so this folder stays a
ModuleScript that `client/init.client.lua` can `require`.

- `Kit` — small builders (labels, buttons with click sound, lists, progress bars, badges, pop animation).
- `Panels` — centered modal panels, one open at a time. Panels register with `Panels.create(name, title, size, onOpen)`.
- `Menu` — left column of buttons that toggle panels, with "!" badges.
- `Effects` — toasts (`Notify`), shout-out banner (`Announce`), floating +numbers, tier-up/ascend celebrations.
- `HUD`, `TaskBar`, `HatchReveal`, `EventBanner` (server event pill under the HUD) — always-on pieces.
- `CapsulePanel`, `InventoryPanel`, `RewardsPanel`, `AscendPanel`, `ShopPanel`, `LeaderboardPanel`, `QuestPanel` — the panels.
- `BattlePrompt`, `TradingPanel` — event-driven popups.

Colors/fonts come from `Shared/UITheme`'s StyleSheet via tags; server data
comes from `client/State.lua`, which listens to each remote once and fans
out to `State.observe` callbacks.
