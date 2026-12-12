# nvim-ui

A small declarative UI layer for Neovim plugins that draw their views in scratch buffers: menus, forms, dashboards and streaming output.

- **The buffer is the UI.** Each view is a scratch buffer in a tab, split, vsplit, float or the current window. Normal Vim motions keep working.
- **Declarative render.** A render function turns state into a tree of `text`, `row` and `col` nodes. The renderer turns the tree into lines and highlights and replaces the whole buffer. The cursor line is kept.
- **The cursor is the selection.** The renderer keeps a line-to-component index, so a keymap asks "which item is under the cursor?" without parsing buffer text.
- **Theme-neutral.** Highlight groups link to standard groups with `default = true`.

About 500 lines of Lua and no dependencies. Needs Neovim 0.10 or later.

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
| `nvim-ui.buffer` | Scratch buffer and window. Render cycle, buffer-local mappings, cursor queries, streaming `append`, `close`. |
| `nvim-ui.component` | `text`, `row`, `col` builders. Options chain (`text.highlight("X")("value")`) and inherit from parents. |
| `nvim-ui.renderer` | Walks the tree into lines, highlight spans and a line-to-component index. No diffing. |
| `nvim-ui.spinner` | `start(view, label)`, `stop(view)`, `frame(view)`. Redraws the view every 80 ms while loading. |
| `nvim-ui.highlights` | `setup(prefix, overrides?)` defines prefixed groups and returns their names. |

### Buffer options

| Option | Meaning |
| --- | --- |
| `name` | Buffer name, e.g. `myplugin://form/deploy` |
| `filetype` | Filetype, so users can attach autocmds |
| `kind` | Window kind (default `split`) |
| `win` | `width`, `height`, `border`, `title` |
| `state` | Table stored on `self.state` |
| `render` | `fn(self) -> children` |
| `mappings` | `{ mode = { key = fn(self) } }`, buffer-local, `nowait` |
| `modifiable` | `true` for views the user types into (forms) |
| `initialize` | `fn(self)` run once after the first render |
| `on_close` | `fn(self)` run when the buffer is wiped |

### Buffer methods

`render()`, `append(lines, follow)`, `scroll_to_bottom()`, `cursor_line()`, `component_at_cursor(fn?)`, `component_on_line(line, fn?)`, `focus_component(fn)`, `is_valid()`, `close()`.

## Patterns

- **Loading state.** Start the spinner, call the backend asynchronously, stop the spinner in the callback and render. In `render`, draw `Spinner.frame(self) .. " loading…"` while `self.state.loading` is set.
- **Lazy load.** In `render`, load the data once when it is `nil`. Check `state.loading` so that spinner redraws do not start the query again.
- **Editable form.** Set `modifiable = true`. On `InsertLeave`, read the values back from the buffer into state, then call `render()`.
- **Streaming output.** Use `append(lines, follow)` from a job callback. Toggle `follow` with a key and show its state in the winbar.

## Tests

```sh
nvim --headless --clean -l tests/smoke.lua
```

## Credits

The component DSL is a small port of the component system in [Neogit](https://github.com/NeogitOrg/neogit).

## License

MIT, see [LICENSE](LICENSE).
