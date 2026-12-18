-- The two screens that cover the game: the one for a player who fainted, and the victory
-- screen with its scrolling credits.
local TweenService = game:GetService("TweenService")

local UI = require(script.Parent.UI)

local TEXT = {
	FAINTED = "You fainted...",
	RESPAWN_COUNTDOWN = "Respawning in %d", -- the seconds left
	RESPAWNING = "Respawning...",
	DISMISS = "Press Space",
}
local SHADE_COLOR = Color3.new(0, 0, 0)
local SHADE_TRANSPARENCY = 0.35

-- Times are in seconds.
local DEATH_FADE = 0.4
local COUNTDOWN_REFRESH = 0.1
local VICTORY_FADE_IN, VICTORY_FADE_OUT = 0.6, 0.5
-- The credits start to scroll this long after the victory screen shows.
local SCROLL_DELAY = 1

-- Sizes and distances are in pixels. The credits scroll up through a window, at SCROLL_SPEED
-- pixels each second, until the last line is in the middle of the window.
local LINE_HEIGHT = 28
local ROLL_WIDTH, ROLL_HEIGHT = 800, 320
local SCROLL_SPEED = 40
-- The fainted screen's lines are a little above the middle of the screen.
local DEATH_HEIGHT = 0.45
local COUNTDOWN_OFFSET = 44
-- The victory screen's title is this far down the screen. The credits window and the
-- "Press Space" line follow below it.
local TITLE_HEIGHT = 0.18
local ROLL_OFFSET = 56
local DISMISS_OFFSET = 80
local TOP, MIDDLE = Vector2.new(0.5, 0), Vector2.new(0.5, 0.5)

local Screens = {}

function Screens.mount(gui)
	local function screen()
		return UI.make("TextButton", gui, {
			BackgroundColor3 = SHADE_COLOR,
			BackgroundTransparency = SHADE_TRANSPARENCY,
			Size = UDim2.fromScale(1, 1),
			Visible = false,
			ZIndex = 10,
		})
	end

	local death = screen()
	UI.line(death, UI.textSize.large, {
		Text = TEXT.FAINTED,
		AnchorPoint = MIDDLE,
		Position = UDim2.fromScale(0.5, DEATH_HEIGHT),
	})
	local countdown = UI.line(death, UI.textSize.normal, {
		AnchorPoint = MIDDLE,
		Position = UDim2.new(0.5, 0, DEATH_HEIGHT, COUNTDOWN_OFFSET),
	})

	local victory = screen()
	local title = UI.line(victory, UI.textSize.large, {
		TextColor3 = UI.color.gold,
		AnchorPoint = TOP,
		Position = UDim2.fromScale(0.5, TITLE_HEIGHT),
	})
	local window = UI.make("Frame", victory, {
		AnchorPoint = TOP,
		Position = UDim2.new(0.5, 0, TITLE_HEIGHT, ROLL_OFFSET),
		Size = UDim2.fromOffset(ROLL_WIDTH, ROLL_HEIGHT),
		ClipsDescendants = true,
	})
	local roll = UI.make("Frame", window, { Size = UDim2.fromScale(1, 0) })
	local prompt = UI.line(victory, UI.textSize.normal, {
		AnchorPoint = TOP,
		Position = UDim2.new(0.5, 0, TITLE_HEIGHT, DISMISS_OFFSET + ROLL_HEIGHT),
	})

	local nextDeath, nextVictory = UI.serial(), UI.serial()
	local deathOpen, victoryOpen, victoryReady = false, false, false

	local function dead(payload)
		local current = nextDeath()
		local endsAt = os.clock() + (tonumber(payload.respawnIn) or 0)
		deathOpen = true
		UI.fadeIn(death, DEATH_FADE)
		task.spawn(function()
			while current() and os.clock() < endsAt do
				countdown.Text = string.format(TEXT.RESPAWN_COUNTDOWN, math.ceil(endsAt - os.clock()))
				task.wait(COUNTDOWN_REFRESH)
			end
			if current() then
				countdown.Text = TEXT.RESPAWNING
			end
		end)
	end

	local function respawned()
		deathOpen = false
		UI.fadeOut(death, DEATH_FADE, nextDeath())
	end

	local function showVictory(payload)
		local current = nextVictory()
		local credits = if type(payload.credits) == "table" then payload.credits else {}
		roll:ClearAllChildren()
		for index, line in ipairs(credits) do
			local position = UDim2.fromOffset(0, (index - 1) * LINE_HEIGHT)
			UI.label(roll, { Text = tostring(line), Position = position, Size = UDim2.new(1, 0, 0, LINE_HEIGHT) })
		end
		title.Text = tostring(payload.title or "")
		roll.Position = UDim2.fromOffset(0, ROLL_HEIGHT)
		prompt.Text = ""
		victoryOpen, victoryReady = true, false
		UI.fadeIn(victory, VICTORY_FADE_IN)
		local finalY = ROLL_HEIGHT / 2 - #credits * LINE_HEIGHT
		local seconds = if #credits > 0 then (ROLL_HEIGHT - finalY) / SCROLL_SPEED else 0
		task.delay(SCROLL_DELAY, function()
			if current() then
				local scroll = TweenInfo.new(seconds, Enum.EasingStyle.Linear)
				TweenService:Create(roll, scroll, { Position = UDim2.fromOffset(0, finalY) }):Play()
				task.delay(seconds, function()
					if current() then
						victoryReady = true
						prompt.Text = TEXT.DISMISS
					end
				end)
			end
		end)
	end

	local function closeVictory()
		if victoryReady then
			victoryOpen, victoryReady = false, false
			UI.fadeOut(victory, VICTORY_FADE_OUT, nextVictory())
		end
	end
	victory.Activated:Connect(closeVictory)

	local function isOpen()
		return deathOpen or victoryOpen
	end

	return { dead = dead, respawned = respawned, victory = showVictory, dismiss = closeVictory, isOpen = isOpen }
end

return Screens
