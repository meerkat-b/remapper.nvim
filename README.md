# neovim-remapper

A Neovim plugin that provides a floating buffer UI for discovering and remapping keybindings defined in your Lua config files.

## Features

- Fuzzy-filter all keybindings parsed from your config
- Remap any binding interactively without editing files manually
- Supports multiple keybinding declaration styles
- Undo last remap
- Floating window with configurable size and border

## Requirements

- Neovim >= 0.9

## Installation

### lazy.nvim

```lua
{
  "username/neovim-remapper",
  keys = {
    { "<leader>rk", function() require("remapper").open() end, desc = "Remap keybindings" },
  },
  opts = {},
}
```

### Manual

```lua
require("remapper").setup({})
vim.keymap.set("n", "<leader>rk", function()
  require("remapper").open()
end, { desc = "Remap keybindings" })
```

## Configuration

```lua
require("remapper").setup({
  width         = 0.8,       -- float width (0–1 = fraction of editor)
  height        = 0.6,       -- float height (0–1 = fraction of editor)
  border        = "rounded", -- "rounded", "single", "double", "shadow", "none"
  filter_on_open = true,     -- start in insert mode (filter bar focused)
})
```

| Option          | Default     | Description                              |
|-----------------|-------------|------------------------------------------|
| `width`         | `0.8`       | Float width as fraction of editor width  |
| `height`        | `0.6`       | Float height as fraction of editor height|
| `border`        | `"rounded"` | Border style for the floating window     |
| `filter_on_open`| `true`      | Open with filter bar focused (insert mode)|

## Usage

Open with `:Remapper` or your configured keybinding. Start typing to filter the list.

### Key bindings

**Insert mode (filter bar)**

| Key           | Action                        |
|---------------|-------------------------------|
| Any character | Append to filter              |
| `<BS>`        | Delete last filter character  |
| `<Esc>`       | Switch to normal mode         |

**Normal mode**

| Key      | Action                                          |
|----------|-------------------------------------------------|
| `j` / `k`| Navigate binding list                           |
| `<CR>`   | Remap selected binding (or enter insert on filter bar) |
| `I`      | Enter insert mode (when on filter bar)          |
| `<Tab>`  | Show binding details                            |
| `u`      | Undo last remap                                 |
| `<Esc>`  | Close the floating buffer                       |

## Supported Keybinding Patterns

- `vim.keymap.set()`
- `vim.api.nvim_set_keymap()` / `nvim_buf_set_keymap()`
- which-key spec tables
- lazy.nvim `keys` tables
