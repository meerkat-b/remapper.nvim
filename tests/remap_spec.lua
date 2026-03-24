-- tests/remap_spec.lua
describe("remap", function()
  local remap = require("remapper.remap")
  local test_file = "/tmp/remapper_test_remap.lua"

  before_each(function()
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
      col = 24,
      type = "keymap.set",
    }

    local ok = remap.apply(binding, "<leader>sf")
    assert.is_true(ok)

    local f = io.open(test_file, "r")
    local content = f:read("*a")
    f:close()

    assert.truthy(content:find("<leader>sf"))
    assert.falsy(content:find("<leader>ff"))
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

    local f = io.open(test_file, "r")
    local changed = f:read("*a")
    f:close()
    assert.truthy(changed:find("<leader>sf"))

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

    remap.undo()
    local f = io.open(test_file, "r")
    local content = f:read("*a")
    f:close()
    assert.truthy(content:find("<leader>bb") == nil)
    assert.truthy(content:find("<leader>fg"))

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

    local no_conflict = remap.find_conflict(bindings, "i", "<leader>fg")
    assert.is_nil(no_conflict)

    local none = remap.find_conflict(bindings, "n", "<leader>zz")
    assert.is_nil(none)
  end)

  it("returns false when undo stack is empty", function()
    assert.is_false(remap.undo())
  end)
end)
