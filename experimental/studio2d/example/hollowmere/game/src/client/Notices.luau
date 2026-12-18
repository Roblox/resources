-- The notices that come and go: the banner with a map's name, the boss's health bar, the
-- toasts, and the red flash when the player is hurt.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Constants = require(ReplicatedStorage.RpgShared.Constants)
local UI = require(script.Parent.UI)

local TONES = Constants.TONES
local TONE_COLORS = {
	[TONES.GOOD] = UI.color.gold,
	[TONES.BAD] = UI.color.red,
	[TONES.INFO] = UI.color.text,
}
local FLASH_COLOR = Color3.fromRGB(220, 24, 24)

-- Times are in seconds.
local BANNER_FADE_IN, BANNER_HOLD, BANNER_FADE_OUT = 0.3, 2.3, 0.5
local TOAST_FADE_IN, TOAST_FADE_OUT = 0.15, 0.3
-- A toast stays for TOAST_SECONDS unless the server asks for a time, which is kept in these limits.
local TOAST_SECONDS, TOAST_MIN_SECONDS, TOAST_MAX_SECONDS = 2.5, 1, 15
local BOSS_BAR_TWEEN = 0.2
-- The flash starts this transparent and fades away in FLASH_SECONDS.
local FLASH_TRANSPARENCY, FLASH_SECONDS = 0.55, 0.15

local MAX_TOASTS = 3
-- Sizes and distances are in pixels.
local BANNER_TOP, BANNER_PADDING, BANNER_SPACING = 8, 12, 10
local BOSS_TOP, BOSS_WIDTH, BOSS_HEIGHT, BOSS_PADDING = 100, 440, 56, 8
local BOSS_BAR_TOP, BOSS_BAR_HEIGHT = 26, 12
-- The toasts stack upward from just above the dialogue box.
local TOAST_STACK_BOTTOM, TOAST_STACK_WIDTH, TOAST_STACK_HEIGHT = 196, 640, 120
local TOAST_SPACING, TOAST_PADDING = 6, 8
local TOP = Vector2.new(0.5, 0)
local VERTICAL, CENTER = Enum.FillDirection.Vertical, Enum.HorizontalAlignment.Center

local Notices = {}

function Notices.mount(gui)
	local banner = UI.panel("Frame", gui, {
		AnchorPoint = TOP,
		Position = UDim2.new(0.5, 0, 0, BANNER_TOP),
		AutomaticSize = Enum.AutomaticSize.XY,
		Visible = false,
	}, BANNER_PADDING)
	UI.list(banner, VERTICAL, BANNER_SPACING, CENTER)
	local title = UI.line(banner, UI.textSize.large, { TextColor3 = UI.color.gold, LayoutOrder = 1 })
	local subtitle = UI.line(banner, UI.textSize.normal, { LayoutOrder = 2 })
	local nextBanner = UI.serial()

	local boss = UI.panel("Frame", gui, {
		AnchorPoint = TOP,
		Position = UDim2.new(0.5, 0, 0, BOSS_TOP),
		Size = UDim2.fromOffset(BOSS_WIDTH, BOSS_HEIGHT),
		Visible = false,
	}, BOSS_PADDING)
	local bossName = UI.label(boss, { Size = UDim2.new(1, 0, 0, UI.textSize.normal) })
	local bossFill = UI.bar(boss, UI.color.red, {
		Position = UDim2.fromOffset(0, BOSS_BAR_TOP),
		Size = UDim2.new(1, 0, 0, BOSS_BAR_HEIGHT),
	})

	local toastStack = UI.make("Frame", gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -TOAST_STACK_BOTTOM),
		Size = UDim2.fromOffset(TOAST_STACK_WIDTH, TOAST_STACK_HEIGHT),
	})
	UI.list(toastStack, VERTICAL, TOAST_SPACING, CENTER, Enum.VerticalAlignment.Bottom)
	local toasts = {}
	local toastsMade = 0

	local flash = UI.solid(gui, FLASH_COLOR, { Size = UDim2.fromScale(1, 1), ZIndex = 20 })
	flash.BackgroundTransparency = 1

	local function showBanner(payload)
		local current = nextBanner()
		title.Text = tostring(payload.title or "")
		subtitle.Text = tostring(payload.subtitle or "")
		subtitle.Visible = subtitle.Text ~= ""
		UI.fadeIn(banner, BANNER_FADE_IN)
		task.delay(BANNER_HOLD, function()
			if current() then
				UI.fadeOut(banner, BANNER_FADE_OUT, current)
			end
		end)
	end

	local function showToast(payload)
		if #toasts >= MAX_TOASTS then
			table.remove(toasts, 1):Destroy()
		end
		toastsMade += 1
		local toast = UI.panel(
			"Frame",
			toastStack,
			{ AutomaticSize = Enum.AutomaticSize.XY, LayoutOrder = toastsMade },
			TOAST_PADDING
		)
		local color = TONE_COLORS[payload.tone] or TONE_COLORS[TONES.INFO]
		UI.line(toast, UI.textSize.normal, { Text = tostring(payload.text or ""), TextColor3 = color })
		table.insert(toasts, toast)
		UI.fadeIn(toast, TOAST_FADE_IN)
		local seconds = if type(payload.seconds) == "number"
			then math.clamp(payload.seconds, TOAST_MIN_SECONDS, TOAST_MAX_SECONDS)
			else TOAST_SECONDS
		task.delay(seconds, function()
			local index = table.find(toasts, toast)
			if index then
				table.remove(toasts, index)
				UI.fadeOut(toast, TOAST_FADE_OUT)
				task.delay(TOAST_FADE_OUT, toast.Destroy, toast)
			end
		end)
	end

	local function showBoss(payload)
		if payload.hidden then
			boss.Visible = false
			return
		end
		local max = tonumber(payload.max) or 0
		local ratio = if max > 0 then math.clamp((tonumber(payload.hp) or 0) / max, 0, 1) else 0
		bossName.Text = tostring(payload.name or "")
		TweenService:Create(bossFill, TweenInfo.new(BOSS_BAR_TWEEN), { Size = UDim2.fromScale(ratio, 1) }):Play()
		boss.Visible = true
	end

	local function showHit()
		flash.BackgroundTransparency = FLASH_TRANSPARENCY
		TweenService:Create(flash, TweenInfo.new(FLASH_SECONDS), { BackgroundTransparency = 1 }):Play()
	end

	return { banner = showBanner, toast = showToast, boss = showBoss, hit = showHit }
end

return Notices
