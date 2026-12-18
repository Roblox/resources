-- Reads the saved project's entries from the Instances in the place. It only reads. The editor's
-- Plugin/Storage.luau is the one writer.
local Codec = require(script.Parent.Codec)
local Store = {}
function Store.entries(root, pendingId)
	if not root then
		return nil
	end
	assert(root:IsA("Folder"), "Studio2DProject must be a Folder")
	local marker = root:FindFirstChild("PendingCommit")
	assert(
		not marker or (pendingId and marker:IsA("StringValue") and marker.Value == pendingId),
		"Interrupted Studio2D commit; recover its preimage before loading"
	)
	local format = root:FindFirstChild("Format")
	assert(
		format and format:IsA("StringValue") and format.Value == "9",
		"Unsupported project format; fresh Studio2D 2.0 projects only"
	)
	local entries = {}
	local function walk(parent, prefix)
		local names = {}
		for _, node in ipairs(parent:GetChildren()) do
			assert(not names[node.Name], "Duplicate storage name: " .. prefix .. node.Name)
			names[node.Name] = true
			if parent == root and node == marker then
				continue
			end
			local path = prefix .. node.Name
			if node:IsA("Folder") then
				walk(node, path .. "/")
			else
				assert(node:IsA("StringValue") and #node.Value <= Codec.entryBytes, "Invalid storage entry: " .. path)
				entries[path] = node.Value
			end
		end
	end
	walk(root, "")
	return entries
end
return Store
