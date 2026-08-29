local store = require('nvim-review.store')
local render = require('nvim-review.render')

local M = {}

local function compose(title, initial, on_submit)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].filetype = 'markdown'
  vim.bo[buf].bufhidden = 'wipe'
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, initial or { '' })

  local width = math.min(78, math.floor(vim.o.columns * 0.7))
  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'cursor',
    row = 1,
    col = 0,
    width = width,
    height = 8,
    border = 'rounded',
    title = ' ' .. title .. '  ·  C-s save  ·  q cancel ',
    style = 'minimal',
  })

  local function close()
    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
  end
  local function submit()
    local body = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
    close()
    body = body:gsub('^%s+', ''):gsub('%s+$', '')
    if body ~= '' then on_submit(body) end
  end

  vim.keymap.set({ 'n', 'i' }, '<C-s>', submit, { buffer = buf })
  vim.keymap.set('n', 'q', close, { buffer = buf })
  vim.cmd('startinsert')
end

function M.comment(line1, line2)
  local bufnr = vim.api.nvim_get_current_buf()
  if vim.api.nvim_buf_get_name(bufnr) == '' then
    return vim.notify('nvim-review: buffer has no file', vim.log.levels.WARN)
  end
  local n = line2 - line1 + 1
  compose(('comment · %d line%s'):format(n, n == 1 and '' or 's'), nil, function(body)
    store.add(bufnr, line1, line2, body)
    render.render(bufnr)
  end)
end

function M.delete()
  local c = render.at_cursor()
  if not c then return vim.notify('nvim-review: no comment here', vim.log.levels.WARN) end
  store.remove(c.id)
  render.render(0)
end

function M.toggle_resolved()
  local c = render.at_cursor()
  if not c then return vim.notify('nvim-review: no comment here', vim.log.levels.WARN) end
  store.set_status(c.id, c.status == 'resolved' and 'open' or 'resolved')
  render.render(0)
end

function M.list()
  local items = {}
  for _, c in ipairs(store.session.comments) do
    items[#items + 1] = {
      filename = store.abspath(c.file),
      lnum = c.start_line,
      text = ('#%d %s%s'):format(c.id, c.status == 'resolved' and '[done] ' or '', (c.body:gsub('%s+', ' '))),
    }
  end
  vim.fn.setqflist({}, ' ', { title = 'nvim-review', items = items })
  vim.cmd('copen')
end

function M.setup(opts)
  opts = opts or {}
  render.setup_highlights()
  store.load()

  local cmd = vim.api.nvim_create_user_command
  cmd('ReviewComment', function(a) M.comment(a.line1, a.line2) end, { range = true })
  cmd('ReviewDelete', M.delete, {})
  cmd('ReviewResolve', M.toggle_resolved, {})
  cmd('ReviewList', M.list, {})
  cmd('ReviewClear', function(a)
    store.load()
    local n = #store.session.comments
    if n == 0 then
      return vim.notify('nvim-review: no comments to clear')
    end
    local label = ('%d comment%s'):format(n, n == 1 and '' or 's')
    if not a.bang and vim.fn.confirm('Delete all ' .. label .. '?', '&Yes\n&No', 2) ~= 1 then
      return
    end
    store.clear()
    render.render_all()
    vim.notify('nvim-review: cleared ' .. label)
  end, { bang = true, desc = 'Delete every comment in this worktree' })
  cmd('ReviewPath', function() vim.notify(store.session_path()) end, {})

  if opts.keymaps ~= false then
    local p = opts.prefix or '<leader>r'
    vim.keymap.set({ 'n', 'x' }, p .. 'c', ':ReviewComment<CR>', { silent = true, desc = 'Review: comment' })
    vim.keymap.set('n', p .. 'd', M.delete, { desc = 'Review: delete comment' })
    vim.keymap.set('n', p .. 'x', M.toggle_resolved, { desc = 'Review: toggle resolved' })
    vim.keymap.set('n', p .. 'l', M.list, { desc = 'Review: list comments' })
  end

  local grp = vim.api.nvim_create_augroup('NvimReview', { clear = true })
  vim.api.nvim_create_autocmd({ 'BufReadPost', 'BufEnter' }, {
    group = grp,
    callback = function(a)
      store.reload_if_changed()
      render.render(a.buf)
    end,
  })
  vim.api.nvim_create_autocmd('BufWritePost', {
    group = grp,
    callback = function(a)
      render.sync(a.buf)
      render.render(a.buf)
    end,
  })
  vim.api.nvim_create_autocmd('ColorScheme', { group = grp, callback = render.setup_highlights })

end

return M
