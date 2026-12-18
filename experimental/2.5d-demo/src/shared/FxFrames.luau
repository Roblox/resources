--!strict
-- Which frame of an effect book (FxArt.json) shows at a moment, and how long the book plays. A book plays at its
-- `fps`, or, when it has `durations` (seconds, one a frame: frames held unevenly, from an edit in Aseprite),
-- each frame for its own time; such a book's fps is its frames over its length, so code that
-- reads frames / fps still gets its length. Pure: no Roblox API.
local FxFrames = {}

export type Timed = { frames: number, fps: number, durations: { number }? }

-- How long the book plays one time, in seconds at normal speed.
function FxFrames.length(book: Timed): number
	local durations = book.durations
	if not durations then
		return book.frames / book.fps
	end
	local total = 0
	for _, duration in durations do
		total += duration
	end
	return total
end

-- When the last frame starts, in seconds from the book's start.
function FxFrames.lastStart(book: Timed): number
	local durations = book.durations
	if not durations then
		return math.max(0, (book.frames - 1) / book.fps)
	end
	return FxFrames.length(book) - durations[#durations]
end

-- The frame `t` seconds in, from 0, without wrapping: book.frames or more once the book has played through.
function FxFrames.index(book: Timed, t: number): number
	local durations = book.durations
	if not durations then
		return math.floor(t * book.fps)
	end
	local ends = 0
	for i, duration in durations do
		ends += duration
		if t < ends then
			return i - 1
		end
	end
	return book.frames
end

-- The frame `t` seconds in, from 0, as a loop shows it: past the end it starts again.
function FxFrames.at(book: Timed, t: number): number
	if not book.durations then
		return math.floor(t * book.fps) % book.frames
	end
	local length = FxFrames.length(book)
	return math.min(FxFrames.index(book, t % length), book.frames - 1)
end

return FxFrames
