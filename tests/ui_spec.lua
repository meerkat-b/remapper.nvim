local ui = require("remapper.ui")

describe("fuzzy_match", function()
  local fuzzy_match = ui._fuzzy_match

  it("matches empty pattern to anything", function()
    assert.is_true(fuzzy_match("anything", ""))
    assert.is_true(fuzzy_match("", ""))
  end)

  it("matches exact substring", function()
    assert.is_true(fuzzy_match("telescope find_files", "telescope"))
  end)

  it("matches fuzzy characters in order", function()
    assert.is_true(fuzzy_match("telescope find_files", "tff"))
    assert.is_true(fuzzy_match("<leader>ff", "lff"))
  end)

  it("is case insensitive", function()
    assert.is_true(fuzzy_match("Telescope Find Files", "tff"))
    assert.is_true(fuzzy_match("telescope", "TELE"))
  end)

  it("rejects when characters are not present", function()
    assert.is_false(fuzzy_match("telescope", "xyz"))
  end)

  it("rejects when characters are in wrong order", function()
    assert.is_false(fuzzy_match("abc", "cba"))
  end)

  it("handles single character patterns", function()
    assert.is_true(fuzzy_match("test", "t"))
    assert.is_false(fuzzy_match("test", "z"))
  end)

  it("handles pattern longer than string", function()
    assert.is_false(fuzzy_match("ab", "abc"))
  end)
end)

describe("format_row", function()
  local format_row = ui._format_row

  local test_binding = {
    mode = "n",
    key = "<leader>ff",
    desc = "Find files",
    action = "<cmd>Telescope find_files<cr>",
    file = "lua/keymaps.lua",
    line = 10,
    type = "keymap.set",
  }

  it("does not error on very wide windows (LuaJIT format width limit)", function()
    -- LuaJIT's string.format caps at 99 width — this must not crash
    assert.has_no.errors(function()
      format_row(test_binding, 200)
    end)
  end)

  it("does not error on narrow windows", function()
    assert.has_no.errors(function()
      format_row(test_binding, 40)
    end)
  end)

  it("includes mode, key, desc, and source", function()
    local row = format_row(test_binding, 120)
    assert.truthy(row:find("%[n%]"))
    assert.truthy(row:find("<leader>ff"))
    assert.truthy(row:find("Find files"))
    assert.truthy(row:find("keymaps.lua"))
  end)

  it("handles nil desc gracefully", function()
    local binding = vim.tbl_extend("force", test_binding, { desc = nil })
    assert.has_no.errors(function()
      format_row(binding, 120)
    end)
  end)
end)
