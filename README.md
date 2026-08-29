# nvim-review

Inline code comments in neovim, exported in a form agents can read.

Open a file, hit a key, write a comment. It renders inline and follows the code as you
edit. An agent picks the whole set up with one command and does whatever you tell it to
with them — review the changes, answer your questions, work through a list.

Inspired by [hunk](https://github.com/modem-dev/hunk)'s review flow, but file-centric
rather than diff-centric: annotate anywhere in the tree, not just inside a changeset.

```
  export function amountDue(invoice: Invoice) {
▌   if (invoice.status === 'paid') {
▌     return invoice.total
▌   }
  ▌ #1
  ▌ This branch ignores credits for paid invoices.
  ▌ Intentional, or a bug we've been eating?
    return invoice.total - invoice.credits
  }
```

## Install

lazy.nvim:

```lua
{ "brundagejoe/nvim-review", config = true }
```

packer:

```lua
use { "brundagejoe/nvim-review", config = function() require("nvim-review").setup() end }
```

Requires neovim 0.10+ and git 2.31+.

## Use

| key | does |
| --- | --- |
| `<leader>rc` | comment on the current line, or the visual selection |
| `<leader>rl` | list every comment in a quickfix window |
| `<leader>rx` | toggle a comment resolved |
| `<leader>rd` | delete the comment under the cursor |

In the compose window: `C-s` saves, `q` cancels.

Commands: `:ReviewComment` (accepts a range), `:ReviewList`, `:ReviewResolve`,
`:ReviewDelete`, `:ReviewPath`.

## Clearing

`:ReviewClear` deletes every comment in the current worktree. It tells you how many
there are and asks first; `:ReviewClear!` skips the prompt. `<leader>rd` deletes just
the one under the cursor.

Comments persist across neovim restarts — they have to, or closing the editor to run an
agent would throw them away. `:ReviewClear` is how a batch ends.

To change the prefix, or turn the default keymaps off entirely:

```lua
require("nvim-review").setup({ prefix = "<leader>c" })
require("nvim-review").setup({ keymaps = false })
```

## Handing comments to an agent

Comments live in a JSON file inside the git dir, so they are per-worktree, invisible to
`git status`, and cleaned up with the worktree. An agent reads all of them with:

```bash
cat "$(git rev-parse --path-format=absolute --git-path nvim-review.json)"
```

`skills/nvim-review/SKILL.md` is a ready-made Claude Code skill that does this. Copy it
into `.claude/skills/` in your project, or point your own tooling at the file.

The format is documented in [SCHEMA.md](SCHEMA.md) and is meant to be built on — the
plugin is plumbing, the interesting part is what you write on top of it.

Each comment carries the source lines as they were when you wrote it, so an agent that
has since edited the file can still find the code you meant.

## Scope

The plugin is the only writer. Nothing outside neovim modifies the session file.

Comments are not committed, not shared, and not synced anywhere.

Two neovim instances open on the same worktree share one session. Each reloads before
writing, so they will not overwrite each other, and each picks up the other's comments
when you switch buffers.
