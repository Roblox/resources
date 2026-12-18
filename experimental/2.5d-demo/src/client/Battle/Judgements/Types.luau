-- One judgement's word and its look: the fill from `top` to `bottom` in a `stroke` outline, how long it holds
-- (seconds), its tilt (degrees), and whether it stamps in as a slam and stands at the screen's middle.
export type Style = {
	word: string,
	top: Color3,
	bottom: Color3,
	stroke: Color3,
	hold: number,
	tilt: number,
	slam: boolean,
	centre: boolean,
	glow: Color3?,
	-- Small capitals: the first letter at size / SMALL_CAPS_SHARE, the rest at size.
	smallCaps: boolean?,
	-- A light halo round the dark stroke (a dark fill's edge), and its thickness in units.
	halo: Color3?,
}

return nil
