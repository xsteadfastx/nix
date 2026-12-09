--!strict
-- Reports plays back to the server. Navidrome only counts a play when a client
-- says so, so the mpv URL (which carries the song id) is turned back into a
-- scrobble: "now playing" when the track starts, the actual play once it is past
-- halfway. Without this, Recent and Frequent never move for anything this plugin
-- plays.

local api = require("./lib/api.luau")

local currentId: string? = nil
local startMs = 0
local submitted = false
local ready = false

-- Navidrome's own rule for a finished play (reportPlayback): half the song or four
-- minutes, whichever comes first.
local function thresholdMs(lengthMs: number): number
	return math.min(lengthMs / 2, 4 * 60 * 1000)
end

local function songId(url: string?): string?
	if not url then
		return nil
	end
	return string.match(url, "[?&]id=([%w%-_]+)")
end

api.init(function()
	ready = true
end)

noctalia.setUpdateInterval(1000)

function update()
	if not ready then
		return
	end
	local player = noctalia.mediaPlayer()
	if player == nil or string.find(string.lower(player.identity or ""), "mpv", 1, true) == nil then
		currentId, submitted = nil, false
		return
	end
	local id = songId(player.url)
	if not id then
		return
	end
	if id ~= currentId then
		currentId, submitted = id, false
		-- The play started `positionMs` ago; keep that moment for the submission so
		-- the server records when it happened, not when the threshold was crossed.
		startMs = noctalia.nowMs() - player.positionMs
		api.scrobble(id, false, player.positionMs / 1000)
		return
	end
	if not submitted and player.lengthMs > 0 and player.positionMs >= thresholdMs(player.lengthMs) then
		submitted = true
		api.scrobble(id, true, nil, startMs)
	end
end
