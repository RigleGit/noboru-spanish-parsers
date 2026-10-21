MangaTV = Parser:new("MangaTV", "https://mangatv.net", "ESP", "MANGATVESP", 2)

local JPEG_PROXY = "https://wsrv.nl/?url="
local BASE64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local function urlEncode(value)
	return tostring(value):gsub("([^%w%-_%.~])", function(char)
		return string.format("%%%02X", string.byte(char))
	end)
end

local function fetch(url)
	local result = {}
	Threads.insertTask(result, {
		Type = "StringRequest", Link = url, Table = result, Index = "text",
		Header1 = "Referer: https://mangatv.net/",
	})
	while Threads.check(result) do coroutine.yield(false) end
	return result.text or ""
end

local function trim(text)
	return (text or ""):gsub("<[^>]->", ""):gsub("&amp;", "&"):gsub("&#039;", "'"):gsub("&quot;", '"'):gsub("^%s+", ""):gsub("%s+$", "")
end

local function compatibleImage(url)
	url = (url or "")
	if url:sub(1, 2) == "//" then url = "https:" .. url end
	-- The current CDN serves JPEG bytes under .webp names, but requires the
	-- site's referer. Noboru accepts image tasks carrying their own headers.
	if url:match('^https://[^/]+%.mangatv%.net/') then
		return {Link = url, Header1 = "Referer: https://mangatv.net/"}
	end
	if url:lower():find(".webp", 1, true) then return JPEG_PROXY .. urlEncode(url) .. "&output=jpg" end
	return url
end

local function base64Decode(value)
	local output, buffer, bits = {}, 0, 0
	for char in (value or ""):gmatch(".") do
		if char == "=" then break end
		local offset = BASE64:find(char, 1, true)
		if offset then
			buffer = buffer * 64 + offset - 1
			bits = bits + 6
			while bits >= 8 do
				bits = bits - 8
				output[#output + 1] = string.char(math.floor(buffer / (2 ^ bits)) % 256)
				buffer = buffer % (2 ^ bits)
			end
		end
	end
	return table.concat(output)
end

local function unpackScript(body)
	local payload, radix, count, dictionary = body:match("return p}%('(.-)',(%d+),(%d+),'(.-)'%.split%('|'%)[^<]*")
	if not payload then return body end
	radix, count = tonumber(radix), tonumber(count)
	if radix < 2 or radix > 62 then return body end
	local words, index = {}, 0
	for word in (dictionary .. "|"):gmatch('(.-)|') do words[index] = word; index = index + 1 end
	local alphabet = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
	-- Decode Packer's dictionary as data; never execute downloaded JavaScript.
	return payload:gsub('[%w_]+', function(token)
		local value = 0
		for char in token:gmatch('.') do
			local digit = alphabet:find(char, 1, true)
			if not digit or digit > radix then return token end
			value = value * radix + digit - 1
			if value >= count then return token end
		end
		return words[value] and words[value] ~= "" and words[value] or token
	end)
end

-- ReaderBlob uses AES-256-GCM with the key and 96-bit IV supplied in the
-- page itself. This implements the browser's WebCrypto decoding in Lua so
-- the parser also works on Noboru's runtime without a crypto dependency.
local function decryptReaderBlob(key, iv, data)
	if #key ~= 32 or #iv ~= 12 or #data < 16 then return nil end
	local xor = bit32 and bit32.bxor
	if not xor then
		-- Keep desktop Lua 5.1/5.4 compatible as well as Vita's bit32 runtime.
		local nibbles = {}
		for a = 0, 15 do
			for b = 0, 15 do
				local x, y, value, power = a, b, 0, 1
				for _ = 1, 4 do
					if x % 2 ~= y % 2 then value = value + power end
					x, y, power = math.floor(x / 2), math.floor(y / 2), power * 2
				end
				nibbles[a * 16 + b] = value
			end
		end
		xor = function(a, b)
			return nibbles[(a % 16) * 16 + b % 16] + 16 * nibbles[math.floor(a / 16) * 16 + math.floor(b / 16)]
		end
	end
	local sbox, twice = {}, {}
	local hex = "637c777bf26b6fc53001672bfed7ab76ca82c97dfa5947f0add4a2af9ca472c0"
		.. "b7fd9326363ff7cc34a5e5f171d8311504c723c31896059a071280e2eb27b275"
		.. "09832c1a1b6e5aa0523bd6b329e32f8453d100ed20fcb15b6acbbe394a4c58cf"
		.. "d0efaafb434d338545f9027f503c9fa851a3408f929d38f5bcb6da2110fff3d2"
		.. "cd0c13ec5f974417c4a77e3d645d197360814fdc222a908846eeb814de5e0bdb"
		.. "e0323a0a4906245cc2d3ac629195e479e7c8376d8dd54ea96c56f4ea657aae08"
		.. "ba78252e1ca6b4c6e8dd741f4bbd8b8a703eb5664803f60e613557b986c11d9e"
		.. "e1f8981169d98e949b1e87e9ce5528df8ca1890dbfe6426841992d0fb054bb16"
	for i = 0, 255 do
		sbox[i] = tonumber(hex:sub(i * 2 + 1, i * 2 + 2), 16)
		twice[i] = i < 128 and i * 2 or xor((i * 2) % 256, 27)
	end
	local expanded = {key:byte(1, #key)}
	local rcon = 1
	for offset = 32, 236, 4 do
		local word = {expanded[offset - 3], expanded[offset - 2], expanded[offset - 1], expanded[offset]}
		if offset % 32 == 0 then
			word = {xor(sbox[word[2]], rcon), sbox[word[3]], sbox[word[4]], sbox[word[1]]}
			rcon = twice[rcon]
		elseif offset % 32 == 16 then
			for i = 1, 4 do word[i] = sbox[word[i]] end
		end
		for i = 1, 4 do expanded[offset + i] = xor(expanded[offset + i - 32], word[i]) end
	end
	local function encrypt(block)
		local state = {}
		for i = 1, 16 do state[i] = xor(block[i], expanded[i]) end
		for round = 1, 14 do
			local shifted = {}
			for row = 0, 3 do
				for column = 0, 3 do shifted[column * 4 + row + 1] = sbox[state[((column + row) % 4) * 4 + row + 1]] end
			end
			if round < 14 then
				for i = 1, 16, 4 do
					local a, b, c, d = shifted[i], shifted[i + 1], shifted[i + 2], shifted[i + 3]
					local total = xor(xor(a, b), xor(c, d))
					shifted[i] = xor(xor(a, total), twice[xor(a, b)])
					shifted[i + 1] = xor(xor(b, total), twice[xor(b, c)])
					shifted[i + 2] = xor(xor(c, total), twice[xor(c, d)])
					shifted[i + 3] = xor(xor(d, total), twice[xor(d, a)])
				end
			end
			for i = 1, 16 do state[i] = xor(shifted[i], expanded[round * 16 + i]) end
		end
		return state
	end
	local zero, hash = {}, {}
	for i = 1, 16 do zero[i], hash[i] = 0, 0 end
	local h = encrypt(zero)
	local function ghash(block)
		local x, v, z = {}, {}, {}
		for i = 1, 16 do x[i], v[i], z[i] = xor(hash[i], block[i]), h[i], 0 end
		for i = 1, 16 do
			for bit = 7, 0, -1 do
				if math.floor(x[i] / (2 ^ bit)) % 2 == 1 then
					for j = 1, 16 do z[j] = xor(z[j], v[j]) end
				end
				local low = v[16] % 2
				for j = 16, 1, -1 do v[j] = math.floor(v[j] / 2) + (j > 1 and (v[j - 1] % 2) * 128 or 0) end
				if low == 1 then v[1] = xor(v[1], 225) end
			end
		end
		hash = z
	end
	local ciphertext = data:sub(1, -17)
	for offset = 1, #ciphertext, 16 do
		local block = {}
		for i = 1, 16 do block[i] = ciphertext:byte(offset + i - 1) or 0 end
		ghash(block)
	end
	local lengths, bits = {}, #ciphertext * 8
	for i = 16, 1, -1 do lengths[i], bits = bits % 256, math.floor(bits / 256) end
	ghash(lengths)
	local counter = {iv:byte(1, #iv)}
	counter[13], counter[14], counter[15], counter[16] = 0, 0, 0, 1
	local mask, difference = encrypt(counter), 0
	for i = 1, 16 do difference = difference + xor(xor(hash[i], mask[i]), data:byte(#ciphertext + i)) end
	if difference ~= 0 then return nil end
	local plaintext = {}
	for offset = 1, #ciphertext, 16 do
		for i = 16, 13, -1 do
			counter[i] = (counter[i] + 1) % 256
			if counter[i] ~= 0 then break end
		end
		mask = encrypt(counter)
		for i = 1, math.min(16, #ciphertext - offset + 1) do
			plaintext[#plaintext + 1] = string.char(xor(ciphertext:byte(offset + i - 1), mask[i]))
		end
	end
	return table.concat(plaintext)
end

local function unescapeURL(url)
	return url:gsub('\\/', '/'):gsub('\\u(%x%x%x%x)', function(hex) return u8c(tonumber(hex, 16)) end)
end

local function appendCatalog(body, results)
	results.NoPages = not body:find('rel="next"', 1, true)
	for link, name, image in body:gmatch('<a href="(https://mangatv%.net/manga/[^"]+)"%s+title="(.-)"[^>]->.-<img%s+src="(.-)"') do
		name = trim(name)
		if name ~= "" then
			results[#results + 1] = CreateManga(name, link, compatibleImage(image), MangaTV.ID, link)
			coroutine.yield(false)
		end
	end
end

function MangaTV:getPopularManga(page, results)
	appendCatalog(fetch(self.Link .. "/lista/?s=&page=" .. page), results)
end

function MangaTV:searchManga(query, page, results)
	-- ParserManager has already escaped the query, including its spaces.
	appendCatalog(fetch(self.Link .. "/lista/?s=" .. query .. "&page=" .. page), results)
end

function MangaTV:getChapters(manga, results)
	local body = fetch(manga.Link)
	for name, link in body:gmatch('<li[^>]->.-<div class="eph%-num">.-<span class="chapternum">(.-)</span>.-<div class="dt">.-<a href="(https://mangatv%.net/leer/[^"]+)"') do
		name = trim(name)
		if name ~= "" then
			results[#results + 1] = {Name = name, Link = link, Pages = {}, Manga = manga}
			coroutine.yield(false)
		end
	end
end

function MangaTV:prepareChapter(chapter, results)
	local body = unpackScript(fetch(chapter.Link))
	local blob = body:match('ReaderBlob%.start%((%b{})%)')
	if blob then
		local key, iv, ciphertext = blob:match('"k"%s*:%s*"([^"]+)"'), blob:match('"iv"%s*:%s*"([^"]+)"'), blob:match('"c"%s*:%s*"([^"]+)"')
		if not key or not iv or not ciphertext then return end
		local plaintext = decryptReaderBlob(base64Decode(key), base64Decode(iv), base64Decode(ciphertext))
		if not plaintext then return end
		local pages = plaintext:match('"p"%s*:%s*(%b[])')
		if not pages then return end
		local skipped, index = {}, 0
		for number in (plaintext:match('"s"%s*:%s*(%b[])') or ''):gmatch('%d+') do skipped[tonumber(number)] = true end
		for url in pages:gmatch('"([^"]+)"') do
			if not skipped[index] then results[#results + 1] = compatibleImage(unescapeURL(url)) end
			index = index + 1
		end
		return
	end
	local seen = {}
	for encoded in body:gmatch("([A-Za-z0-9+/=]+)") do
		if #encoded >= 24 and #encoded % 4 == 0 then
			local url = base64Decode(encoded)
			local lower = url:lower()
			if url:sub(1, 2) == "//" and (lower:match("%.jpg$") or lower:match("%.jpeg$") or lower:match("%.png$") or lower:match("%.webp$")) then
			if not seen[url] then
				seen[url] = true
				results[#results + 1] = compatibleImage(url)
			end
		end
		end
	end
end

function MangaTV:loadChapterPage(link, results)
	results.Link = link
end
