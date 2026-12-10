-- Uploaded ForgeGUI art for the task quick-time events (client/Minigames).
-- Every entry is optional: a missing/nil id makes the minigame draw its
-- plain shape/emoji fallback instead, so art can be swapped or removed
-- without touching minigame code.

local MinigameArt: { [string]: string? } = {
	face = "rbxassetid://81210161490103", -- skincare "Pimple Popper": front-facing cartoon head
	phone = "rbxassetid://128967480371518", -- sleep_schedule "Phone Purge": phone frame
	barbell = "rbxassetid://94662609747642", -- gym "PR Attempt": barbell over the power meter
	jaw = "rbxassetid://118349380423313", -- jaw_reps "Chew Rhythm": side-profile chad in the target ring
}

return MinigameArt
