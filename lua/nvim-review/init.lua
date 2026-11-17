local rex = require('nvim-review.rex')

local M = {}

local MAX_QUOTE = 120

local function compose(title, on_submit)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].filetype = 'markdown'
  vim.bo[buf].bufhidden = 'wipe'

  local width = math.min(78, math.floor(vim.o.columns * 0.7))
  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'cursor',
    row = 1,
    col = 0,
    width = width,
    height = 8,
    border = 'rounded',
    title = ' ' .. title .. '  ·  C-s send  ·  q cancel ',
    style = 'minimal',
  })

  local function close()
    vim.cmd('stopinsert')
    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
  end
  local function submit()
    local body = vim.trim(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n'))
    if body == '' then return close() end
    on_submit(body, close)
  end

  vim.keymap.set({ 'n', 'i' }, '<C-s>', submit, { buffer = buf })
  vim.keymap.set('n', 'q', close, { buffer = buf })
  vim.cmd('startinsert')
end

local function inline_code(text)
  local t = vim.trim(text)
  if vim.fn.strchars(t) > MAX_QUOTE then t = vim.fn.strcharpart(t, 0, MAX_QUOTE - 1) .. '…' end
  return t:find('`', 1, true) and ('`` ' .. t .. ' ``') or ('`' .. t .. '`')
end

-- Claude resolves @ mentions from its own working directory.
local function mention(path, cwd)
  if cwd and path:sub(1, #cwd + 1) == cwd .. '/' then return path:sub(#cwd + 2) end
  return path
end

local function format(c, cwd)
  local single = c.line1 == c.line2
  local head = ('@%s:%s'):format(mention(c.path, cwd), single and c.line1 or (c.line1 .. '-' .. c.line2))
  if single and vim.trim(c.quote) ~= '' then head = head .. '  ' .. inline_code(c.quote) end
  return head .. '\n' .. c.body
end

local function warn(msg)
  vim.notify('nvim-review: ' .. msg, vim.log.levels.WARN)
end

function M.comment(line1, line2)
  local bufnr = vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name == '' then return warn('buffer has no file') end

  local path = (vim.uv or vim.loop).fs_realpath(name) or name
  local root = vim.fs.root(path, '.git') or vim.fn.getcwd()
  local quote = vim.api.nvim_buf_get_lines(bufnr, line1 - 1, line1, false)[1] or ''
  local n = line2 - line1 + 1

  compose(('comment · %d line%s'):format(n, n == 1 and '' or 's'), function(body, close)
    rex.target(root, function(pane, err)
      if not pane then
        if err then warn(err) end
        return
      end
      local c = { path = path, line1 = line1, line2 = line2, quote = quote, body = body }
      local ok, send_err = rex.stage(pane, format(c, pane.cwd))
      if not ok then return warn(send_err) end
      close()
    end)
  end)
end

function M.setup(opts)
  opts = opts or {}
  vim.api.nvim_create_user_command('ReviewComment', function(a) M.comment(a.line1, a.line2) end, { range = true })
  if opts.keymaps ~= false then
    local key = (opts.prefix or '<leader>r') .. 'c'
    vim.keymap.set({ 'n', 'x' }, key, ':ReviewComment<CR>', { silent = true, desc = 'Review: comment to agent' })
  end
end

return M
