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
end)
