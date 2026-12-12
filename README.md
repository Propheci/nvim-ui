# nvim-ui

A small declarative UI layer for Neovim plugins that draw their views in scratch buffers: menus, forms, dashboards and streaming output.

- **The buffer is the UI.** Each view is a scratch buffer in a tab, split, vsplit, float or the current window. Normal Vim motions keep working.
- **Declarative render.** A render function turns state into a tree of `text`, `row` and `col` nodes. The renderer turns the tree into lines and highlights and replaces the whole buffer. The cursor line is kept.
- **The cursor is the selection.** The renderer keeps a line-to-component index, so a keymap asks "which item is under the cursor?" without parsing buffer text.
- **Theme-neutral.** Highlight groups link to standard groups with `default = true`.

About 800 lines of Lua and no dependencies. Needs Neovim 0.10 or later.

## Install

lazy.nvim:

```lua
{ "<you>/nvim-ui", lazy = true }
```

Or vendor `lua/nvim-ui/` into your own plugin and rename the module path.

## Example

```lua
local ui = require("nvim-ui")
local C = ui.Component
local row, text = C.row, C.text

local hl = ui.highlights.setup("MyPlugin") -- MyPluginTitle, MyPluginMuted, ...

ui.Buffer.create({
  name = "myplugin://menu",
  filetype = "myplugin-menu",
  kind = "tab", -- "split" | "vsplit" | "float" | "current" | "tab"
  win = { height = 20 }, -- float: width, height, border, title
  state = { items = { "alpha", "beta" } },
  render = function(self)
    local children = { row({ text.highlight(hl.Title)("menu") }), C.EmptyLine }
    for _, name in ipairs(self.state.items) do
      children[#children + 1] = C.row.tag({ kind = "item", name = name })({
        text("  "),
        text.highlight(hl.Key)(name),
      })
    end
    children[#children + 1] = C.EmptyLine
    children[#children + 1] = row({ text.highlight(hl.Muted)("<CR> open · q quit") })
    return children
  end,
  mappings = {
    n = {
      ["<CR>"] = function(self)
        local node = self:component_at_cursor(function(n)
          return n.options.tag and n.options.tag.kind == "item"
        end)
        if node then
          vim.notify("picked " .. node.options.tag.name)
        end
      end,
      ["q"] = function(self)
        self:close()
      end,
    },
  },
})
```

## Modules

| Module | Purpose |
| --- | --- |
| `nvim-ui.buffer` | Scratch buffer and window. Render cycle (full or partial), buffer-local mappings, cursor queries, streaming `append`, `close`. |
| `nvim-ui.component` | `text`, `row`, `col` builders. Options chain (`text.highlight("X")("value")`) and inherit from parents. |
| `nvim-ui.renderer` | Walks the tree into lines, highlight spans, decorations and a line-to-component index. No diffing. |
| `nvim-ui.spinner` | View spinner: `start(view, label)`, `stop(view)`, `frame(view)`, redrawing the view every 80 ms. Inline spinners: `inline(view, key, { find, label?, hl? })`, `stop_inline(view, key)`, `is_inline(view, key)`, drawn as virtual text on one item without a redraw. |
| `nvim-ui.highlights` | `setup(prefix, overrides?)` defines prefixed groups and returns their names. |

### Component options

| Option | On | Meaning |
| --- | --- | --- |
| `highlight` | any | Highlight group for the text; inherited by children. |
| `line_hl` | any | Whole-line highlight; inherited by children. |
| `tag` | any | Marks the node as an item, found by cursor and line queries. |
| `virt_text`, `virt_text_pos` | block | `{ { text, group }, ... }` after the node's first line (`eol` by default). |
| `virt_lines_above`, `virt_lines` | block | `{ { { text, group }, ... }, ... }` above / below the node's first line. |

A block node is a `col`, or a `row`/`text` that is its own line. Decoration options are not inherited.

### Buffer options

| Option | Meaning |
| --- | --- |
| `name` | Buffer name, e.g. `myplugin://form/deploy` |
| `filetype` | Filetype, so users can attach autocmds |
| `kind` | Window kind (default `split`) |
| `win` | `width`, `height`, `border`, `title`. For `split`/`vsplit`, `split = "below" \| "above" \| "left" \| "right"` with `relative = <winid>` opens next to that window instead of at the editor edge. |
| `window_options` | Window options applied after the defaults (`wrap = false`, no numbers, no sign column, `cursorline`), e.g. `{ wrap = true, breakindent = true }` |
| `state` | Table stored on `self.state` |
| `render` | `fn(self) -> children` |
| `mappings` | `{ mode = { key = fn(self) } }`, buffer-local, `nowait` |
| `modifiable` | `true` for views the user types into (forms) |
| `initialize` | `fn(self)` run once after the first render |
| `on_close` | `fn(self)` run when the buffer is wiped |

### Buffer methods

| Method | Does |
| --- | --- |
| `render(children?)` | Full render: replaces every line, keeps the cursor line. |
| `append_components(children, follow?)` | Renders `children` after the last line, with highlights, decorations and index entries. |
| `prepend_components(children)` | Renders `children` before the first line; the window keeps showing the same content. |
| `replace_component(fn, children, from_end?)` | Re-renders the item matching `fn` in place; `{}` removes it. Returns `false` when none matches. |
| `component_lines(fn, from_end?)` | First line, last line and the component of the first (or last) item matching `fn`. |
| `component_at_cursor(fn?)`, `component_on_line(line, fn?)` | The component on a line, or its first ancestor matching `fn`. |
| `focus_component(fn)` | Moves the cursor to the first item matching `fn`. |
| `append(lines, follow?)` | Appends raw lines (no index entries), for streaming output. |
| `scroll_to_bottom()`, `cursor_line()`, `is_blank()`, `is_valid()`, `close()` | |

`Buffer.namespace` and `Spinner.namespace` are the extmark namespaces.

## Patterns

- **Loading state.** Start the spinner, call the backend asynchronously, stop the spinner in the callback and render. In `render`, draw `Spinner.frame(self) .. " loading…"` while `self.state.loading` is set.
- **Lazy load.** In `render`, load the data once when it is `nil`. Check `state.loading` so that spinner redraws do not start the query again.
- **Editable form.** Set `modifiable = true`. On `InsertLeave`, read the values back from the buffer into state, then call `render()`.
- **Streaming output.** Use `append(lines, follow)` from a job callback. Toggle `follow` with a key and show its state in the winbar.
- **Long, growing lists** (a chat history). Keep the items in `state` and have `render` draw them all, then use the partial renders for changes: `append_components` for new items, `prepend_components` for an older page, `replace_component` for an edited item. A partial render must draw what `render()` would draw for the same state, so a full render (on resize, or on request) changes nothing visible.
- **Pending items.** `Spinner.inline(view, id, { find = is_item(id), label = "sending…" })` while a request for that item runs; call it again to update the label (progress), `stop_inline` when done.

## Tests

```sh
nvim --headless --clean -l tests/smoke.lua
```

## Credits

The component DSL is a small port of the component system in [Neogit](https://github.com/NeogitOrg/neogit).

## License

MIT, see [LICENSE](LICENSE).
