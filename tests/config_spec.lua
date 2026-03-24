describe("config", function()
  local config = require("remapper.config")

  after_each(function()
    -- Reset to defaults
    config.setup({})
  end)

  it("has sensible defaults", function()
    config.setup({})
    assert.equals(0.8, config.values.width)
    assert.equals(0.6, config.values.height)
    assert.equals("rounded", config.values.border)
    assert.equals(true, config.values.filter_on_open)
  end)

  it("merges partial overrides", function()
    config.setup({ width = 0.5 })
    assert.equals(0.5, config.values.width)
    -- Other defaults preserved
    assert.equals(0.6, config.values.height)
    assert.equals("rounded", config.values.border)
    assert.equals(true, config.values.filter_on_open)
  end)

  it("handles empty opts", function()
    config.setup({})
    assert.equals(0.8, config.values.width)
  end)

  it("handles nil opts", function()
    config.setup(nil)
    assert.equals(0.8, config.values.width)
  end)

  it("overrides all values", function()
    config.setup({
      width = 0.5,
      height = 0.4,
      border = "single",
      filter_on_open = false,
    })
    assert.equals(0.5, config.values.width)
    assert.equals(0.4, config.values.height)
    assert.equals("single", config.values.border)
    assert.equals(false, config.values.filter_on_open)
  end)

  it("does not persist between setup calls", function()
    config.setup({ width = 0.3 })
    assert.equals(0.3, config.values.width)

    config.setup({})
    assert.equals(0.8, config.values.width)
  end)
end)
