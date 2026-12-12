-- nvim-ui: a small declarative UI layer for buffer-based Neovim plugin views.
--
--   local ui = require("nvim-ui")
--   ui.Buffer      -- scratch buffer + window, render cycle, cursor -> component
--   ui.Component   -- text / row / col DSL with chainable options
--   ui.Renderer    -- component tree -> lines + highlights + line index
--   ui.Spinner     -- timer-driven loading spinner for a Buffer view
--   ui.highlights  -- prefixed highlight groups linked to standard groups

return {
  Buffer = require("nvim-ui.buffer"),
  Component = require("nvim-ui.component"),
  Renderer = require("nvim-ui.renderer"),
  Spinner = require("nvim-ui.spinner"),
  highlights = require("nvim-ui.highlights"),
}
