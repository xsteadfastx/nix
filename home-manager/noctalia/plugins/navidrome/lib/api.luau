--!strict
-- Shared Subsonic client for the entries of this plugin: auth, API calls, cover
-- cache, playback. Each entry gets its own module instance, so the password
-- command runs once per entry (two entries: panel and launcher).
--
-- Auth: Navidrome's /rest API does NOT accept HTTP basic auth (it answers
-- "missing parameter: 'u'"), and token auth (t=md5(pass+salt)) is out because
-- the plugin sandbox has no MD5. It does accept `p=enc:<hex of the password>`,
-- which is what every request below uses.

export type Album = {
	id: string,
	name: string,
	artist: string?,
	year: number?,
	coverArt: string?,
}

export type Artist = {
	id: string?,
	name: string,
}

export type Song = {
	id: string,
	coverArt: string?,
	artist: string?,
	title: string?,
}

type Params = { [string]: string }

local M = {}

local base = ""
local user = ""
local pass = ""
local havePass = false
local waiting: { () -> () } = {}
local resolving = false

local function hex(s: string): string
	return (s:gsub(".", function(c: string): string
		return string.format("%02x", string.byte(c))
	end))
end

local function enc(s: string): string
	return noctalia.string.urlEncode(tostring(s))
end

local function auth(): string
	return "u=" .. enc(user) .. "&p=enc:" .. hex(pass) .. "&v=1.16.1&c=noctalia&f=json"
end

local function url(path: string, params: Params?): string
	local parts = { auth() }
	for k, v in pairs(params or {}) do
		table.insert(parts, enc(k) .. "=" .. enc(v))
	end
	return base .. "/rest/" .. path .. "?" .. table.concat(parts, "&")
end

-- Subsonic JSON collapses a one-element array into a bare object on some
-- servers, so every list read from the response goes through this.
local function list(value: any): { any }
	if value == nil then
		return {}
	end
	if value[1] == nil then
		return { value }
	end
	return value
end

function M.init(onReady: () -> ())
	base = (noctalia.getConfig("server") or ""):gsub("/+$", "")
	user = noctalia.getConfig("user") or ""
	if havePass then
		onReady()
		return
	end
	table.insert(waiting, onReady)
	if resolving then
		return
	end
	resolving = true

	local cmd = noctalia.getConfig("password_command") or ""
	if noctalia.string.trim(cmd) == "" then
		noctalia.notifyError("Navidrome", "password_command is empty")
		return
	end
	-- ponytail: no retry on a failed command; the gear icon / plugin reload is
	-- one click away. Add a retry loop if gopass ever turns flaky on unlock.
	noctalia.runAsync(cmd, function(res)
		resolving = false
		local out = (res.stdout or ""):gsub("%s+$", "")
		if res.exitCode ~= 0 or out == "" then
			noctalia.notifyError("Navidrome", "password_command failed: " .. (res.stderr or "no output"))
			return
		end
		pass = out
		havePass = true
		local pending = waiting
		waiting = {}
		for _, fn in ipairs(pending) do
			fn()
		end
	end)
end

local function get(path: string, params: Params?, cb: (any?, string?) -> ())
	local requestUrl = url(path, params)
	local started = noctalia.nowMs()
	-- Logged at both ends: a request that never returns is indistinguishable from an
	-- empty result in the panel, and only the journal can tell the two apart.
	noctalia.log("GET " .. path .. " " .. tostring(params and params["type"] or ""))
	noctalia.http({ url = requestUrl }, function(res)
		noctalia.log("done " .. path .. " status=" .. tostring(res.status) .. " " .. tostring(noctalia.nowMs() - started) .. "ms")
		if not res.ok then
			cb(nil, "HTTP " .. tostring(res.status))
			return
		end
		local body = noctalia.json.decode(res.body) :: any
		if not body then
			cb(nil, "bad JSON")
			return
		end
		local r = body["subsonic-response"]
		if not r or r["status"] ~= "ok" then
			local msg = "request failed"
			if r and r["error"] and r["error"]["message"] then
				msg = r["error"]["message"]
			end
			cb(nil, msg)
			return
		end
		cb(r, nil)
	end)
end

-- kind: "newest" or "recent"
function M.albums(kind: string, cb: ({ Album }?, string?) -> ())
	-- Random rows each start a cover download, and 100 of those in flight starved the
	-- request that fetched them in the first place (panel stuck on "Loading…").
	local size = if kind == "random" then "30" else "100"
	get("getAlbumList2", { type = kind, size = size }, function(r, err)
		if not r then
			noctalia.log("getAlbumList2 type=" .. kind .. " failed: " .. tostring(err))
			cb(nil, err)
			return
		end
		local albums = list(r["albumList2"] and r["albumList2"]["album"]) :: { Album }
		if #albums == 0 then
			-- Never silent: an empty list is why the panel would look blank, and the
			-- request that produced it is worth a log line.
			noctalia.log("getAlbumList2 type=" .. kind .. " returned no albums")
		end
		cb(albums, nil)
	end)
end

function M.search(q: string, cb: ({ Artist }?, { Album }?, string?) -> ())
	get("search3", { query = q, artistCount = "6", albumCount = "20", songCount = "0" }, function(r, err)
		if not r then
			cb(nil, nil, err)
			return
		end
		local s = r["searchResult3"] or {}
		cb(list(s["artist"]) :: { Artist }, list(s["album"]) :: { Album }, nil)
	end)
end

-- cover: album art already on disk. mpv-mpris only exposes mpris:artUrl for a
-- local cover (remote streams have no embedded art to read), which is what the
-- shell's media widget shows, so the album cover travels with the player.
function M.play(songs: { Song }, cover: string?)
	if #songs == 0 then
		noctalia.notify("Navidrome", "Nothing to play")
		return
	end
	local lines = {}
	for _, song in ipairs(songs) do
		table.insert(lines, base .. "/rest/stream?" .. auth() .. "&id=" .. enc(song.id))
	end
	-- The stream URLs carry the password, so the playlist stays owner-only.
	local dir, dirErr = noctalia.pluginDataDir()
	if not dir then
		noctalia.notifyError("Navidrome", dirErr or "no plugin data directory")
		return
	end
	local file = dir .. "/current.m3u"
	local ok, err = noctalia.writeFile(file, table.concat(lines, "\n") .. "\n")
	if not ok then
		noctalia.notifyError("Navidrome", err or "could not write the playlist")
		return
	end
	-- One mpv at a time: stop the previous instance (through MPRIS) before
	-- starting the next, sequenced so the newcomer cannot be the one killed.
	-- ponytail: restart mpv per album; an `mpv --idle --input-ipc-server`
	-- daemon would keep gapless playback, add it if the gap ever annoys.
	noctalia.runAsync({ "playerctl", "-p", "mpv", "stop" }, function()
		local args: { string } = {
			"mpv",
			"--no-video",
			"--force-window=no",
			"--really-quiet",
			"--playlist=" .. file,
		}
		if cover then
			table.insert(args, "--cover-art-files=" .. cover)
		end
		noctalia.runAsync(args)
	end)
end

-- Starts a list with `coverArt` attached to the player. The panel has almost
-- always cached that cover already; on a first play the start waits for the
-- download so the shell's media widget gets art too -- one round trip, and a
-- failed download still plays, just without art.
local function playWithArt(songs: { Song }, coverArt: string?)
	if not coverArt or coverArt == "" then
		M.play(songs)
		return
	end
	local cached = M.cover(coverArt, function(downloaded)
		M.play(songs, downloaded)
	end)
	if cached then
		M.play(songs, cached)
	end
end

function M.playAlbum(id: string, cb: ((boolean?, string?) -> ())?)
	get("getAlbum", { id = id }, function(r, err)
		if not r then
			if cb then
				cb(nil, err)
			end
			return
		end
		local album = r["album"] or {}
		playWithArt(list(album["song"]) :: { Song }, album["coverArt"])
		if cb then
			cb(true)
		end
	end)
end

function M.playArtist(name: string)
	get("getTopSongs", { artist = name, count = "50" }, function(r, err)
		if not r then
			noctalia.notifyError("Navidrome", err or "request failed")
			return
		end
		local top = r["topSongs"] or {}
		local songs = list(top["song"]) :: { Song }
		-- Top songs span albums, so the first track's art is the closest thing to a
		-- cover for the list; getArtist's image is an external URL and may be absent.
		playWithArt(songs, if songs[1] then songs[1].coverArt else nil)
	end)
end

-- Subsonic `scrobble`. Per Navidrome's API notes, `stream` and `download` never
-- count as a play -- only a client that says so does:
--   submission = false  -> "now playing", `position` in seconds
--   submission = true   -> the play itself, with the original `time` in ms
-- The client decides when a song counts; the shell uses the server's own rule for
-- reportPlayback: half the song or four minutes, whichever comes first.
function M.scrobble(id: string, submission: boolean, positionSec: number?, timeMs: number?)
	local params: Params = { id = id, submission = if submission then "true" else "false" }
	if positionSec then
		params["position"] = tostring(math.floor(positionSec))
	end
	if timeMs then
		params["time"] = tostring(math.floor(timeMs))
	end
	get("scrobble", params, function(_, err)
		if err then
			noctalia.log("scrobble " .. id .. " failed: " .. tostring(err))
		end
	end)
end

-- Cover cache. Downloads are capped: a panel row starts one per album, and a
-- burst of those starves the host's HTTP client -- the follow-up request (album
-- list, search) then sits in the queue and the panel looks hung. Three at a time
-- keeps the client free for what the user is actually waiting for.
local COVER_PARALLEL = 3
local coverQueue: { { file: string, url: string } } = {}
local coverQueued: { [string]: boolean } = {}
local coverWaiters: { [string]: { (string?) -> () } } = {}
local coverInflight = 0

local function flushCover(file: string, path: string?)
	local waiters = coverWaiters[file]
	coverWaiters[file] = nil
	for _, fn in ipairs(waiters or {}) do
		fn(path)
	end
end

local function pumpCovers()
	while coverInflight < COVER_PARALLEL and #coverQueue > 0 do
		local job = table.remove(coverQueue, 1) :: { file: string, url: string }
		coverInflight = coverInflight + 1
		noctalia.download(job.url, job.file, function(ok)
			coverInflight = coverInflight - 1
			coverQueued[job.file] = nil
			if not ok then
				noctalia.log("cover download failed: " .. job.file)
			end
			flushCover(job.file, if ok then job.file else nil)
			pumpCovers()
		end)
	end
end

-- Returns the cached cover file when it is already on disk or queued for
-- download, otherwise queues it and returns nil; `cb` fires with the path when
-- the file is ready (nil when the download failed).
function M.cover(coverArt: string?, cb: (string?) -> ()): string?
	if not coverArt or coverArt == "" then
		return nil
	end
	local root = noctalia.pluginDataDir()
	if not root then
		return nil
	end
	local dir = root .. "/covers"
	local file = dir .. "/" .. (coverArt:gsub("[^%w_.-]", "_")) .. ".jpg"
	if noctalia.fileExists(file) then
		return file
	end

	local waiters = coverWaiters[file]
	if not waiters then
		waiters = {}
		coverWaiters[file] = waiters
	end
	table.insert(waiters, cb)

	if not coverQueued[file] then
		coverQueued[file] = true
		noctalia.mkdirAll(dir)
		table.insert(coverQueue, { file = file, url = url("getCoverArt", { id = coverArt, size = "300" }) })
		pumpCovers()
	end
	return nil
end

return M
