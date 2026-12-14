-- Explorer Order for VLC - video rotation key. Copyright (C) 2026 Joncas0
-- SPDX-License-Identifier: GPL-2.0-or-later
--
-- Each press of a key turns the picture 90 degrees clockwise: 0, 90, 180, 270, 0.
-- It uses VLC's own "transform" filter, so only the picture on the screen turns, never the file.
-- The key is 3. To change it, write another one in video-rotate-key.txt, in VLC's settings folder.

local MODIFIERS = { alt = 0x01000000, shift = 0x02000000, ctrl = 0x04000000 }

-- VLC's code for a key written as "3", "r", "F7" or "Ctrl+r". Nothing when it is not one of these.
local function key_code(name)
	local modifiers = 0
	local key = name:lower():gsub("%s", ""):gsub("(%a+)%+", function(modifier)
		if not MODIFIERS[modifier] then return end -- leaves the name as it is, so it is refused below
		modifiers = modifiers + MODIFIERS[modifier]
		return ""
	end)
	local f = tonumber(key:match("^f(%d%d?)$"))
	if f and f >= 1 and f <= 12 then return modifiers + (0x26 + f) * 0x10000 end
	if #key == 1 then return modifiers + key:byte() end
end

local function chosen_key()
	local file = vlc.io.open(vlc.config.userdatadir() .. "\\video-rotate-key.txt", "rb")
	if file then
		local name = file:read("*a"):match("[%w%p ]+") or ""
		file:close()
		local code = key_code(name)
		if code then return code end
		vlc.msg.err("video_rotate: unknown key '" .. name .. "' in video-rotate-key.txt, using 3")
	end
	return key_code("3")
end

-- Adds to the angle of the video on the screen, and keeps the user's other video filters.
-- Returns the new angle, or nothing when no video is on the screen.
local function turn(degrees)
	local vout = vlc.object.vout()
	if not vout then return end
	local filters = ":" .. (vlc.var.get(vout, "video-filter") or "") .. ":"
	local angle = tonumber(filters:match(":transform{type=(%d+)}:")) or 0
	filters = filters:gsub(":transform%b{}:", ":"):gsub(":transform:", ":")
	angle = (angle + degrees) % 360
	if angle ~= 0 then filters = filters .. "transform{type=" .. angle .. "}" end
	vlc.var.set(vout, "video-filter", (filters:gsub("^:+", ""):gsub(":+$", "")))
	vout = nil
	collectgarbage() -- lets go of VLC's video object now
	return angle
end

local KEY = chosen_key()
local libvlc = vlc.object.libvlc()
local turned, turned_angle -- the playlist item that the user turned, and how far

while true do
	-- VLC keeps its filters for the next video. Only the video that the user turned stays turned.
	if turned and vlc.playlist.current() ~= turned and turn(-turned_angle) then
		turned = nil
	end
	-- VLC remembers the last key. Clearing it makes a second press of the same key visible.
	if vlc.var.get(libvlc, "key-pressed") == KEY then
		vlc.var.set(libvlc, "key-pressed", 0)
		local angle = turn(90)
		if angle then turned, turned_angle = vlc.playlist.current(), angle end
	end
	vlc.misc.mwait(vlc.misc.mdate() + 20000) -- 50 times a second, so that quick presses all count
end
