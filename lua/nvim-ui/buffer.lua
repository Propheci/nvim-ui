-- Buffer: a thin wrapper over a scratch buffer + its window. Owns the render
-- cycle (component tree -> lines + highlights) and the line->component index
-- used by cursor queries. Users act via keymaps that mutate state and trigger
-- a render: a full `render()`, or a partial one (`append_components`,
-- `prepend_components`, `replace_component`) for views too long to redraw on
-- every change. A partial render must draw what `render()` would draw for the
-- same state, so a later full render changes nothing visible.

local Component = require("nvim-ui.component")
local Renderer = require("nvim-ui.renderer")

local ns = vim.api.nvim_create_namespace("nvim-ui")

local Buffer = {}
Buffer.__index = Buffer
Buffer.namespace = ns

local function open_split(bufnr, win_opts)
  -- A split placed relative to a window (`relative`, default the current one).
  local config = { split = win_opts.split, win = win_opts.relative or 0 }
  if win_opts.split == "below" or win_opts.split == "above" then
    config.height = win_opts.height
  else
    config.width = win_opts.width
  end
  return vim.api.nvim_open_win(bufnr, true, config)
end

local function open_window(bufnr, kind, win_opts)
  kind = kind or "split"
  if win_opts.split and (kind == "split" or kind == "vsplit") then
    return open_split(bufnr, win_opts)
  end
  if kind == "current" then
    vim.api.nvim_win_set_buf(0, bufnr)
    return vim.api.nvim_get_current_win()
  elseif kind == "float" then
    local cols, rows = vim.o.columns, vim.o.lines
    local width = win_opts.width or math.floor(cols * 0.8)
    local height = win_opts.height or math.floor(rows * 0.8)
    return vim.api.nvim_open_win(bufnr, true, {
      relative = "editor",
      width = width,
      height = height,
      row = math.floor((rows - height) / 2),
      col = math.floor((cols - width) / 2),
      style = "minimal",
      border = win_opts.border or "rounded",
      title = win_opts.title,
      title_pos = win_opts.title and "center" or nil,
    })
  end
  local cmd = ({ split = "botright split", vsplit = "botright vsplit", tab = "tabnew" })[kind]
    or "botright split"
  vim.cmd(cmd)
  local win = vim.api.nvim_get_current_win()
  local placeholder = vim.api.nvim_win_get_buf(win)
  vim.api.nvim_win_set_buf(win, bufnr)
  -- `tabnew` leaves an empty [No Name] buffer behind; drop it.
  if
    kind == "tab"
    and placeholder ~= bufnr
    and vim.api.nvim_buf_get_name(placeholder) == ""
    and not vim.bo[placeholder].modified
  then
    pcall(vim.api.nvim_buf_delete, placeholder, {})
  end
  if kind == "split" and win_opts.height then
    vim.api.nvim_win_set_height(win, win_opts.height)
  elseif kind == "vsplit" and win_opts.width then
    vim.api.nvim_win_set_width(win, win_opts.width)
  end
  return win
end

--- Create a buffer-backed view.
--- opts: name, filetype, kind, win (width/height/border/title, or
--- split/relative for a split next to a given window), window_options,
--- mappings (mode -> key -> fn(self)), render (self -> layout children),
--- state, modifiable, initialize, on_close.
function Buffer.create(opts)
  local self = setmetatable({
    opts = opts,
    state = opts.state or {},
    render_fn = opts.render,
    index = {},
  }, Buffer)

  self.bufnr = vim.api.nvim_create_buf(false, true)
  vim.bo[self.bufnr].bufhidden = "wipe"
  vim.bo[self.bufnr].buftype = "nofile"
  vim.bo[self.bufnr].swapfile = false
  vim.bo[self.bufnr].filetype = opts.filetype or "nvim-ui"
  pcall(vim.api.nvim_buf_set_name, self.bufnr, opts.name or ("nvim-ui://" .. self.bufnr))

  self.win = open_window(self.bufnr, opts.kind, opts.win or {})
  vim.wo[self.win].wrap = false
  vim.wo[self.win].number = false
  vim.wo[self.win].relativenumber = false
  vim.wo[self.win].signcolumn = "no"
  vim.wo[self.win].cursorline = true
  for name, value in pairs(opts.window_options or {}) do
    vim.wo[self.win][name] = value
  end

  self:set_mappings(opts.mappings or {})

  if opts.on_close then
    vim.api.nvim_create_autocmd({ "BufWipeout", "BufUnload" }, {
      buffer = self.bufnr,
      once = true,
      callback = function()
        opts.on_close(self)
      end,
    })
  end

  if self.render_fn then
    self:render()
  end
  if opts.initialize then
    opts.initialize(self)
  end
  return self
end

function Buffer:set_mappings(mappings)
  for mode, keys in pairs(mappings) do
    for key, fn in pairs(keys) do
      vim.keymap.set(mode, key, function()
        fn(self)
      end, { buffer = self.bufnr, nowait = true, silent = true })
    end
  end
end

function Buffer:is_valid()
  return self.bufnr and vim.api.nvim_buf_is_valid(self.bufnr)
end

-- Write `lines` over buffer rows [start, finish) (0-based, end-exclusive; -1 =
-- the end), unlocking the buffer for the write.
function Buffer:write_lines(start, finish, lines)
  vim.bo[self.bufnr].modifiable = true
  vim.api.nvim_buf_set_lines(self.bufnr, start, finish, false, lines)
  -- Editable views (e.g. a form's text fields) stay modifiable; display-only
  -- views are locked so users act via keymaps, not raw edits.
  vim.bo[self.bufnr].modifiable = self.opts.modifiable == true
end

-- Draw a renderer output's highlights and decorations, its line 0 at buffer
-- row `offset` (0-based).
function Buffer:decorate(out, offset)
  for _, hl in ipairs(out.line_highlights) do
    vim.api.nvim_buf_set_extmark(self.bufnr, ns, hl.line + offset, 0, {
      line_hl_group = hl.group,
      end_row = hl.line + offset + 1,
    })
  end
  for _, hl in ipairs(out.highlights) do
    pcall(vim.api.nvim_buf_set_extmark, self.bufnr, ns, hl.line + offset, hl.col_start, {
      end_col = hl.col_end,
      hl_group = hl.group,
    })
  end
  for _, d in ipairs(out.decorations) do
    local mark = {}
    if d.virt_text then
      mark.virt_text = d.virt_text
      mark.virt_text_pos = d.virt_text_pos or "eol"
      mark.hl_mode = "combine"
    end
    if d.virt_lines_above then
      mark.virt_lines = d.virt_lines_above
      mark.virt_lines_above = true
    elseif d.virt_lines then
      mark.virt_lines = d.virt_lines
    end
    pcall(vim.api.nvim_buf_set_extmark, self.bufnr, ns, d.line + offset, 0, mark)
    if d.virt_lines_above and d.virt_lines then
      pcall(vim.api.nvim_buf_set_extmark, self.bufnr, ns, d.line + offset, 0, { virt_lines = d.virt_lines })
    end
  end
end

-- Whether the buffer holds only the single empty line of a fresh buffer.
function Buffer:is_blank()
  return vim.api.nvim_buf_line_count(self.bufnr) == 1
    and vim.api.nvim_buf_get_lines(self.bufnr, 0, 1, false)[1] == ""
    and next(self.index) == nil
end

-- Shift index entries at or after `from` (1-based) by `delta` lines.
function Buffer:shift_index(from, delta)
  if delta == 0 then
    return
  end
  local shifted = {}
  for line, node in pairs(self.index) do
    if line >= from then
      line = line + delta
      if node.position then
        node.position.row = line
      end
    end
    shifted[line] = node
  end
  self.index = shifted
end

--- Run the render function (or explicit children), swap content, reapply
--- decorations. Cursor line is preserved across the swap.
function Buffer:render(children)
  if not self:is_valid() then
    return
  end
  children = children or (self.render_fn and self.render_fn(self)) or {}

  local out, index = Renderer.new(children):render()
  self.index = index

  local cursor = vim.api.nvim_win_is_valid(self.win) and vim.api.nvim_win_get_cursor(self.win) or { 1, 0 }

  self:write_lines(0, -1, out.lines)
  vim.api.nvim_buf_clear_namespace(self.bufnr, ns, 0, -1)
  self:decorate(out, 0)

  if vim.api.nvim_win_is_valid(self.win) then
    local line = math.min(cursor[1], math.max(#out.lines, 1))
    pcall(vim.api.nvim_win_set_cursor, self.win, { line, cursor[2] })
  end
end

--- Render `children` after the last line, with their highlights, decorations
--- and index entries. With `follow`, the cursor moves to the new tail.
function Buffer:append_components(children, follow)
  if not self:is_valid() then
    return
  end
  local out, index = Renderer.new(children):render()
  if #out.lines == 0 then
    return
  end
  local at = self:is_blank() and 0 or vim.api.nvim_buf_line_count(self.bufnr)
  self:write_lines(at, -1, out.lines)
  self:decorate(out, at)
  for line, node in pairs(index) do
    self.index[line + at] = node
    node.position.row = line + at
  end
  if follow then
    self:scroll_to_bottom()
  end
end

--- Render `children` before the first line. Existing lines, their marks and
--- index entries move down; the window keeps showing the same content.
function Buffer:prepend_components(children)
  if not self:is_valid() then
    return
  end
  local out, index = Renderer.new(children):render()
  local count = #out.lines
  if count == 0 then
    return
  end
  local blank = self:is_blank()
  local view
  if vim.api.nvim_win_is_valid(self.win) then
    view = vim.api.nvim_win_call(self.win, vim.fn.winsaveview)
  end
  self:write_lines(0, blank and -1 or 0, out.lines)
  self:shift_index(1, count)
  for line, node in pairs(index) do
    self.index[line] = node
  end
  self:decorate(out, 0)
  if view and not blank then
    view.lnum = view.lnum + count
    view.topline = view.topline + count
    vim.api.nvim_win_call(self.win, function()
      vim.fn.winrestview(view)
    end)
  end
end

--- First and last line (1-based) of the first component matching `fn` (the
--- line's component or an ancestor): the lines that component spans. With
--- `from_end`, the last matching component is found instead (cheaper for
--- items near the bottom). Also returns the component. Nil when none matches.
function Buffer:component_lines(fn, from_end)
  local total = vim.api.nvim_buf_line_count(self.bufnr)
  local function match(line)
    local node = self.index[line]
    return node and node:find_parent(fn)
  end
  local first, last, step = 1, total, 1
  if from_end then
    first, last, step = total, 1, -1
  end
  for line = first, last, step do
    local found = match(line)
    if found then
      local other = line
      while match(other + step) == found do
        other = other + step
      end
      if from_end then
        return other, line, found
      end
      return line, other, found
    end
  end
end

--- Re-render the item matching `fn` (see `component_lines`) as `children`
--- (an empty list removes it). Returns false when nothing matches.
function Buffer:replace_component(fn, children, from_end)
  if not self:is_valid() then
    return false
  end
  local first, last = self:component_lines(fn, from_end)
  if not first then
    return false
  end
  local out, index = Renderer.new(children):render()
  local delta = #out.lines - (last - first + 1)
  vim.api.nvim_buf_clear_namespace(self.bufnr, ns, first - 1, last)
  for line = first, last do
    self.index[line] = nil
  end
  self:write_lines(first - 1, last, out.lines)
  self:shift_index(last + 1, delta)
  for line, node in pairs(index) do
    self.index[line + first - 1] = node
    node.position.row = line + first - 1
  end
  self:decorate(out, first - 1)
  return true
end

--- Append raw text lines (used by streaming output buffers). When `follow` is
--- truthy the cursor jumps to the new tail; otherwise the view stays put.
--- Raw lines have no index entries; use `append_components` for items.
function Buffer:append(lines, follow)
  if not self:is_valid() then
    return
  end
  local at = vim.api.nvim_buf_line_count(self.bufnr)
  if at == 1 and vim.api.nvim_buf_get_lines(self.bufnr, 0, 1, false)[1] == "" then
    at = 0
  end
  self:write_lines(at, -1, lines)
  if follow then
    self:scroll_to_bottom()
  end
end

--- Move the cursor to the last line.
function Buffer:scroll_to_bottom()
  if vim.api.nvim_win_is_valid(self.win) then
    local total = vim.api.nvim_buf_line_count(self.bufnr)
    pcall(vim.api.nvim_win_set_cursor, self.win, { total, 0 })
  end
end

function Buffer:cursor_line()
  if not vim.api.nvim_win_is_valid(self.win) then
    return 1
  end
  return vim.api.nvim_win_get_cursor(self.win)[1]
end

--- Component on `line` (1-based), optionally the first ancestor matching `fn`.
function Buffer:component_on_line(line, fn)
  local node = self.index[line]
  if node and fn then
    return node:find_parent(fn)
  end
  return node
end

--- Component under the cursor (optionally filtered to a matching ancestor).
function Buffer:component_at_cursor(fn)
  return self:component_on_line(self:cursor_line(), fn)
end

--- Move the cursor to the first line whose component matches `fn`.
function Buffer:focus_component(fn)
  local line = self:component_lines(fn)
  if line and vim.api.nvim_win_is_valid(self.win) then
    pcall(vim.api.nvim_win_set_cursor, self.win, { line, 0 })
  end
end

function Buffer:close()
  if self.win and vim.api.nvim_win_is_valid(self.win) then
    pcall(vim.api.nvim_win_close, self.win, true)
  end
  if self:is_valid() then
    pcall(vim.api.nvim_buf_delete, self.bufnr, { force = true })
  end
end

Buffer.Component = Component

return Buffer
