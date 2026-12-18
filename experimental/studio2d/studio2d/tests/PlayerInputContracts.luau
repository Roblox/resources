-- The shared player keys and the movement intent they make.
local Tests = {}
function Tests.run(package)
	local PlayerInput = require(package.Shared.PlayerInput)
	local n = 0
	local function check(value, message)
		n += 1
		assert(value, message)
	end
	local function intent(...)
		local held = {}
		for _, keyName in ipairs({ ... }) do
			held[keyName] = true
		end
		return PlayerInput.intent(held)
	end
	local function same(a, b)
		return a.x == b.x and a.y == b.y and a.jump == b.jump
	end
	check(same(intent(), { x = 0, y = 0, jump = false }), "No held key makes no intent")
	for keyName, expected in pairs({
		W = { x = 0, y = -1 },
		Up = { x = 0, y = -1 },
		S = { x = 0, y = 1 },
		Down = { x = 0, y = 1 },
		A = { x = -1, y = 0 },
		Left = { x = -1, y = 0 },
		D = { x = 1, y = 0 },
		Right = { x = 1, y = 0 },
	}) do
		check(same(intent(keyName), { x = expected.x, y = expected.y, jump = false }), keyName .. " moves its way")
	end
	check(same(intent("W", "D"), { x = 1, y = -1, jump = false }), "Two held keys make a diagonal")
	check(same(intent("W", "Up", "D", "Right"), { x = 1, y = -1, jump = false }), "Both keys of one way count once")
	check(same(intent("A", "D", "W", "S"), { x = 0, y = 0, jump = false }), "Opposite keys cancel")
	check(same(intent("Space"), { x = 0, y = 0, jump = true }), "Space holds Jump")
	check(PlayerInput.bound("interact", "E") and not PlayerInput.bound("interact", "Space"), "Interact has its own key")
	check(table.isfrozen(PlayerInput.bindings.up), "Callers cannot change the shared keys")

	local function key(name)
		return { KeyCode = Enum.KeyCode[name] }
	end
	local held = {}
	local w, d = key("W"), key("D")
	check(PlayerInput.press(held, w) and held.W == w, "A press holds its key")
	check(not PlayerInput.press(held, w), "Another delivery of a held press is not a new press")
	check(not PlayerInput.release(held, w) and held.W == nil, "Its end clears the key")
	check(PlayerInput.press(held, w) and held.W == w, "The same object begins a new press after its end")
	local later = key("W")
	check(PlayerInput.press(held, later) and held.W == later, "A new object for a held key takes the key over")
	PlayerInput.release(held, w)
	check(held.W == later, "A late end of the earlier press leaves the newer press held")
	PlayerInput.press(held, d)
	check(same(PlayerInput.intent(held), { x = 1, y = -1, jump = false }), "Held presses make the intent")
	PlayerInput.release(held, later)
	check(held.W == nil and held.D == d, "Ending one key keeps the other held")
	local shared = key("A")
	PlayerInput.press(held, shared)
	shared.KeyCode = Enum.KeyCode.S
	PlayerInput.press(held, shared)
	shared.KeyCode = Enum.KeyCode.A
	check(PlayerInput.release(held, shared) and held.S == shared, "An object that still holds a key keeps its watch")
	shared.KeyCode = Enum.KeyCode.S
	check(not PlayerInput.release(held, shared) and held.S == nil, "Its last end releases the watch")
	return n
end
return Tests
