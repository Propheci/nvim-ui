-- Timer-driven spinners for Buffer views.
--
-- View spinner: while a background query runs we can't block the UI, so views
-- start a spinner (sets state.loading + ticks a frame counter on a repeating
-- timer, re-rendering each tick) and stop it when the result arrives. Render
-- functions call `frame(self)` to draw the glyph.
--
-- Inline spinners: several at once, each drawn as virtual text at the end of
-- the item it belongs to, without re-rendering the view. An item is found by a
-- predicate over the component index on every tick, so the spinner follows its
-- item through appends, prepends, replacements and full renders. One timer per
-- view drives all of them.

local M = {}

M.frames = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }
M.interval = 80

local inline_ns = vim.api.nvim_create_namespace("nvim-ui-spinner")
M.namespace = inline_ns

--- Begin spinning on `view` with the status `label`. Idempotent: restarts a
--- running spinner. The view keeps redrawing until `stop` is called.
function M.start(view, label)
  view.state.loading = label
  view.state.spinner = 0
  M.stop_timer(view)
  view._spinner_timer = vim.fn.timer_start(M.interval, function()
    if not (view.is_valid and view:is_valid()) then
      M.stop_timer(view)
      return
    end
    view.state.spinner = (view.state.spinner or 0) + 1
    view:render()
  end, { ["repeat"] = -1 })
end

--- Stop the timer only (leaves state.loading as-is). Internal helper.
function M.stop_timer(view)
  if view._spinner_timer then
    pcall(vim.fn.timer_stop, view._spinner_timer)
    view._spinner_timer = nil
  end
end

--- Stop spinning and clear the loading status.
function M.stop(view)
  M.stop_timer(view)
  view.state.loading = nil
end

--- The current spinner glyph for `view`.
function M.frame(view)
  return M.frames[((view.state.spinner or 0) % #M.frames) + 1]
end

local function stop_inline_timer(view)
  if view._inline_timer then
    pcall(vim.fn.timer_stop, view._inline_timer)
    view._inline_timer = nil
  end
end

local function draw_inline(view)
  view._inline_tick = (view._inline_tick or 0) + 1
  local glyph = M.frames[(view._inline_tick % #M.frames) + 1]
  for _, entry in pairs(view._inline_spinners) do
    local _, last = view:component_lines(entry.find, true)
    if last then
      local text = entry.label and (glyph .. " " .. entry.label) or glyph
      entry.mark = vim.api.nvim_buf_set_extmark(view.bufnr, inline_ns, last - 1, 0, {
        id = entry.mark,
        virt_text = { { " " .. text, entry.hl or "Comment" } },
        virt_text_pos = "eol",
        hl_mode = "combine",
      })
    elseif entry.mark then
      pcall(vim.api.nvim_buf_del_extmark, view.bufnr, inline_ns, entry.mark)
      entry.mark = nil
    end
  end
end

--- Spin at the end of the item matching `opts.find` (a predicate over
--- components, as `Buffer:component_lines`), followed by `opts.label` in
--- `opts.hl` (default `Comment`). Calling again with the same `key` updates
--- the label (e.g. progress) and keeps the spinner.
function M.inline(view, key, opts)
  view._inline_spinners = view._inline_spinners or {}
  local entry = view._inline_spinners[key] or {}
  entry.find, entry.label, entry.hl = opts.find, opts.label, opts.hl
  view._inline_spinners[key] = entry
  if not view._inline_timer then
    view._inline_timer = vim.fn.timer_start(M.interval, function()
      if not (view.is_valid and view:is_valid()) then
        stop_inline_timer(view)
        return
      end
      draw_inline(view)
    end, { ["repeat"] = -1 })
  end
  if view:is_valid() then
    draw_inline(view)
  end
end

--- Stop the inline spinner `key` and remove its virtual text.
function M.stop_inline(view, key)
  local entry = view._inline_spinners and view._inline_spinners[key]
  if not entry then
    return
  end
  view._inline_spinners[key] = nil
  if entry.mark and view:is_valid() then
    pcall(vim.api.nvim_buf_del_extmark, view.bufnr, inline_ns, entry.mark)
  end
  if next(view._inline_spinners) == nil then
    stop_inline_timer(view)
  end
end

--- Whether the inline spinner `key` is running.
function M.is_inline(view, key)
  return view._inline_spinners ~= nil and view._inline_spinners[key] ~= nil
end

return M
