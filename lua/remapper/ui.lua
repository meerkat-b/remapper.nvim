local config = require("remapper.config")
local parser = require("remapper.parser")
local remap = require("remapper.remap")

local M = {}

-- UI state
local state = {
  buf = nil,
  win = nil,
  bindings = {},       -- all parsed bindings
  filtered = {},       -- currently filtered bindings
  filter_text = "",    -- current filter string
  cursor_row = 1,      -- 1-based index into filtered list (0 = filter bar)
  mode = "insert",     -- "insert" or "normal"
}

-- Highlight group definitions
local function setup_highlights()
  local hl = vim.api.nvim_set_hl
  hl(0, "RemapperModeN", { fg = "#89b4fa", bold = true })
  hl(0, "RemapperModeI", { fg = "#a6e3a1", bold = true })
  hl(0, "RemapperModeV", { fg = "#cba6f7", bold = true })
  hl(0, "RemapperModeX", { fg = "#cba6f7", bold = true })
  hl(0, "RemapperModeS", { fg = "#f9e2af", bold = true })
  hl(0, "RemapperModeO", { fg = "#fab387", bold = true })
  hl(0, "RemapperModeT", { fg = "#94e2d5", bold = true })
  hl(0, "RemapperModeC", { fg = "#f38ba8", bold = true })
  hl(0, "RemapperKey", { fg = "#f9e2af" })
  hl(0, "RemapperDesc", { fg = "#cdd6f4" })
  hl(0, "RemapperSource", { fg = "#6c7086" })
  hl(0, "RemapperFilter", { fg = "#74c7ec" })
  hl(0, "RemapperHeader", { fg = "#6c7086", bold = true })
  hl(0, "RemapperSelected", { bg = "#313244" })
  hl(0, "RemapperStatusBar", { fg = "#6c7086" })
end

--- Simple fuzzy match
--- @param str string
--- @param pattern string
--- @return boolean
local function fuzzy_match(str, pattern)
  if pattern == "" then return true end
  pattern = pattern:lower()
  str = str:lower()
  local pi = 1
  for i = 1, #str do
    if str:sub(i, i) == pattern:sub(pi, pi) then
      pi = pi + 1
      if pi > #pattern then return true end
    end
  end
  return false
end

-- Expose for testing
M._fuzzy_match = fuzzy_match

--- Apply filter to bindings
local function apply_filter()
  if state.filter_text == "" then
    state.filtered = vim.deepcopy(state.bindings)
  else
    state.filtered = {}
    for _, b in ipairs(state.bindings) do
      local search_str = (b.mode or "") .. " " .. (b.key or "") .. " " .. (b.desc or "") .. " " .. (b.file or "")
      if fuzzy_match(search_str, state.filter_text) then
        table.insert(state.filtered, b)
      end
    end
  end
  state.cursor_row = math.min(state.cursor_row, math.max(1, #state.filtered))
end

--- Format a binding row for display
--- @param binding table
--- @param width number available width
--- @return string
local function format_row(binding, width)
  local mode_col = string.format(" %-5s", "[" .. binding.mode .. "]")
  local key_col = string.format("%-20s", binding.key)
  local source = binding.file and vim.fn.fnamemodify(binding.file, ":~:.") or ""
  source = source .. ":" .. (binding.line or "?")
  local source_width = 30
  local desc_width = width - #mode_col - 20 - source_width - 4
  local desc_col = string.format("%-" .. math.max(1, desc_width) .. "s", (binding.desc or ""))
  if #desc_col > desc_width then
    desc_col = desc_col:sub(1, desc_width - 1) .. "…"
  end
  local source_col = string.format("%" .. source_width .. "s", source)
  if #source_col > source_width then
    source_col = "…" .. source:sub(-(source_width - 1))
  end
  return mode_col .. " " .. key_col .. " " .. desc_col .. " " .. source_col
end

--- Render the buffer contents
local function render()
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then return end

  local width = vim.api.nvim_win_get_width(state.win)
  local lines = {}
  local highlights = {}

  -- Line 1: Filter bar
  local filter_prefix = " Filter: "
  local cursor_char = state.mode == "insert" and "|" or ""
  table.insert(lines, filter_prefix .. state.filter_text .. cursor_char)
  table.insert(highlights, { line = 0, col = 0, end_col = #filter_prefix, hl = "RemapperFilter" })

  -- Line 2: Column headers
  local header = string.format(" %-5s %-20s %-" .. math.max(1, width - 60) .. "s %30s", "MODE", "KEY", "DESCRIPTION", "SOURCE")
  table.insert(lines, header)
  table.insert(highlights, { line = 1, col = 0, end_col = #header, hl = "RemapperHeader" })

  -- Line 3: Separator
  table.insert(lines, string.rep("-", width))

  -- Binding rows
  for i, binding in ipairs(state.filtered) do
    local row = format_row(binding, width)
    table.insert(lines, row)

    local line_idx = i + 2 -- 0-indexed, offset by filter + header + separator
    -- Mode highlight
    local mode_hl = "RemapperMode" .. string.upper(binding.mode or "N")
    table.insert(highlights, { line = line_idx, col = 1, end_col = 7, hl = mode_hl })
    -- Key highlight
    table.insert(highlights, { line = line_idx, col = 7, end_col = 27, hl = "RemapperKey" })

    -- Selected row background
    if i == state.cursor_row then
      table.insert(highlights, { line = line_idx, col = 0, end_col = #row, hl = "RemapperSelected" })
    end
  end

  -- Status bar
  local status_left = " " .. #state.filtered .. " of " .. #state.bindings .. " keybindings"
  local status_right
  if state.mode == "insert" then
    status_right = "<Esc> navigate  "
  else
    status_right = "<CR> remap  <Tab> preview  <Esc> close  u undo  "
  end
  local pad = width - #status_left - #status_right
  local status = status_left .. string.rep(" ", math.max(1, pad)) .. status_right
  table.insert(lines, "")
  table.insert(lines, status)
  local status_line_idx = #lines - 1
  table.insert(highlights, { line = status_line_idx, col = 0, end_col = #status, hl = "RemapperStatusBar" })

  -- Write to buffer
  vim.api.nvim_set_option_value("modifiable", true, { buf = state.buf })
  vim.api.nvim_buf_set_lines(state.buf, 0, -1, false, lines)
  vim.api.nvim_set_option_value("modifiable", false, { buf = state.buf })

  -- Apply highlights
  local ns = vim.api.nvim_create_namespace("remapper")
  vim.api.nvim_buf_clear_namespace(state.buf, ns, 0, -1)
  for _, hl in ipairs(highlights) do
    vim.api.nvim_buf_add_highlight(state.buf, ns, hl.hl, hl.line, hl.col, hl.end_col)
  end

  -- Move cursor to selected row so the viewport scrolls to keep it visible
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    local target_line
    if state.cursor_row == 0 then
      target_line = 1 -- filter bar
    else
      target_line = state.cursor_row + 3 -- offset: filter + header + separator
    end
    target_line = math.min(target_line, #lines)
    vim.api.nvim_win_set_cursor(state.win, { target_line, 0 })
  end
end

--- Handle a remap action on the selected binding
local function do_remap()
  local binding = state.filtered[state.cursor_row]
  if not binding then return end

  vim.ui.input({ prompt = "New binding for [" .. binding.key .. "]: " }, function(new_key)
    if not new_key or new_key == "" then return end

    -- Check for conflicts
    local conflict = remap.find_conflict(state.bindings, binding.mode, new_key)
    if conflict then
      vim.ui.input({
        prompt = "'" .. new_key .. "' already bound to '" .. (conflict.desc or conflict.key) .. "'. Proceed? (y/n): ",
      }, function(answer)
        if answer and answer:lower() == "y" then
          local ok = remap.apply(binding, new_key)
          if ok then
            vim.notify("Remapped " .. binding.key .. " -> " .. new_key .. " -- press u to undo")
            -- Re-parse and refresh
            state.bindings = parser.scan()
            apply_filter()
            render()
          end
        end
      end)
    else
      local ok = remap.apply(binding, new_key)
      if ok then
        vim.notify("Remapped " .. binding.key .. " -> " .. new_key .. " -- press u to undo")
        state.bindings = parser.scan()
        apply_filter()
        render()
      end
    end
  end)
end

--- Set up keymaps for the floating buffer
local function setup_keymaps()
  local buf = state.buf
  local opts = { noremap = true, silent = true, buffer = buf }

  -- Insert mode: catch all printable characters for filtering
  for i = 32, 126 do
    local char = string.char(i)
    vim.keymap.set("n", char, function()
      if state.mode == "insert" then
        state.filter_text = state.filter_text .. char
        apply_filter()
        render()
      elseif char == "j" then
        -- Navigate down, wrap to filter bar past last entry
        if state.cursor_row < #state.filtered then
          state.cursor_row = state.cursor_row + 1
        elseif state.cursor_row == #state.filtered then
          state.cursor_row = 0
          state.mode = "insert"
        end
        render()
      elseif char == "k" then
        -- Navigate up
        if state.cursor_row > 1 then
          state.cursor_row = state.cursor_row - 1
        elseif state.cursor_row == 1 then
          -- Wrap to filter bar -- enter insert mode
          state.cursor_row = 0
          state.mode = "insert"
        end
        render()
      elseif char == "u" then
        local ok = remap.undo()
        if ok then
          vim.notify("Undo: reverted last remap")
          state.bindings = parser.scan()
          apply_filter()
          render()
        else
          vim.notify("Nothing to undo", vim.log.levels.WARN)
        end
      elseif char == "I" then
        if state.cursor_row == 0 then
          state.mode = "insert"
          render()
        end
      end
    end, opts)
  end

  -- Backspace in insert mode
  vim.keymap.set("n", "<BS>", function()
    if state.mode == "insert" and #state.filter_text > 0 then
      state.filter_text = state.filter_text:sub(1, -2)
      apply_filter()
      render()
    end
  end, opts)

  -- Escape: insert -> normal, normal -> close
  vim.keymap.set("n", "<Esc>", function()
    if state.mode == "insert" then
      state.mode = "normal"
      if state.cursor_row == 0 then
        state.cursor_row = 1
      end
      render()
    else
      M.close()
    end
  end, opts)

  -- Enter
  vim.keymap.set("n", "<CR>", function()
    if state.mode == "insert" then
      -- Exit insert mode and go to first result
      state.mode = "normal"
      state.cursor_row = 1
      render()
    elseif state.cursor_row == 0 then
      -- On filter bar in normal mode: enter insert mode
      state.mode = "insert"
      render()
    else
      do_remap()
    end
  end, opts)

  -- Tab: show binding details
  vim.keymap.set("n", "<Tab>", function()
    if state.mode == "normal" and state.cursor_row > 0 then
      local binding = state.filtered[state.cursor_row]
      if binding then
        vim.notify(
          "Action: " .. (binding.action or "N/A") ..
          "\nType: " .. (binding.type or "N/A") ..
          "\nFile: " .. (binding.file or "N/A") .. ":" .. (binding.line or "?"),
          vim.log.levels.INFO
        )
      end
    end
  end, opts)

  -- Arrow keys for navigation in both modes
  vim.keymap.set("n", "<Down>", function()
    if state.cursor_row < #state.filtered then
      state.cursor_row = state.cursor_row + 1
      if state.mode == "insert" then
        state.mode = "normal"
      end
    elseif state.cursor_row == #state.filtered then
      state.cursor_row = 0
      state.mode = "insert"
    end
    render()
  end, opts)

  vim.keymap.set("n", "<Up>", function()
    if state.cursor_row > 1 then
      state.cursor_row = state.cursor_row - 1
      render()
    elseif state.cursor_row == 1 then
      state.cursor_row = 0
      state.mode = "insert"
      render()
    end
  end, opts)
end

--- Open the floating window
function M.open()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_set_current_win(state.win)
    return
  end

  setup_highlights()

  -- Parse all keybindings
  state.bindings = parser.scan()
  state.filtered = vim.deepcopy(state.bindings)
  state.filter_text = ""
  state.cursor_row = 1
  state.mode = config.values.filter_on_open and "insert" or "normal"

  -- Calculate window dimensions
  local editor_width = vim.o.columns
  local editor_height = vim.o.lines
  local win_width = math.floor(editor_width * config.values.width)
  local win_height = math.floor(editor_height * config.values.height)
  local row = math.floor((editor_height - win_height) / 2)
  local col = math.floor((editor_width - win_width) / 2)

  -- Create buffer
  state.buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = state.buf })
  vim.api.nvim_set_option_value("bufhidden", "wipe", { buf = state.buf })

  -- Create floating window
  state.win = vim.api.nvim_open_win(state.buf, true, {
    relative = "editor",
    width = win_width,
    height = win_height,
    row = row,
    col = col,
    style = "minimal",
    border = config.values.border,
    title = " Remapper ",
    title_pos = "center",
  })

  -- Set up keymaps and render
  setup_keymaps()
  render()

  -- Resize handler: reposition and resize window when terminal changes
  vim.api.nvim_create_autocmd("VimResized", {
    buffer = state.buf,
    callback = function()
      if not state.win or not vim.api.nvim_win_is_valid(state.win) then return end
      local new_width = math.floor(vim.o.columns * config.values.width)
      local new_height = math.floor(vim.o.lines * config.values.height)
      local new_row = math.floor((vim.o.lines - new_height) / 2)
      local new_col = math.floor((vim.o.columns - new_width) / 2)
      vim.api.nvim_win_set_config(state.win, {
        relative = "editor",
        width = new_width,
        height = new_height,
        row = new_row,
        col = new_col,
      })
      render()
    end,
  })

  -- Clean up on buffer close
  vim.api.nvim_create_autocmd("BufWipeout", {
    buffer = state.buf,
    callback = function()
      remap.clear_undo_stack()
      state.buf = nil
      state.win = nil
    end,
  })
end

--- Close the floating window
function M.close()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, true)
  end
end

return M
