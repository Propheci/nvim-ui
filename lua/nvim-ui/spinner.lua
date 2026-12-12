-- A tiny timer-driven spinner for Buffer views. While a background query runs we
-- can't block the UI, so views start a spinner (sets state.loading + ticks a
-- frame counter on a repeating timer, re-rendering each tick) and stop it when
-- the result arrives. Render functions call `frame(self)` to draw the glyph.

local M = {}

M.frames = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }

--- Begin spinning on `view` with the status `label`. Idempotent: restarts a
--- running spinner. The view keeps redrawing until `stop` is called.
function M.start(view, label)
  view.state.loading = label
  view.state.spinner = 0
  M.stop_timer(view)
  view._spinner_timer = vim.fn.timer_start(80, function()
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

return M
