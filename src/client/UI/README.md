# UI

GUI here is built programmatically (Instance.new("ScreenGui"/"Frame"/
"TextButton"/etc.)) from plain Luau modules instead of hand-painted in
Studio -- nothing in this game needs hand-painted art, so this stays
fully Rojo-syncable as text. Each panel (HUD, TaskPanel, GachaPanel,
InventoryPanel, BattlePrompt) is its own ModuleScript with an `.init(screenGui)`
function. `init.lua` requires all of them and builds the one shared
ScreenGui; it's named `init.lua` (not `init.client.lua`) so this folder
stays a ModuleScript and `require(script.UI)` from `client/init.client.lua`
works -- Rojo's `init.client.lua` convention would otherwise turn this
whole folder into a LocalScript, which `require()` can't accept.
