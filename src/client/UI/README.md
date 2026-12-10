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
- `Layout` — responsive controller (runs last in `init.lua`): sizes/places HUD, EventBanner, Menu/SideMenu (1-3 column grid), TaskBar, toasts, panels and the minigame window from the ScreenGui's AbsoluteSize + `GuiService.TopbarInset`, and re-runs on resize/rotation. New always-on UI should read `Layout.get()` / `Layout.onChanged(cb)` instead of hard-coding pixel positions; buttons must stay >= 44px and text >= 12px after scaling (`Layout.textSize`).
- `CapsulePanel`, `InventoryPanel`, `RewardsPanel`, `AscendPanel`, `ShopPanel`, `LeaderboardPanel`, `QuestPanel` — the panels.
- `BattlePrompt`, `TradingPanel` — event-driven popups.

Colors/fonts come from `Shared/UITheme`'s StyleSheet via tags; server data
comes from `client/State.lua`, which listens to each remote once and fans
out to `State.observe` callbacks.

## Look & skins

The chunky "simulator" look is a ForgeGUI-generated 9-slice kit listed in
`Shared/Config/ImageAssets.lua` → `ui` (image id, source size, `SliceCenter`
rect, and a `scale` or `fit = "height"`). Source PNGs live in
`/assets/forgegui/ui/`.

- Tag-driven: `Kit` listens on CollectionService, so **any** GuiObject tagged
  `UIPanel`, `UICard`, `UIPrimaryButton` (green), `UIToggleButton` (violet),
  `UIDangerButton` (red) or `UITabButton` (gold) gets the matching art drawn
  behind it -- including UI built with plain `Instance.new` (Trading,
  BattlePrompt, minigames). Tagged buttons also get hover/press scale juice.
- `Kit.skin(gui, "statPlate" | "toast" | "card" | ... | "none")` picks a piece
  explicitly (sets the `Skin` attribute). `Kit.setVariant(button, tag)` swaps a
  button's color. `Kit.tabs(...)` builds a gold/violet tab strip.
- Text objects that get skinned have their text redrawn by a child label
  above the art (`MogSkinText`), so keep setting `.Text`/`.TextColor3` on the
  original object as usual.
- Raising `BackgroundTransparency` on a skinned element dims the art (used for
  claimed/disabled states). Flat `UIStroke` borders are hidden on skinned
  elements unless the element has the `KeepStroke` attribute (rarity outlines).
- Containers with a `UIListLayout`/`UIGridLayout` get the art as a sibling
  backdrop instead of a child, so it doesn't become a layout cell.
- Everything falls back to the flat StyleSheet look when an image id is
  missing. Fonts: `UITheme.Fonts` (Fredoka One); `Kit.new` remaps any Gotham
  font to it, and the sheet outlines all text (`TextLabel::UIStroke`).
