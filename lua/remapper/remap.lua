local M = {}

local undo_stack = {}

function M.apply(binding, new_key)
  local f = io.open(binding.file, "r")
  if not f then return false end
  local lines = {}
  for line in f:lines() do
    table.insert(lines, line)
  end
  f:close()

  local target_line = binding.line
  if target_line < 1 or target_line > #lines then return false end

  local original_line = lines[target_line]
  local old_key = binding.key

  local escaped_old = old_key:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
  local new_line, count = original_line:gsub('"' .. escaped_old .. '"', '"' .. new_key .. '"')
  if count == 0 then
    new_line, count = original_line:gsub("'" .. escaped_old .. "'", "'" .. new_key .. "'")
  end
  if count == 0 then return false end

  table.insert(undo_stack, {
    file = binding.file,
    line = target_line,
    original_line_text = original_line,
    mode = binding.mode,
    old_key = old_key,
    new_key = new_key,
    action = binding.action,
  })

  lines[target_line] = new_line

  f = io.open(binding.file, "w")
  if not f then return false end
  f:write(table.concat(lines, "\n") .. "\n")
  f:close()

  -- Apply the remap live so it takes effect immediately
  pcall(vim.keymap.del, binding.mode, old_key)
  pcall(vim.keymap.set, binding.mode, new_key, binding.action or "", { desc = binding.desc })

  return true
end

function M.undo()
  if #undo_stack == 0 then return false end

  local entry = table.remove(undo_stack)

  local f = io.open(entry.file, "r")
  if not f then return false end
  local lines = {}
  for line in f:lines() do
    table.insert(lines, line)
  end
  f:close()

  lines[entry.line] = entry.original_line_text

  f = io.open(entry.file, "w")
  if not f then return false end
  f:write(table.concat(lines, "\n") .. "\n")
  f:close()

  -- Revert the live keymap
  if entry.mode and entry.new_key then
    pcall(vim.keymap.del, entry.mode, entry.new_key)
    if entry.old_key and entry.action then
      pcall(vim.keymap.set, entry.mode, entry.old_key, entry.action, {})
    end
  end

  return true
end

function M.find_conflict(bindings, mode, key)
  for _, b in ipairs(bindings) do
    if b.mode == mode and b.key == key then
      return b
    end
  end
  return nil
end

function M.clear_undo_stack()
  undo_stack = {}
end

function M.undo_depth()
  return #undo_stack
end

return M
