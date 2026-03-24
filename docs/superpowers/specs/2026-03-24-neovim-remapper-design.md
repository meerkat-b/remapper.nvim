# Neovim Remapper — Design Spec

## Overview

A Neovim plugin that provides a floating buffer UI for discovering and remapping keybindings defined in the user's Lua config files. The plugin scans the config directory, presents all keybindings in a searchable list, and allows the user to remap any binding — writing the change directly to the source file.

## Goals

- Provide a fast, visual way to browse all keybindings in a Neovim config
- Allow in-place remapping without manually hunting through config files
- Zero runtime dependencies — self-contained plugin
- Support all common keybinding definition patterns in the Lua ecosystem

## Non-Goals

- Detecting keybindings defined inside plugin source code (e.g., `~/.local/share/nvim/lazy/...`)
- Detecting dynamically generated keybindings (loops with variable keys, helper function wrappers)
- Telescope or other picker framework integration (may be added later)
- Conflict resolution beyond warning (e.g., automatic chain-remap — may be added later)

## Architecture

### Plugin Structure

```
neovim-remapper/
├── lua/
│   └── remapper/
│       ├── init.lua          -- setup() and open() entry points
│       ├── config.lua        -- default config merged with user overrides
│       ├── parser.lua        -- treesitter-based keybinding extraction
│       ├── ui.lua            -- floating window, rendering, navigation, filtering
│       ├── remap.lua         -- file modification and undo stack
│       └── health.lua        -- :checkhealth support
├── plugin/
│   └── remapper.lua          -- registers :Remapper command
├── doc/
│   └── remapper.txt          -- vimdoc help file
├── tests/
│   ├── parser_spec.lua       -- parser tests
│   └── remap_spec.lua        -- remap/file-write tests
└── README.md
```

### Core Data Structure

The binding object is the central data type passed between all modules:

```lua
{
  key = "<leader>ff",                          -- key sequence
  mode = "n",                                  -- mode string (n/i/v/x/s/o/t/c)
  desc = "Find files",                         -- description (may be nil)
  action = "<cmd>Telescope find_files<cr>",    -- RHS command or function reference
  file = "/home/user/.config/nvim/lua/plugins/telescope.lua",
  line = 42,                                   -- line number in source file
  col = 12,                                    -- column position of the key string
  type = "keymap.set",                         -- pattern type that matched
}
```

### Data Flow

```
User triggers require("remapper").open()
       │
       ▼
┌──────────────┐
│  parser.lua   │  1. Resolves config dir via vim.fn.stdpath("config")
│               │  2. Recursively finds all .lua files
│               │  3. Parses each file with treesitter (Lua parser)
│               │  4. Runs queries for each keybinding pattern
│               │  5. Returns list of binding objects
└──────┬───────┘
       │
       ▼
┌──────────────┐
│   ui.lua      │  1. Opens centered floating window (configurable size)
│               │  2. Renders bindings as formatted lines (mode, key, desc, source)
│               │  3. Filter bar at top — live fuzzy matching as user types
│               │  4. j/k navigation, highlighted current row
│               │  5. Tab for preview (shows action, options, source context)
│               │  6. CR to select a binding for remapping
└──────┬───────┘
       │
       ▼
┌──────────────┐
│  remap.lua    │  1. vim.ui.input() prompts for new key sequence
│               │  2. Checks loaded bindings for conflicts (same mode + key)
│               │  3. If conflict: warns and asks to proceed or cancel
│               │  4. Reads source file, replaces key string at exact line:col
│               │  5. Writes file, pushes original state onto undo stack
│               │  6. Shows confirmation notification
│               │  7. Refreshes binding list in the floating buffer
└──────────────┘
```

## Module Details

### parser.lua — Treesitter-Based Keybinding Extraction

Uses Neovim's built-in Lua treesitter parser to extract keybindings. No external dependencies — the Lua parser ships with Neovim.

**Supported patterns:**

1. **`vim.keymap.set()`** — the modern standard
   ```lua
   vim.keymap.set("n", "<leader>ff", function() ... end, { desc = "Find files" })
   vim.keymap.set({"n", "v"}, "<leader>y", '"+y', { desc = "Yank to clipboard" })
   ```

2. **`vim.api.nvim_set_keymap()` / `nvim_buf_set_keymap()`** — legacy API
   ```lua
   vim.api.nvim_set_keymap("n", "<C-h>", "<C-w>h", { noremap = true })
   ```

3. **`which-key` spec tables** — modern format
   ```lua
   { "<leader>ff", "<cmd>Telescope find_files<cr>", desc = "Find files" },
   ```

4. **`lazy.nvim` keys tables**
   ```lua
   {
     "nvim-telescope/telescope.nvim",
     keys = {
       { "<leader>ff", "<cmd>Telescope find_files<cr>", desc = "Find files" },
     },
   }
   ```

**Strategy:** For each `.lua` file, parse the full AST with `vim.treesitter.get_string_parser()`. Run treesitter queries targeting:
- Function calls where the callee matches `vim.keymap.set` or `vim.api.nvim_set_keymap` / `nvim_buf_set_keymap`
- Table constructors that match which-key or lazy.nvim key spec shapes

The treesitter approach handles multiline calls, nested tables, interspersed comments, and complex expressions that pattern matching would miss. It also provides exact node positions (line + column) for precise file rewrites.

**Multi-mode bindings:** When a keybinding specifies multiple modes (e.g., `vim.keymap.set({"n", "v"}, ...)`), the parser produces one binding object per mode. This keeps filtering and display clean — each row represents exactly one mode + key combination. A remap on one mode entry modifies the source to only affect that mode's key (or all if the user remaps each).

**Limitation:** Keybindings generated dynamically at runtime (variable keys, loop-generated mappings, helper function wrappers) are not detected. This is an accepted trade-off — static analysis cannot evaluate runtime code.

### ui.lua — Floating Window

**Window:**
- Centered floating window, default 80% width × 60% height (configurable)
- Configurable border style (default: `"rounded"`)
- Non-file buffer (`buftype=nofile`, `bufhidden=wipe`)

**Layout:**
- **Filter bar** (line 1): live fuzzy search input, always visible
- **Column headers** (line 2): MODE | KEY | DESCRIPTION | SOURCE
- **Binding rows**: one row per keybinding, highlighted selection row
- **Status bar** (last line): match count + key hints (contextual — shows relevant keys for current input mode)

**Mode badges:** Color-coded by mode using Neovim highlight groups (normal=blue, insert=green, visual=purple, etc.)

**Input modes:**
The floating buffer has two modes, mirroring Neovim's own modal design:

- **Insert mode** (default on open): keystrokes go to the filter bar for live fuzzy filtering
- **Normal mode** (press `<Esc>`): `j`/`k` navigates the binding list
- Navigating past the last entry wraps the cursor back to the filter bar
- `I` or `<CR>` on the filter bar re-enters insert mode to edit the filter
- `<CR>` on a binding row selects it for remapping

**Key bindings (normal mode):**
- `j`/`k` — navigate binding list
- `<CR>` — select binding for remapping (or re-enter insert mode if on filter bar)
- `I` — re-enter insert mode (when on filter bar)
- `<Tab>` — toggle preview pane (shows action/RHS, binding type, options, surrounding source context)
- `<Esc>` — close the floating buffer
- `u` — undo last remap

**Key bindings (insert mode):**
- Any character — appends to filter, list updates in real time
- `<Esc>` — exit to normal mode
- `<BS>` — delete last filter character

### remap.lua — File Modification & Undo

**Remap flow:**
1. User presses `<CR>` on a binding
2. `vim.ui.input({ prompt = "New binding: " })` prompts for the new key
3. Conflict check: scan all loaded bindings for matching mode + new key
   - If conflict found: `vim.ui.input()` confirmation — "Already bound to '<desc>'. Proceed? (y/n)"
4. Read the source file
5. Replace the key string at the exact line and column (using treesitter node position)
6. Write file back
7. Push `{ file, line, original_line_text }` onto the undo stack
8. Show notification: "Remapped <old> → <new> in file:line — press u to undo"
9. Re-parse and refresh the binding list in the floating buffer

**Undo stack:**
- Each remap pushes onto a stack (supports multiple undos per session)
- `u` pops the last entry, restores the original line in the file, refreshes the list
- Stack is cleared when the floating buffer closes

### config.lua — Configuration

```lua
require("remapper").setup({
  width = 0.8,            -- float width as fraction of editor
  height = 0.6,           -- float height as fraction of editor
  border = "rounded",     -- border style: "rounded", "single", "double", "shadow", "none"
  filter_on_open = true,  -- start with cursor in the filter bar
})
```

All fields optional — sensible defaults for everything.

### health.lua — Checkhealth

`:checkhealth remapper` verifies:
- Neovim version >= 0.9 (treesitter API requirement)
- Lua treesitter parser is available
- Config directory is readable
- At least one `.lua` file found in config directory

### plugin/remapper.lua — Command Registration

Registers `:Remapper` user command that calls `require("remapper").open()`.

## Public API

```lua
-- Setup with optional config overrides
require("remapper").setup({})

-- Open the remapper floating buffer
require("remapper").open()
```

**Example lazy.nvim spec:**
```lua
{
  "username/neovim-remapper",
  keys = {
    { "<leader>rk", function() require("remapper").open() end, desc = "Remap keybindings" },
  },
  opts = {
    width = 0.8,
    height = 0.6,
    border = "rounded",
  },
}
```

## Testing Strategy

- **Framework:** `plenary.nvim` busted test harness (`PlenaryBustedDirectory`) — dev dependency only
- **Parser tests:** Feed sample Lua config snippets (one per supported pattern) into the parser. Assert correct binding objects with expected key, mode, desc, action, file, line, col, and type fields.
- **Remap tests:** Given a source file and a binding object, call the remap function with a new key. Assert the file is modified correctly at the right position. Test undo restores the original content.
- **No UI tests in v1:** The floating buffer UI will be validated manually. UI testing in Neovim is complex and not worth the investment for v1.

## Future Considerations (Not In Scope)

- **Chain remap on conflict:** After a conflict warning, offer to remap the conflicting binding immediately
- **Swap bindings:** One-step swap of two keybindings
- **Telescope extension:** Optional picker for users who prefer Telescope UX
- **Binding groups:** Visual grouping by source file or category
- **Export/import:** Save and restore keybinding layouts
