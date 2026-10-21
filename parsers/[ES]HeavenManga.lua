HeavenManga = Parser:new("HeavenManga", "https://heavenmanga.com", "ESP", "HEAVENMANGAESP", 4)
HeavenManga.NSFW = true

local function decodeEntities(text)
	return text:gsub("&#([^;]-);", function(entity)
		local code = tonumber("0" .. entity) or tonumber(entity)
		return code and u8c(code) or "&#" .. entity .. ";"
	end):gsub("&(.-);", function(entity)
		return HTML_entities and HTML_entities[entity] and u8c(HTML_entities[entity]) or "&" .. entity .. ";"
	end)
end

local function urlEncode(value)
	return tostring(value):gsub("([^%w%-_%.~])", function(char)
		return string.format("%%%02X", string.byte(char))
	end)
end

local function fetchPage(url, extra)
	local result = {}
	local task = {Type = "StringRequest", Link = url, Table = result, Index = "text"}
	if extra then for key, value in pairs(extra) do task[key] = value end end
	Threads.insertTask(result, task)
	while Threads.check(result) do coroutine.yield(false) end
	return result.text or ""
end

function HeavenManga:getManga(url, results)
	local body = fetchPage(url):gsub("[\r\n]", " ")
	results.NoPages = true
	for block in body:gmatch('<div class="page%-item%-detail">(.-)<span class="book%-type"') do
		local title = block:match('class="manga%-name">%s*([^<]-)%s*</div>')
		local link = block:match('href="https://heavenmanga%.com(/manga/[^" ]+)')
		local image = block:match("src='([^']+)'")
		if title and link and image then
			results[#results + 1] = CreateManga(decodeEntities(title), link, image, self.ID, self.Link .. link)
			results.NoPages = false
		end
		coroutine.yield(false)
	end
end

function HeavenManga:getPopularManga(page, results)
	self:getManga(self.Link .. "/top?pages=" .. page, results)
end

function HeavenManga:searchManga(query, page, results)
	-- ParserManager already applies Noboru's legacy query escaping. Re-encoding
	-- it here turns its encoded spaces into literal plus signs.
	local body = fetchPage(self.Link .. "/buscar?query=" .. query)
	local seen = {}
	results.NoPages = true
	-- Search uses tab-thumb cards, unlike the page-item-detail catalog. Keep
	-- each thumbnail inside its own anchor so title links cannot duplicate it.
	for anchor in body:gmatch('<a%s[^>]*>.-</a>') do
		local link = anchor:match('href="https://heavenmanga%.com(/manga/[^" ]+)"')
		local image = anchor:match("data%-src=['\"]([^'\"]+)") or anchor:match("src=['\"]([^'\"]+)")
		local title = anchor:match('title="([^"]+)"') or anchor:match('alt="([^"]+)"')
		if link and image and title and not seen[link] then
			seen[link] = true
			results[#results + 1] = CreateManga(decodeEntities(title), link, image, self.ID, self.Link .. link)
		end
		coroutine.yield(false)
	end
end

function HeavenManga:getChapters(manga, results)
	local body = fetchPage(self.Link .. manga.Link .. "?draw=1&start=0&length=2000", {Header1 = "X-Requested-With: XMLHttpRequest"})
	local chapters = {}
	for id, slug in body:gmatch('"id":(%d+).-"slug":"([^"]+)"') do
		local number = slug:match("^(%d+%.?%d*)")
		chapters[#chapters + 1] = {Name = number and ("Capítulo " .. number) or decodeEntities(slug), Link = "/manga/leer/" .. id, Pages = {}, Manga = manga}
	end
	table.sort(chapters, function(first, second)
		local firstNumber = tonumber(first.Name:match("([%d%.]+)"))
		local secondNumber = tonumber(second.Name:match("([%d%.]+)"))
		if firstNumber and secondNumber then return firstNumber < secondNumber end
		return first.Name < second.Name
	end)
	for _, chapter in ipairs(chapters) do results[#results + 1] = chapter end
end

function HeavenManga:prepareChapter(chapter, results)
	local body = fetchPage(self.Link .. chapter.Link)
	for url in body:gmatch('"imgURL":%s*"([^"]+)"') do
		local imageURL = url:gsub("\\/", "/")
		-- Noboru's image runtime cannot decode the WebP files served by i.ibb.co.
		if imageURL:lower():find(".webp", 1, true) then
			imageURL = "https://wsrv.nl/?url=" .. urlEncode(imageURL) .. "&output=jpg"
		end
		results[#results + 1] = imageURL
	end
end

function HeavenManga:loadChapterPage(link, results)
	results.Link = link
end
