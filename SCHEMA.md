# nvim-review export contract

Canonical location: `$(git rev-parse --path-format=absolute --git-path nvim-review.json)`

Living inside the git dir makes the session per-worktree by construction, invisible to
`git status`, and removed along with the worktree. Outside a git repo it falls back to
`stdpath('state')/nvim-review/<sha256(cwd)[0:16]>.json`.

```json
{
  "version": 1,
  "root": "/Users/joebrundage/code/myapp",
  "generated_at": "2026-08-28T21:55:04Z",
  "comments": [
    {
      "id": 3,
      "file": "src/billing/invoice.ts",
      "start_line": 88,
      "end_line": 92,
      "source": [
        "  if (invoice.status === 'paid') {",
        "    return invoice.total",
        "  }",
        "  return invoice.total - invoice.credits",
        "}"
      ],
      "body": "This branch ignores credits for paid invoices.\nIntentional, or a bug we've been eating?",
      "status": "open",
      "created_at": "2026-08-28T21:52:10Z",
      "git_sha": "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0"
    }
  ]
}
```

## Field notes

- `file` is relative to `root`. Always POSIX separators.
- `source` is the commented lines **as they were when you commented**. This is the
  content anchor — an agent that has since edited the file can re-locate the code by
  matching this instead of trusting `start_line`.
- `start_line` / `end_line` are 1-indexed, inclusive. Kept live by extmarks while the
  buffer is open, resynced on `BufWritePost`.
- `status` is `"open"` or `"resolved"`, toggled by the human in nvim.
- `git_sha` is omitted outside a git repo.

## Read-only

Nothing outside nvim writes this file. Agents consume it; the plugin owns it.
