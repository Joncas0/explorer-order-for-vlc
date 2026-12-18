-- Explorer Order for VLC - Delete and 4 keys. Copyright (C) 2026 Joncas0
-- SPDX-License-Identifier: GPL-2.0-or-later
--
-- Delete: moves the file that is playing to the Recycle Bin, and plays the next one.
-- 4:      selects the file that is playing in the Explorer window of its folder, or unselects it
--         when it is selected, like Ctrl+click. Playback and the other selected files stay as they are.
--
-- Both need Windows features that a VLC script cannot reach. This script writes a request file,
-- and ExplorerOrder.exe, which stays in the background while VLC is open, carries it out.

local DELETE, SELECT = 0x00360000, string.byte("4") -- VLC's codes for these keys
local DATA = vlc.config.userdatadir() .. "\\"
local PROGRAM = os.getenv("LOCALAPPDATA") .. "\\ExplorerOrder\\ExplorerOrder.exe"
local libvlc = vlc.object.libvlc()

local function wait(seconds) vlc.misc.mwait(vlc.misc.mdate() + seconds * 1000000) end

local function read(name) -- the text of a file in VLC's settings folder, or nothing
	local file = vlc.io.open(DATA .. name, "rb")
	if not file then return end
	local text = file:read("*a")
	file:close()
	return text
end

-- Adds a file to a request, and makes sure ExplorerOrder.exe is there to take it.
local function ask(request, path)
	local file = vlc.io.open(DATA .. request, "ab")
	file:write(path .. "\n")
	file:close()
	for _ = 1, 10 do
		if not read(request) then return end -- taken
		wait(0.1)
	end
	-- VLC was opened some other way, so the program is not there. Starting it from a script
	-- shows a command window for a moment; it then stays until VLC closes.
	os.execute('start "" "' .. PROGRAM .. '" --stay')
end

local function playing() -- the playlist id and the full path of the file that plays
	local item = vlc.input.item()
	return vlc.playlist.current(), item and vlc.strings.make_path(item:uri())
end

local function delete()
	local id, path = playing()
	if not path then return end -- nothing plays, or it is not a file on this PC
	vlc.playlist.next()
	for _ = 1, 50 do -- up to 5 seconds for the next video to start; VLC then lets go of the file
		if vlc.playlist.current() ~= id then break end
		wait(0.1)
	end
	vlc.playlist.delete(id)
	ask("explorer-order-delete.txt", path)
end

local function select()
	local _, path = playing()
	if not path then return end
	vlc.io.unlink(DATA .. "explorer-order-message.txt")
	ask("explorer-order-select.txt", path)
	for _ = 1, 20 do -- show the result, so it is clear even in fullscreen
		local message = read("explorer-order-message.txt")
		if message then
			vlc.io.unlink(DATA .. "explorer-order-message.txt")
			return vlc.osd.message(message, nil, "top-left", 2000000)
		end
		wait(0.1)
	end
end

while true do
	local key = vlc.var.get(libvlc, "key-pressed")
	if key == DELETE or key == SELECT then
		-- VLC remembers the last key. Clearing it makes a second press of the same key visible.
		vlc.var.set(libvlc, "key-pressed", 0)
		local ok, err = pcall(key == DELETE and delete or select)
		if not ok then
			-- VLC says this once, when it closes. Going on would keep VLC running without a window.
			if tostring(err):find("Interrupted", 1, true) then return end
			vlc.msg.err("explorer_keys: " .. tostring(err))
		end
	end
	wait(0.02)
end
