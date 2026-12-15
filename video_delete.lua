-- Explorer Order for VLC - delete key. Copyright (C) 2026 Joncas0
-- SPDX-License-Identifier: GPL-2.0-or-later
--
-- The Delete key moves the file that is playing to the Recycle Bin, and plays the next one.
-- VLC keeps the file open while it plays and a script cannot use the Recycle Bin, so this
-- lists the file, and ExplorerOrder.exe moves it once VLC has let go of it.

local DELETE = 0x00360000 -- VLC's code for the Delete key
local LIST = vlc.config.userdatadir() .. "\\explorer-order-delete.txt"
local PROGRAM = os.getenv("LOCALAPPDATA") .. "\\ExplorerOrder\\ExplorerOrder.exe"
local libvlc = vlc.object.libvlc()

local function delete_current()
	local id, item = vlc.playlist.current(), vlc.input.item()
	local path = item and vlc.strings.make_path(item:uri())
	if not path then return end -- nothing plays, or it is not a file on this PC

	local list = vlc.io.open(LIST, "ab")
	list:write(path .. "\n")
	list:close()

	vlc.playlist.next()
	for _ = 1, 50 do -- up to 5 seconds for the next video to start
		if vlc.playlist.current() ~= id then break end
		vlc.misc.mwait(vlc.misc.mdate() + 100000)
	end
	vlc.playlist.delete(id)

	-- ExplorerOrder.exe stays in the background while VLC runs, when it opened VLC, and takes the list.
	for _ = 1, 10 do
		local still = vlc.io.open(LIST, "rb")
		if not still then return end
		still:close()
		vlc.misc.mwait(vlc.misc.mdate() + 100000)
	end
	-- VLC was opened some other way. Starting the program from a script shows a command window for a moment.
	os.execute('start "" "' .. PROGRAM .. '" --recycle')
end

while true do
	-- VLC remembers the last key. Clearing it makes a second press of the same key visible.
	if vlc.var.get(libvlc, "key-pressed") == DELETE then
		vlc.var.set(libvlc, "key-pressed", 0)
		local ok, err = pcall(delete_current)
		if not ok then vlc.msg.err("video_delete: " .. tostring(err)) end
	end
	vlc.misc.mwait(vlc.misc.mdate() + 20000)
end
