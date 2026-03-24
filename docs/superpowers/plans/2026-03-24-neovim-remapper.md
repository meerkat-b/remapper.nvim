# Neovim Remapper Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a zero-dependency Neovim plugin that discovers keybindings in Lua config files and allows remapping them via a floating buffer UI.

**Architecture:** Modular Lua plugin with four core modules — config (defaults), parser (treesitter-based keybinding extraction), remap (file modification + undo stack), and ui (floating window with modal input). Modules communicate through a shared binding object data structure.

**Tech Stack:** Lua, Neovim API (`vim.api`, `vim.fn`, `vim.treesitter`), plenary.nvim (test-only dependency)

---

## File Structure

| File | Responsibility |
|------|---------------|
| `lua/remapper/init.lua` | Public API: `setup()` and `open()` |
| `lua/remapper/config.lua` | Default config, merging with user overrides |
| `lua/remapper/parser.lua` | Treesitter-based scanning of Lua files for keybinding patterns |
| `lua/remapper/ui.lua` | Floating window creation, rendering, modal input, filtering, navigation |
| `lua/remapper/remap.lua` | File modification at exact positions, conflict detection, undo stack |
| `lua/remapper/health.lua` | `:checkhealth remapper` diagnostics |
| `plugin/remapper.lua` | Registers `:Remapper` user command |
| `tests/parser_spec.lua` | Parser tests for all keybinding patterns |
| `tests/remap_spec.lua` | Remap + undo tests |
| `tests/fixtures/keymap_set.lua` | Test fixture: `vim.keymap.set()` examples |
| `tests/fixtures/nvim_set_keymap.lua` | Test fixture: legacy API examples |
| `tests/fixtures/whichkey.lua` | Test fixture: which-key spec examples |
| `tests/fixtures/lazy_keys.lua` | Test fixture: lazy.nvim keys examples |
| `tests/fixtures/multimode.lua` | Test fixture: multi-mode binding examples |
| `tests/minimal_init.lua` | Minimal Neovim init for running tests |

---

### Task 1: Project Scaffolding & Config Module

**Files:**
- Create: `lua/remapper/config.lua`
- Create: `lua/remapper/init.lua`
- Create: `plugin/remapper.lua`

- [ ] **Step 1: Create directory structure**

```bash
mkdir -p lua/remapper plugin doc tests/fixtures
```

- [ ] **Step 2: Write `lua/remapper/config.lua`**

```lua
local M = {}

local defaults = {
  width = 0.8,
  height = 0.6,
  border = "rounded",
  filter_on_open = true,
}

M.values = vim.deepcopy(defaults)

function M.setup(opts)
  M.values = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
end

return M
```

- [ ] **Step 3: Write `lua/remapper/init.lua`**

```lua
local M = {}

function M.setup(opts)
  require("remapper.config").setup(opts)
end

function M.open()
  -- Will be implemented in Task 5 (UI module)
  vim.notify("remapper: open() not yet implemented", vim.log.levels.WARN)
end

return M
```

- [ ] **Step 4: Write `plugin/remapper.lua`**

```lua
vim.api.nvim_create_user_command("Remapper", function()
  require("remapper").open()
end, { desc = "Open keybinding remapper" })
```

- [ ] **Step 5: Manual smoke test**

Open Neovim from the plugin directory with:
```bash
nvim --cmd "set rtp+=." -c "lua require('remapper').setup({})"
```
Verify no errors. Run `:Remapper` — should show the "not yet implemented" warning.

- [ ] **Step 6: Commit**

```bash
git add lua/ plugin/
git commit -m "feat: project scaffolding with config module and command registration"
```

---

### Task 2: Parser — `vim.keymap.set()` Support

**Files:**
- Create: `lua/remapper/parser.lua`
- Create: `tests/fixtures/keymap_set.lua`
- Create: `tests/parser_spec.lua`

- [ ] **Step 1: Create test fixture `tests/fixtures/keymap_set.lua`**

```lua
vim.keymap.set("n", "<leader>ff", "<cmd>Telescope find_files<cr>", { desc = "Find files" })
vim.keymap.set("n", "<leader>fg", "<cmd>Telescope live_grep<cr>", { desc = "Live grep" })
vim.keymap.set("v", "<leader>y", '"+y', { desc = "Yank to clipboard" })
vim.keymap.set("n", "<C-h>", "<C-w>h", { noremap = true, silent = true })
vim.keymap.set("n", "<leader>w", function() vim.cmd("write") end, { desc = "Save file" })
```

- [ ] **Step 2: Write the failing parser test**

```lua
-- tests/parser_spec.lua
describe("parser", function()
  local parser = require("remapper.parser")

  describe("vim.keymap.set", function()
    it("extracts basic keymap.set bindings", function()
      local filepath = "tests/fixtures/keymap_set.lua"
      local bindings = parser.parse_file(filepath)

      assert.is_not_nil(bindings)
      assert.equals(5, #bindings)

      -- First binding
      assert.equals("n", bindings[1].mode)
      assert.equals("<leader>ff", bindings[1].key)
      assert.equals("Find files", bindings[1].desc)
      assert.equals("<cmd>Telescope find_files<cr>", bindings[1].action)
      assert.equals(filepath, bindings[1].file)
      assert.equals(1, bindings[1].line)
      assert.equals("keymap.set", bindings[1].type)

      -- Binding without desc
      assert.equals("n", bindings[4].mode)
      assert.equals("<C-h>", bindings[4].key)
      assert.is_nil(bindings[4].desc)

      -- Binding with function action
      assert.equals("n", bindings[5].mode)
      assert.equals("<leader>w", bindings[5].key)
      assert.equals("Save file", bindings[5].desc)
      assert.equals("keymap.set", bindings[5].type)
    end)
  end)
end)
```

- [ ] **Step 3: Run test to verify it fails**

Run: `nvim --headless -c "PlenaryBustedFile tests/parser_spec.lua"`
Expected: FAIL — `module 'remapper.parser' not found` or `parse_file` not defined

- [ ] **Step 4: Implement `lua/remapper/parser.lua` — file scanning + `vim.keymap.set` query**

```lua
local M = {}

-- Treesitter query for vim.keymap.set() calls
local keymap_set_query_str = [[
(function_call
  name: (dot_index_expression
    table: (dot_index_expression
      table: (identifier) @_vim (#eq? @_vim "vim")
      field: (identifier) @_keymap (#eq? @_keymap "keymap"))
    field: (identifier) @_set (#eq? @_set "set"))
  arguments: (arguments . (_) @mode (_) @key (_) @action (_)? @opts)
) @call
]]

--- Extract a string value from a treesitter node
--- @param source string the full file content
--- @param node TSNode
--- @return string|nil
local function node_text(source, node)
  return vim.treesitter.get_node_text(node, source)
end

--- Extract a Lua string literal value (strip quotes)
--- @param source string
--- @param node TSNode
--- @return string|nil
local function string_value(source, node)
  local text = node_text(source, node)
  if not text then return nil end
  -- Strip surrounding quotes (single, double, or long brackets)
  if text:match('^"') or text:match("^'") then
    return text:sub(2, -2)
  end
  return text
end

--- Extract desc from opts table node
--- @param source string
--- @param node TSNode
--- @return string|nil
local function extract_desc(source, node)
  if node:type() ~= "table_constructor" then return nil end
  for child in node:iter_children() do
    if child:type() == "field" then
      local name_node = child:field("name")[1]
      local value_node = child:field("value")[1]
      if name_node and value_node then
        local name = node_text(source, name_node)
        if name == "desc" then
          return string_value(source, value_node)
        end
      end
    end
  end
  return nil
end

--- Extract modes from a mode argument node (string or table of strings)
--- @param source string
--- @param node TSNode
--- @return string[]
local function extract_modes(source, node)
  if node:type() == "string" then
    return { string_value(source, node) }
  elseif node:type() == "table_constructor" then
    local modes = {}
    for child in node:iter_children() do
      if child:type() == "string" then
        table.insert(modes, string_value(source, child))
      end
    end
    return modes
  end
  return {}
end

--- Extract action text from the RHS node
--- @param source string
--- @param node TSNode
--- @return string
local function extract_action(source, node)
  if node:type() == "string" then
    return string_value(source, node)
  end
  -- For function expressions, return a placeholder
  return node_text(source, node)
end

--- Parse a single file for keybindings
--- @param filepath string absolute or relative path
--- @return table[] list of binding objects
function M.parse_file(filepath)
  local f = io.open(filepath, "r")
  if not f then return {} end
  local source = f:read("*a")
  f:close()

  local bindings = {}
  local lang = "lua"
  local ok, ts_parser = pcall(vim.treesitter.get_string_parser, source, lang)
  if not ok then return {} end

  local tree = ts_parser:parse()[1]
  if not tree then return {} end
  local root = tree:root()

  -- Parse vim.keymap.set calls
  local ok_query, query = pcall(vim.treesitter.query.parse, lang, keymap_set_query_str)
  if ok_query then
    for _, match, _ in query:iter_matches(root, source) do
      local mode_node, key_node, action_node, opts_node
      for id, nodes in pairs(match) do
        local name = query.captures[id]
        local node = type(nodes) == "table" and nodes[1] or nodes
        if name == "mode" then mode_node = node end
        if name == "key" then key_node = node end
        if name == "action" then action_node = node end
        if name == "opts" then opts_node = node end
      end

      if mode_node and key_node then
        local modes = extract_modes(source, mode_node)
        local key = string_value(source, key_node)
        local action = action_node and extract_action(source, action_node) or ""
        local desc = opts_node and extract_desc(source, opts_node) or nil
        local row, col = key_node:range()

        for _, mode in ipairs(modes) do
          table.insert(bindings, {
            key = key,
            mode = mode,
            desc = desc,
            action = action,
            file = filepath,
            line = row + 1, -- convert 0-indexed to 1-indexed
            col = col,
            type = "keymap.set",
          })
        end
      end
    end
  end

  return bindings
end

--- Scan a directory recursively for .lua files and parse all of them
--- @param config_dir string|nil defaults to vim.fn.stdpath("config")
--- @return table[] list of all binding objects
function M.scan(config_dir)
  config_dir = config_dir or vim.fn.stdpath("config")
  local lua_files = vim.fn.glob(config_dir .. "/**/*.lua", false, true)
  -- Also include init.lua at the root
  local init_lua = config_dir .. "/init.lua"
  if vim.fn.filereadable(init_lua) == 1 and not vim.tbl_contains(lua_files, init_lua) then
    table.insert(lua_files, 1, init_lua)
  end

  local all_bindings = {}
  for _, filepath in ipairs(lua_files) do
    local bindings = M.parse_file(filepath)
    vim.list_extend(all_bindings, bindings)
  end
  return all_bindings
end

return M
```

- [ ] **Step 5: Run test to verify it passes**

Run: `nvim --headless -c "PlenaryBustedFile tests/parser_spec.lua"`
Expected: PASS — all assertions green

- [ ] **Step 6: Commit**

```bash
git add lua/remapper/parser.lua tests/
git commit -m "feat: parser with vim.keymap.set() treesitter extraction"
```

---

### Task 3: Parser — Legacy API & Multi-Mode Support

**Files:**
- Create: `tests/fixtures/nvim_set_keymap.lua`
- Create: `tests/fixtures/multimode.lua`
- Modify: `lua/remapper/parser.lua`
- Modify: `tests/parser_spec.lua`

- [ ] **Step 1: Create test fixture `tests/fixtures/nvim_set_keymap.lua`**

```lua
vim.api.nvim_set_keymap("n", "<C-h>", "<C-w>h", { noremap = true })
vim.api.nvim_set_keymap("n", "<C-l>", "<C-w>l", { noremap = true, desc = "Move right" })
vim.api.nvim_buf_set_keymap(0, "n", "q", "<cmd>close<cr>", { noremap = true, silent = true })
```

- [ ] **Step 2: Create test fixture `tests/fixtures/multimode.lua`**

```lua
vim.keymap.set({"n", "v"}, "<leader>y", '"+y', { desc = "Yank to clipboard" })
vim.keymap.set({"n", "i", "v"}, "<C-s>", "<cmd>write<cr>", { desc = "Save file" })
```

- [ ] **Step 3: Write failing tests for legacy API and multi-mode**

Add to `tests/parser_spec.lua`:

```lua
describe("nvim_set_keymap", function()
  it("extracts nvim_set_keymap bindings", function()
    local filepath = "tests/fixtures/nvim_set_keymap.lua"
    local bindings = parser.parse_file(filepath)

    assert.equals(3, #bindings)
    assert.equals("n", bindings[1].mode)
    assert.equals("<C-h>", bindings[1].key)
    assert.equals("nvim_set_keymap", bindings[1].type)

    assert.equals("Move right", bindings[2].desc)
    assert.equals("nvim_buf_set_keymap", bindings[3].type)
  end)
end)

describe("multi-mode", function()
  it("expands multi-mode bindings into separate entries", function()
    local filepath = "tests/fixtures/multimode.lua"
    local bindings = parser.parse_file(filepath)

    -- {"n","v"} -> 2 entries + {"n","i","v"} -> 3 entries = 5 total
    assert.equals(5, #bindings)

    -- First call expands to n and v
    assert.equals("n", bindings[1].mode)
    assert.equals("<leader>y", bindings[1].key)
    assert.equals("v", bindings[2].mode)
    assert.equals("<leader>y", bindings[2].key)

    -- Second call expands to n, i, v
    assert.equals("n", bindings[3].mode)
    assert.equals("i", bindings[4].mode)
    assert.equals("v", bindings[5].mode)
    assert.equals("<C-s>", bindings[3].key)
  end)
end)
```

- [ ] **Step 4: Run tests to verify they fail**

Run: `nvim --headless -c "PlenaryBustedFile tests/parser_spec.lua"`
Expected: FAIL — legacy API tests fail, multi-mode tests may already pass from Task 2

- [ ] **Step 5: Add `nvim_set_keymap` treesitter query to parser**

Add to `lua/remapper/parser.lua` after the `keymap_set_query_str`:

```lua
-- Treesitter query for vim.api.nvim_set_keymap() calls
local nvim_set_keymap_query_str = [[
(function_call
  name: (dot_index_expression
    table: (dot_index_expression
      table: (identifier) @_vim (#eq? @_vim "vim")
      field: (identifier) @_api (#eq? @_api "api"))
    field: (identifier) @_func (#match? @_func "^nvim_.*set_keymap$"))
  arguments: (arguments) @args
) @call
]]
```

Add parsing logic in `parse_file` after the keymap.set block:

```lua
-- Parse vim.api.nvim_set_keymap / nvim_buf_set_keymap calls
local ok_legacy, legacy_query = pcall(vim.treesitter.query.parse, lang, nvim_set_keymap_query_str)
if ok_legacy then
  for _, match, _ in legacy_query:iter_matches(root, source) do
    local func_node, args_node
    for id, nodes in pairs(match) do
      local name = legacy_query.captures[id]
      local node = type(nodes) == "table" and nodes[1] or nodes
      if name == "_func" then func_node = node end
      if name == "args" then args_node = node end
    end

    if args_node then
      local func_name = func_node and node_text(source, func_node) or "nvim_set_keymap"
      local is_buf = func_name == "nvim_buf_set_keymap"
      local children = {}
      for child in args_node:iter_children() do
        if child:type() ~= "," and child:type() ~= "(" and child:type() ~= ")" then
          table.insert(children, child)
        end
      end

      -- nvim_buf_set_keymap has an extra first arg (buffer number)
      local offset = is_buf and 1 or 0
      local mode_node = children[1 + offset]
      local key_node = children[2 + offset]
      local action_node = children[3 + offset]
      local opts_node = children[4 + offset]

      if mode_node and key_node then
        local mode = string_value(source, mode_node)
        local key = string_value(source, key_node)
        local action = action_node and string_value(source, action_node) or ""
        local desc = opts_node and extract_desc(source, opts_node) or nil
        local row, col = key_node:range()

        table.insert(bindings, {
          key = key,
          mode = mode,
          desc = desc,
          action = action,
          file = filepath,
          line = row + 1,
          col = col,
          type = is_buf and "nvim_buf_set_keymap" or "nvim_set_keymap",
        })
      end
    end
  end
end
```

- [ ] **Step 6: Run tests to verify they pass**

Run: `nvim --headless -c "PlenaryBustedFile tests/parser_spec.lua"`
Expected: PASS — all tests green

- [ ] **Step 7: Commit**

```bash
git add lua/remapper/parser.lua tests/
git commit -m "feat: parser support for nvim_set_keymap and multi-mode bindings"
```

---

### Task 4: Parser — which-key & lazy.nvim Support

**Files:**
- Create: `tests/fixtures/whichkey.lua`
- Create: `tests/fixtures/lazy_keys.lua`
- Modify: `lua/remapper/parser.lua`
- Modify: `tests/parser_spec.lua`

- [ ] **Step 1: Create test fixture `tests/fixtures/whichkey.lua`**

```lua
local wk = require("which-key")
wk.add({
  { "<leader>f", group = "find" },
  { "<leader>ff", "<cmd>Telescope find_files<cr>", desc = "Find files" },
  { "<leader>fg", "<cmd>Telescope live_grep<cr>", desc = "Live grep" },
  { "<leader>fb", "<cmd>Telescope buffers<cr>", desc = "Buffers", mode = "n" },
})
```

- [ ] **Step 2: Create test fixture `tests/fixtures/lazy_keys.lua`**

```lua
return {
  {
    "nvim-telescope/telescope.nvim",
    keys = {
      { "<leader>ff", "<cmd>Telescope find_files<cr>", desc = "Find files" },
      { "<leader>fg", "<cmd>Telescope live_grep<cr>", desc = "Live grep" },
    },
  },
  {
    "folke/flash.nvim",
    keys = {
      { "s", mode = { "n", "x", "o" }, function() require("flash").jump() end, desc = "Flash" },
    },
  },
}
```

- [ ] **Step 3: Write failing tests**

Add to `tests/parser_spec.lua`:

```lua
describe("which-key", function()
  it("extracts which-key spec bindings", function()
    local filepath = "tests/fixtures/whichkey.lua"
    local bindings = parser.parse_file(filepath)

    -- group-only entries ({ "<leader>f", group = "find" }) are skipped — no action
    -- 3 actionable bindings
    assert.equals(3, #bindings)
    assert.equals("<leader>ff", bindings[1].key)
    assert.equals("Find files", bindings[1].desc)
    assert.equals("which-key", bindings[1].type)

    assert.equals("<leader>fb", bindings[3].key)
    assert.equals("n", bindings[3].mode)
  end)
end)

describe("lazy.nvim keys", function()
  it("extracts lazy.nvim keys table bindings", function()
    local filepath = "tests/fixtures/lazy_keys.lua"
    local bindings = parser.parse_file(filepath)

    -- 2 from telescope + 3 from flash (multi-mode {n,x,o})
    assert.equals(5, #bindings)
    assert.equals("<leader>ff", bindings[1].key)
    assert.equals("lazy-keys", bindings[1].type)

    -- Flash multi-mode expansion
    assert.equals("s", bindings[3].key)
    assert.equals("n", bindings[3].mode)
    assert.equals("s", bindings[4].key)
    assert.equals("x", bindings[4].mode)
    assert.equals("s", bindings[5].key)
    assert.equals("o", bindings[5].mode)
  end)
end)
```

- [ ] **Step 4: Run tests to verify they fail**

Run: `nvim --headless -c "PlenaryBustedFile tests/parser_spec.lua"`
Expected: FAIL — which-key and lazy-keys tests fail

- [ ] **Step 5: Implement which-key and lazy.nvim parsing in `parser.lua`**

These patterns use table constructors rather than function calls. The strategy is:
1. Find table constructors where the first element is a string that looks like a key sequence (starts with `<` or is a single character or short sequence)
2. Check for `desc` field (required to be considered a keybinding, not a random table)
3. Check for `group` field — if present without an action, skip (it's a which-key group header)
4. Check for `keys` field in parent table — if present, it's a lazy.nvim spec

Add the following function and query to `lua/remapper/parser.lua`:

```lua
-- Treesitter query for table constructors that look like keybinding specs
-- Matches tables whose first positional element is a string
local key_table_query_str = [[
(table_constructor
  (field
    value: (string) @first_val)?
  (string) @first_positional?
) @tbl
]]

--- Check if a string looks like a key sequence
--- @param s string
--- @return boolean
local function is_key_sequence(s)
  -- Matches: <leader>..., <C-...>, <A-...>, <S-...>, <CR>, single chars, etc.
  if s:match("^<") then return true end
  if #s <= 2 then return true end -- single char or two-char sequences like "gd"
  return false
end

--- Extract a named field value from a table_constructor node
--- @param source string
--- @param tbl_node TSNode
--- @param field_name string
--- @return TSNode|nil value_node
local function get_table_field(source, tbl_node, field_name)
  for child in tbl_node:iter_children() do
    if child:type() == "field" then
      local name_node = child:field("name")[1]
      if name_node and node_text(source, name_node) == field_name then
        return child:field("value")[1]
      end
    end
  end
  return nil
end

--- Check if a node is nested under a "keys" field
--- @param node TSNode
--- @param source string
--- @return boolean
local function is_under_keys_field(node, source)
  local parent = node:parent()
  while parent do
    if parent:type() == "field" then
      local name_node = parent:field("name")[1]
      if name_node and node_text(source, name_node) == "keys" then
        return true
      end
    end
    parent = parent:parent()
  end
  return false
end

--- Parse keybinding table specs (which-key and lazy.nvim formats)
--- @param source string file content
--- @param root TSNode treesitter root
--- @param filepath string
--- @return table[] bindings
local function parse_key_tables(source, root, filepath)
  local bindings = {}

  -- Walk all table_constructor nodes
  local query_str = [[ (table_constructor) @tbl ]]
  local ok_q, query = pcall(vim.treesitter.query.parse, "lua", query_str)
  if not ok_q then return bindings end

  for _, match, _ in query:iter_matches(root, source) do
    for id, nodes in pairs(match) do
      local name = query.captures[id]
      if name == "tbl" then
        local tbl_node = type(nodes) == "table" and nodes[1] or nodes

        -- Get positional children (non-field entries)
        local positional = {}
        local fields = {}
        for child in tbl_node:iter_children() do
          if child:type() == "field" then
            local n = child:field("name")[1]
            local v = child:field("value")[1]
            if n and v then
              fields[node_text(source, n)] = v
            end
          elseif child:type() == "string" or child:type() == "function_definition"
              or child:type() == "function_call" then
            table.insert(positional, child)
          end
        end

        -- Must have a string as first positional element
        if #positional == 0 or positional[1]:type() ~= "string" then
          goto continue
        end

        local key_str = string_value(source, positional[1])
        if not key_str or not is_key_sequence(key_str) then
          goto continue
        end

        -- Must have a desc field to confirm it's a keybinding
        local desc_node = fields["desc"]
        if not desc_node then
          goto continue
        end

        -- Skip group-only entries (has "group" field but no action)
        if fields["group"] and #positional < 2 then
          goto continue
        end

        local desc = string_value(source, desc_node)
        local action = ""
        if #positional >= 2 then
          action = extract_action(source, positional[2])
        end

        -- Extract mode (defaults to "n")
        local modes = { "n" }
        local mode_node = fields["mode"]
        if mode_node then
          modes = extract_modes(source, mode_node)
        end

        -- Determine type: lazy-keys if under a "keys" field, else which-key
        local binding_type = is_under_keys_field(tbl_node, source) and "lazy-keys" or "which-key"

        local row, col = positional[1]:range()

        for _, mode in ipairs(modes) do
          table.insert(bindings, {
            key = key_str,
            mode = mode,
            desc = desc,
            action = action,
            file = filepath,
            line = row + 1,
            col = col,
            type = binding_type,
          })
        end

        ::continue::
      end
    end
  end

  return bindings
end
```

Then add the following call at the end of `parse_file`, before `return bindings`:

```lua
  -- Parse which-key and lazy.nvim key table specs
  local table_bindings = parse_key_tables(source, root, filepath)
  vim.list_extend(bindings, table_bindings)
```

- [ ] **Step 6: Run tests to verify they pass**

Run: `nvim --headless -c "PlenaryBustedFile tests/parser_spec.lua"`
Expected: PASS — all tests green

- [ ] **Step 7: Commit**

```bash
git add lua/remapper/parser.lua tests/
git commit -m "feat: parser support for which-key and lazy.nvim keybinding patterns"
```

---

### Task 5: Remap Module — File Modification & Undo

**Files:**
- Create: `lua/remapper/remap.lua`
- Create: `tests/remap_spec.lua`

- [ ] **Step 1: Write test fixture and failing test**

```lua
-- tests/remap_spec.lua
describe("remap", function()
  local remap = require("remapper.remap")
  local test_file = "/tmp/remapper_test_remap.lua"

  before_each(function()
    -- Write a test file before each test
    local f = io.open(test_file, "w")
    f:write('vim.keymap.set("n", "<leader>ff", "<cmd>Telescope find_files<cr>", { desc = "Find files" })\n')
    f:write('vim.keymap.set("n", "<leader>fg", "<cmd>Telescope live_grep<cr>", { desc = "Live grep" })\n')
    f:close()
  end)

  after_each(function()
    os.remove(test_file)
    remap.clear_undo_stack()
  end)

  it("replaces a keybinding in a file", function()
    local binding = {
      key = "<leader>ff",
      mode = "n",
      file = test_file,
      line = 1,
      col = 24, -- position of the key string in the line
      type = "keymap.set",
    }

    local ok = remap.apply(binding, "<leader>sf")
    assert.is_true(ok)

    local f = io.open(test_file, "r")
    local content = f:read("*a")
    f:close()

    assert.truthy(content:find("<leader>sf"))
    assert.falsy(content:find("<leader>ff"))
    -- Second line should be untouched
    assert.truthy(content:find("<leader>fg"))
  end)

  it("supports undo", function()
    local binding = {
      key = "<leader>ff",
      mode = "n",
      file = test_file,
      line = 1,
      col = 24,
      type = "keymap.set",
    }

    remap.apply(binding, "<leader>sf")

    -- Verify the change was made
    local f = io.open(test_file, "r")
    local changed = f:read("*a")
    f:close()
    assert.truthy(changed:find("<leader>sf"))

    -- Undo
    local undo_ok = remap.undo()
    assert.is_true(undo_ok)

    f = io.open(test_file, "r")
    local restored = f:read("*a")
    f:close()
    assert.truthy(restored:find("<leader>ff"))
    assert.falsy(restored:find("<leader>sf"))
  end)

  it("supports multiple undos (stack)", function()
    local binding1 = { key = "<leader>ff", mode = "n", file = test_file, line = 1, col = 24, type = "keymap.set" }
    local binding2 = { key = "<leader>fg", mode = "n", file = test_file, line = 2, col = 24, type = "keymap.set" }

    remap.apply(binding1, "<leader>aa")
    remap.apply(binding2, "<leader>bb")

    -- Undo second remap
    remap.undo()
    local f = io.open(test_file, "r")
    local content = f:read("*a")
    f:close()
    assert.truthy(content:find("<leader>bb") == nil)
    assert.truthy(content:find("<leader>fg"))

    -- Undo first remap
    remap.undo()
    f = io.open(test_file, "r")
    content = f:read("*a")
    f:close()
    assert.truthy(content:find("<leader>ff"))
  end)

  it("detects conflicts", function()
    local bindings = {
      { key = "<leader>ff", mode = "n" },
      { key = "<leader>fg", mode = "n" },
      { key = "<leader>fg", mode = "v" },
    }

    local conflict = remap.find_conflict(bindings, "n", "<leader>fg")
    assert.is_not_nil(conflict)
    assert.equals("<leader>fg", conflict.key)
    assert.equals("n", conflict.mode)

    -- No conflict in a different mode
    local no_conflict = remap.find_conflict(bindings, "i", "<leader>fg")
    assert.is_nil(no_conflict)

    -- No conflict with unused key
    local none = remap.find_conflict(bindings, "n", "<leader>zz")
    assert.is_nil(none)
  end)

  it("returns false when undo stack is empty", function()
    assert.is_false(remap.undo())
  end)
end)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `nvim --headless -c "PlenaryBustedFile tests/remap_spec.lua"`
Expected: FAIL

- [ ] **Step 3: Implement `lua/remapper/remap.lua`**

```lua
local M = {}

local undo_stack = {}

--- Replace a keybinding in a source file
--- @param binding table the binding object (must have file, line, key fields)
--- @param new_key string the new key sequence
--- @return boolean success
function M.apply(binding, new_key)
  local f = io.open(binding.file, "r")
  if not f then return false end
  local lines = {}
  for line in f:lines() do
    table.insert(lines, line)
  end
  f:close()

  local target_line = binding.line
  if target_line < 1 or target_line > #lines then return false end

  local original_line = lines[target_line]
  local old_key = binding.key

  -- Replace the old key with the new key on the target line
  -- Use plain string find/replace (escape pattern chars in old_key)
  local escaped_old = old_key:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
  local new_line, count = original_line:gsub('"' .. escaped_old .. '"', '"' .. new_key .. '"')
  if count == 0 then
    -- Try single quotes
    new_line, count = original_line:gsub("'" .. escaped_old .. "'", "'" .. new_key .. "'")
  end
  if count == 0 then return false end

  -- Push onto undo stack before modifying
  table.insert(undo_stack, {
    file = binding.file,
    line = target_line,
    original_line_text = original_line,
  })

  lines[target_line] = new_line

  f = io.open(binding.file, "w")
  if not f then return false end
  f:write(table.concat(lines, "\n") .. "\n")
  f:close()

  return true
end

--- Undo the last remap
--- @return boolean success
function M.undo()
  if #undo_stack == 0 then return false end

  local entry = table.remove(undo_stack)

  local f = io.open(entry.file, "r")
  if not f then return false end
  local lines = {}
  for line in f:lines() do
    table.insert(lines, line)
  end
  f:close()

  lines[entry.line] = entry.original_line_text

  f = io.open(entry.file, "w")
  if not f then return false end
  f:write(table.concat(lines, "\n") .. "\n")
  f:close()

  return true
end

--- Find a conflicting binding
--- @param bindings table[] list of all bindings
--- @param mode string the mode to check
--- @param key string the key to check
--- @return table|nil the conflicting binding, or nil
function M.find_conflict(bindings, mode, key)
  for _, b in ipairs(bindings) do
    if b.mode == mode and b.key == key then
      return b
    end
  end
  return nil
end

--- Clear the undo stack (called when the floating buffer closes)
function M.clear_undo_stack()
  undo_stack = {}
end

--- Get the current undo stack depth
--- @return number
function M.undo_depth()
  return #undo_stack
end

return M
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `nvim --headless -c "PlenaryBustedFile tests/remap_spec.lua"`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add lua/remapper/remap.lua tests/remap_spec.lua
git commit -m "feat: remap module with file modification, conflict detection, and undo stack"
```

---

### Task 6: UI — Floating Window & Rendering

**Files:**
- Create: `lua/remapper/ui.lua`
- Modify: `lua/remapper/init.lua`

- [ ] **Step 1: Implement `lua/remapper/ui.lua` — window creation and rendering**

```lua
local config = require("remapper.config")
local parser = require("remapper.parser")
local remap = require("remapper.remap")

local M = {}

-- UI state
local state = {
  buf = nil,
  win = nil,
  bindings = {},       -- all parsed bindings
  filtered = {},       -- currently filtered bindings
  filter_text = "",    -- current filter string
  cursor_row = 1,      -- 1-based index into filtered list (0 = filter bar)
  mode = "insert",     -- "insert" or "normal"
}

-- Highlight group definitions
local function setup_highlights()
  local hl = vim.api.nvim_set_hl
  hl(0, "RemapperModeN", { fg = "#89b4fa", bold = true })
  hl(0, "RemapperModeI", { fg = "#a6e3a1", bold = true })
  hl(0, "RemapperModeV", { fg = "#cba6f7", bold = true })
  hl(0, "RemapperModeX", { fg = "#cba6f7", bold = true })
  hl(0, "RemapperModeS", { fg = "#f9e2af", bold = true })
  hl(0, "RemapperModeO", { fg = "#fab387", bold = true })
  hl(0, "RemapperModeT", { fg = "#94e2d5", bold = true })
  hl(0, "RemapperModeC", { fg = "#f38ba8", bold = true })
  hl(0, "RemapperKey", { fg = "#f9e2af" })
  hl(0, "RemapperDesc", { fg = "#cdd6f4" })
  hl(0, "RemapperSource", { fg = "#6c7086" })
  hl(0, "RemapperFilter", { fg = "#74c7ec" })
  hl(0, "RemapperHeader", { fg = "#6c7086", bold = true })
  hl(0, "RemapperSelected", { bg = "#313244" })
  hl(0, "RemapperStatusBar", { fg = "#6c7086" })
end

--- Simple fuzzy match
--- @param str string
--- @param pattern string
--- @return boolean
local function fuzzy_match(str, pattern)
  if pattern == "" then return true end
  pattern = pattern:lower()
  str = str:lower()
  local pi = 1
  for i = 1, #str do
    if str:sub(i, i) == pattern:sub(pi, pi) then
      pi = pi + 1
      if pi > #pattern then return true end
    end
  end
  return false
end

--- Apply filter to bindings
local function apply_filter()
  if state.filter_text == "" then
    state.filtered = vim.deepcopy(state.bindings)
  else
    state.filtered = {}
    for _, b in ipairs(state.bindings) do
      local search_str = (b.mode or "") .. " " .. (b.key or "") .. " " .. (b.desc or "") .. " " .. (b.file or "")
      if fuzzy_match(search_str, state.filter_text) then
        table.insert(state.filtered, b)
      end
    end
  end
  state.cursor_row = math.min(state.cursor_row, math.max(1, #state.filtered))
end

--- Format a binding row for display
--- @param binding table
--- @param width number available width
--- @return string
local function format_row(binding, width)
  local mode_col = string.format(" %-5s", "[" .. binding.mode .. "]")
  local key_col = string.format("%-20s", binding.key)
  local source = binding.file and vim.fn.fnamemodify(binding.file, ":~:.") or ""
  source = source .. ":" .. (binding.line or "?")
  local source_width = 30
  local desc_width = width - #mode_col - 20 - source_width - 4
  local desc_col = string.format("%-" .. math.max(1, desc_width) .. "s", (binding.desc or ""))
  if #desc_col > desc_width then
    desc_col = desc_col:sub(1, desc_width - 1) .. "…"
  end
  local source_col = string.format("%" .. source_width .. "s", source)
  if #source_col > source_width then
    source_col = "…" .. source:sub(-(source_width - 1))
  end
  return mode_col .. " " .. key_col .. " " .. desc_col .. " " .. source_col
end

--- Render the buffer contents
local function render()
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then return end

  local width = vim.api.nvim_win_get_width(state.win)
  local lines = {}
  local highlights = {}

  -- Line 1: Filter bar
  local filter_prefix = " Filter: "
  local cursor_char = state.mode == "insert" and "│" or ""
  table.insert(lines, filter_prefix .. state.filter_text .. cursor_char)
  table.insert(highlights, { line = 0, col = 0, end_col = #filter_prefix, hl = "RemapperFilter" })

  -- Line 2: Column headers
  local header = string.format(" %-5s %-20s %-" .. math.max(1, width - 60) .. "s %30s", "MODE", "KEY", "DESCRIPTION", "SOURCE")
  table.insert(lines, header)
  table.insert(highlights, { line = 1, col = 0, end_col = #header, hl = "RemapperHeader" })

  -- Line 3: Separator
  table.insert(lines, string.rep("─", width))

  -- Binding rows
  for i, binding in ipairs(state.filtered) do
    local row = format_row(binding, width)
    table.insert(lines, row)

    local line_idx = i + 2 -- 0-indexed, offset by filter + header + separator
    -- Mode highlight
    local mode_hl = "RemapperMode" .. string.upper(binding.mode or "N")
    table.insert(highlights, { line = line_idx, col = 1, end_col = 7, hl = mode_hl })
    -- Key highlight
    table.insert(highlights, { line = line_idx, col = 7, end_col = 27, hl = "RemapperKey" })

    -- Selected row background
    if i == state.cursor_row then
      table.insert(highlights, { line = line_idx, col = 0, end_col = #row, hl = "RemapperSelected" })
    end
  end

  -- Status bar
  local status_left = " " .. #state.filtered .. " of " .. #state.bindings .. " keybindings"
  local status_right
  if state.mode == "insert" then
    status_right = "<Esc> navigate  "
  else
    status_right = "<CR> remap  <Tab> preview  <Esc> close  u undo  "
  end
  local pad = width - #status_left - #status_right
  local status = status_left .. string.rep(" ", math.max(1, pad)) .. status_right
  table.insert(lines, "")
  table.insert(lines, status)
  local status_line_idx = #lines - 1
  table.insert(highlights, { line = status_line_idx, col = 0, end_col = #status, hl = "RemapperStatusBar" })

  -- Write to buffer
  vim.api.nvim_buf_set_option(state.buf, "modifiable", true)
  vim.api.nvim_buf_set_lines(state.buf, 0, -1, false, lines)
  vim.api.nvim_buf_set_option(state.buf, "modifiable", false)

  -- Apply highlights
  local ns = vim.api.nvim_create_namespace("remapper")
  vim.api.nvim_buf_clear_namespace(state.buf, ns, 0, -1)
  for _, hl in ipairs(highlights) do
    vim.api.nvim_buf_add_highlight(state.buf, ns, hl.hl, hl.line, hl.col, hl.end_col)
  end
end

--- Handle a remap action on the selected binding
local function do_remap()
  local binding = state.filtered[state.cursor_row]
  if not binding then return end

  vim.ui.input({ prompt = "New binding for [" .. binding.key .. "]: " }, function(new_key)
    if not new_key or new_key == "" then return end

    -- Check for conflicts
    local conflict = remap.find_conflict(state.bindings, binding.mode, new_key)
    if conflict then
      vim.ui.input({
        prompt = "'" .. new_key .. "' already bound to '" .. (conflict.desc or conflict.key) .. "'. Proceed? (y/n): ",
      }, function(answer)
        if answer and answer:lower() == "y" then
          local ok = remap.apply(binding, new_key)
          if ok then
            vim.notify("Remapped " .. binding.key .. " → " .. new_key .. " — press u to undo")
            -- Re-parse and refresh
            state.bindings = parser.scan()
            apply_filter()
            render()
          end
        end
      end)
    else
      local ok = remap.apply(binding, new_key)
      if ok then
        vim.notify("Remapped " .. binding.key .. " → " .. new_key .. " — press u to undo")
        state.bindings = parser.scan()
        apply_filter()
        render()
      end
    end
  end)
end

--- Set up keymaps for the floating buffer
local function setup_keymaps()
  local buf = state.buf
  local opts = { noremap = true, silent = true, buffer = buf }

  -- Insert mode: catch all printable characters for filtering
  for i = 32, 126 do
    local char = string.char(i)
    vim.keymap.set("n", char, function()
      if state.mode == "insert" then
        state.filter_text = state.filter_text .. char
        apply_filter()
        render()
      elseif char == "j" then
        -- Navigate down, wrap to filter bar past last entry
        if state.cursor_row < #state.filtered then
          state.cursor_row = state.cursor_row + 1
        elseif state.cursor_row == #state.filtered then
          state.cursor_row = 0
          state.mode = "insert"
        end
        render()
      elseif char == "k" then
        -- Navigate up
        if state.cursor_row > 1 then
          state.cursor_row = state.cursor_row - 1
        elseif state.cursor_row == 1 then
          -- Wrap to filter bar — enter insert mode
          state.cursor_row = 0
          state.mode = "insert"
        end
        render()
      elseif char == "u" then
        local ok = remap.undo()
        if ok then
          vim.notify("Undo: reverted last remap")
          state.bindings = parser.scan()
          apply_filter()
          render()
        else
          vim.notify("Nothing to undo", vim.log.levels.WARN)
        end
      elseif char == "I" then
        if state.cursor_row == 0 then
          state.mode = "insert"
          render()
        end
      end
    end, opts)
  end

  -- Backspace in insert mode
  vim.keymap.set("n", "<BS>", function()
    if state.mode == "insert" and #state.filter_text > 0 then
      state.filter_text = state.filter_text:sub(1, -2)
      apply_filter()
      render()
    end
  end, opts)

  -- Escape: insert -> normal, normal -> close
  vim.keymap.set("n", "<Esc>", function()
    if state.mode == "insert" then
      state.mode = "normal"
      if state.cursor_row == 0 then
        state.cursor_row = 1
      end
      render()
    else
      M.close()
    end
  end, opts)

  -- Enter
  vim.keymap.set("n", "<CR>", function()
    if state.mode == "insert" then
      -- Exit insert mode and go to first result
      state.mode = "normal"
      state.cursor_row = 1
      render()
    elseif state.cursor_row == 0 then
      -- On filter bar in normal mode: enter insert mode
      state.mode = "insert"
      render()
    else
      do_remap()
    end
  end, opts)

  -- Tab: toggle preview (placeholder for now)
  vim.keymap.set("n", "<Tab>", function()
    -- Preview will be a stretch goal — for now, just show binding info
    if state.mode == "normal" and state.cursor_row > 0 then
      local binding = state.filtered[state.cursor_row]
      if binding then
        vim.notify(
          "Action: " .. (binding.action or "N/A") ..
          "\nType: " .. (binding.type or "N/A") ..
          "\nFile: " .. (binding.file or "N/A") .. ":" .. (binding.line or "?"),
          vim.log.levels.INFO
        )
      end
    end
  end, opts)

  -- Arrow keys for navigation in both modes
  vim.keymap.set("n", "<Down>", function()
    if state.cursor_row < #state.filtered then
      state.cursor_row = state.cursor_row + 1
      if state.mode == "insert" then
        state.mode = "normal"
      end
    elseif state.cursor_row == #state.filtered then
      state.cursor_row = 0
      state.mode = "insert"
    end
    render()
  end, opts)

  vim.keymap.set("n", "<Up>", function()
    if state.cursor_row > 1 then
      state.cursor_row = state.cursor_row - 1
      render()
    elseif state.cursor_row == 1 then
      state.cursor_row = 0
      state.mode = "insert"
      render()
    end
  end, opts)
end

--- Open the floating window
function M.open()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_set_current_win(state.win)
    return
  end

  setup_highlights()

  -- Parse all keybindings
  state.bindings = parser.scan()
  state.filtered = vim.deepcopy(state.bindings)
  state.filter_text = ""
  state.cursor_row = 1
  state.mode = config.values.filter_on_open and "insert" or "normal"

  -- Calculate window dimensions
  local editor_width = vim.o.columns
  local editor_height = vim.o.lines
  local win_width = math.floor(editor_width * config.values.width)
  local win_height = math.floor(editor_height * config.values.height)
  local row = math.floor((editor_height - win_height) / 2)
  local col = math.floor((editor_width - win_width) / 2)

  -- Create buffer
  state.buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_option(state.buf, "buftype", "nofile")
  vim.api.nvim_buf_set_option(state.buf, "bufhidden", "wipe")

  -- Create floating window
  state.win = vim.api.nvim_open_win(state.buf, true, {
    relative = "editor",
    width = win_width,
    height = win_height,
    row = row,
    col = col,
    style = "minimal",
    border = config.values.border,
    title = " Remapper ",
    title_pos = "center",
  })

  -- Set up keymaps and render
  setup_keymaps()
  render()

  -- Clean up on buffer close
  vim.api.nvim_create_autocmd("BufWipeout", {
    buffer = state.buf,
    callback = function()
      remap.clear_undo_stack()
      state.buf = nil
      state.win = nil
    end,
  })
end

--- Close the floating window
function M.close()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, true)
  end
end

return M
```

- [ ] **Step 2: Update `lua/remapper/init.lua` to wire up open()**

```lua
local M = {}

function M.setup(opts)
  require("remapper.config").setup(opts)
end

function M.open()
  require("remapper.ui").open()
end

return M
```

- [ ] **Step 3: Manual smoke test**

```bash
nvim --cmd "set rtp+=." -c "lua require('remapper').setup({})" -c "Remapper"
```

Verify:
- Floating window opens centered with border
- Filter bar is focused (insert mode)
- Typing filters the list
- Escape switches to normal mode, j/k navigates
- Escape again closes the window

- [ ] **Step 4: Commit**

```bash
git add lua/remapper/
git commit -m "feat: floating window UI with modal input, filtering, and navigation"
```

---

### Task 7: UI — Remap Integration & Undo Wiring

**Files:**
- Modify: `lua/remapper/ui.lua`

This task verifies the remap + undo flow works end-to-end through the UI. The code is already wired in Task 6 — this task is the manual integration test.

- [ ] **Step 1: Manual integration test — remap flow**

```bash
nvim --cmd "set rtp+=." -c "lua require('remapper').setup({})" -c "Remapper"
```

1. Filter to find a keybinding
2. Press `<Esc>` to enter normal mode
3. Navigate with `j`/`k` to a binding
4. Press `<CR>` to remap
5. Enter a new key sequence in the prompt
6. Verify the confirmation notification appears
7. Verify the source file was modified (open it in another split)

- [ ] **Step 2: Manual integration test — conflict detection**

1. Try remapping a binding to a key that already exists
2. Verify the conflict warning appears
3. Press `y` to proceed, verify it writes
4. Repeat and press `n`, verify it cancels

- [ ] **Step 3: Manual integration test — undo**

1. Remap a binding
2. Press `u` in the floating buffer
3. Verify the file is restored
4. Verify the notification says "reverted"

- [ ] **Step 4: Manual integration test — undo stack**

1. Remap two different bindings
2. Press `u` — verify second remap is undone
3. Press `u` again — verify first remap is undone
4. Press `u` again — verify "Nothing to undo" warning

- [ ] **Step 5: Fix any issues found and commit**

```bash
git add lua/remapper/
git commit -m "fix: integration fixes from manual UI testing"
```

---

### Task 8: Health Check

**Files:**
- Create: `lua/remapper/health.lua`

- [ ] **Step 1: Implement `lua/remapper/health.lua`**

```lua
local M = {}

function M.check()
  vim.health.start("remapper")

  -- Check Neovim version
  if vim.fn.has("nvim-0.9") == 1 then
    vim.health.ok("Neovim >= 0.9")
  else
    vim.health.error("Neovim >= 0.9 required for treesitter API")
  end

  -- Check Lua treesitter parser
  local ok = pcall(vim.treesitter.get_string_parser, "local x = 1", "lua")
  if ok then
    vim.health.ok("Lua treesitter parser available")
  else
    vim.health.error("Lua treesitter parser not found — run :TSInstall lua")
  end

  -- Check config directory
  local config_dir = vim.fn.stdpath("config")
  if vim.fn.isdirectory(config_dir) == 1 then
    vim.health.ok("Config directory readable: " .. config_dir)
  else
    vim.health.error("Config directory not found: " .. config_dir)
  end

  -- Check for .lua files
  local lua_files = vim.fn.glob(config_dir .. "/**/*.lua", false, true)
  if #lua_files > 0 then
    vim.health.ok("Found " .. #lua_files .. " Lua config files")
  else
    vim.health.warn("No .lua files found in " .. config_dir)
  end
end

return M
```

- [ ] **Step 2: Manual test**

Run in Neovim: `:checkhealth remapper`
Expected: all checks pass (green OK)

- [ ] **Step 3: Commit**

```bash
git add lua/remapper/health.lua
git commit -m "feat: :checkhealth remapper diagnostics"
```

---

### Task 9: Documentation

**Files:**
- Create: `doc/remapper.txt`
- Create: `README.md`

- [ ] **Step 1: Write vimdoc `doc/remapper.txt`**

```
*remapper.txt*  Quick keybinding remapper for Neovim

==============================================================================
CONTENTS                                                    *remapper-contents*

  1. Introduction .......................... |remapper-introduction|
  2. Setup ................................ |remapper-setup|
  3. Usage ................................ |remapper-usage|
  4. Configuration ........................ |remapper-configuration|
  5. Key Bindings ......................... |remapper-keybindings|

==============================================================================
1. INTRODUCTION                                         *remapper-introduction*

Remapper is a Neovim plugin that provides a floating buffer UI for discovering
and remapping keybindings defined in your Lua config files.

Supported keybinding patterns:
- `vim.keymap.set()`
- `vim.api.nvim_set_keymap()` / `nvim_buf_set_keymap()`
- which-key spec tables
- lazy.nvim keys tables

==============================================================================
2. SETUP                                                      *remapper-setup*

Using lazy.nvim: >lua
  {
    "username/neovim-remapper",
    keys = {
      { "<leader>rk", function() require("remapper").open() end,
        desc = "Remap keybindings" },
    },
    opts = {},
  }
<

Manual setup: >lua
  require("remapper").setup({})
  vim.keymap.set("n", "<leader>rk", function()
    require("remapper").open()
  end, { desc = "Remap keybindings" })
<

==============================================================================
3. USAGE                                                      *remapper-usage*

Open the remapper with `:Remapper` or your configured keybinding.

The floating window opens in insert mode — start typing to filter keybindings.
Press <Esc> to switch to normal mode for navigation.

To remap a binding:
1. Navigate to the binding with j/k
2. Press <CR>
3. Type the new key sequence in the prompt
4. Confirm (or cancel with empty input)

==============================================================================
4. CONFIGURATION                                      *remapper-configuration*

>lua
  require("remapper").setup({
    width = 0.8,            -- float width (0-1 = fraction of editor)
    height = 0.6,           -- float height (0-1 = fraction of editor)
    border = "rounded",     -- "rounded", "single", "double", "shadow", "none"
    filter_on_open = true,  -- start in insert mode (filter bar focused)
  })
<

==============================================================================
5. KEY BINDINGS                                        *remapper-keybindings*

Insert mode (filter bar):~
  Any character        Append to filter
  <BS>                 Delete last filter character
  <Esc>                Switch to normal mode

Normal mode:~
  j / k                Navigate binding list
  <CR>                 Remap selected binding (or enter insert on filter bar)
  I                    Enter insert mode (when on filter bar)
  <Tab>                Show binding details
  u                    Undo last remap
  <Esc>                Close the floating buffer

vim:tw=78:ts=8:ft=help:norl:
```

- [ ] **Step 2: Write `README.md`**

Write a concise README covering: what the plugin does (1-2 sentences), a feature list, installation (lazy.nvim and manual), configuration options, usage with key bindings table, supported keybinding patterns, and requirements (Neovim >= 0.9).

- [ ] **Step 3: Generate help tags and verify**

Run in Neovim: `:helptags doc/`
Then: `:help remapper`
Verify the help page loads correctly.

- [ ] **Step 4: Commit**

```bash
git add doc/ README.md
git commit -m "docs: vimdoc help file and README"
```

---

### Task 10: Final Integration & Cleanup

**Files:**
- Modify: various (cleanup only)

- [ ] **Step 1: Run full test suite**

```bash
nvim --headless -c "PlenaryBustedDirectory tests/ {minimal_init = 'tests/minimal_init.lua'}"
```

If `tests/minimal_init.lua` doesn't exist, create it:
```lua
-- tests/minimal_init.lua
vim.cmd([[set runtimepath+=.]])
```

- [ ] **Step 2: Full manual integration test**

Open Neovim with the plugin loaded against your actual config:
```bash
nvim --cmd "set rtp+=." -c "lua require('remapper').setup({})" -c "Remapper"
```

Verify:
- Keybindings from your config are listed
- Filtering works (fuzzy)
- Navigation works (j/k, arrow keys, wrap to filter bar)
- Remapping modifies the correct file at the correct line
- Undo restores the original
- Closing the buffer clears undo state
- `:checkhealth remapper` passes

- [ ] **Step 3: Add `.gitignore`**

```
.superpowers/
```

- [ ] **Step 4: Final commit**

```bash
git add .
git commit -m "chore: final integration verification and gitignore"
```
