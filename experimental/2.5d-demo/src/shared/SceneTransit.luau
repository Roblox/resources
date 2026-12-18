-- Pure entry protocol. Old or out-of-order messages cannot release a newer character or transit.
local SceneTransit = {}

-- This file keeps the protocol's codes, and its own copy of Types.SceneTransit, where another module would have a
-- Constants module and take the type from Types: a check also loads it outside Roblox with a plain `require`, and
-- there it has no `script` to reach a second module by.
type Transit = { id: number, phase: string, dark: boolean }

-- Where an entry stands: the screen going dark at a portal (COVER) or held dark at a spawn (SPAWNING), the scene
-- made ready under the dark (PREPARE), the screen coming back (REVEAL), and DONE. The server marks an entry it
-- gives up CANCELLED.
local PHASES = {
	COVER = "cover",
	SPAWNING = "spawning",
	PREPARE = "prepare",
	REVEAL = "reveal",
	DONE = "done",
	CANCELLED = "cancelled",
}

-- What the server tells a client. SYNC answers a client that asked where its entry stands, and SPAWN is never sent:
-- it is what a SYNC comes to for an entry in PREPARE that knows its destination (SceneTransit.syncKind).
local KINDS = {
	LEAVE = "leave",
	ARRIVE = "arrive",
	SPAWN = "spawn",
	SPAWN_HOLD = "spawnHold",
	RELEASE = "release",
	CANCEL = "cancel",
	SYNC = "sync",
}

-- What a client tells the server: its screen is DARK, its scene is READY, the world is VISIBLE again; or SYNC, to ask
-- where its entry stands.
local REPORTS = {
	DARK = "dark",
	READY = "ready",
	VISIBLE = "visible",
	SYNC = "sync",
}

SceneTransit.PHASES = PHASES
SceneTransit.KINDS = KINDS
SceneTransit.REPORTS = REPORTS

function SceneTransit.syncKind(phase: unknown, hasDestination: boolean): string?
	if phase == PHASES.COVER then
		return KINDS.LEAVE
	elseif phase == PHASES.SPAWNING then
		return KINDS.SPAWN_HOLD
	elseif phase == PHASES.PREPARE then
		return if hasDestination then KINDS.SPAWN else KINDS.SPAWN_HOLD
	elseif phase == PHASES.REVEAL or phase == PHASES.DONE then
		return KINDS.RELEASE
	end
	return nil
end

function SceneTransit.new(id: number, spawn: boolean): Transit
	return { id = id, phase = if spawn then PHASES.SPAWNING else PHASES.COVER, dark = spawn }
end

function SceneTransit.arrive(transit: Transit)
	if transit.phase == PHASES.COVER or transit.phase == PHASES.SPAWNING then
		transit.phase = PHASES.PREPARE
	end
end

function SceneTransit.accept(transit: Transit, kind: unknown, id: unknown): boolean
	if id ~= transit.id then
		return false
	end
	if kind == REPORTS.DARK and transit.phase == PHASES.COVER then
		transit.dark = true
		return true
	elseif kind == REPORTS.READY and transit.phase == PHASES.PREPARE then
		transit.phase = PHASES.REVEAL
		return true
	elseif kind == REPORTS.VISIBLE and transit.phase == PHASES.REVEAL then
		transit.phase = PHASES.DONE
		return true
	end
	return false
end

return SceneTransit
