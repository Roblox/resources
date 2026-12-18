-- The "E" prompt above the bottom edge. The server names the action; this only draws it.
local RunService = game:GetService("RunService")

local UI = require(script.Parent.UI)

-- The Studio2D runtime's interact key, as the prompt shows it.
local KEY_TEXT = "E"
-- Sizes and distances are in pixels.
local KEY_SIZE = 26
local BOTTOM_MARGIN = 24
local PADDING = 8
local SPACING = 10

local Prompt = {}

function Prompt.mount(gui, blocked: () -> boolean)
	local panel = UI.panel("Frame", gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -BOTTOM_MARGIN),
		AutomaticSize = Enum.AutomaticSize.XY,
		Visible = false,
	}, PADDING)
	UI.list(panel, Enum.FillDirection.Horizontal, SPACING)
	local key = UI.solid(panel, UI.color.gold, { Size = UDim2.fromOffset(KEY_SIZE, KEY_SIZE), LayoutOrder = 1 })
	UI.label(key, {
		Text = KEY_TEXT,
		TextColor3 = UI.color.panel,
		Size = UDim2.fromScale(1, 1),
	})
	local text = UI.line(panel, UI.textSize.normal, { LayoutOrder = 2 })

	local current: string? = nil
	RunService.Heartbeat:Connect(function()
		local visible = current ~= nil and not blocked()
		if panel.Visible ~= visible then
			panel.Visible = visible
		end
	end)

	local function set(payload)
		current = if type(payload.text) == "string" then payload.text else nil
		text.Text = current or ""
	end

	return { set = set }
end

return Prompt
