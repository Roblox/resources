-- The same independent vectors exercise native SHA-256 in Studio and the
-- portable implementation in headless tooling. Hashes are binary-data hashes.
local Contracts = {}
function Contracts.run(package)
	local Hash = require(package.Shared.SHA256)
	local checks = 0
	local function check(value, label)
		assert(value, "[HashContracts] " .. label)
		checks += 1
	end
	-- Generated independently with Lune serde.hash("sha256", input), including
	-- padding boundaries on both sides of a 64-byte block and native data size.
	local vectors = {
		{ 0, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" },
		{ 1, "5feceb66ffc86f38d952786c6d696c79c2dbc239dd4e91b46729d73a27fb57e9" },
		{ 7, "5f6121bc06e18e209920d57d2f16b17cc82dfc2ade1d375d6951b99c65d1b89d" },
		{ 55, "72fa96f64bf2dd082aafb08cf80ed17f5b3d2c6cd527c4b138b69506f5e5c173" },
		{ 56, "67e4026bfbe6f1cd3f40518f324bcdf4426ae00faf5a0cddeae67a0e60ecf665" },
		{ 57, "c5acf2328bc8bb46744c0d87810eb30571e953de6e4e2edc18e5e522aae917dc" },
		{ 63, "057ee79ece0b9a849552ab8d3c335fe9a5f1c46ef5f1d9b190c295728628299c" },
		{ 64, "a8ae6e6ee929abea3afcfc5258c8ccd6f85273e0d4626d26c7279f3250f77c8e" },
		{ 65, "2a6ad82f3620d3ebe9d678c812ae12312699d673240d5be8fac0910a70000d93" },
		{ 119, "d35c1f1837833831770e239839643070c6502a21b1df3b55fe81a4f7f6d33063" },
		{ 120, "b55c6052a3c9b52cfe373d8a12149b45d01df4477a91ad7c7925b0a02d8f2a30" },
		{ 121, "aaeca8c48073dfd9652536a049818c85a578dd82f9dc5050783887f2627b01c1" },
		{ 127, "946f20371660907be02a9c0b20d2e03b4ac3549456be49a1b80f64a719dfd089" },
		{ 128, "b320e85978db05134003a2914eebddd8d3b8726818f2e2c679e1898c721562a9" },
		{ 129, "2edb811dcaeedd02ce4facf443480f6ecd18dc5e21049a055c7a39c8aee8666c" },
		{ 1000, "3e918709dd35766bdbe95e5460b5ab044f883fcc1e5ff2ca705928b6ee4cb89d" },
		{ 160000, "48705161f98666a9d694f3b8e9d1bc5b842fa1ff0e85d710150616c433af9aae" },
		{ 1048576, "aca1cd027e979588d14b877b7b0cb8585ad9fec599eb45801992ee5382b3760f" },
	}
	for _, vector in ipairs(vectors) do
		local input = string.rep("0123456789abcdef", math.ceil(vector[1] / 16)):sub(1, vector[1])
		check(Hash.hex(input) == vector[2], "exact SHA-256 for " .. vector[1] .. " input bytes")
	end
	local binary = {}
	for byte = 0, 255 do
		binary[byte + 1] = string.char(byte)
	end
	check(
		Hash.hex(table.concat(binary)) == "40aff2e9d2d8922e47afd4648e6967497158785fbd1da870e7110266bf944880",
		"all binary bytes are hashed without UTF-8 conversion"
	)
	check(
		Hash.hex("雪✨ café" .. string.char(0) .. "\n")
			== "20e92f3ec333c350bd4da21b638062c1f1b451eb94271dff3eaf1f43d173be06",
		"Unicode and embedded zero/newline bytes remain exact"
	)
	for _, value in ipairs({ false, 42, {}, buffer.create(1) }) do
		check(not pcall(Hash.hex, value), "invalid input types refuse")
	end
	check(not pcall(Hash.hex), "missing input refuses")
	check(
		not pcall(Hash.hex, string.rep("x", 20000001)),
		"existing input-size limit also applies to the native provider"
	)
	print("HashContracts: " .. checks .. " exact digest assertions")
	return checks
end
return Contracts
