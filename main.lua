-- yatline-disk-free: free space of the filesystem holding the current directory.
--
-- Yazi's Lua API has no statfs binding, so `stat -f` (a single statfs syscall,
-- lighter than `df`) is run on the active tab's cwd in a short one-shot async
-- task. The status-line getter fires that task when the cwd changes, or when the
-- cached value is older than `interval` seconds. There is deliberately no
-- long-running loop: Yazi tracks async plugin runs as tasks, and a loop that never
-- ends makes quitting complain about "unfinished tasks".

local PLUGIN = "yatline-disk-free"

local M = {}

local get_cwd = ya.sync(function() return tostring(cx.active.current.cwd) end)

local set_info = ya.sync(function(st, info)
	st.busy = nil
	local key = info and (info.avail .. "/" .. info.total) or ""
	if st.key ~= key then
		st.key, st.info = key, info
		ui.render()
	end
end)

local function query(cwd)
	-- Skip virtual locations (search://, sftp://, archives, ...)
	if cwd:sub(1, 1) ~= "/" then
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

-- Async entry: one refresh, then exit (so it never blocks quitting).
function M:entry()
	set_info(query(get_cwd()))
end

function M:setup(opts)
	opts = opts or {}
	local st = self
	st.interval = opts.interval or 5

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

	function Yatline.coloreds.get:disk_free()
		-- Kick off a refresh on cwd change or when the value is stale.
		-- `busy` prevents piling up tasks; it self-clears after 10s just in case.
		local cwd = tostring(cx.active.current.cwd)
		local now = ya.time()
		if (not st.busy or now - st.busy > 10)
			and (cwd ~= st.cwd or now - (st.last or 0) >= st.interval) then
			st.busy, st.cwd, st.last = now, cwd, now
			ya.emit("plugin", { PLUGIN })
		end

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
