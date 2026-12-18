--# selene: allow(shadowing)
-- A small event. Game scripts get only Connect. The module that owns the event keeps the function
-- that fires it.
local Signal = {}
function Signal.new(spawn)
	local callbacks, serial, closed = {}, 0, false
	spawn = spawn or function(callback, ...)
		task.spawn(callback, ...)
	end
	local event = {}
	function event:Connect(callback)
		assert(not closed, "Event is closed")
		assert(type(callback) == "function", "Callback must be a function")
		serial += 1
		local token = serial
		local connection = { Connected = true }
		function connection:Disconnect()
			if not self.Connected then
				return
			end
			self.Connected = false
			callbacks[token] = nil
		end
		callbacks[token] = { callback = callback, connection = connection }
		return connection
	end
	local owner = { Event = table.freeze(event) }
	function owner:fire(...)
		if closed then
			return
		end
		local args = table.pack(...)
		local tokens = {}
		for token in pairs(callbacks) do
			table.insert(tokens, token)
		end
		table.sort(tokens)
		for _, token in ipairs(tokens) do
			local entry = callbacks[token]
			if entry then
				spawn(function()
					if closed or not entry.connection.Connected then
						return
					end
					local ok, problem = xpcall(function()
						entry.callback(table.unpack(args, 1, args.n))
					end, debug.traceback)
					if not ok then
						warn("Studio2D callback: " .. tostring(problem))
					end
				end)
			end
		end
	end
	function owner:destroy()
		if closed then
			return
		end
		closed = true
		for _, entry in pairs(callbacks) do
			entry.connection.Connected = false
		end
		callbacks = {}
	end
	return owner
end
return Signal
