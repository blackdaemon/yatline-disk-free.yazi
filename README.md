# yatline-disk-free.yazi

An addon for [yatline.yazi](https://github.com/imsi32/yatline.yazi) that shows the free space
of the filesystem holding the current directory, e.g. `󰋊 112.4G free (23%)`.
The text turns yellow and then red as the disk fills up.

Yazi's Lua API has no `statfs` binding, so the plugin runs `stat -f` (a single syscall, lighter
than `df`). It refreshes right away when you change directory or switch tabs, and otherwise every
`interval` seconds, even while Yazi sits idle.

The polling loop runs as a `ya.async()` coroutine started from `setup()`, not as an async plugin
entry. The task scheduler never sees it, so it doesn't show in the task manager (`w`) and quitting
Yazi never stops at "There are unfinished tasks".

## Requirements

- [yazi](https://github.com/sxyazi/yazi) version >= 25.12.29 (for `ya.async()`)
- [yatline.yazi](https://github.com/imsi32/yatline.yazi)
- `stat` from GNU coreutils (supports `-f -c`)

## Installation

```sh
ya pkg add blackdaemon/yatline-disk-free.yazi
```

## Usage

> [!IMPORTANT]
> Add this to your `~/.config/yazi/init.lua` after `yatline.yazi` initialization.

With default settings:
```lua
require("yatline-disk-free"):setup()
```

Overriding the default settings:
```lua
require("yatline-disk-free"):setup({
    interval = 5,          -- seconds between periodic refreshes
    tick = 1,              -- seconds between cwd-change checks
    icon = "󰋊",
    color = "silver",      -- normal color
    warn_color = "yellow", -- used below warn_percent free
    crit_color = "red",    -- used below crit_percent free
    warn_percent = 20,
    crit_percent = 10,
    show_percent = true,   -- append "(NN%)"
})
```

Then, add it in one of your sections in the yatline configuration using:

```lua
{ type = "coloreds", name = "disk_free" }
```

Virtual locations (search results, archives, remote filesystems) show nothing.
