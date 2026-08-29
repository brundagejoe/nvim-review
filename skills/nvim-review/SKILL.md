---
name: nvim-review
description: Read the inline code comments the user left in their neovim session. Use when the user refers to "my comments", "the comments I left", "what I marked up", or invokes a review skill built on nvim-review.
---

# nvim-review

The user annotates code inline in neovim. Those annotations live in a JSON file
keyed to this project.

## Read the comments

```bash
cat "$(git rev-parse --path-format=absolute --git-path nvim-review.json)"
```

If the file does not exist there are no comments — say so, do not guess. Outside a git
repo, run `nvim --headless -c 'lua io.write(require("nvim-review.store").session_path())' -c qa`
to locate it instead.

## Interpreting a comment

Each comment carries `file`, `start_line`, `end_line`, and `source` — the exact lines
as they were when the user wrote it.

**Trust `source` over `start_line`.** Line numbers drift once you edit a file. Locate
the code by matching `source`; fall back to the line numbers only when the source no
longer appears in the file, and say so when that happens.

Skip comments with `"status": "resolved"` unless asked otherwise.

## Scope

This file is read-only. Do not write to it — report findings in your normal output,
referencing comments by `#id` so the user can match them up.
