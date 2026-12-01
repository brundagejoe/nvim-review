# nvim-review

Comment on code in neovim and have the comment typed into the Claude Code or Codex pane
next to you in Rex.

`<leader>rc` on a line or a visual selection opens a small compose window. `C-s` sends,
`q` cancels. This appears in the agent's prompt:

```
@src/cart.ts:4  `if (coupon == "HALF") sum = sum / 2;`
Use === here, and coupon codes should be case-insensitive
```

The `@path:line` is a file mention the agent opens itself, relative to the agent's working
directory. The quoted line, included for single-line comments, lets it find the spot after
line numbers shift. A selection becomes `@path:4-9`.

Comments are typed but not submitted. They pile up in the prompt, separated by a blank
line; press Enter in the agent pane when you're done. Notes from
[hunk-rex](https://github.com/brundagejoe/hunk-rex) stack in the same prompt the same way.

## Install

lazy.nvim:

```lua
{ "brundagejoe/nvim-review", config = true }
```

Requires neovim 0.10+ and running inside Rex.

To change the prefix, or turn the keymap off and use `:ReviewComment` (accepts a range):

```lua
require("nvim-review").setup({ prefix = "<leader>c" })
require("nvim-review").setup({ keymaps = false })
```

## Finding the agent pane

Neovim inherits `REX_BLOCK` from the pane it runs in. The plugin lists the other panes
in the session containing that block (or `REX_SESSION`, if set) and asks Rex about each one:

1. `rex block call -b <pane> program_status` — Claude Code reports itself as `claude-code`.
   A record only counts if the process that sent it is still the pane's foreground process.
2. Otherwise `rex block call -b <pane> process` — a foreground `claude` or `codex` counts.

Panes in the same tab win, then panes whose working directory is in this repo. If that
still leaves a tie, it asks once and remembers. The choice is re-checked before every
send, so a closed or replaced agent is never typed into.

If the agent is showing a permission or question prompt, the comment is not sent, since
typed text could pick an option. The compose window stays open; answer the agent, then
`C-s` again.

Comments are sent as bracketed pastes of at most one line break and 500 characters each,
because Claude Code hides larger pastes behind a `[Pasted text #1]` placeholder.
