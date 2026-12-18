-- Play and the Walk preview read the player's keys only here. Keys are code, not saved data.
local PlayerInput = {}
PlayerInput.bindings = table.freeze({
	up = table.freeze({ "W", "Up" }),
	down = table.freeze({ "S", "Down" }),
	left = table.freeze({ "A", "Left" }),
	right = table.freeze({ "D", "Right" }),
	jump = table.freeze({ "Space" }),
	interact = table.freeze({ "E" }),
})
function PlayerInput.bound(action, keyName)
	return table.find(PlayerInput.bindings[action], keyName) ~= nil
end
-- held maps a KeyCode name to the InputObject of the press that holds it. Roblox can deliver one
-- press to several GUI objects and reuse a keyboard InputObject for the next press of its key, so
-- object identity marks a press only between its Begin and its End.
-- Returns false for another delivery of the press that already holds the key.
function PlayerInput.press(held, input)
	local keyName = input.KeyCode.Name
	if held[keyName] == input then
		return false
	end
	held[keyName] = input
	return true
end
-- Clears the key that input ends only while input holds it, so a late end of an earlier press
-- cannot clear a newer press. Returns whether input still holds another key.
function PlayerInput.release(held, input)
	local keyName = input.KeyCode.Name
	if held[keyName] == input then
		held[keyName] = nil
	end
	for _, owner in pairs(held) do
		if owner == input then
			return true
		end
	end
	return false
end
-- held maps a KeyCode name to a truthy value while that key is held.
function PlayerInput.down(held, action)
	for _, keyName in ipairs(PlayerInput.bindings[action]) do
		if held[keyName] then
			return true
		end
	end
	return false
end
function PlayerInput.intent(held)
	local function axis(minus, plus)
		return (if PlayerInput.down(held, plus) then 1 else 0) - (if PlayerInput.down(held, minus) then 1 else 0)
	end
	return { x = axis("left", "right"), y = axis("up", "down"), jump = PlayerInput.down(held, "jump") }
end
return PlayerInput
