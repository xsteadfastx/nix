--!strict
-- `/music <text>` -- newest albums when the query is empty, otherwise albums and
-- artists together. Selecting an album plays it; selecting an artist plays the
-- server's top songs for that artist.

local api = require("./lib/api.luau")

type Album = api.Album
type Artist = api.Artist

local ready = false
local pending: string? = nil

local function publish(text: string, artists: { Artist }, albums: { Album })
	local results: { any } = {}
	for _, artist in ipairs(artists) do
		table.insert(results, {
			id = "artist:" .. artist.name,
			title = artist.name,
			subtitle = "Artist · top songs",
			glyph = "user",
		})
	end
	for _, album in ipairs(albums) do
		table.insert(results, {
			id = "album:" .. album.id,
			title = album.name,
			subtitle = (album.artist or "") .. " · Album",
			glyph = "album",
		})
	end
	launcher.setResults(text, results)
end

local function fail(text: string, err: string?)
	launcher.setResults(text, { { id = "error", title = err or "request failed", glyph = "alert-triangle" } })
end

local function run(text: string)
	local q = noctalia.string.trim(text)
	if q == "" then
		api.albums("newest", function(albums, err)
			if err then
				fail(text, err)
				return
			end
			publish(text, {}, albums or {})
		end)
		return
	end
	api.search(q, function(artists, albums, err)
		if err then
			fail(text, err)
			return
		end
		publish(text, artists or {}, albums or {})
	end)
end

function onQuery(text: string)
	if not ready then
		pending = text
		launcher.setResults(text, { { id = "wait", title = "Connecting to Navidrome…", glyph = "loader" } })
		return
	end
	run(text)
end

function onActivate(id: string)
	local kind, value = string.match(id, "^(%a+):(.+)$")
	if kind == "album" and value then
		api.playAlbum(value, function(ok, err)
			if not ok then
				noctalia.notifyError("Navidrome", err)
			end
		end)
	elseif kind == "artist" and value then
		api.playArtist(value)
	end
end

api.init(function()
	ready = true
	if pending ~= nil then
		local text = pending
		pending = nil
		run(text)
	end
end)
