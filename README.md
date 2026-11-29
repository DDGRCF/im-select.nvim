# im-select.nvim

Automatic input-method switching for Neovim, done correctly: ASCII input
method in normal mode, your real input method back when you start typing —
**including terminal mode**, which is where agent CLIs and every other
`vim.ui` terminal workflow live.

## Why not the other implementations

Most "switch IM on InsertLeave" snippets and plugins break in practice:

1. **Terminal mode is not Insert mode.** Leaving a terminal with
   `<C-\><C-n>` never fires `InsertLeave`, so the agent terminal you're
   typing Chinese prompts into is left uncovered. This plugin hooks
   `ModeChanged` with `t:*` / `*:t` patterns, so terminal mode is a
   first-class citizen alongside insert mode.

2. **Fire-and-forget async switching races with reality.** Spawning the
   switch detached while querying state synchronously means a fast
   `Esc`-then-`i` ends with the English IM stuck in insert mode — the
   classic "sometimes it just doesn't work". IM tools finish in a few
   milliseconds, so this plugin switches **synchronously**: deterministic
   ordering, no races, no perceptible cost.

3. **Saved state gets clobbered.** Implementations that unconditionally
   remember the current IM overwrite your saved Chinese input method with
   the English one as soon as any second event fires while you're already
   in normal mode (e.g. `CmdlineLeave` after running `:`). Here, the
   default IM never overwrites a pending saved state.

## Requirements

One of these input-method tools:

| Platform      | Tool             | Queried as            | Default IM               |
| ------------- | ---------------- | --------------------- | ------------------------ |
| Linux (fcitx5)| `fcitx5-remote`  | input method name     | `keyboard-us`            |
| Linux (ibus)  | `ibus`           | engine name           | `xkb:us::eng`            |
| macOS         | `macism`         | input source id       | `com.apple.keylayout.ABC`|
| macOS         | `im-select`      | input source id       | `com.apple.keylayout.ABC`|
| Windows / WSL | `im-select.exe`  | locale id             | `1033`                   |

## Installation

lazy.nvim:

```lua
{
  "DDGRCF/im-select.nvim",
  opts = {},
}
```

Zero configuration is needed in the common case: the backend is
auto-detected and the event wiring covers insert, cmdline and terminal
modes.

## Configuration

```lua
require("im_select").setup({
  -- override the ASCII input method if auto-detection guesses wrong
  default_im = nil, -- e.g. "keyboard-us", "com.apple.keylayout.ABC", "1033"

  -- force a backend by name ("fcitx5" | "ibus" | "macism" | "im-select" | "im-select.exe")
  -- or pass a custom backend table:
  --   { default_im = "keyboard-us",
  --     query = function() return ... end,
  --     set = function(im) ... end }
  backend = nil,

  -- events that remember the active IM and switch to the ASCII one.
  -- entries are event names or { event, pattern } tuples:
  default_events = {
    "InsertLeave",
    "CmdlineLeave",
    "VimEnter",
    { "ModeChanged", "t:*" },
  },

  -- events that restore the remembered IM:
  restore_events = {
    "InsertEnter",
    { "ModeChanged", "*:t" },
  },

  -- log every event/query/switch for diagnosing intermittent desyncs:
  -- debug = true  -> stdpath("state")/im-select.log
  debug = false,
})
```

## How it behaves

- You're typing Chinese in insert mode or in an agent terminal and hit
  `<Esc>` / `<C-\><C-n>`: the plugin remembers `pinyin` (or `rime`, …) and
  activates `keyboard-us`, so `j`/`k`/`dd` just work.
- You press `i` or re-enter the terminal: `pinyin` comes back exactly
  where you left off.
- Anything in between — running `:commands`, rapid mode flipping, manually
  toggling the IM in normal mode — cannot lose the remembered state.

## Troubleshooting

`:checkhealth im_select` reports the detected backend, the default IM and
the currently active input method.

fcitx5 notes: the plugin switches input methods by **name**
(`fcitx5-remote -s <name>`), so every IM you use must be in your fcitx5
profile — run `fcitx5-remote -n` while your IM is active to see its exact
name.

## Development

Headless smoke test (mock backend, no real IM switching):

```sh
nvim --headless -u NONE -l tests/smoke.lua
```

## License

MIT
