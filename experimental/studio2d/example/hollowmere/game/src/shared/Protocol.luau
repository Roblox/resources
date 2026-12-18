-- The contract between the server scripts and the HUD. Payload shapes are listed beside each kind.
return {
	folder = "RpgRemotes",
	action = "Action", -- client to server: Action:FireServer(kind, payload)
	event = "Event", -- server to client: Event:FireClient(player, kind, payload)

	actions = {
		attack = "attack", -- nil
		potion = "potion", -- nil
		choose = "choose", -- { dialogue = string, choice = string? }; choice is nil when the lines simply end
	},

	events = {
		toast = "toast", -- { text = string, tone = "info" | "good" | "bad", seconds = number? }
		banner = "banner", -- { title = string, subtitle = string? }
		-- portrait is the script key of the speaker's object on the player's current map.
		dialogue = "dialogue", -- { id = string, speaker = string, portrait = string?, lines = { string }, choices = { { id = string, text = string } }? }
		prompt = "prompt", -- { text = string } for what one interact press would do now, or { hidden = true }
		boss = "boss", -- { name = string, hp = number, max = number } or { hidden = true }
		hit = "hit", -- { damage = number }
		dead = "dead", -- { respawnIn = number }
		respawned = "respawned", -- nil
		victory = "victory", -- { title = string, credits = { string } }
	},

	-- Player attributes the HUD reads. Hearts are counted in half hearts; XP and XPNext count within the current level.
	attributes = {
		hearts = "Hearts",
		maxHearts = "MaxHearts",
		gold = "Gold",
		xp = "XP",
		xpNext = "XPNext",
		level = "Level",
		potions = "Potions",
		sword = "Sword", -- "", "wood" or "steel"
		quest = "Quest",
	},
}
