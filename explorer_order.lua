-- Explorer Order for VLC - VLC interface script. Copyright (C) 2026 Joncas0
-- SPDX-License-Identifier: GPL-2.0-or-later
--
-- Plays the list written by ExplorerOrder.exe when a video is opened.
-- explorer-order.txt: line 1 = position to start at, then one path per line in Explorer's order.

local QUEUE = vlc.config.userdatadir() .. "\\explorer-order.txt"

local function play(text)
	local start, items = nil, {}
	for line in text:gmatch("[^\r\n]+") do
		if start then
			items[#items + 1] = { path = vlc.strings.make_uri(line) }
		else
			start = tonumber(line)
		end
	end

	vlc.playlist.clear()
	vlc.playlist.enqueue(items)
	vlc.playlist.gotoitem(vlc.playlist.get("playlist", false).children[start].id)
end

-- At startup, wait for the main window. Playing sooner opens the video in a separate window.
while not vlc.var.get(vlc.object.playlist(), "window") do
	vlc.misc.mwait(vlc.misc.mdate() + 10000)
end

while true do
	-- vlc.io, not io: plain io cannot open the file when the Windows user name is not English.
	local file = vlc.io.open(QUEUE, "rb")
	if file then
		local text = file:read("*a")
		file:close()
		-- Deleting it tells the launcher that VLC took the list. If two VLC windows
		-- are open, only the one that deletes it plays it.
		if vlc.io.unlink(QUEUE) == 0 then
			local ok, err = pcall(play, text)
			if not ok then vlc.msg.err("explorer_order: " .. tostring(err)) end
		end
	end
	vlc.misc.mwait(vlc.misc.mdate() + 100000) -- check 10 times a second
end
