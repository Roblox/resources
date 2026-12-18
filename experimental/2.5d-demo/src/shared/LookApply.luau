--!strict
-- Applies one mood of Look.json to Lighting: its properties and one post effect of each kind, named
-- Look<Kind> so a second apply updates them in place. It requires only Constants and Types, which lie beside it.
--
-- A mood's rain block holds the values its lighting, bloom, grade, sun rays and vignette take in a full shower.
-- LookApply.rain (src/client/Weather) moves the light toward it, and LookApply.apply lands on the same blend, so an
-- area's mood (src/client/AreaMood.luau) and the weather never undo each other. Lighting's attributes record what
-- was applied last: Mood, Style, Vignette and Rain (0 to 1, how far toward the rain block). A rain block never names
-- dof: the battle camera holds the depth of field while a battle runs.
--
-- A style (Look.json `styles`, e.g. the end-of-demo "storybook" look) lays overrides over every mood: its "*" block
-- first, then the block named after the mood, kind by kind (a kind set to false is taken away). A style's blocks may
-- carry their own rain block. LookApply.resolve gives the result, and apply, blend and rain all go through it, so a
-- shower after a style change moves toward the style's rain, never the plain mood's.
local Constants = require(script.Parent.Constants)
local Types = require(script.Parent.Types)

local LookApply = {}

type Look = Types.Look
type Mood = Types.LookMood
type Properties = Types.LookProperties
type Value = Types.LookValue

-- A table of Look.json walked by its keys: a mood, a style's overrides for a mood, or a rain block.
type Entries = { [string]: unknown }

-- The class of the effect that draws each kind.
local EFFECTS: { [string]: string } = {
	bloom = "BloomEffect",
	dof = "DepthOfFieldEffect",
	grade = "ColorCorrectionEffect",
	sunRays = "SunRaysEffect",
	atmosphere = "Atmosphere",
	tonemap = "ColorGradingEffect",
}
-- The kinds whose values a rain block may move.
local RAINY: { [string]: boolean } = { lighting = true, bloom = true, grade = true, sunRays = true }
-- The entries of a mood that no effect draws.
local KINDS = {
	LIGHTING = "lighting",
	RAIN = "rain",
	VIGNETTE = "vignette",
}
-- The name of a style's overrides for every mood.
local EVERY_MOOD = "*"
-- An effect of class <Kind>Effect is named Look<Kind>.
local EFFECT_NAME_PREFIX = "Look"
local EFFECT_CLASS_SUFFIX = "Effect$"

local function value(raw: Value): Value | Color3
	if type(raw) == "table" and #raw == 3 then
		return Color3.fromRGB(raw[1], raw[2], raw[3])
	end
	return raw
end

local function set(target: Instance, properties: Properties)
	for name, raw in properties do
		-- Only `any` lets a property be set by its name.
		(target :: any)[name] = value(raw)
	end
end

local function nameOf(className: string): string
	return EFFECT_NAME_PREFIX .. (className:gsub(EFFECT_CLASS_SUFFIX, ""))
end

local function mixNumber(from: number, to: number, amount: number): number
	return from + (to - from) * amount
end

local function mix(from: Value, to: Value, amount: number): Value
	if type(from) == "number" and type(to) == "number" then
		return mixNumber(from, to, amount)
	elseif type(from) == "table" and type(to) == "table" and #from == 3 and #to == 3 then
		return {
			mixNumber(from[1], to[1], amount),
			mixNumber(from[2], to[2], amount),
			mixNumber(from[3], to[3], amount),
		}
	end
	return if amount < 0.5 then from else to
end

-- The mood's table: the one named, else the file's default mood.
function LookApply.mood(look: Look, name: string?): Mood
	local mood = look.moods[name or look.mood]
	assert(mood, "Look.json has no mood " .. tostring(name or look.mood))
	return mood
end

-- `over` laid on `base`: kinds merged key by key, a false kind taken away, colours and numbers replaced. The rain
-- block is left to resolve.
local function overlay(base: Entries, over: Entries): Entries
	local out = table.clone(base)
	for kind, values in over do
		if kind == KINDS.RAIN then
			continue
		elseif values == false then
			out[kind] = nil
		elseif type(values) == "table" and #values == 0 and type(out[kind]) == "table" then
			out[kind] = overlay(out[kind] :: Entries, values :: Entries)
		else
			out[kind] = values
		end
	end
	return out
end

-- The mood as a style draws it: the mood itself when the style is nil or not in Look.json's styles, else the mood
-- under the style's "*" overrides and then its overrides for this mood. Under a style the rain block is the style's
-- own (the mood's block, else the "*" block), or none, so a shower never brings back the plain mood's light.
function LookApply.resolve(look: Look, name: string?, style: string?): Mood
	local mood = LookApply.mood(look, name)
	local styled = style and look.styles and look.styles[style]
	if type(styled) ~= "table" then
		return mood
	end
	local overrides = styled.overrides or {}
	local star = overrides[EVERY_MOOD]
	local own = overrides[name or look.mood]
	local out = overlay(mood :: Entries, (star or {}) :: Entries)
	if own then
		out = overlay(out, own :: Entries)
	end
	out.rain = (own and own.rain) or (star and star.rain) or nil
	return out :: Mood
end

local function styleOf(lighting: Lighting): string?
	local style = lighting:GetAttribute(Constants.STYLE_ATTRIBUTE)
	return if type(style) == "string" then style else nil
end

-- The mood `amount` (0 to 1) of the way toward its rain block, in Look.json's own values (numbers and [r, g, b]
-- colours). Only the values the block names move, and only where the mood has them. At 0, or without a rain
-- block, it is the mood itself.
function LookApply.blend(mood: Mood, amount: number): Mood
	local rain = mood.rain
	local t = math.clamp(amount, 0, 1)
	if not rain or t <= 0 then
		return mood
	end
	local kinds = mood :: Entries
	local out = table.clone(kinds)
	for kind, values in rain :: Entries do
		if RAINY[kind] and type(kinds[kind]) == "table" then
			local blended = table.clone(kinds[kind] :: Properties)
			for key, target in values :: Properties do
				if blended[key] ~= nil then
					blended[key] = mix(blended[key], target, t)
				end
			end
			out[kind] = blended
		elseif kind == KINDS.VIGNETTE and type(mood.vignette) == "number" then
			out.vignette = mix(mood.vignette, values :: Value, t)
		end
	end
	return out :: Mood
end

-- Applies a mood in a style (by default the style applied last, Lighting's Style attribute), blended as far toward
-- its rain block as Lighting's Rain attribute says.
function LookApply.apply(lighting: Lighting, look: Look, name: string?, style: string?)
	local rain = lighting:GetAttribute(Constants.RAIN_ATTRIBUTE)
	local drawn = if style ~= nil then style else styleOf(lighting)
	local mood = LookApply.blend(LookApply.resolve(look, name, drawn), if type(rain) == "number" then rain else 0)
	local kinds = mood :: Entries
	set(lighting, mood.lighting)
	for key, className in EFFECTS do
		local effectName = nameOf(className)
		local effect = lighting:FindFirstChild(effectName)
		if kinds[key] then
			if not effect then
				effect = Instance.new(className)
				effect.Name = effectName
				effect.Parent = lighting
			end
			set(effect :: Instance, kinds[key] :: Properties)
			if (effect :: Instance):IsA("PostEffect") then
				(effect :: PostEffect).Enabled = true
			end
		elseif effect then
			effect:Destroy()
		end
	end
	lighting:SetAttribute(Constants.VIGNETTE_ATTRIBUTE, mood.vignette or 0)
	lighting:SetAttribute(Constants.MOOD_ATTRIBUTE, name or look.mood)
	lighting:SetAttribute(Constants.STYLE_ATTRIBUTE, drawn)
end

-- Moves the light of the mood applied last `amount` (0 to 1) of the way toward its rain block, and records it in
-- Lighting's Rain attribute. It writes only the values the block names, so the depth of field and the rest stay as
-- they are; a mood without a rain block keeps its light.
function LookApply.rain(lighting: Lighting, look: Look, amount: number)
	lighting:SetAttribute(Constants.RAIN_ATTRIBUTE, amount)
	local name = lighting:GetAttribute(Constants.MOOD_ATTRIBUTE)
	local moodName = if type(name) == "string" then name else look.mood
	if not look.moods[moodName] then
		return
	end
	local mood = LookApply.resolve(look, moodName, styleOf(lighting))
	if not mood.rain then
		return
	end
	local blended = LookApply.blend(mood, amount)
	local kinds = blended :: Entries
	for kind, values in mood.rain :: Entries do
		if kind == KINDS.VIGNETTE then
			lighting:SetAttribute(Constants.VIGNETTE_ATTRIBUTE, blended.vignette or 0)
		elseif RAINY[kind] and type(kinds[kind]) == "table" then
			local target = if kind == KINDS.LIGHTING then lighting else lighting:FindFirstChild(nameOf(EFFECTS[kind]))
			if target then
				local only: Properties = {}
				for key in values :: Properties do
					only[key] = (kinds[kind] :: Properties)[key]
				end
				set(target, only)
			end
		end
	end
end

return LookApply
