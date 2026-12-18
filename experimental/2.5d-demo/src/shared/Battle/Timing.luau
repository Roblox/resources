-- Judges timed presses. An offset is the press's time minus the hit's time, in
-- seconds; a window is a half width, its edges included. Pure: numbers in, words out.
local Constants = require(script.Parent.Constants)
local Types = require(script.Parent.Types)

local Timing = {}

local JUDGEMENTS = Constants.JUDGEMENTS
local PRESSES = Constants.PRESSES

-- Float subtraction must not move a press that lies on a window's edge out of the window.
local EDGE = 1e-9

-- A defence press. Each kind counts only in its own window: a "parry" press is a parry inside the parry
-- window and a miss outside it, even inside the dodge window; a "dodge" press is a dodge inside the dodge
-- window. No press (offset nil) or any other kind is a miss.
function Timing.defend(kind: Types.PressKind?, offset: number?, windows: Types.Windows): Types.Judgement
	if offset == nil then
		return JUDGEMENTS.MISS
	end
	local distance = math.abs(offset)
	if kind == PRESSES.PARRY then
		return if distance <= windows.parry + EDGE then JUDGEMENTS.PARRY else JUDGEMENTS.MISS
	elseif kind == PRESSES.DODGE then
		return if distance <= windows.dodge + EDGE then JUDGEMENTS.DODGE else JUDGEMENTS.MISS
	end
	return JUDGEMENTS.MISS
end

-- An attack beat: "perfect" inside the perfect window, "good" inside the good window, otherwise "miss".
function Timing.beat(offset: number?, beats: Types.Beats): Types.Judgement
	if offset == nil then
		return JUDGEMENTS.MISS
	end
	local distance = math.abs(offset)
	if distance <= beats.perfect + EDGE then
		return JUDGEMENTS.PERFECT
	elseif distance <= beats.good + EDGE then
		return JUDGEMENTS.GOOD
	end
	return JUDGEMENTS.MISS
end

local function counts(hit: Types.Hit, press: Types.Press): boolean
	if hit.windows then
		return press.kind == PRESSES.PARRY or press.kind == PRESSES.DODGE
	end
	return press.kind == nil or press.kind == PRESSES.ATTACK
end

local function closes(hit: Types.Hit): number
	return hit.at + (if hit.windows then hit.windows.dodge else hit.beats.good) + EDGE
end

-- Judges every hit of one action from the presses made during it, as {[hit index] = judgement}. hits are a
-- plan's hits (each with `at` and `windows` or `beats`); presses are { at, kind } with `at` in seconds from
-- the action's start and kind "parry", "dodge" or "attack". Each hit time owns a range: from the close of
-- the previous hit's widest window (for the first, from the action's start) to the close of its own. The
-- first press of a matching kind in that range decides the hit, and later presses in the range do nothing,
-- so an early press (a feint's bait) spends the hit. Hits that share a time share one judgement.
function Timing.judge(hits: { Types.Hit }, presses: { Types.Press }): Types.Judgements
	local times: { number } = {}
	local first: { [number]: Types.Hit } = {}
	for _, hit in hits do
		if not first[hit.at] then
			first[hit.at] = hit
			table.insert(times, hit.at)
		end
	end
	table.sort(times)
	local ordered = table.clone(presses)
	table.sort(ordered, function(a: Types.Press, b: Types.Press)
		return a.at < b.at
	end)
	local byTime: { [number]: Types.Judgement } = {}
	local open = 0
	local nextPress = 1
	for _, at in times do
		local hit = first[at]
		local close = closes(hit)
		local chosen: Types.Press? = nil
		while nextPress <= #ordered and ordered[nextPress].at <= close do
			local press = ordered[nextPress]
			if chosen == nil and press.at >= open and counts(hit, press) then
				chosen = press
			end
			nextPress += 1
		end
		if chosen == nil then
			byTime[at] = JUDGEMENTS.MISS
		elseif hit.windows then
			byTime[at] = Timing.defend(chosen.kind, chosen.at - at, hit.windows)
		else
			byTime[at] = Timing.beat(chosen.at - at, hit.beats)
		end
		open = close
	end
	local judgements: Types.Judgements = {}
	for index, hit in hits do
		judgements[index] = byTime[hit.at]
	end
	return judgements
end

return Timing
