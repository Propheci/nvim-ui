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

if failures > 0 then
  print(("%d failure(s)"):format(failures))
  os.exit(1)
end
print("all passed")
