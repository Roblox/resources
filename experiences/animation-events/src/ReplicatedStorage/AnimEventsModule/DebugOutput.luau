--!strict

local DebugOutput = {}

function DebugOutput.new(prefix: string): (...any) -> ()
	return function(...: any)
		-- Toggled at runtime by a boolean "DebugOutput" attribute on Workspace
		if workspace:GetAttribute("AnimEventsDebugOutput") ~= true then
			return
		end
		print(prefix, ...)
	end
end

return DebugOutput