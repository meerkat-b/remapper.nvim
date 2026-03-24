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
end)
