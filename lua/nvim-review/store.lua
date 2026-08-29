-- Session store. Owns the export contract; see SCHEMA.md.
local M = {}

M.session = nil

local root_cache

local function project_root()
  if root_cache then return root_cache end
  local out = vim.fn.systemlist({ 'git', 'rev-parse', '--show-toplevel' })
  if vim.v.shell_error == 0 and out[1] and out[1] ~= '' then
    root_cache = out[1]
  else
    root_cache = vim.fn.getcwd()
  end
  return root_cache
end
M.root = project_root

function M.relpath(abs)
  local root = project_root()
  if abs:sub(1, #root + 1) == root .. '/' then return abs:sub(#root + 2) end
  return abs
end

function M.abspath(rel)
  if rel:sub(1, 1) == '/' then return rel end
  return project_root() .. '/' .. rel
end

local path_cache

-- Lives in the git dir: per-worktree by construction, invisible to git status,
-- removed with `git worktree remove`, and readable in one command.
function M.session_path()
  if path_cache then return path_cache end
  local out = vim.fn.systemlist({
    'git', 'rev-parse', '--path-format=absolute', '--git-path', 'nvim-review.json',
  })
  if vim.v.shell_error == 0 and out[1] and out[1] ~= '' then
    path_cache = out[1]
  else
    local dir = vim.fn.stdpath('state') .. '/nvim-review'
    vim.fn.mkdir(dir, 'p')
    path_cache = dir .. '/' .. vim.fn.sha256(project_root()):sub(1, 16) .. '.json'
  end
  return path_cache
end

local function now()
  return os.date('!%Y-%m-%dT%H:%M:%SZ')
end

local function head_sha()
  local out = vim.fn.systemlist({ 'git', 'rev-parse', 'HEAD' })
  if vim.v.shell_error == 0 and out[1] and out[1] ~= '' then return out[1] end
  return nil
end

local last_mtime

local function stamp()
  local st = (vim.uv or vim.loop).fs_stat(M.session_path())
  last_mtime = st and (st.mtime.sec * 1000000000 + st.mtime.nsec) or 0
end

local function empty()
  return { version = 1, root = project_root(), comments = {} }
end

function M.load()
  local f = io.open(M.session_path(), 'r')
  if not f then
    M.session = empty()
    return M.session
  end
  local raw = f:read('*a')
  f:close()
  local ok, decoded = pcall(vim.json.decode, raw)
  if ok and type(decoded) == 'table' and type(decoded.comments) == 'table' then
    M.session = decoded
    M.session.root = M.session.root or project_root()
  else
    M.session = empty()
  end
  stamp()
  return M.session
end

-- Another nvim instance in this repo may have written since we last looked.
function M.reload_if_changed()
  local st = (vim.uv or vim.loop).fs_stat(M.session_path())
  local m = st and (st.mtime.sec * 1000000000 + st.mtime.nsec) or 0
  if m ~= last_mtime then
    M.load()
    return true
  end
  return false
end

-- Hand-rolled: vim.json.encode has no pretty mode, an empty Lua table encodes as {}
-- rather than [], and table order is arbitrary. Field order here is the contract.
local FIELDS = {
  'id', 'file', 'start_line', 'end_line', 'source', 'body',
  'status', 'created_at', 'git_sha',
}

local function encode_comment(c)
  local parts = {}
  for _, k in ipairs(FIELDS) do
    local v = c[k]
    if v ~= nil then
      parts[#parts + 1] = vim.json.encode(k) .. ':' .. vim.json.encode(v)
    end
  end
  for k, v in pairs(c) do
    if not vim.tbl_contains(FIELDS, k) then
      parts[#parts + 1] = vim.json.encode(k) .. ':' .. vim.json.encode(v)
    end
  end
  return '{' .. table.concat(parts, ',') .. '}'
end

local function encode()
  local rows = {}
  for _, c in ipairs(M.session.comments) do
    rows[#rows + 1] = '    ' .. encode_comment(c)
  end
  return table.concat({
    '{',
    '  "version": 1,',
    '  "root": ' .. vim.json.encode(M.session.root) .. ',',
    '  "generated_at": ' .. vim.json.encode(now()) .. ',',
    '  "comments": [',
    table.concat(rows, ',\n'),
    '  ]',
    '}',
    '',
  }, '\n')
end

function M.save()
  local f = assert(io.open(M.session_path(), 'w'))
  f:write(encode())
  f:close()
  stamp()
end

function M.get(id)
  for _, c in ipairs(M.session.comments) do
    if c.id == id then return c end
  end
end

function M.add(bufnr, srow, erow, body)
  M.load()
  local next_id = 0
  for _, c in ipairs(M.session.comments) do next_id = math.max(next_id, c.id) end
  local c = {
    id = next_id + 1,
    file = M.relpath(vim.api.nvim_buf_get_name(bufnr)),
    start_line = srow,
    end_line = erow,
    source = vim.api.nvim_buf_get_lines(bufnr, srow - 1, erow, false),
    body = body,
    status = 'open',
    created_at = now(),
    git_sha = head_sha(),
  }
  table.insert(M.session.comments, c)
  M.save()
  return c
end

function M.remove(id)
  M.load()
  for i, c in ipairs(M.session.comments) do
    if c.id == id then
      table.remove(M.session.comments, i)
      M.save()
      return true
    end
  end
end

function M.set_status(id, status)
  M.load()
  local c = M.get(id)
  if c then
    c.status = status
    M.save()
  end
end

function M.clear()
  M.load()
  local n = #M.session.comments
  M.session = empty()
  M.save()
  return n
end

return M
