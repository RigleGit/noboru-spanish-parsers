LectorJPG = Parser:new("LectorJPG", "https://visorjpg.lat", "ESP", "LECTORJPGESP", 1)

local API = "https://api.visorjpg.lat"
local JPEG_PROXY = "https://wsrv.nl/?url="

local function urlEncode(value)
	return tostring(value):gsub("([^%w%-_%.~])", function(char)
		return string.format("%%%02X", string.byte(char))
	end)
end

local function fetch(url)
	local result = {}
	Threads.insertTask(result, {
		Type = "StringRequest", Link = url, Table = result, Index = "text",
		Header1 = "Referer: https://visorjpg.lat/",
		Header2 = "Origin: https://visorjpg.lat",
	})
	while Threads.check(result) do coroutine.yield(false) end
	return result.text or ""
end

local function decodeJSON(text)
	local position = 1
	local parseValue
	local function whitespace()
		while text:sub(position, position):match("[ \t\r\n]") do position = position + 1 end
	end
	local function parseString()
		position = position + 1
		local parts = {}
		while position <= #text do
			local char = text:sub(position, position)
			if char == '"' then position = position + 1; return table.concat(parts) end
			if char == "\\" then
				local escape = text:sub(position + 1, position + 1)
				local escaped = {['"'] = '"', ['\\'] = '\\', ['/'] = '/', b = '\b', f = '\f', n = '\n', r = '\r', t = '\t'}
				if escape == "u" then
					local code = tonumber(text:sub(position + 2, position + 5), 16)
					parts[#parts + 1] = code and u8c(code) or ""
					position = position + 6
				else
					parts[#parts + 1] = escaped[escape] or escape
					position = position + 2
				end
			else
				parts[#parts + 1] = char
				position = position + 1
			end
		end
		error("unterminated JSON string")
	end
	local function parseArray()
		position = position + 1
		local result = {}
		whitespace()
		if text:sub(position, position) == "]" then position = position + 1; return result end
		while true do
			result[#result + 1] = parseValue()
			whitespace()
			local separator = text:sub(position, position)
			if separator == "]" then position = position + 1; return result end
			assert(separator == ",", "invalid JSON array")
			position = position + 1
			whitespace()
		end
	end
	local function parseObject()
		position = position + 1
		local result = {}
		whitespace()
		if text:sub(position, position) == "}" then position = position + 1; return result end
		while true do
			assert(text:sub(position, position) == '"', "invalid JSON object key")
			local key = parseString()
			whitespace()
			assert(text:sub(position, position) == ":", "invalid JSON object separator")
			position = position + 1
			result[key] = parseValue()
			whitespace()
			local separator = text:sub(position, position)
			if separator == "}" then position = position + 1; return result end
			assert(separator == ",", "invalid JSON object")
			position = position + 1
			whitespace()
		end
	end
	parseValue = function()
		whitespace()
		local char = text:sub(position, position)
		if char == '"' then return parseString() end
		if char == "{" then return parseObject() end
		if char == "[" then return parseArray() end
		if text:sub(position, position + 3) == "true" then position = position + 4; return true end
		if text:sub(position, position + 4) == "false" then position = position + 5; return false end
		if text:sub(position, position + 3) == "null" then position = position + 4; return nil end
		local first = text:sub(position, position)
		if first == "-" or first:match("%d") then
			local start = position
			position = position + 1
			while text:sub(position, position):match("[%d%.eE%+%-]") do position = position + 1 end
			return tonumber(text:sub(start, position - 1))
		end
		error("invalid JSON value at byte " .. position .. " (" .. (string.byte(first) or 0) .. ")")
	end
	return parseValue()
end

local function trim(text)
	return (text or ""):gsub("<[^>]->", ""):gsub("&nbsp;", " "):gsub("^%s+", ""):gsub("%s+$", "")
end

local function compatibleImage(url)
	url = (url or ""):gsub("\\/", "/")
	if url:lower():find(".webp", 1, true) then return JPEG_PROXY .. urlEncode(url) .. "&output=jpg" end
	return url
end

local function unescapeJSON(value)
	value = (value or ""):gsub("\\u(%x%x%x%x)", function(hex)
		local code = tonumber(hex, 16)
		return code and u8c(code) or ""
	end)
	return value:gsub("\\/", "/"):gsub('\\"', '"'):gsub("\\\\", "\\")
end

local function appendManga(text, results)
	results.NoPages = true
	local ok, payload = pcall(decodeJSON, text)
	if not ok or type(payload) ~= "table" or type(payload.data) ~= "table" then return end
	for _, manga in ipairs(payload.data) do
		if type(manga) == "table" and type(manga.name) == "string" and type(manga.slug) == "string" and type(manga.cover_url) == "string" then
			results[#results + 1] = CreateManga(manga.name, manga.slug, compatibleImage(manga.cover_url), LectorJPG.ID, LectorJPG.Link .. "/series/" .. manga.slug)
			results.NoPages = false
			coroutine.yield(false)
		end
	end
end

function LectorJPG:getPopularManga(page, results)
	if page ~= 1 then results.NoPages = true; return end
	appendManga(fetch(API .. "/home/trending"), results)
end

function LectorJPG:searchManga(query, page, results)
	if page ~= 1 then results.NoPages = true; return end
	-- The query is already escaped by ParserManager before reaching parsers.
	appendManga(fetch(API .. "/search?cursor=&name=" .. query), results)
end

function LectorJPG:getChapters(manga, results)
	local body = fetch(self.Link .. "/series/" .. manga.Link)
	for link, name in body:gmatch('<a href="%.%./read/([^\"]+)"[^>]->.-<span class="truncate text%-sm">(.-)</span>') do
		name = trim(name)
		if name ~= "" then
			results[#results + 1] = {Name = name, Link = "/read/" .. link, Pages = {}, Manga = manga}
			coroutine.yield(false)
		end
	end
end

function LectorJPG:prepareChapter(chapter, results)
	local body = fetch(self.Link .. chapter.Link)
	local images = body:match("images:(%b[])")
	if not images then return end
	for url in images:gmatch('"([^\"]+)"') do results[#results + 1] = compatibleImage(url) end
end

function LectorJPG:loadChapterPage(link, results)
	results.Link = link
end
