local M = {}

function M.setup(opts)
  require("remapper.config").setup(opts)
end

function M.open()
  require("remapper.ui").open()
end

return M
