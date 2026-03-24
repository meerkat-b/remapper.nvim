vim.keymap.set(
  "n",
  "<leader>tt",
  "<cmd>Telescope<cr>",
  {
    desc = "Open Telescope",
    noremap = true,
  }
)

vim.keymap.set("n", "<leader>xx", function()
  local buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_delete(buf, { force = true })
end, { desc = "Close buffer" })
