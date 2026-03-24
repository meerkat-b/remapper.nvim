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
      assert.is_number(bindings[1].col)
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

  describe("which-key", function()
    it("extracts which-key spec bindings", function()
      local filepath = "tests/fixtures/whichkey.lua"
      local bindings = parser.parse_file(filepath)

      -- group-only entries ({ "<leader>f", group = "find" }) are skipped — no action and no desc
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

  describe("multiline", function()
    it("handles multiline keymap.set calls", function()
      local filepath = "tests/fixtures/multiline.lua"
      local bindings = parser.parse_file(filepath)

      assert.equals(2, #bindings)

      assert.equals("n", bindings[1].mode)
      assert.equals("<leader>tt", bindings[1].key)
      assert.equals("Open Telescope", bindings[1].desc)
      assert.equals("keymap.set", bindings[1].type)

      assert.equals("n", bindings[2].mode)
      assert.equals("<leader>xx", bindings[2].key)
      assert.equals("Close buffer", bindings[2].desc)
    end)
  end)

  describe("mixed patterns", function()
    it("extracts bindings from multiple pattern types in one file", function()
      local filepath = "tests/fixtures/mixed.lua"
      local bindings = parser.parse_file(filepath)

      -- Should find keymap.set + nvim_set_keymap, but NOT the config table
      assert.equals(2, #bindings)

      assert.equals("<leader>a", bindings[1].key)
      assert.equals("keymap.set", bindings[1].type)
      assert.equals("Dashboard", bindings[1].desc)

      assert.equals("<leader>b", bindings[2].key)
      assert.equals("nvim_set_keymap", bindings[2].type)
      assert.equals("Buffers", bindings[2].desc)
    end)
  end)

  describe("edge cases", function()
    it("returns empty table for empty file", function()
      local bindings = parser.parse_file("tests/fixtures/empty.lua")
      assert.equals(0, #bindings)
    end)

    it("returns empty table for nonexistent file", function()
      local bindings = parser.parse_file("tests/fixtures/does_not_exist.lua")
      assert.equals(0, #bindings)
    end)
  end)

  describe("scan", function()
    it("recursively finds bindings in a directory", function()
      local bindings = parser.scan("tests/fixtures")

      -- Should find bindings across all fixture files
      assert.is_true(#bindings > 0)

      -- Verify bindings come from multiple files
      local files = {}
      for _, b in ipairs(bindings) do
        files[b.file] = true
      end
      local file_count = 0
      for _ in pairs(files) do file_count = file_count + 1 end
      assert.is_true(file_count > 1)
    end)
  end)
end)
