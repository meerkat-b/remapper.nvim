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
