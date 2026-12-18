-- Runs the agent endpoint's requests one at a time and keeps a limited number of answers. A
-- request that is sent again gets its kept answer. It never runs twice, also after its answer is
-- dropped.
local U = require(script.Parent.Parent.Shared.Util)
local Queue = {}
-- A metatable class. In new code, prefer a plain table of data and functions that take it as an
-- argument, because a metatable makes code harder to debug. See studio2d/DEVELOPMENT.md, Metatables.
Queue.__index = Queue
function Queue.new(options)
	return setmetatable({ options = options, sequence = 0, queue = {}, pending = {}, answers = {}, order = {} }, Queue)
end
function Queue:emit(id, value)
	value.nextSequence = self.sequence + 1
	local ok, answer = pcall(self.options.emit, id, value)
	if ok then
		self.deliveryProblem = nil
		return answer
	end
	self.deliveryProblem = tostring(answer)
	if self.options.deliveryError then
		pcall(self.options.deliveryError, self.deliveryProblem)
	end
	return nil
end
function Queue:publish(id, work)
	work.answer = self:emit(id, work.payload)
	if work.answer ~= nil then
		work.payload = nil
	end
end
function Queue:receive(bytes)
	if self.destroyed or bytes == "" then
		return
	end
	local valid, request = pcall(function()
		assert(type(bytes) == "string" and #bytes <= 32768, "Request exceeds 32 KiB")
		local r = self.options.decode(bytes)
		assert(type(r) == "table" and U.id(r.requestId), "A request object with a stable requestId is required")
		assert(type(r.command) == "string", "Command is required")
		return r
	end)
	if not valid then
		self:emit("invalid", { ok = false, error = tostring(request) })
		return
	end
	local id = request.requestId
	local previous = self.answers[id] or self.pending[id]
	if previous then
		if previous.bytes ~= bytes then
			self:emit(id, { ok = false, error = "Request ID reused with different contents" })
		elseif self.pending[id] then
			return
		elseif previous.answer then
			local ok, problem = pcall(self.options.replay, previous.answer, id, self.sequence + 1)
			if not ok then
				self.deliveryProblem = tostring(problem)
			end
		elseif previous.payload then
			self:publish(id, previous)
		end
		return
	end
	if U.count(self.pending) >= 32 then
		self:emit(id, { ok = false, error = "Request queue is full; retry after pending work completes" })
		return
	end
	local work = { request = request, bytes = bytes }
	self.pending[id] = work
	table.insert(self.queue, work)
	if self.running then
		return
	end
	self.running = true
	while not self.destroyed and #self.queue > 0 do
		local current = table.remove(self.queue, 1)
		local r = current.request
		local ok, result = pcall(function()
			if r.command ~= "describe" then
				assert(r.editorSession == self.options.session(), "Editor session changed; call describe")
				assert(U.integer(r.sequence, 1, 2 ^ 53 - 1), "The next request sequence is required; call describe")
				assert(
					r.sequence == self.sequence + 1,
					if r.sequence <= self.sequence
						then "Request sequence is consumed; its response expired"
						else "Request sequence has a gap; call describe"
				)
				self.sequence = r.sequence
			end
			return self.options.dispatch(r, current)
		end)
		if self.destroyed then
			break
		end
		-- Remember execution before publishing; failed publication never re-runs it.
		current.payload = if ok then { ok = true, result = result } else { ok = false, error = tostring(result) }
		self.answers[r.requestId] = current
		current.request = nil
		current.plan = nil
		table.insert(self.order, r.requestId)
		if #self.order > 128 then
			self.answers[table.remove(self.order, 1)] = nil
		end
		self:publish(r.requestId, current)
		self.pending[r.requestId] = nil
	end
	self.running = false
end
function Queue:destroy()
	self.destroyed = true
	self.queue = {}
	self.pending = {}
	self.answers = {}
	self.order = {}
end
return Queue
