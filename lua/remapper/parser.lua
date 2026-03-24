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

--- Check if a string looks like a key sequence (starts with < or is 1-2 chars)
--- @param s string
--- @return boolean
local function is_key_sequence(s)
  if not s or s == "" then return false end
  if s:sub(1, 1) == "<" then return true end
  if #s <= 2 then return true end
  return false
end

--- Check if a node is nested under a "keys" field by walking the parent chain
--- @param node TSNode
--- @param source string
--- @return boolean
local function is_under_keys_field(node, source)
  local cur = node:parent()
  while cur do
    if cur:type() == "field" then
      local name_nodes = cur:field("name")
      if #name_nodes > 0 then
        local name = node_text(source, name_nodes[1])
        if name == "keys" then return true end
      end
    end
    cur = cur:parent()
  end
  return false
end

--- Extract named field value from a table_constructor by field name
--- @param source string
--- @param tc_node TSNode table_constructor node
--- @param field_name string the key name to look for
--- @return TSNode|nil the value node
local function get_named_field(source, tc_node, field_name)
  for child in tc_node:iter_children() do
    if child:type() == "field" then
      local name_nodes = child:field("name")
      if #name_nodes > 0 then
        local name = node_text(source, name_nodes[1])
        if name == field_name then
          return child:field("value")[1]
        end
      end
    end
  end
  return nil
end

--- Check if a table_constructor has a named field with the given name
--- @param source string
--- @param tc_node TSNode table_constructor node
--- @param field_name string
--- @return boolean
local function has_named_field(source, tc_node, field_name)
  return get_named_field(source, tc_node, field_name) ~= nil
end

--- Get all positional (unnamed) field values from a table_constructor
--- @param source string
--- @param tc_node TSNode
--- @return TSNode[] list of value nodes
local function get_positional_fields(source, tc_node)
  local result = {}
  for child in tc_node:iter_children() do
    if child:type() == "field" then
      local name_nodes = child:field("name")
      if #name_nodes == 0 then
        -- Positional field: extract value
        local val = child:field("value")[1]
        if val then
          table.insert(result, val)
        end
      end
    end
  end
  return result
end

--- Parse which-key and lazy.nvim key table bindings from the AST
--- @param source string the full file content
--- @param root TSNode root of the syntax tree
--- @param filepath string the file path
--- @return table[] list of binding objects
local function parse_key_tables(source, root, filepath)
  local bindings = {}

  -- Recursively collect all table_constructor nodes
  local function collect_tables(node, tables)
    if node:type() == "table_constructor" then
      table.insert(tables, node)
    end
    for child in node:iter_children() do
      collect_tables(child, tables)
    end
  end

  local all_tables = {}
  collect_tables(root, all_tables)

  for _, tc in ipairs(all_tables) do
    -- Get positional fields
    local positional = get_positional_fields(source, tc)
    if #positional == 0 then goto continue_kt end

    -- First positional must be a string that looks like a key sequence
    local first = positional[1]
    if first:type() ~= "string" then goto continue_kt end
    local key = string_value(source, first)
    if not is_key_sequence(key) then goto continue_kt end

    -- Must have a desc field to confirm it's a keybinding
    local desc_node = get_named_field(source, tc, "desc")
    if not desc_node then goto continue_kt end
    local desc = string_value(source, desc_node)

    -- Skip group-only entries (has "group" field but no action/second positional)
    if has_named_field(source, tc, "group") then goto continue_kt end

    -- Determine action: second positional field (string or function), if present
    local action = ""
    if #positional >= 2 then
      action = extract_action(source, positional[2])
    end

    -- Determine type based on whether we're under a "keys" field
    local binding_type = is_under_keys_field(tc, source) and "lazy-keys" or "which-key"

    -- Extract mode(s)
    local mode_node = get_named_field(source, tc, "mode")
    local modes
    if mode_node then
      modes = extract_modes(source, mode_node)
    else
      modes = { "n" }
    end

    local row, _ = first:range()
    local _, key_col = first:range()

    for _, mode in ipairs(modes) do
      table.insert(bindings, {
        key = key,
        mode = mode,
        desc = desc,
        action = action,
        file = filepath,
        line = row + 1,
        col = key_col,
        type = binding_type,
      })
    end

    ::continue_kt::
  end

  return bindings
end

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

  -- Parse which-key and lazy.nvim key table bindings
  local kt_bindings = parse_key_tables(source, root, filepath)
  vim.list_extend(bindings, kt_bindings)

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
