-- This file has multiple keybinding patterns mixed together
vim.keymap.set("n", "<leader>a", "<cmd>Alpha<cr>", { desc = "Dashboard" })
vim.api.nvim_set_keymap("n", "<leader>b", "<cmd>Buffers<cr>", { noremap = true, desc = "Buffers" })

-- A non-keybinding table that should not be detected
local my_config = { "some string", option = true, desc = "not a keybinding" }
