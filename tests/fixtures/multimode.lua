vim.keymap.set({"n", "v"}, "<leader>y", '"+y', { desc = "Yank to clipboard" })
vim.keymap.set({"n", "i", "v"}, "<C-s>", "<cmd>write<cr>", { desc = "Save file" })
