describe("fuzzy_match", function()
  local ui = require("remapper.ui")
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
