-- The world's style, owned by the server: the workspace attributes Style ("pixel" or "storybook") and StyleAt (the
-- server time at which the reveal's page covers every screen). Clients draw from them
-- (src/client/Style/StyleClient), so a late joiner lands on the same look. StyleServer.reveal() turns the page for
-- everyone; the quest's last step calls it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.GameShared
local SharedConstants = require(Shared.Constants)
local StyleConstants = require(Shared.StyleMap.Constants)
local Constants = require(script.Constants)

local StyleServer = {}

local function now(): number
	return workspace:GetServerTimeNow()
end

function StyleServer.reveal(lead: number?)
	workspace:SetAttribute(SharedConstants.STYLE_AT_ATTRIBUTE, now() + (lead or Constants.REVEAL_LEAD_SECONDS))
	workspace:SetAttribute(SharedConstants.STYLE_ATTRIBUTE, StyleConstants.STORYBOOK_STYLE)
end

function StyleServer.start()
	if workspace:GetAttribute(SharedConstants.STYLE_ATTRIBUTE) == nil then
		workspace:SetAttribute(SharedConstants.STYLE_ATTRIBUTE, StyleConstants.PIXEL_STYLE)
	end
	if workspace:GetAttribute(SharedConstants.STYLE_AT_ATTRIBUTE) == nil then
		workspace:SetAttribute(SharedConstants.STYLE_AT_ATTRIBUTE, 0)
	end
end

return StyleServer
