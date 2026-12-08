--!strict
-- Skating styles players can choose from, and the published animation and sound assets skating uses.
-- A player's style is the "SkatingStyle" attribute on their Player. UIs change it by firing
-- ReplicatedStorage.SetSkatingStyle with a style name; PlayerSettings validates, applies and saves it.
-- Asset IDs are also recorded in roblox/published_assets.json.

export type Style = {
	name: string,
	displayName: string,
	description: string,
	walk: string,
	run: string,
	sprint: string, -- blended in over the run while sprinting; same length as run
	jump: string, -- jumping pirouette, from takeoff through the landing
	preview: string?, -- image for pickers, rendered by blender/style_previews.py
	pushPitch: number, -- push carve sounds: playback speed and loudness for this style
	pushVolume: number,
}

local function asset(id: number): string
	return "rbxassetid://" .. id
end

local SkatingStyles = {}

SkatingStyles.DEFAULT = "Graceful"
SkatingStyles.ORDER = { "Graceful", "Speed", "Casual", "Showtime" }

SkatingStyles.styles = {
	Graceful = {
		name = "Graceful",
		displayName = "Graceful",
		description = "Figure-skating strokes with long glides and flowing arms.",
		walk = asset(117303953471327),
		run = asset(82396474658640),
		sprint = asset(136787815187019),
		jump = asset(96966076872370),
		preview = asset(82755499701255),
		pushPitch = 1,
		pushVolume = 0.7,
	},
	Speed = {
		name = "Speed",
		displayName = "Speed",
		description = "A racer's crouch with long sideways pushes and a big arm swing.",
		walk = asset(74975921041369),
		run = asset(139047442408744),
		sprint = asset(106411503927239),
		jump = asset(125701651097589),
		preview = asset(102803520337716),
		pushPitch = 0.9,
		pushVolume = 0.9,
	},
	Casual = {
		name = "Casual",
		displayName = "Casual",
		description = "Relaxed and upright, with short easy pushes and loose arms.",
		walk = asset(73092341463680),
		run = asset(115881617682298),
		sprint = asset(117097933997564),
		jump = asset(103706107333612),
		preview = asset(117323114800236),
		pushPitch = 1.1,
		pushVolume = 0.5,
	},
	Showtime = {
		name = "Showtime",
		displayName = "Showtime",
		description = "Ice-dance flair: deep pushes, arabesque glides, arms sweeping overhead.",
		walk = asset(99612292260091),
		run = asset(83076297002633),
		sprint = asset(113920755737022),
		jump = asset(114597419952289),
		preview = asset(117758169541428),
		pushPitch = 0.95,
		pushVolume = 0.8,
	},
} :: { [string]: Style }

-- One-shot moves, each paired with a sound laid out on the same timeline as the animation, so
-- starting both together keeps every tap and whoosh in sync.
SkatingStyles.idleFidgets = {
	{ animation = asset(107254661309335), sound = asset(104787520867127) }, -- blade check
	{ animation = asset(112900552717622), sound = asset(86102698079543) }, -- warm hands
	{ animation = asset(137519711529488), sound = asset(104430743670524) }, -- spin
}
SkatingStyles.pirouette = { animation = asset(134427475328275), sound = asset(115779171060122) }

SkatingStyles.sounds = {
	glide = asset(109336567011181),
	pushes = { asset(129595123382321), asset(100312680758307), asset(123091709559176) },
	toeTap = asset(80809241435250),
	wind = asset(112833351499268),
	aurora = asset(77400824004257),
	iceSing = { asset(111573227626766), asset(101527945929599), asset(85450826143215) },
	iceBoom = { asset(132427985153154), asset(133091396907699) },
}

function SkatingStyles.get(name: any): Style
	return SkatingStyles.styles[name] or SkatingStyles.styles[SkatingStyles.DEFAULT]
end

-- Style for a walk or run animation ID, for recognizing locomotion tracks on any character
function SkatingStyles.styleForAnimation(animationId: string): Style?
	for _, style in SkatingStyles.styles do
		if style.walk == animationId or style.run == animationId then
			return style
		end
	end
	return nil
end

return SkatingStyles
