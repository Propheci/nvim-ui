-- Highlight groups, linked to standard groups so they adapt to any colorscheme.
--
-- Each plugin gets its own prefixed set: `setup("MyPlugin")` defines
-- `MyPluginTitle`, `MyPluginMuted`, ... All links use `default = true`, so a
-- user's own `:highlight` (or colorscheme) override always wins.

local M = {}

--- Role -> standard group the role links to.
M.links = {
  Title = "Title", -- view title
  Accent = "Function", -- emphasis
  Muted = "Comment", -- labels, hints, meta text, spinner
  Key = "Identifier", -- item and field names
  Group = "Type", -- section headers
  Select = "String", -- cycle / multi-select values
  String = "Constant", -- text field values
  Required = "DiagnosticError", -- required marker, row marks
  Preview = "DiagnosticOk", -- command preview, success lines
  Button = "DiffAdd", -- [ Run ] style buttons
  Stream = "DiagnosticInfo", -- streaming tags
  Error = "ErrorMsg", -- load errors
}

--- Define `<prefix><Role>` for every role in `M.links`. `overrides` (optional)
--- maps a role to a different target group, or adds new roles.
--- Returns the role -> full group name map, e.g. `hl.Title == "MyPluginTitle"`.
function M.setup(prefix, overrides)
  local names = {}
  local links = vim.tbl_extend("force", M.links, overrides or {})
  for role, target in pairs(links) do
    local name = prefix .. role
    vim.api.nvim_set_hl(0, name, { link = target, default = true })
    names[role] = name
  end
  return names
end

return M
