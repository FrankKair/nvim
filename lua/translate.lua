local M = {}

local function strip_ansi_codes(s)
  return s:gsub('\27%[[0-9;]*m', '')
end

local function display_text_in_floating_window(text)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(text, '\n'))
  local width = math.floor(vim.o.columns * 0.7)
  local height = math.floor(vim.o.lines * 0.5)
  local row = math.floor((vim.o.lines - height) / 2)
  local col = math.floor((vim.o.columns - width) / 2)

  vim.api.nvim_open_win(buf, true, {
    relative = 'editor',
    width = width,
    height = height,
    row = row,
    col = col,
    style = 'minimal',
    border = 'rounded'
  })
end

local function show_definition(result)
  if result.code ~= 0 then
    local stderr = vim.trim(strip_ansi_codes(result.stderr or ''))
    local message = 'Dictionary lookup failed (exit ' .. result.code .. ')'
    vim.notify(stderr == '' and message or message .. '\n' .. stderr, vim.log.levels.ERROR)
    return
  end

  local definition = strip_ansi_codes(result.stdout or '')
  if vim.trim(definition) == '' then
    vim.notify('No definition found', vim.log.levels.INFO)
  else
    display_text_in_floating_window(definition)
  end
end

function M.define_word()
  local word = vim.fn.expand('<cword>')
  if word == nil or word == '' then
    vim.notify('No word selected or under cursor', vim.log.levels.WARN)
    return
  end

  if vim.fn.executable('trans') == 0 then
    vim.notify('Dictionary lookup requires Translate Shell (trans)', vim.log.levels.WARN)
    return
  end

  vim.notify('Looking up: ' .. word, vim.log.levels.INFO)
  local ok, err = pcall(vim.system, { 'trans', '-d', word }, { text = true }, vim.schedule_wrap(show_definition))
  if not ok then
    vim.notify('Could not start trans: ' .. tostring(err), vim.log.levels.ERROR)
  end
end

function M.setup()
  vim.keymap.set(
    'n',
    '<leader>lw',
    function() require('translate').define_word() end,
    { noremap = true, silent = true, desc = '[L]ookup [w]ord' }
  )
end

return M
