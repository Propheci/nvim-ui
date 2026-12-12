-- Headless smoke test. Run from the repo root:
--   nvim --headless --clean -l tests/smoke.lua

vim.opt.rtp:prepend(vim.fn.getcwd())

local ui = require("nvim-ui")
local C = ui.Component
local row, text = C.row, C.text

local failures = 0
local function check(cond, msg)
  if cond then
    io.stdout:write("ok   " .. msg .. "\n")
  else
    failures = failures + 1
    io.stdout:write("FAIL " .. msg .. "\n")
  end
end

-- Highlights: prefixed groups linked to standard groups.
local hl = ui.highlights.setup("Smoke")
check(hl.Title == "SmokeTitle", "highlights.setup returns prefixed names")
check(vim.api.nvim_get_hl(0, { name = "SmokeTitle" }).link == "Title", "SmokeTitle links to Title")

-- Buffer: render a tagged list, query the component under the cursor.
local pressed
local view = ui.Buffer.create({
  name = "nvim-ui://smoke",
  filetype = "nvim-ui-smoke",
  kind = "current",
  state = { items = { "alpha", "beta" } },
  render = function(self)
    local children = { row({ text.highlight(hl.Title)("items") }), C.EmptyLine }
    for i, name in ipairs(self.state.items) do
      children[#children + 1] = C.row.tag({ kind = "item", idx = i })({
        text("  "),
        text.highlight(hl.Key)(name),
      })
    end
    children[#children + 1] = C.col({ text("a"), text("b") })
    return children
  end,
  mappings = {
    n = {
      ["<CR>"] = function(self)
        local node = self:component_at_cursor(function(n)
          return n.options.tag and n.options.tag.kind == "item"
        end)
        pressed = node and node.options.tag.idx
      end,
    },
  },
})

local lines = vim.api.nvim_buf_get_lines(view.bufnr, 0, -1, false)
check(vim.deep_equal(lines, { "items", "", "  alpha", "  beta", "a", "b" }), "render produces expected lines")
check(vim.bo[view.bufnr].filetype == "nvim-ui-smoke", "filetype is set")
check(vim.bo[view.bufnr].modifiable == false, "display buffer is locked")

local marks = vim.api.nvim_buf_get_extmarks(view.bufnr, -1, 0, -1, { details = true })
check(#marks == 3, "one highlight extmark per highlighted span")

view:focus_component(function(n)
  return n.options.tag and n.options.tag.idx == 2
end)
check(view:cursor_line() == 4, "focus_component moves cursor to tagged row")

vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<CR>", true, false, true), "x", false)
check(pressed == 2, "buffer-local mapping resolves the item under the cursor")

-- Re-render keeps the cursor line.
view.state.items = { "alpha", "beta", "gamma" }
view:render()
check(view:cursor_line() == 4, "render preserves cursor line")

-- Append (streaming) with follow.
view:append({ "tail-1", "tail-2" }, true)
check(view:cursor_line() == vim.api.nvim_buf_line_count(view.bufnr), "append with follow scrolls to tail")

-- Spinner frame advances with state.
view.state.spinner = 0
local f0 = ui.Spinner.frame(view)
view.state.spinner = 1
check(ui.Spinner.frame(view) ~= f0, "spinner frame advances")

-- Option inheritance: a row highlight cascades to children without one.
local out = ui.Renderer.new({ row.highlight("X")({ text("a"), text.highlight("Y")("b") }) }):render()
check(out.highlights[1].group == "X" and out.highlights[2].group == "Y", "row highlight cascades, child overrides")

view:close()
check(not view:is_valid(), "close wipes the buffer")

-- Items for the partial-render tests: a two-line message per id.
local function item(id, extra)
  local rows = {
    row({ text.highlight("Key")("msg " .. id) }),
    row({ text("  body " .. id) }),
  }
  vim.list_extend(rows, extra or {})
  return C.col.tag({ kind = "msg", id = id })(rows)
end
local function is_msg(id)
  return function(n)
    return n.options.tag and n.options.tag.kind == "msg" and n.options.tag.id == id
  end
end
local function buf_lines(v)
  return vim.api.nvim_buf_get_lines(v.bufnr, 0, -1, false)
end

-- Decorations: virt_text and virt_lines_above on a block node's first line.
local deco = ui.Buffer.create({
  name = "nvim-ui://deco",
  kind = "current",
  render = function()
    return {
      C.EmptyLine,
      C.col.virt_lines_above({ { { "quoted", "Comment" } } })({
        row.virt_text({ { "(edited)", "Comment" } })({ text("hello") }),
        row({ text("world") }),
      }),
    }
  end,
})
local deco_marks = vim.api.nvim_buf_get_extmarks(deco.bufnr, ui.Buffer.namespace, 0, -1, { details = true })
local saw_virt_text, saw_virt_lines = false, false
for _, m in ipairs(deco_marks) do
  local d = m[4]
  if d.virt_text and d.virt_text[1][1] == "(edited)" and m[2] == 1 then
    saw_virt_text = true
  end
  if d.virt_lines and d.virt_lines_above and d.virt_lines[1][1][1] == "quoted" and m[2] == 1 then
    saw_virt_lines = true
  end
end
check(saw_virt_text, "virt_text option draws on the node's line")
check(saw_virt_lines, "virt_lines_above on a col draws above its first line")
deco:close()

-- append_components / prepend_components / replace_component.
local list = ui.Buffer.create({ name = "nvim-ui://list", kind = "current" })
check(list:is_blank(), "a buffer with no render is blank")
list:append_components({ item(1), item(2) })
check(vim.deep_equal(buf_lines(list), { "msg 1", "  body 1", "msg 2", "  body 2" }), "append into a blank buffer")
list:append_components({ item(3) }, true)
check(#buf_lines(list) == 6, "append adds after the last line")
check(list:cursor_line() == 6, "append with follow moves to the tail")
local at_tail = list:component_at_cursor(function(n)
  return n.options.tag
end)
check(at_tail and at_tail.options.tag.id == 3, "appended lines are in the index")
local first3, last3 = list:component_lines(is_msg(3))
check(first3 == 5 and last3 == 6, "component_lines spans a multi-line item")
local hl_marks = vim.api.nvim_buf_get_extmarks(list.bufnr, ui.Buffer.namespace, { 4, 0 }, { 4, -1 }, { details = true })
check(#hl_marks == 1 and hl_marks[1][4].hl_group == "Key", "appended lines get their highlights")

list:prepend_components({ item(0) })
check(buf_lines(list)[1] == "msg 0" and #buf_lines(list) == 8, "prepend inserts before the first line")
check(list:cursor_line() == 8, "prepend keeps the cursor on the same content")
local f1 = list:component_lines(is_msg(1))
check(f1 == 3, "prepend shifts existing index entries")
local moved = vim.api.nvim_buf_get_extmarks(list.bufnr, ui.Buffer.namespace, { 6, 0 }, { 6, -1 }, { details = true })
check(#moved == 1 and moved[1][4].hl_group == "Key", "existing highlights move with their lines")

check(list:replace_component(is_msg(1), { item(1, { row({ text("  more 1") }) }) }), "replace finds the item")
check(vim.deep_equal(buf_lines(list), {
  "msg 0",
  "  body 0",
  "msg 1",
  "  body 1",
  "  more 1",
  "msg 2",
  "  body 2",
  "msg 3",
  "  body 3",
}), "replace re-renders the item in place")
local f2, l2 = list:component_lines(is_msg(2))
check(f2 == 6 and l2 == 7, "lines after a replaced item shift in the index")
check(list:replace_component(is_msg(2), {}), "replace with no children")
check(list:component_lines(is_msg(2)) == nil and #buf_lines(list) == 7, "replace with no children removes the item")
check(not list:replace_component(is_msg(42), {}), "replace of a missing item returns false")
local tail_first = list:component_lines(function(n)
  return n.options.tag ~= nil
end, true)
check(tail_first == 6, "component_lines from_end finds the last item")

-- Prepend keeps the visible window on the same content.
local long = ui.Buffer.create({ name = "nvim-ui://long", kind = "current" })
local many = {}
for i = 1, 40 do
  many[#many + 1] = item(100 + i)
end
long:append_components(many)
vim.api.nvim_win_call(long.win, function()
  vim.fn.winrestview({ topline = 21, lnum = 25, col = 0 })
end)
long:prepend_components({ item(99) })
local view_after = vim.api.nvim_win_call(long.win, vim.fn.winsaveview)
check(view_after.topline == 23 and view_after.lnum == 27, "prepend shifts topline and cursor by the new lines")

-- Inline spinners follow their item.
ui.Spinner.inline(long, "send", { find = is_msg(120), label = "sending…" })
local function spinner_mark()
  local marks = vim.api.nvim_buf_get_extmarks(long.bufnr, ui.Spinner.namespace, 0, -1, { details = true })
  return marks[1]
end
local first120, last120 = long:component_lines(is_msg(120))
local sm = spinner_mark()
check(sm and sm[2] == last120 - 1, "inline spinner sits on the item's last line")
check(sm and sm[4].virt_text[1][1]:find("sending…", 1, true) ~= nil, "inline spinner shows its label")
long:prepend_components({ item(98) })
ui.Spinner.inline(long, "send", { find = is_msg(120), label = "50%" })
sm = spinner_mark()
check(sm and sm[2] == last120 + 1 and sm[4].virt_text[1][1]:find("50%", 1, true), "inline spinner follows a prepend and updates its label")
check(ui.Spinner.is_inline(long, "send") and long._inline_timer ~= nil, "inline spinner runs on a view timer")
ui.Spinner.stop_inline(long, "send")
check(spinner_mark() == nil and long._inline_timer == nil, "stop_inline removes the mark and the idle timer")
local _ = first120
long:close()
list:close()

-- Split placed relative to a window, with window options.
local top = ui.Buffer.create({ name = "nvim-ui://top", kind = "current" })
local below = ui.Buffer.create({
  name = "nvim-ui://below",
  kind = "split",
  win = { split = "below", relative = top.win, height = 5 },
  window_options = { wrap = true, breakindent = true },
})
local top_pos, below_pos = vim.api.nvim_win_get_position(top.win), vim.api.nvim_win_get_position(below.win)
check(below_pos[1] > top_pos[1] and below_pos[2] == top_pos[2], "split opens below the relative window")
check(vim.api.nvim_win_get_height(below.win) == 5, "relative split takes its height")
check(vim.wo[below.win].wrap and vim.wo[below.win].breakindent, "window_options override the defaults")
below:close()

-- A tab view leaves no empty [No Name] buffer behind.
local function unnamed()
  local n = 0
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(b) and vim.api.nvim_buf_get_name(b) == "" then
      n = n + 1
    end
  end
  return n
end
local before_tab = unnamed()
local tabview = ui.Buffer.create({ name = "nvim-ui://tab", kind = "tab" })
check(unnamed() == before_tab, "tab view drops the placeholder buffer")
tabview:close()
top:close()

if failures > 0 then
  print(("%d failure(s)"):format(failures))
  os.exit(1)
end
print("all passed")
