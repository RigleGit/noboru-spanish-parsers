MangaOni = Parser:new("MangaOni", "https://manga-oni.com", "ESP", "MANGAONIESP", 2)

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
		Header1 = "Referer: https://manga-oni.com/",
	})
	while Threads.check(result) do coroutine.yield(false) end
	return result.text or ""
end

local function trim(text)
	return (text or ""):gsub("<[^>]->", ""):gsub("&amp;", "&"):gsub("&#039;", "'"):gsub("&quot;", '"'):gsub("^%s+", ""):gsub("%s+$", "")
end

local function compatibleImage(url)
	url = (url or ""):gsub("&amp;", "&")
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

local function appendCatalog(body, results)
	results.NoPages = not body:find('rel="next"', 1, true)
	local seen = {}
	-- A pattern spanning multiple anchors paired the login/navigation link
	-- with the next manga's image. Inspect only the contents of each anchor.
	for link, anchor in body:gmatch('<a%s+[^>]-href="(https://manga%-oni%.com/[^"]+)"[^>]*>(.-)</a>') do
		local imageTag = anchor:match('<img%s+[^>]*>')
		if imageTag and (link:find("/manga/", 1, true) or link:find("/oneshot/", 1, true)) then
			local image = imageTag:match('data%-src="([^"]+)"') or imageTag:match('src="([^"]+)"')
			local name = trim(imageTag:match('alt="([^"]+)"'))
			if image and name ~= "" and not seen[link] then
				seen[link] = true
				results[#results + 1] = CreateManga(name, link, compatibleImage(image), MangaOni.ID, link)
			end
		end
		coroutine.yield(false)
	end
end

function MangaOni:getPopularManga(page, results)
	appendCatalog(fetch(self.Link .. "/directorio?genero=false&estado=false&filtro=visitas&tipo=false&adulto=0&orden=desc&p=" .. page), results)
end

function MangaOni:searchManga(query, page, results)
	-- Preserve ParserManager's encoded spaces instead of encoding them twice.
	appendCatalog(fetch(self.Link .. "/buscar?q=" .. query .. "&p=" .. page), results)
end

function MangaOni:getChapters(manga, results)
	local body = fetch(manga.Link)
	for link, name in body:gmatch('<a href="(https://manga%-oni%.com/lector/[^"]+)"[^>]->.-<h3[^>]->(.-)</h3>') do
		name = trim(name)
		if name ~= "" then
			results[#results + 1] = {Name = name, Link = link, Pages = {}, Manga = manga}
			coroutine.yield(false)
		end
	end
end

function MangaOni:prepareChapter(chapter, results)
	local encoded = fetch(chapter.Link):match("var%s+unicap%s*=%s*'([^']+)'")
	if not encoded then return end
	local decoded = base64Decode(encoded)
	local path, pages = decoded:match("^([^|]+)||%[(.-)%]||")
	if not path or not pages then return end
	for page in pages:gmatch('"(.-)"') do results[#results + 1] = compatibleImage(path .. page) end
end

function MangaOni:loadChapterPage(link, results)
	results.Link = link
end
