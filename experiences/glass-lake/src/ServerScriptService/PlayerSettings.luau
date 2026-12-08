--!strict
-- Each player's chosen settings, kept as Player attributes: the skating style (applied here from
-- ReplicatedStorage.SetSkatingStyle) and the carve color (applied by CarveServer from SetCarveColor).
-- A setting the player has never picked starts random each visit; once they pick one it's saved to a
-- data store and restored on later visits. WorldHintSeen is kept the same way: false until SkateHUD
-- reports through SeenWorldHint that the World button's call to action has been seen, then true for good.

local PlayerSettings = {}
local started = false

function PlayerSettings.start()
	if started then
		return
	end
	started = true

	local DataStoreService = game:GetService("DataStoreService")
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")

	local CarveStyle = require(ReplicatedStorage:WaitForChild("CarveStyle"))
	local SkatingStyles = require(ReplicatedStorage:WaitForChild("SkatingStyles"))
	local setSkatingStyle = ReplicatedStorage:WaitForChild("SetSkatingStyle") :: RemoteEvent
	local setCarveColor = ReplicatedStorage:WaitForChild("SetCarveColor") :: RemoteEvent
	local seenWorldHint = ReplicatedStorage:WaitForChild("SeenWorldHint") :: RemoteEvent

	local STORE_NAME = "PlayerSettings"
	local SAVE_INTERVAL = 6 -- seconds between writes for one player; picks in between share one save
	local LOAD_ATTEMPTS = 3
	local SAVE_ATTEMPTS = 3
	local MIN_STYLE_CHANGE_INTERVAL = 0.5

	type Setting = { valid: (any) -> boolean, random: () -> any }
	type State = {
		loaded: boolean,
		picked: { [string]: any }, -- values picked this visit, by attribute name
		unsaved: { [string]: any },
		lastSave: number,
		saveQueued: boolean,
		-- One write at a time per player; picks made during it are written straight after
		saving: boolean,
		saveAgain: boolean,
		lastStyleChange: number,
	}

	local random = Random.new()
	local SETTINGS: { [string]: Setting } = {
		SkatingStyle = {
			valid = function(value)
				return typeof(value) == "string" and SkatingStyles.styles[value] ~= nil
			end,
			random = function()
				return SkatingStyles.ORDER[random:NextInteger(1, #SkatingStyles.ORDER)]
			end,
		},
		CarveColor = {
			valid = function(value)
				return typeof(value) == "number" and value % 1 == 0 and CarveStyle.PALETTE[value] ~= nil
			end,
			random = function()
				return random:NextInteger(1, #CarveStyle.PALETTE)
			end,
		},
		WorldHintSeen = {
			valid = function(value)
				return typeof(value) == "boolean"
			end,
			random = function()
				return false
			end,
		},
	}

	local storeOk, store = pcall(DataStoreService.GetDataStore, DataStoreService, STORE_NAME)
	if not storeOk then
		warn("PlayerSettings: data store unavailable, so choices won't be remembered:", store)
	end

	local states: { [Player]: State } = {}
	local savesInFlight = 0

	local function storeKey(player: Player): string
		return "player_" .. player.UserId
	end

	-- Merges this player's unsaved picks into their stored record, retrying a failed write. A departing player's
	-- state is held here until its write is done, and shutdown waits on every write in flight
	local function save(player: Player, state: State)
		if not storeOk or next(state.unsaved) == nil then
			return
		end
		if state.saving then
			state.saveAgain = true
			return
		end
		state.saving = true
		savesInFlight += 1
		repeat
			state.saveAgain = false
			local changes = state.unsaved
			state.unsaved = {}
			state.lastSave = os.clock()
			local ok, err
			for attempt = 1, SAVE_ATTEMPTS do
				ok, err = pcall(function()
					store:UpdateAsync(storeKey(player), function(old)
						local record = if type(old) == "table" then old else {}
						for name, value in changes do
							record[name] = value
						end
						return record
					end)
				end)
				if ok then
					break
				elseif attempt < SAVE_ATTEMPTS then
					task.wait(attempt)
				end
			end
			if not ok then
				warn("PlayerSettings: couldn't save settings for", player.Name, err)
				-- Kept for the next save, unless a newer pick replaced them
				for name, value in changes do
					if state.unsaved[name] == nil then
						state.unsaved[name] = value
					end
				end
				break
			end
		until not state.saveAgain or next(state.unsaved) == nil
		savesInFlight -= 1
		state.saving = false
	end

	local function queueSave(player: Player, state: State)
		if state.saveQueued or not state.loaded then
			return
		end
		state.saveQueued = true
		task.delay(math.max(0, SAVE_INTERVAL - (os.clock() - state.lastSave)), function()
			state.saveQueued = false
			if states[player] == state then
				save(player, state)
			end
		end)
	end

	local function recordPick(player: Player, name: string, value: any)
		local state = states[player]
		if not state then
			return
		end
		state.picked[name] = value
		state.unsaved[name] = value
		queueSave(player, state)
	end

	local function loadSaved(player: Player): { [string]: any }?
		if not storeOk then
			return nil
		end
		for attempt = 1, LOAD_ATTEMPTS do
			local ok, result = pcall(store.GetAsync, store, storeKey(player))
			if ok then
				return if type(result) == "table" then result else {}
			end
			if attempt == LOAD_ATTEMPTS then
				warn("PlayerSettings: couldn't load settings for", player.Name, result)
			else
				task.wait(attempt)
			end
		end
		return nil
	end

	local function onPlayerAdded(player: Player)
		local state: State = {
			loaded = false,
			picked = {},
			unsaved = {},
			lastSave = -math.huge,
			saveQueued = false,
			saving = false,
			saveAgain = false,
			lastStyleChange = -math.huge,
		}
		states[player] = state
		local saved = loadSaved(player)
		if states[player] ~= state then
			return
		end
		for name, setting in SETTINGS do
			-- A pick made while loading wins over the saved or random value
			if state.picked[name] == nil then
				local value = saved and saved[name]
				player:SetAttribute(name, if setting.valid(value) then value else setting.random())
			end
		end
		state.loaded = true
		queueSave(player, state)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		local state = states[player]
		states[player] = nil
		if state then
			save(player, state)
		end
	end)

	-- Players leaving at shutdown start their saves from PlayerRemoving, so wait on every save in flight
	game:BindToClose(function()
		for player, state in states do
			task.spawn(save, player, state)
		end
		local deadline = os.clock() + 25
		repeat
			task.wait(0.1)
		until savesInFlight == 0 or os.clock() > deadline
	end)

	setSkatingStyle.OnServerEvent:Connect(function(player, styleName)
		local state = states[player]
		if not state or not SETTINGS.SkatingStyle.valid(styleName) then
			return
		end
		local now = os.clock()
		if now - state.lastStyleChange < MIN_STYLE_CHANGE_INTERVAL then
			return
		end
		state.lastStyleChange = now
		player:SetAttribute("SkatingStyle", styleName)
		recordPick(player, "SkatingStyle", styleName)
	end)

	-- CarveServer applies the color; this only remembers it
	setCarveColor.OnServerEvent:Connect(function(player, index)
		if SETTINGS.CarveColor.valid(index) then
			recordPick(player, "CarveColor", index)
		end
	end)

	seenWorldHint.OnServerEvent:Connect(function(player)
		if player:GetAttribute("WorldHintSeen") ~= true then
			player:SetAttribute("WorldHintSeen", true)
			recordPick(player, "WorldHintSeen", true)
		end
	end)
end

return PlayerSettings
