-- R15 character animations (generated with Roblox AutoAnim, published as
-- Animation assets owned by the game creator). Keyed by task id for the
-- grind tasks, plus one-shot emotes. Played by Client.Animations.TaskAnimator;
-- a missing key is a silent no-op there.
return {
	jaw_reps = "rbxassetid://132312175036186", -- chewing/jaw clench, head bob, fists pumping
	mewing = "rbxassetid://77228215234389", -- smug chin-up, jawline stroke, shush
	skincare = "rbxassetid://118299387044214", -- patting/rubbing cheeks
	gym = "rbxassetid://102781848902905", -- bicep curls then double-bicep flex
	sleep_schedule = "rbxassetid://105792389046943", -- yawn, stretch, slumped standing sleep
	-- Area tasks reuse the closest plaza animation (resolved in TaskAnimator).
	emote_mog = "rbxassetid://121830719862792", -- one-shot victory flex
	emote_mogged = "rbxassetid://106611510066705", -- one-shot defeat slump
}
