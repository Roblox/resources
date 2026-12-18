-- Independent byte comparison invoked by the Pillow/zlib oracle.
local fs = require("@lune/fs")
local process = require("@lune/process")
local H = require("./Harness")
local package, load = H.loadPackage()
local PNG = load(package.Plugin.PixelPNG)
local source = fs.readFile(assert(process.args[1], "PNG path required"))
if process.args[2] == "reject" then
	local ok = pcall(PNG.decode, source)
	assert(not ok, "Malformed PNG was accepted")
else
	local decoded = PNG.decode(source)
	local expected = fs.readFile(assert(process.args[2], "RGBA byte path required"))
	assert(buffer.tostring(decoded.pixels) == expected, "Decoded RGBA bytes differ from Pillow")
	print(decoded.width, decoded.height)
end
