-- The battle's words on the screen: the banner that names the move of the moment on an opaque plate at the top
-- centre, its user's name in gold over it;
-- and the keys of the moment at the bottom centre, each key on a cream key cap with its verb after it, on a soft dark
-- strip (UiKit.keyRow). A hint is text in which a key stands in brackets: "[F] Parry in the gold   [Space] Dodge in
-- the blue" (UiKit.parseKeys); text with no key reads as a plain line ("Rowan is choosing").
local UiKit = require(script.Parent.UiKit)
local Constants = require(script.Constants)

local Messages = {}

local SIZE = UiKit.SIZE

local root: Instance? = nil
local banner: GuiObject? = nil
local bannerText: TextLabel? = nil
local bannerActor: TextLabel? = nil
local bannerStamp = 0
local hintRow: GuiObject? = nil
local hintText = ""

function Messages.build(parent: Instance)
	root = parent
	local made = UiKit.plate(
		parent,
		UDim2.fromOffset(SIZE.BANNER_W, SIZE.BANNER_H),
		UDim2.new(0.5, 0, 0, Constants.BANNER_TOP),
		Vector2.new(0.5, 0)
	)
	made.Visible = false
	bannerText = UiKit.text(made, "", SIZE.TEXT_TITLE, UiKit.STRONG, UiKit.CREAM, {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = UiKit.Z.ui,
	})
	-- The move's user, in gold over the plate (over the world, so outlined).
	local actor = UiKit.text(made, "", SIZE.TEXT_LABEL, UiKit.STRONG, UiKit.GOLD, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0, -Constants.USER_GAP),
		Size = UDim2.new(1, 0, 0, SIZE.TEXT_LABEL + Constants.USER_LEADING),
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = UiKit.Z.ui,
	})
	UiKit.outline(actor)
	bannerActor = actor
	banner = made
	hintRow = nil
	hintText = ""
end

-- Shows the move `value` for `length` seconds (1.6 if not given), with its user `actor` over it; nil hides the banner.
function Messages.banner(value: string?, length: number?, actor: string?)
	local shown = banner
	local label = bannerText
	if not (shown and label) then
		return
	end
	if not value then
		shown.Visible = false
		return
	end
	shown.Visible = true
	label.Text = value
	if bannerActor then
		bannerActor.Text = actor or ""
	end
	local stamp = os.clock()
	bannerStamp = stamp
	task.delay(length or Constants.BANNER_SECONDS, function()
		if bannerStamp == stamp and banner == shown then
			shown.Visible = false
		end
	end)
end

-- The keys of the moment ("" clears them).
function Messages.hint(value: string)
	if value == hintText and (hintRow ~= nil or value == "") then
		return
	end
	hintText = value
	if hintRow then
		hintRow:Destroy()
		hintRow = nil
	end
	if value == "" or not root then
		return
	end
	hintRow =
		UiKit.keyRow(root, UiKit.parseKeys(value), UDim2.new(0.5, 0, 1, -Constants.KEYS_RISE), Vector2.new(0.5, 1))
end

-- Takes the banner and the keys away (the results board).
function Messages.hide()
	Messages.banner(nil)
	Messages.hint("")
end

function Messages.destroy()
	root = nil
	banner = nil
	bannerText = nil
	bannerActor = nil
	hintRow = nil
	hintText = ""
end

return Messages
