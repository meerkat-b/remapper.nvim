local M = {}

function M.setup(opts)
  require("remapper.config").setup(opts)
end

function M.open()
  -- Will be implemented in Task 5 (UI module)
  vim.notify("remapper: open() not yet implemented", vim.log.levels.WARN)
end

return M
