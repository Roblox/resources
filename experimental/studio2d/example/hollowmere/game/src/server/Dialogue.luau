local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.RpgShared
local Protocol = require(Shared.Protocol)
local Types = require(Shared.Types)
local Net = require(script.Parent.Net)

local Dialogue = {}

local pending: { [Player]: any } = {}
local sequence = 0

-- onDone receives the chosen id, or nil when the player only read the lines.
function Dialogue.open(
	player: Player,
	speaker: Types.Speaker,
	lines: { string },
	choices: { Types.Choice }?,
	onDone: ((string?) -> ())?
)
	sequence += 1
	local id = tostring(sequence)
	pending[player] = { id = id, choices = choices, onDone = onDone }
	Net.send(player, Protocol.events.dialogue, {
		id = id,
		speaker = speaker.name,
		portrait = speaker.portrait,
		lines = lines,
		choices = choices,
	})
end

function Dialogue.choose(player: Player, payload)
	local open = pending[player]
	if type(payload) ~= "table" or not open or payload.dialogue ~= open.id then
		return
	end
	pending[player] = nil
	local choice = nil
	for _, option in ipairs(open.choices or {}) do
		if option.id == payload.choice then
			choice = option.id
		end
	end
	if open.onDone then
		open.onDone(choice)
	end
end

function Dialogue.peek(player: Player)
	return pending[player]
end

function Dialogue.remove(player: Player)
	pending[player] = nil
end

return Dialogue
