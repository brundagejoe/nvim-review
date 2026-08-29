-- Extmark rendering. Extmarks are what make comments survive edits to the buffer.
local store = require('nvim-review.store')

local M = {}
local ns = vim.api.nvim_create_namespace('nvim-review')
M.ns = ns

-- bufnr -> { { mark = <extmark id>, comment = <comment id> }, ... }
M.marks = {}

function M.setup_highlights()
  local hl = vim.api.nvim_set_hl
  hl(0, 'NvimReviewSign', { link = 'DiagnosticSignInfo', default = true })
  hl(0, 'NvimReviewGutter', { link = 'DiagnosticVirtualTextInfo', default = true })
  hl(0, 'NvimReviewBody', { link = 'Comment', default = true })
  hl(0, 'NvimReviewRange', { underline = true, default = true })
end

local function wrap(text, width)
  local out = {}
  for _, para in ipairs(vim.split(text, '\n', { plain = true })) do
    local line = ''
    for word in para:gmatch('%S+') do
      if line == '' then
        line = word
      elseif vim.fn.strdisplaywidth(line .. ' ' .. word) <= width then
        line = line .. ' ' .. word
      else
        out[#out + 1] = line
        line = word
      end
    end
    out[#out + 1] = line
  end
  return out
end

local function virt_lines(c, indent)
  local pad = string.rep(' ', indent)
  local lines = {}
  local head = ('#%d'):format(c.id)
  if c.status == 'resolved' then head = head .. '  · resolved' end
  lines[#lines + 1] = { { pad .. '▌ ', 'NvimReviewGutter' }, { head, 'NvimReviewGutter' } }
  for _, l in ipairs(wrap(c.body, 74 - indent)) do
    lines[#lines + 1] = { { pad .. '▌ ', 'NvimReviewGutter' }, { l, 'NvimReviewBody' } }
  end
  return lines
end

local function line_len(bufnr, row)
  return #(vim.api.nvim_buf_get_lines(bufnr, row - 1, row, false)[1] or '')
end

function M.render(bufnr)
  if not bufnr or bufnr == 0 then bufnr = vim.api.nvim_get_current_buf() end
  if not vim.api.nvim_buf_is_loaded(bufnr) then return end
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name == '' or vim.bo[bufnr].buftype ~= '' then return end

  local rel = store.relpath(name)
  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
  M.marks[bufnr] = {}

  local last = vim.api.nvim_buf_line_count(bufnr)
  for _, c in ipairs(store.session.comments) do
    if c.file == rel then
      local srow = math.max(1, math.min(c.start_line, last))
      local erow = math.max(srow, math.min(c.end_line, last))
      local anchor = vim.api.nvim_buf_get_lines(bufnr, srow - 1, srow, false)[1] or ''
      local indent = #(anchor:match('^%s*') or '')

      -- Range mark: owns the highlight, the sign, and the tracked position.
      local mark = vim.api.nvim_buf_set_extmark(bufnr, ns, srow - 1, 0, {
        end_row = erow - 1,
        end_col = line_len(bufnr, erow),
        hl_group = 'NvimReviewRange',
        sign_text = '▌',
        sign_hl_group = 'NvimReviewSign',
      })
      -- Body mark: virt_lines render below their own row, so it hangs off the last line.
      vim.api.nvim_buf_set_extmark(bufnr, ns, erow - 1, 0, {
        virt_lines = virt_lines(c, indent),
      })
      table.insert(M.marks[bufnr], { mark = mark, comment = c.id })
    end
  end
end

function M.render_all()
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) then M.render(b) end
  end
end

-- Pull positions back out of the extmarks after the user has edited the file.
function M.sync(bufnr)
  if not bufnr or bufnr == 0 then bufnr = vim.api.nvim_get_current_buf() end
  local marks = M.marks[bufnr]
  if not marks then return end
  local dirty = false
  for _, m in ipairs(marks) do
    local pos = vim.api.nvim_buf_get_extmark_by_id(bufnr, ns, m.mark, { details = true })
    if pos and pos[1] then
      local c = store.get(m.comment)
      if c then
        local s = pos[1] + 1
        local e = ((pos[3] and pos[3].end_row) or pos[1]) + 1
        if c.start_line ~= s or c.end_line ~= e then
          c.start_line, c.end_line = s, e
          c.source = vim.api.nvim_buf_get_lines(bufnr, s - 1, e, false)
          dirty = true
        end
      end
    end
  end
  if dirty then store.save() end
end

function M.at_cursor()
  local bufnr = vim.api.nvim_get_current_buf()
  local row = vim.api.nvim_win_get_cursor(0)[1]
  local rel = store.relpath(vim.api.nvim_buf_get_name(bufnr))
  for _, c in ipairs(store.session.comments) do
    if c.file == rel and row >= c.start_line and row <= c.end_line then return c end
  end
end

return M
