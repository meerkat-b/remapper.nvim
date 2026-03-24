local M = {}

function M.check()
  vim.health.start("remapper")

  -- Check Neovim version
  if vim.fn.has("nvim-0.9") == 1 then
    vim.health.ok("Neovim >= 0.9")
  else
    vim.health.error("Neovim >= 0.9 required for treesitter API")
  end

  -- Check Lua treesitter parser
  local ok = pcall(vim.treesitter.get_string_parser, "local x = 1", "lua")
  if ok then
    vim.health.ok("Lua treesitter parser available")
  else
    vim.health.error("Lua treesitter parser not found — run :TSInstall lua")
  end

  -- Check config directory
  local config_dir = vim.fn.stdpath("config")
  if vim.fn.isdirectory(config_dir) == 1 then
    vim.health.ok("Config directory readable: " .. config_dir)
  else
    vim.health.error("Config directory not found: " .. config_dir)
  end

  -- Check for .lua files
  local lua_files = vim.fn.glob(config_dir .. "/**/*.lua", false, true)
  if #lua_files > 0 then
    vim.health.ok("Found " .. #lua_files .. " Lua config files")
  else
    vim.health.warn("No .lua files found in " .. config_dir)
  end
end

return M
