-- Optional text-client transport. The plugin owns batch state and all import work.
return function(transferId, batch, rows)
	local http = game:GetService("HttpService")
	local endpoint = assert(game:GetService("ServerStorage"):FindFirstChild("Studio2DAuthoring"), "Activate Studio2D")
	local requestId = transferId .. "-batch-" .. batch
	task.defer(function()
		local describeId = requestId .. "-describe"
		endpoint.Request.Value = http:JSONEncode({ command = "describe", requestId = describeId })
		local untilTime = os.clock() + 15
		repeat
			task.wait(0.1)
			local ok, response = pcall(http.JSONDecode, http, endpoint.Response.Value)
			if ok and response.requestId == describeId then
				assert(response.ok, response.error)
				assert(
					table.find(response.result.endpointCommands, "input_transfer"),
					"Update Studio2D for deterministic transfer batches"
				)
				endpoint.Request.Value = http:JSONEncode({
					command = "input_transfer",
					requestId = requestId,
					editorSession = response.editorSession,
					sequence = response.nextSequence,
					transferId = transferId,
					batch = batch,
					rows = rows,
					cancel = batch == 0,
				})
				return
			end
		until os.clock() > untilTime
		warn("Studio2D transfer: describe deadline elapsed; inspect the endpoint before continuing")
	end)
	return http:JSONEncode({ transferId = transferId, batch = batch, requestId = requestId, status = "queued" })
end
