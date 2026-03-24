vim.api.nvim_create_user_command("Remapper", function()
  require("remapper").open()
end, { desc = "Open keybinding remapper" })
