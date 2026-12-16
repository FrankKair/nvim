local M = {}
local api = vim.api

local function make_entries(path)
  local lines = vim.fn.readfile(path)
  local entries, by_name = {}, {}

  local function add(name, lnum, phony)
    if not name:match('^[%w_./+@%-]+$') or name:match('^%.[A-Z_]+$') then
      return
    end

    local entry = by_name[name]
    if not entry then
      entry = {
        value = name,
        display = name,
        ordinal = name,
        path = path,
        lnum = lnum,
        phony = phony,
      }
      entries[#entries + 1] = entry
      by_name[name] = entry
    elseif entry.phony and not phony then
      entry.lnum, entry.phony = lnum, false
    end
  end

  local index, define_depth = 1, 0

  while index <= #lines do
    local lnum, line = index, lines[index]
    index = index + 1

    while line:sub(-1) == '\\' and index <= #lines do
      line = line:sub(1, -2) .. ' ' .. lines[index]
      index = index + 1
    end

    if line:sub(1, 1) ~= '\t' then
      local rule = line:match('^([^#]*)')

      if rule:match('^%s*define%s') then
        define_depth = define_depth + 1
      elseif define_depth > 0 and vim.trim(rule) == 'endef' then
        define_depth = define_depth - 1
      elseif define_depth == 0 and not rule:match('^%s*[^%s:=]+%s*[:+?!]*=') then
        local names, rest = rule:match('^([^:]+):+%s*(.*)$')
        if names then
          local phony = vim.trim(names) == '.PHONY'
          for name in (phony and rest or names):gmatch('%S+') do
            add(name, lnum, phony)
          end
        end
      end
    end
  end

  return entries
end

local function find_terminal()
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    local buf = api.nvim_win_get_buf(win)
    local job = vim.b[buf].make_target_job
    if job then
      return win, buf, job
    end
  end
end

local function run_target(path, name)
  local win, previous_buf, previous_job = find_terminal()

  if previous_job and vim.fn.jobwait({ previous_job }, 0)[1] == -1 then
    vim.notify('Make is still running in the output split', vim.log.levels.WARN)
    return
  end

  local buf = api.nvim_create_buf(true, false)
  local exited = false

  local function clean_hidden_output()
    vim.schedule(function()
      if exited and api.nvim_buf_is_valid(buf) and #vim.fn.win_findbuf(buf) == 0 then
        api.nvim_buf_delete(buf, { force = true })
      end
    end)
  end

  local ok, job = pcall(function()
    if win then
      api.nvim_win_set_buf(win, buf)
    else
      win = api.nvim_open_win(buf, false, { split = 'right' })
    end

    return api.nvim_win_call(win, function()
      return vim.fn.jobstart({ 'make', '-f', vim.fs.basename(path), '--', name }, {
        cwd = vim.fs.dirname(path),
        term = true,
        on_exit = function()
          exited = true
          clean_hidden_output()
        end,
      })
    end)
  end)

  if not ok or job <= 0 then
    if previous_buf then
      api.nvim_win_set_buf(win, previous_buf)
    elseif win then
      api.nvim_win_close(win, true)
    end
    api.nvim_buf_delete(buf, { force = true })
    vim.notify('Could not start make ' .. name, vim.log.levels.ERROR)
    return
  end

  vim.b[buf].make_target_job = job
  vim.bo[buf].bufhidden = 'hide'
  vim.keymap.set('n', '<leader>w', '<Cmd>close<CR>', { buffer = buf, desc = 'Close Make split' })
  api.nvim_create_autocmd('BufHidden', { buffer = buf, callback = clean_hidden_output })
end

local function pick()
  local name = api.nvim_buf_get_name(0)
  local directory = vim.bo.buftype == '' and name ~= '' and vim.fs.dirname(name) or vim.fn.getcwd()
  local path = vim.fs.find({ 'GNUmakefile', 'makefile', 'Makefile' }, {
    path = directory,
    upward = true,
    type = 'file',
  })[1]

  if not path then
    vim.notify('No Makefile found', vim.log.levels.WARN)
    return
  end

  local ok, entries = pcall(make_entries, path)
  if not ok then
    vim.notify('Could not read ' .. path, vim.log.levels.ERROR)
    return
  end

  if #entries == 0 then
    vim.notify('No explicit targets found in ' .. path, vim.log.levels.WARN)
    return
  end

  local actions = require('telescope.actions')
  local action_state = require('telescope.actions.state')
  local config = require('telescope.config').values

  require('telescope.pickers').new({}, {
    prompt_title = 'Make targets · ' .. vim.fs.basename(path),
    finder = require('telescope.finders').new_table {
      results = entries,
      entry_maker = function(entry) return entry end,
    },
    sorter = config.generic_sorter({}),
    previewer = config.grep_previewer({}),
    attach_mappings = function(prompt_bufnr)
      actions.select_default:replace(function()
        local entry = action_state.get_selected_entry()
        if entry then
          actions.close(prompt_bufnr)
          run_target(path, entry.value)
        end
      end)
      return true
    end,
  }):find()
end

function M.setup()
  vim.keymap.set('n', '<leader>m', pick, { desc = 'Run Make target' })
end

return M
