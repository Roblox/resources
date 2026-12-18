--!strict
-- Which look a client draws: "pixel" (the game's own) or "storybook" (the painted look the demo's ending turns to).
-- The server owns the world's style (workspace attribute Style); in Studio a dev key overrides it. Pure.
local Constants = require(script.Constants)

local StyleMap = {}

StyleMap.STYLES = Constants.STYLES
StyleMap.DEFAULT = Constants.DEFAULT_STYLE
StyleMap.PIXEL = Constants.PIXEL_STYLE
StyleMap.STORYBOOK = Constants.STORYBOOK_STYLE

local KNOWN: { [string]: boolean } = {}
for _, name in Constants.STYLES do
	KNOWN[name] = true
end

function StyleMap.known(style: unknown): boolean
	return type(style) == "string" and KNOWN[style] == true
end

-- The style to draw: the dev override if it names a style; else the world's style; else pixel.
function StyleMap.effective(world: unknown, dev: unknown): string
	if StyleMap.known(dev) then
		return dev :: string
	end
	if StyleMap.known(world) then
		return world :: string
	end
	return StyleMap.DEFAULT
end

-- `list` cut into runs of at most `size` items, in order, so a client can spread a swap over frames.
function StyleMap.chunks<T>(list: { T }, size: number): { { T } }
	assert(size >= 1, "a chunk holds at least one item")
	local out: { { T } } = {}
	for i = 1, #list, size do
		table.insert(out, table.move(list, i, math.min(i + size - 1, #list), 1, {}))
	end
	return out
end

return StyleMap
