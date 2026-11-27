local M = {}

--- Open a note with the given name (relative to the notes root).
--- @param name string
--- @return string|nil
function M.open(name)
  local notesdir = require('notes.paths').getdir()
  if not notesdir then
    return nil
  end
  local cfg = require('notes.config').get()
  local filepath = vim.fs.joinpath(notesdir, name .. cfg.file_extension)
  return M.open_absolute(filepath)
end

function M.open_absolute(filepath)
  local parent = vim.fs.dirname(filepath)
  if vim.fn.isdirectory(parent) == 0 then
    if vim.fn.mkdir(parent, 'p') == 0 then
      vim.notify('Failed to create parent directory: ' .. parent, vim.log.levels.ERROR)
      return nil
    end
  end

  -- Reuse an existing buffer for this note: `:edit` on an already-open, modified
  -- buffer would fail with E37 (it means "reload from disk").
  local existing
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(b) == filepath then
      existing = b
      break
    end
  end
  if existing then
    if existing ~= vim.api.nvim_get_current_buf() then
      vim.api.nvim_win_set_buf(0, existing)
    end
    vim.bo[existing].buflisted = true
  else
    vim.cmd('edit ' .. vim.fn.fnameescape(filepath))
  end
  if vim.fn.filereadable(filepath) == 1 then
    return filepath
  end

  local bufnr = vim.api.nvim_get_current_buf()
  -- An unsaved new note may already be open in this buffer; don't overwrite it.
  local lines_now = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  if #lines_now > 1 or lines_now[1] ~= '' then
    return filepath
  end

  local name = vim.fs.basename(filepath)
  name = name:gsub('%..*$', '')

  local template_path = vim.fs.joinpath(parent, '_template.md')
  local lines
  if vim.fn.filereadable(template_path) == 1 then
    local date = name:match '%d%d%d%d%-%d%d%-%d%d' or vim.fn.strftime '%Y-%m-%d'
    local time = vim.fn.strftime '%H:%M'
    lines = vim.tbl_map(function(line)
      return (line:gsub('{{date}}', date):gsub('{{time}}', time):gsub('{{name}}', name))
    end, vim.fn.readfile(template_path))
  else
    lines = { '# ' .. name, '' }
  end

  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.api.nvim_set_option_value('modified', false, { buf = bufnr })
  vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(bufnr), 0 })
  vim.notify('New note: ' .. filepath, vim.log.levels.INFO)
  return filepath
end

--- Open the note for today in the active notes path.
--- @param subdir? string override subdir (relative to root, for backward compat)
function M.daily_open_today(subdir)
  local cfg = require('notes.config').get()
  local date = vim.fn.strftime '%Y-%m-%d'
  local basedir
  if subdir and subdir ~= '' then
    basedir = vim.fs.joinpath(require('notes.paths').getdir(), subdir)
  else
    basedir = require('notes.paths').get_active_path()
  end
  M.open_absolute(vim.fs.joinpath(basedir, date .. cfg.file_extension))
end

function M.daily_open_adjacent(forward)
  local bufnr = vim.api.nvim_get_current_buf()
  local bufname = vim.api.nvim_buf_get_name(bufnr)
  local dirname = vim.fs.dirname(bufname)
  local basename = vim.fs.basename(bufname)
  local _, _, prefix, datebit, suffix = string.find(basename, '^(.*)(%d%d%d%d%-%d%d%-%d%d)(.*)$')
  if not datebit or vim.fn.strptime('%Y-%m-%d', datebit) == 0 then
    vim.notify('Current buffer is not a date-named note', vim.log.levels.ERROR)
    return
  end

  -- Find the nearest existing note in the same directory with the same
  -- prefix/suffix. ISO dates sort lexically, so string comparison is enough.
  local nearest
  for name, type in vim.fs.dir(dirname) do
    if type == 'file' and name:sub(1, #prefix) == prefix then
      local d = name:sub(#prefix + 1, #prefix + 10)
      if
        name:sub(#prefix + 11) == suffix
        and d:match '^%d%d%d%d%-%d%d%-%d%d$'
        and (forward and d > datebit or not forward and d < datebit)
        and (not nearest or (forward and d < nearest or not forward and d > nearest))
      then
        nearest = d
      end
    end
  end

  if not nearest then
    if not forward then
      vim.notify('No earlier note', vim.log.levels.INFO)
      return
    end
    -- Nothing later exists: create the next day's note, e.g. to plan tomorrow.
    local date = vim.fn.strptime('%Y-%m-%d', datebit) + 24 * 60 * 60
    nearest = vim.fn.strftime('%Y-%m-%d', date)
  end

  M.open_absolute(vim.fs.joinpath(dirname, prefix .. nearest .. suffix))
end

--- Open the previous existing date-named note in the same directory
function M.daily_open_yesterday()
  M.daily_open_adjacent(false)
end

--- Open the next existing date-named note, or create the next day's note if there is none
function M.daily_open_tomorrow()
  M.daily_open_adjacent(true)
end

--- Open the note for a specific date in the active notes path.
--- @param date_str string date in YYYY-MM-DD format
function M.open_date(date_str)
  if not date_str or date_str == '' then
    vim.notify('NotesDate requires a date (YYYY-MM-DD)', vim.log.levels.ERROR)
    return
  end
  if not date_str:match '^%d%d%d%d%-%d%d%-%d%d$' then
    vim.notify('Invalid date format, expected YYYY-MM-DD: ' .. date_str, vim.log.levels.ERROR)
    return
  end
  local cfg = require('notes.config').get()
  local active = require('notes.paths').get_active_path()
  M.open_absolute(vim.fs.joinpath(active, date_str .. cfg.file_extension))
end

--- Append a captured note to today's file in the active notes path, without opening it.
--- @param text string
function M.capture(text)
  local cfg = require('notes.config').get()
  local active = require('notes.paths').get_active_path()
  local date = vim.fn.strftime '%Y-%m-%d'
  local time = vim.fn.strftime '%H:%M'
  local filepath = vim.fs.joinpath(active, date .. cfg.file_extension)

  local parent = vim.fs.dirname(filepath)
  if vim.fn.isdirectory(parent) == 0 then
    vim.fn.mkdir(parent, 'p')
  end

  local is_new = vim.fn.filereadable(filepath) == 0
  local lines = vim.split(text, '\n', { plain = true })
  local entry
  if #lines <= 1 then
    entry = '- ' .. time .. ' ' .. text
  else
    local indented = vim.tbl_map(function(l)
      return '  ' .. l
    end, lines)
    entry = '- ' .. time .. '\n' .. table.concat(indented, '\n')
  end

  local file = io.open(filepath, 'a')
  if not file then
    vim.notify('Failed to open ' .. filepath, vim.log.levels.ERROR)
    return
  end
  if is_new then
    file:write('# ' .. date .. '\n\n' .. entry .. '\n')
  else
    file:write('\n' .. entry .. '\n')
  end
  file:close()

  -- Reload buffer if the file is already open
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(buf) == filepath then
      vim.api.nvim_buf_call(buf, function()
        vim.cmd 'checktime'
      end)
      break
    end
  end

  vim.notify('Captured to ' .. vim.fs.basename(filepath), vim.log.levels.INFO)

  if cfg.auto_sync then
    require('notes.git').sync_notes()
  end
end

--- List folders under the notes root (relative paths), configured paths first, '.' (root) last.
--- @return string[]
function M.folders()
  local root = require('notes.paths').getdir()
  if not root then
    return {}
  end
  local result, seen = {}, {}
  for _, e in ipairs(require('notes.paths').entries()) do
    table.insert(result, e.name)
    seen[e.name] = true
  end
  local others = {}
  for name, type in
    vim.fs.dir(root, {
      depth = 5,
      skip = function(dir)
        return not vim.fs.basename(dir):match '^%.'
      end,
    })
  do
    if type == 'directory' and not vim.fs.basename(name):match '^%.' and not seen[name] then
      table.insert(others, name)
    end
  end
  table.sort(others)
  vim.list_extend(result, others)
  table.insert(result, '.')
  return result
end

--- Move the current note into another folder under the notes root.
--- Without a target, prompts with vim.ui.select.
--- @param target? string folder relative to the notes root ('.' for the root)
function M.move(target)
  local paths = require 'notes.paths'
  local root = paths.getdir()
  local buf = vim.api.nvim_get_current_buf()
  local src = vim.api.nvim_buf_get_name(buf)
  if not root or src == '' or vim.fn.isdirectory(src) == 1 or not paths.is_notes_buffer(buf) then
    vim.notify('Current buffer is not a note', vim.log.levels.ERROR)
    return
  end

  if not target or target == '' then
    vim.ui.select(M.folders(), { prompt = 'Move ' .. vim.fs.basename(src) .. ' to:' }, function(choice)
      if choice then
        M.move(choice)
      end
    end)
    return
  end

  target = target:gsub('^/+', ''):gsub('/+$', '')
  if target == '' then
    target = '.'
  end
  if vim.tbl_contains(vim.split(target, '/', { plain = true }), '..') then
    vim.notify('Folder must be inside the notes directory: ' .. target, vim.log.levels.ERROR)
    return
  end

  local destdir = target == '.' and root or vim.fs.joinpath(root, target)
  local dest = vim.fs.joinpath(destdir, vim.fs.basename(src))
  if dest == src then
    vim.notify('Note is already in ' .. target, vim.log.levels.INFO)
    return
  end
  if vim.uv.fs_stat(dest) then
    vim.notify('Already exists: ' .. dest, vim.log.levels.ERROR)
    return
  end
  if vim.fn.isdirectory(destdir) == 0 and vim.fn.mkdir(destdir, 'p') == 0 then
    vim.notify('Failed to create ' .. destdir, vim.log.levels.ERROR)
    return
  end

  if vim.uv.fs_stat(src) then
    local ok, err = vim.uv.fs_rename(src, dest)
    if not ok then
      vim.notify('Move failed: ' .. err, vim.log.levels.ERROR)
      return
    end
  end

  -- Rename the buffer in place (keeps cursor, undo and windows), then write it at
  -- the new path so unsaved changes land there and auto_sync picks up the move.
  vim.api.nvim_buf_set_name(buf, dest)
  vim.api.nvim_buf_call(buf, function()
    vim.cmd 'silent write!'
  end)
  -- Renaming leaves an unlisted buffer behind for the old name; drop it.
  local old = vim.fn.bufnr(src)
  if old ~= -1 and old ~= buf then
    vim.api.nvim_buf_delete(old, { force = true })
  end

  vim.notify('Moved to ' .. dest:sub(#root + 2), vim.log.levels.INFO)
end

--- Open the notes directory in a file explorer or telescope.
function M.open_notes_dir()
  local notesdir = require('notes.paths').get_active_path()
  if not notesdir then
    return
  end

  local ok, telescope = pcall(require, 'telescope.builtin')
  if ok then
    telescope.find_files {
      prompt_title = 'Notes',
      cwd = notesdir,
    }
    return
  end

  vim.cmd('edit ' .. vim.fn.fnameescape(notesdir))
end

function M.grep_notes()
  local notesdir = require('notes.paths').get_active_path()
  if not notesdir then
    return
  end
  local ok, telescope = pcall(require, 'telescope.builtin')
  if ok then
    telescope.live_grep {
      prompt_title = 'Grep Notes',
      cwd = notesdir,
    }
    return
  end
  vim.notify('Telescope not found', vim.log.levels.ERROR)
end

return M
