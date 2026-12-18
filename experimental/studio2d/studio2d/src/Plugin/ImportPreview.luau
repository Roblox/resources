--# selene: allow(shadowing)
-- Shows and plays art in Import review. It draws from the picked file's own pixels, so a preview
-- needs no upload and saves nothing.
local AssetService = game:GetService("AssetService")

local U = require(script.Parent.Parent.Shared.Util)
local Library = require(script.Parent.Parent.Shared.Library)
local Preview = {}
function Preview.new(source, slices, frames, loop)
	U.list(frames, 1, 128, "Preview frames")
	assert(loop == "loop" or loop == "once" or loop == "pingpong", "Invalid preview loop")
	local w, h = 1, 1
	for _, frame in ipairs(frames) do
		assert(U.integer(frame.ms, 1, 60000), "Invalid preview duration")
		local p = assert(slices[frame.slice], "Preview frame is missing").pixels
		assert(U.integer(p.size.w, 1, 1024) and U.integer(p.size.h, 1, 1024), "Preview frames must fit 1024 pixels")
		w, h = math.max(w, p.size.w), math.max(h, p.size.h)
		if p.kind == "crop" then
			local r, t = p.rect, p.trim
			assert(
				U.integer(r.x, 0, source.width - 1)
					and U.integer(r.y, 0, source.height - 1)
					and U.integer(r.w, 1, source.width - r.x)
					and U.integer(r.h, 1, source.height - r.y),
				"Preview crop is outside source pixels"
			)
			assert(
				U.integer(t.x, 0, p.size.w - r.w) and U.integer(t.y, 0, p.size.h - r.h),
				"Preview trim is outside the frame"
			)
		else
			assert(p.kind == "empty", "Unsupported preview pixels")
		end
	end
	local pixels = buffer.create(w * h * 4)
	local size = Vector2.new(w, h)
	local image = AssetService:CreateEditableImage({ Size = size })
	assert(image, "Local animation preview allocation failed")
	local self = { image = image, width = w, height = h }
	local ended, last = false, nil
	function self:destroy()
		if not ended then
			ended = true
			image:Destroy()
		end
	end
	function self:step(seconds)
		assert(not ended, "Preview is closed")
		local frame, index = Library.sample(frames, loop, seconds)
		if frame.slice ~= last then
			local ok, problem = pcall(function()
				buffer.fill(pixels, 0, 0)
				local p = slices[frame.slice].pixels
				if p.kind == "crop" then
					local r, t = p.rect, p.trim
					for y = 0, r.h - 1 do
						buffer.copy(
							pixels,
							((y + t.y) * w + t.x) * 4,
							source.pixels,
							((y + r.y) * source.width + r.x) * 4,
							r.w * 4
						)
					end
				end
				image:WritePixelsBuffer(Vector2.zero, size, pixels)
			end)
			if not ok then
				self:destroy()
				error(problem, 0)
			end
			last = frame.slice
		end
		return index
	end
	self:step(0)
	return self
end
-- Shared source/bound-image presenter. Uses fractional GUI positioning so pivots
-- do not drift when differently trimmed frames have half-pixel registrations.
function Preview.present(parent, slices, frames, loop, resolve)
	U.list(frames, 1, 128, "Preview frames")
	local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
	for _, frame in ipairs(frames) do
		local s = assert(slices[frame.slice], "Preview frame missing")
		local p, pivot = s.pixels, Library.pivot(s)
		left, top = math.min(left, -pivot.x), math.min(top, -pivot.y)
		right, bottom = math.max(right, p.size.w - pivot.x), math.max(bottom, p.size.h - pivot.y)
	end
	local view = Instance.new("ImageLabel")
	view.BackgroundTransparency = 1
	view.ResampleMode = Enum.ResamplerMode.Pixelated
	view.Parent = parent
	local result, index, ended = {}, nil, false
	function result:show(nextIndex)
		assert(not ended, "Preview closed")
		index = nextIndex
		local slice = slices[frames[index].slice]
		local p, pivot = slice.pixels, Library.pivot(slice)
		view.Visible = p.kind == "crop" and not slice.removed
		if not view.Visible then
			return index
		end
		local art = resolve(slice)
		if art.content then
			view.ImageContent = art.content
		else
			view.Image = art.image or ""
		end
		view.ImageRectOffset = Vector2.new(art.rect.x, art.rect.y)
		view.ImageRectSize = Vector2.new(art.rect.w, art.rect.h)
		local size = parent.AbsoluteSize
		local scale = math.min(size.X / math.max(1, right - left), size.Y / math.max(1, bottom - top))
		view.Size = UDim2.fromScale(p.rect.w * scale / math.max(1, size.X), p.rect.h * scale / math.max(1, size.Y))
		view.Position = UDim2.fromScale(
			((size.X - (right - left) * scale) / 2 + (p.trim.x - pivot.x - left) * scale) / math.max(1, size.X),
			((size.Y - (bottom - top) * scale) / 2 + (p.trim.y - pivot.y - top) * scale) / math.max(1, size.Y)
		)
		return index
	end
	function result:step(seconds)
		local _, nextIndex = Library.sample(frames, loop, seconds)
		if nextIndex ~= index then
			self:show(nextIndex)
		end
		return nextIndex
	end
	local resize = parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if index and not ended then
			result:show(index)
		end
	end)
	function result:destroy()
		if ended then
			return
		end
		ended = true
		resize:Disconnect()
		view:Destroy()
	end
	local ok, problem = pcall(result.step, result, 0)
	if not ok then
		result:destroy()
		error(problem, 0)
	end
	return result
end
return Preview
