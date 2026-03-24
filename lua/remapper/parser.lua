local M = {}

-- Treesitter query for vim.keymap.set() calls
-- We match the full call and capture the arguments node,
-- then extract individual args by child index to avoid
-- ambiguous wildcard matching.
local keymap_set_query_str = [[
(function_call
  name: (dot_index_expression
    table: (dot_index_expression
      table: (identifier) @_vim (#eq? @_vim "vim")
      field: (identifier) @_keymap (#eq? @_keymap "keymap"))
    field: (identifier) @_set (#eq? @_set "set"))
  arguments: (arguments) @args
) @call
]]

--- Extract the text of a treesitter node
--- @param source string the full file content
--- @param node TSNode
--- @return string|nil
local function node_text(source, node)
  return vim.treesitter.get_node_text(node, source)
end

--- Extract a Lua string literal value (strip quotes)
--- @param source string
--- @param node TSNode
--- @return string|nil
local function string_value(source, node)
  local text = node_text(source, node)
  if not text then return nil end
  -- Strip surrounding quotes (single or double)
  if text:match('^"') or text:match("^'") then
    return text:sub(2, -2)
  end
  return text
end

--- Extract desc from opts table node
--- @param source string
--- @param node TSNode
--- @return string|nil
local function extract_desc(source, node)
  if node:type() ~= "table_constructor" then return nil end
  for child in node:iter_children() do
    if child:type() == "field" then
      local name_node = child:field("name")[1]
      local value_node = child:field("value")[1]
      if name_node and value_node then
        local name = node_text(source, name_node)
        if name == "desc" then
          return string_value(source, value_node)
        end
      end
    end
  end
  return nil
end

--- Extract modes from a mode argument node (string or table of strings)
--- @param source string
--- @param node TSNode
--- @return string[]
local function extract_modes(source, node)
  if node:type() == "string" then
    return { string_value(source, node) }
  elseif node:type() == "table_constructor" then
    local modes = {}
    for child in node:iter_children() do
      if child:type() == "string" then
        -- Direct string child (uncommon but handle it)
        table.insert(modes, string_value(source, child))
      elseif child:type() == "field" then
        -- Sequence table entries like {"n","v"} produce field nodes
        -- whose value child is a string node
        local val = child:field("value")[1]
        if val and val:type() == "string" then
          table.insert(modes, string_value(source, val))
        end
      end
    end
    return modes
  end
  return {}
end

--- Extract action text from the RHS node
--- @param source string
--- @param node TSNode
--- @return string
local function extract_action(source, node)
  if node:type() == "string" then
    return string_value(source, node)
  end
  -- For function expressions or other types, return the raw text
  return node_text(source, node)
end

-- Treesitter query for vim.api.nvim_set_keymap() and vim.api.nvim_buf_set_keymap() calls
local nvim_set_keymap_query_str = [[
(function_call
  name: (dot_index_expression
    table: (dot_index_expression
      table: (identifier) @_vim (#eq? @_vim "vim")
      field: (identifier) @_api (#eq? @_api "api"))
    field: (identifier) @_func (#match? @_func "^nvim_.*set_keymap$"))
  arguments: (arguments) @args
) @call
]]

--- Parse a single file for keybindings
--- @param filepath string absolute or relative path
--- @return table[] list of binding objects
function M.parse_file(filepath)
  local f = io.open(filepath, "r")
  if not f then return {} end
  local source = f:read("*a")
  f:close()

  local bindings = {}
  local lang = "lua"
  local ok, ts_parser = pcall(vim.treesitter.get_string_parser, source, lang)
  if not ok then return {} end

  local tree = ts_parser:parse()[1]
  if not tree then return {} end
  local root = tree:root()

  -- Parse vim.keymap.set calls
  local ok_query, query = pcall(vim.treesitter.query.parse, lang, keymap_set_query_str)
  if not ok_query then return {} end

  for _, match, _ in query:iter_matches(root, source) do
    local args_node
    for id, nodes in pairs(match) do
      local name = query.captures[id]
      local node = type(nodes) == "table" and nodes[1] or nodes
      if name == "args" then args_node = node end
    end

    if args_node then
      local child_count = args_node:named_child_count()
      if child_count < 2 then goto continue end

      local mode_node = args_node:named_child(0)
      local key_node = args_node:named_child(1)
      local action_node = child_count >= 3 and args_node:named_child(2) or nil
      local opts_node = child_count >= 4 and args_node:named_child(3) or nil

      -- If the 3rd arg looks like a table_constructor and there's no 4th arg,
      -- it might be the opts (no action). But for vim.keymap.set the 3rd arg
      -- is always the rhs/action, so we keep it as-is.

      local modes = extract_modes(source, mode_node)
      local key = string_value(source, key_node)
      local action = action_node and extract_action(source, action_node) or ""
      local desc = opts_node and extract_desc(source, opts_node) or nil
      local row, _ = mode_node:range()
      local _, key_col = key_node:range()

      for _, mode in ipairs(modes) do
        table.insert(bindings, {
          key = key,
          mode = mode,
          desc = desc,
          action = action,
          file = filepath,
          line = row + 1, -- convert 0-indexed to 1-indexed
          col = key_col,
          type = "keymap.set",
        })
      end
    end

    ::continue::
  end

  -- Parse vim.api.nvim_set_keymap and vim.api.nvim_buf_set_keymap calls
  local ok_nsk_query, nsk_query = pcall(vim.treesitter.query.parse, lang, nvim_set_keymap_query_str)
  if not ok_nsk_query then return bindings end

  for _, match, _ in nsk_query:iter_matches(root, source) do
    local args_node
    local func_name
    for id, nodes in pairs(match) do
      local name = nsk_query.captures[id]
      local node = type(nodes) == "table" and nodes[1] or nodes
      if name == "args" then args_node = node end
      if name == "_func" then func_name = node_text(source, node) end
    end

    if args_node and func_name then
      local child_count = args_node:named_child_count()
      local is_buf = func_name == "nvim_buf_set_keymap"
      -- nvim_buf_set_keymap(bufnr, mode, key, action, opts) -> offset=1
      -- nvim_set_keymap(mode, key, action, opts) -> offset=0
      local offset = is_buf and 1 or 0
      local min_args = 3 + offset -- need at least mode, key, action
      if child_count < min_args then goto continue_nsk end

      local mode_node = args_node:named_child(0 + offset)
      local key_node = args_node:named_child(1 + offset)
      local action_node = args_node:named_child(2 + offset)
      local opts_node = child_count >= (4 + offset) and args_node:named_child(3 + offset) or nil

      local mode = string_value(source, mode_node)
      local key = string_value(source, key_node)
      local action = extract_action(source, action_node)
      local desc = opts_node and extract_desc(source, opts_node) or nil
      local row, _ = mode_node:range()
      local _, key_col = key_node:range()

      table.insert(bindings, {
        key = key,
        mode = mode,
        desc = desc,
        action = action,
        file = filepath,
        line = row + 1,
        col = key_col,
        type = func_name,
      })
    end

    ::continue_nsk::
  end

  return bindings
end

--- Scan a directory recursively for .lua files and parse all of them
--- @param config_dir string|nil defaults to vim.fn.stdpath("config")
--- @return table[] list of all binding objects
function M.scan(config_dir)
  config_dir = config_dir or vim.fn.stdpath("config")
  local lua_files = vim.fn.glob(config_dir .. "/**/*.lua", false, true)
  -- Also include init.lua at the root
  local init_lua = config_dir .. "/init.lua"
  if vim.fn.filereadable(init_lua) == 1 and not vim.tbl_contains(lua_files, init_lua) then
    table.insert(lua_files, 1, init_lua)
  end

  local all_bindings = {}
  for _, fp in ipairs(lua_files) do
    local file_bindings = M.parse_file(fp)
    vim.list_extend(all_bindings, file_bindings)
  end
  return all_bindings
end

return M
