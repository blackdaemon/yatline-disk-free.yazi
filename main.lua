-- yatline-disk-free: free space of the filesystem holding the current directory.
--
-- Yazi's Lua API has no statfs binding, so `stat -f` (a single statfs syscall,
-- lighter than `df`) is run on the active tab's cwd:
--   * as soon as the cwd changes (checked every `tick` seconds),
--   * otherwise every `interval` seconds, so background disk usage shows up even
--     while Yazi sits idle.
--
-- The polling loop is started with `ya.async()` from `setup()`, i.e. on the main
-- Lua state. Unlike an async plugin entry (`ya.emit("plugin", ...)`), which the
-- scheduler registers as a user task, a `ya.async()` coroutine is not a task: it
-- never appears in the task manager and never triggers the "There are unfinished
-- tasks" prompt on quit. (Same mechanism Yazi's bundled zoxide/trash/dds plugins use.)
--
-- `cx` is scoped userdata that is only valid inside synchronous callbacks, so the
-- loop never touches it: the cwd is captured as a string by a `cd`/`tab`
-- subscription and by the status-line getter, and the loop reads that string.

local M = {}

-- `ya.time()` returns a number on Yazi <= 26.9.1 and a `Time` userdata on nightly (yazi#4395).
local function now()
	local t = ya.time()
	if type(t) == "userdata" then
		return t.unix
	end
	return t
end

local function query(cwd)
	-- Skip virtual locations (search://, sftp://, archives, ...)
	if not cwd or cwd:sub(1, 1) ~= "/" then
		return nil
	end
	local out = Command("stat"):arg({ "-f", "-c", "%a %b %S", "--", cwd }):output()
	if not out or not out.status.success then
		return nil
	end
	local avail, blocks, bsize = out.stdout:match("(%d+)%s+(%d+)%s+(%d+)")
	if not avail then
		return nil
	end
	bsize = tonumber(bsize)
	return { avail = tonumber(avail) * bsize, total = tonumber(blocks) * bsize }
end

local function human(bytes)
	local units = { "B", "K", "M", "G", "T", "P" }
	local i = 1
	while bytes >= 1024 and i < #units do
		bytes, i = bytes / 1024, i + 1
	end
	return string.format(i == 1 and "%d%s" or "%.1f%s", bytes, units[i])
end

-- Background loop. Runs for the lifetime of Yazi and is simply dropped on exit.
local function poll(st)
	local last_cwd, last_time = nil, 0
	while true do
		local cwd, t = st.cwd, now()
		if cwd and (cwd ~= last_cwd or t - last_time >= st.interval) then
			last_cwd, last_time = cwd, t
			local ok, info = pcall(query, cwd)
			info = ok and info or nil
			local key = info and (info.avail .. "/" .. info.total) or ""
			if st.key ~= key then
				st.key, st.info = key, info
				ui.render()
			end
		end
		ya.sleep(st.tick)
	end
end

function M:setup(opts)
	opts = opts or {}
	local st = { interval = opts.interval or 5, tick = opts.tick or 1 }

	local icon = opts.icon or "󰋊"
	local color = opts.color or "silver"
	local warn_color = opts.warn_color or "yellow"
	local crit_color = opts.crit_color or "red"
	local warn_percent = opts.warn_percent or 20
	local crit_percent = opts.crit_percent or 10
	local show_percent = opts.show_percent ~= false

	if Yatline == nil then
		return
	end

	local function capture_cwd() st.cwd = tostring(cx.active.current.cwd) end
	ps.sub("cd", capture_cwd)
	ps.sub("tab", capture_cwd)

	ya.async(poll, st)

	function Yatline.coloreds.get:disk_free()
		capture_cwd()

		local info = st.info
		if not info or info.total == 0 then
			return {}
		end

		local pct = info.avail * 100 / info.total
		local fg = pct < crit_percent and crit_color or pct < warn_percent and warn_color or color
		local text = string.format(" %s %s free", icon, human(info.avail))
		if show_percent then
			text = text .. string.format(" (%d%%)", math.floor(pct + 0.5))
		end
		return { { text .. " ", fg } }
	end
end

return M
