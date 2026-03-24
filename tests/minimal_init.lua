vim.cmd([[set runtimepath+=.]])
-- Add plenary.nvim from standard lazy.nvim location
vim.cmd([[set runtimepath+=]] .. vim.fn.stdpath("data") .. "/lazy/plenary.nvim")
