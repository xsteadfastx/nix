--!nonstrict
-- Asserts for lib/api.luau against test/mock.luau. Run through test/run.sh --
-- Luau gives every module its own globals, so the runner injects the mock into
-- a temporary copy of api.luau rather than editing the repo file.

local host = require("./lib/mock")
local api = require("./lib/api")

local mock = host.state

local function last(list)
	return list[#list]
end

local ready = false
api.init(function() ready = true end)
assert(ready, "init should resolve the password command synchronously in the mock")

-- 1. auth + list normalisation
local newest = 0
api.albums("newest", function(albums)
	newest = #albums
end)
assert(newest == 1, "a single album object must normalise to a 1-element list")
assert(mock.requests[1]:find("/rest/getAlbumList2?", 1, true), "unexpected URL: " .. mock.requests[1])
assert(mock.requests[1]:find("u=admin", 1, true), "missing user")
assert(mock.requests[1]:find("p=enc:733363723374", 1, true), "wrong password encoding: " .. mock.requests[1])
assert(not mock.requests[1]:find("example.test//", 1, true), "trailing slash not stripped")

-- 2. search returns artists and albums
local artists, albums = 0, 0
api.search("one", function(foundArtists, foundAlbums)
	artists, albums = #foundArtists, #foundAlbums
	assert(foundArtists[1].name == "One", "artist list broken")
	assert(foundAlbums[1].name == "Solo", "album list broken")
end)
assert(artists == 1 and albums == 1, "search returned " .. artists .. "/" .. albums)

-- 3. playback: playlist contents, then playerctl stop before mpv starts
api.playAlbum("a1", function(ok) assert(ok, "playAlbum reported failure") end)
local playlist = mock.written["/data/current.m3u"]
assert(playlist, "no playlist written")
local lines = {}
for line in playlist:gmatch("[^\n]+") do
	table.insert(lines, line)
end
assert(#lines == 2, "expected 2 tracks, got " .. #lines)
assert(lines[1]:find("/rest/stream?", 1, true) and lines[1]:find("id=s1", 1, true), "bad first track: " .. lines[1])
assert(lines[2]:find("id=s2", 1, true), "bad second track: " .. lines[2])
assert(#mock.ran == 3, "expected password + 2 subprocesses, got " .. #mock.ran)
assert(mock.ran[2][1] == "playerctl" and mock.ran[2][4] == "stop", "playerctl stop must come first")
local argv = last(mock.ran)
assert(argv[1] == "mpv", "mpv not started")
local function argWithPrefix(prefix: string): string?
	for _, arg in ipairs(argv) do
		if type(arg) == "string" and arg:sub(1, #prefix) == prefix then
			return arg
		end
	end
	return nil
end
assert(argWithPrefix("--playlist=") == "--playlist=/data/current.m3u", "playlist not passed")
-- The album cover must ride along, otherwise mpv-mpris has no mpris:artUrl and
-- the shell's media widget shows a placeholder.
assert(
	argWithPrefix("--cover-art-files=") == "--cover-art-files=" .. mock.downloads[1].dest,
	"cover not passed to mpv: " .. tostring(argWithPrefix("--cover-art-files="))
)

-- 4. covers: URL shape, then the cache hit
assert(
	mock.downloads[1].url:find("getCoverArt", 1, true) and mock.downloads[1].url:find("id=al%-a1_x"),
	"bad cover URL: " .. mock.downloads[1].url
)
assert(api.cover("al-a1_x", function() end) == mock.downloads[1].dest, "cache miss after the download")

-- An uncached cover returns nil and starts a download whose callback reports the
-- path; the next call finds it on disk.
local downloaded: string? = nil
assert(api.cover("al-new_x", function(path) downloaded = path end) == nil, "an uncached cover must return nil")
assert(downloaded == mock.downloads[2].dest, "the download callback must report the cached path")
assert(api.cover("al-new_x", function() end) == mock.downloads[2].dest, "second cover call must hit the cache")

-- 5. artists play the server's top songs, with the first track's cover as art
local downloadsBefore = #mock.downloads
api.playArtist("One")
assert(last(mock.requests):find("getTopSongs", 1, true), "artist playback should use getTopSongs")
assert(#mock.downloads == downloadsBefore + 1, "artist playback should fetch a cover")
local artistCover: string? = nil
for _, arg in ipairs(last(mock.ran)) do
	if type(arg) == "string" and arg:find("^%-%-cover%-art%-files=") then
		artistCover = arg
	end
end
assert(
	artistCover == "--cover-art-files=" .. mock.downloads[#mock.downloads].dest,
	"artist playback has no art: " .. tostring(artistCover)
)

-- 6. cover downloads are capped: a panel row starts one per album, and a burst of
-- them starves the host's HTTP client (the album list / search behind it stalls)
mock.deferDownloads = true
for i = 1, 6 do
	api.cover("cap-" .. i, function() end)
end
assert(#mock.pendingDownloads == 3, "expected 3 in-flight cover downloads, got " .. #mock.pendingDownloads)
mock.completeDownload()
assert(#mock.pendingDownloads == 3, "a finished download must let the next one start")
for _ = 1, 10 do
	mock.completeDownload()
end
assert(#mock.pendingDownloads == 0, "download queue did not drain")
mock.deferDownloads = false

print("ok: api.luau")
