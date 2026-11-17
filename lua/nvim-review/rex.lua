-- Finds the Claude Code or Codex pane in this Rex session and types into it.
local M = {}

M.AGENTS = { ['claude-code'] = 'Claude Code', codex = 'Codex' }
local BINARIES = { claude = 'claude-code', codex = 'codex' }

local MAX_SEGMENT = 500

local target

local function start(args)
  return vim.system(vim.list_extend({ 'rex' }, args), { text = true, timeout = 5000 })
end

local function json(job)
  local r = job:wait()
  if r.code ~= 0 then return nil, vim.trim(r.stderr or '') end
  local ok, v = pcall(vim.json.decode, r.stdout, { luanil = { object = true, array = true } })
  if not ok then return nil, 'rex returned invalid JSON' end
  return v
end

local function canonical(path)
  return (vim.uv or vim.loop).fs_realpath(path) or path
end

local function within(child, parent)
  return child == parent or child:sub(1, #parent + 1) == parent .. '/'
end

-- Rex keeps status records after the program that sent them exits, so a record
-- only counts when the process that sent it is still in the foreground.
local function detect(records, fg)
  if not fg then return nil end
  for _, r in ipairs(records or {}) do
    if r.effective_app and M.AGENTS[r.effective_app] and r.owner and r.owner.pid == fg.pid then
      return { app = r.effective_app, state = r.state, status_at = r.updated_at }
    end
  end
  local names = { fg.argv0, fg.invoked_path and vim.fs.basename(fg.invoked_path), fg.name }
  for i = 1, 3 do
    local app = names[i] and BINARIES[names[i]]
    if app then return { app = app, state = 'unknown' } end
  end
end

local function inspect_start(block)
  return {
    status = start({ 'block', 'call', '-b', block, 'program_status' }),
    process = start({ 'block', 'call', '-b', block, 'process' }),
  }
end

local function inspect_finish(jobs)
  local status = json(jobs.status)
  local proc = json(jobs.process)
  if not status or not proc then return nil end
  local agent = detect(status.records, proc.foreground)
  if agent and proc.foreground.cwd then agent.cwd = canonical(proc.foreground.cwd) end
  return agent
end

-- Agent panes in this Rex session, nearest first: same tab, then working in the repo.
local function find(root)
  local me_job = start({ 'block', 'inspect', vim.env.REX_BLOCK, '--json' })
  local ls_job = start({ 'block', 'ls', '-s', vim.env.REX_SESSION, '--json', '--short=false' })
  local me, err = json(me_job)
  if not me then return nil, err end
  local ls, ls_err = json(ls_job)
  if not ls then return nil, ls_err end

  local pending = {}
  for _, b in ipairs(ls.blocks or {}) do
    if b.block_id ~= me.block.block_id then
      pending[#pending + 1] = { block = b, jobs = inspect_start(b.block_id) }
    end
  end

  root = canonical(root)
  local panes = {}
  for _, p in ipairs(pending) do
    local agent = inspect_finish(p.jobs)
    if agent then
      local cwd = agent.cwd
      panes[#panes + 1] = {
        block = p.block.block_id,
        app = agent.app,
        state = agent.state,
        status_at = agent.status_at,
        cwd = cwd,
        same_window = p.block.window_id == me.block.window_id,
        in_repo = cwd ~= nil and (within(cwd, root) or within(root, cwd)),
      }
    end
  end
  table.sort(panes, function(a, b)
    if a.same_window ~= b.same_window then return a.same_window end
    if a.in_repo ~= b.in_repo then return a.in_repo end
    return false
  end)
  return panes
end

local function label(pane)
  local where = pane.cwd and vim.fn.fnamemodify(pane.cwd, ':~') or pane.block
  local tags = { pane.same_window and 'this tab' or 'other tab' }
  if pane.state ~= 'unknown' then tags[#tags + 1] = pane.state end
  return ('%s — %s (%s)'):format(M.AGENTS[pane.app], where, table.concat(tags, ', '))
end

-- Re-checked before every send so a closed or replaced agent is never typed into.
local function recheck()
  if not target then return nil end
  local agent = inspect_finish(inspect_start(target.block))
  if agent and agent.app == target.app then
    target.state, target.status_at = agent.state, agent.status_at
    return target
  end
  target = nil
end

-- Calls back with the pane to send to, or nil and an error. Nil with no error means cancelled.
function M.target(root, cb)
  if not vim.env.REX_SESSION or not vim.env.REX_BLOCK then
    return cb(nil, 'not running inside Rex')
  end
  local pane = recheck()
  if pane then return cb(pane) end

  local panes, err = find(root)
  if not panes then return cb(nil, err) end
  if #panes == 0 then return cb(nil, 'no Claude Code or Codex pane in this Rex session') end

  local first = panes[1]
  local best = vim.tbl_filter(function(p)
    return p.same_window == first.same_window and p.in_repo == first.in_repo
  end, panes)
  local function pick(p)
    if p then target = p end
    cb(p)
  end
  if #best == 1 then return pick(best[1]) end
  vim.ui.select(best, { prompt = 'Send comments to which agent?', format_item = label }, pick)
end

-- Claude Code folds a paste with three or more line breaks, or roughly 800
-- characters, into a "[Pasted text #1]" placeholder that hides the comment.
-- Each segment carries at most one line break and MAX_SEGMENT characters.
local function segments(text)
  local out = {}
  for i, line in ipairs(vim.split(text, '\n', { plain = true })) do
    local prefix = i > 1 and '\n' or ''
    local n = vim.fn.strchars(line)
    if n == 0 then
      if prefix ~= '' then out[#out + 1] = prefix end
    else
      for s = 0, n - 1, MAX_SEGMENT do
        out[#out + 1] = (s == 0 and prefix or '') .. vim.fn.strcharpart(line, s, MAX_SEGMENT)
      end
    end
  end
  return out
end

-- Shared with hunk-rex so notes from either tool start on their own line. After
-- typing into a pane, a tool records the agent's status timestamp there. If the
-- status hasn't changed since, the prompt hasn't been submitted and still holds
-- earlier notes.
local function marker(pane)
  local dir = (vim.env.XDG_STATE_HOME or (vim.env.HOME .. '/.local/state')) .. '/rex-review'
  return dir, dir .. '/' .. pane.block:gsub('[^%w%-]', '_')
end

local function prompt_has_notes(pane)
  local _, path = marker(pane)
  local f = io.open(path, 'r')
  if not f then return false end
  local recorded = f:read('*a')
  f:close()
  return recorded == (pane.status_at or '')
end

local function remember_paste(pane)
  local dir, path = marker(pane)
  vim.fn.mkdir(dir, 'p')
  local f = io.open(path, 'w')
  if not f then return end
  f:write(pane.status_at or '')
  f:close()
end

-- Types text into the agent's prompt without submitting it.
function M.stage(pane, text)
  if pane.state == 'blocked' then
    return false, M.AGENTS[pane.app] .. ' is waiting on you; answer it, then save again'
  end
  local data = {}
  for _, s in ipairs(segments((prompt_has_notes(pane) and '\n\n' or '') .. text)) do
    data[#data + 1] = '\27[200~' .. s .. '\27[201~'
  end
  local r = vim.system({ 'rex', 'send', '-b', pane.block }, { stdin = table.concat(data), text = true }):wait()
  if r.code ~= 0 then return false, vim.trim(r.stderr or '') end
  remember_paste(pane)
  return true
end

return M
