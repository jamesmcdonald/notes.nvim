local M = {}

function M.apply()
  local cfg = require('notes.config').get()

  -- Per-path keys are explicit opt-in, so they are mapped even when map_keys is false.
  for _, entry in ipairs(require('notes.paths').entries()) do
    if entry.key then
      vim.keymap.set('n', entry.key, function()
        require('notes.note').daily_open_today(entry.name)
      end, {
        desc = "Open or create today's " .. entry.name .. ' note',
        noremap = true,
        silent = true,
      })
    end
  end

  if not cfg.map_keys then
    return
  end

  local keymaps = cfg.keymaps
  if keymaps.open_today then
    vim.keymap.set('n', keymaps.open_today, require('notes.note').daily_open_today, {
      desc = 'Open or create a note for today',
      noremap = true,
      silent = true,
    })
  end
  if keymaps.open_yesterday then
    vim.keymap.set('n', keymaps.open_yesterday, require('notes.note').daily_open_yesterday, {
      desc = 'Open previous dated note',
      noremap = true,
      silent = true,
    })
  end
  if keymaps.open_tomorrow then
    vim.keymap.set('n', keymaps.open_tomorrow, require('notes.note').daily_open_tomorrow, {
      desc = 'Open next dated note',
      noremap = true,
      silent = true,
    })
  end
  if keymaps.open_notes then
    vim.keymap.set('n', keymaps.open_notes, require('notes.note').open_notes_dir, {
      desc = 'Open the notes directory',
      noremap = true,
      silent = true,
    })
  end
  if keymaps.grep_notes then
    vim.keymap.set('n', keymaps.grep_notes, require('notes.note').grep_notes, {
      desc = 'Grep notes with Telescope',
      noremap = true,
      silent = true,
    })
  end
  if keymaps.sync_notes then
    vim.keymap.set('n', keymaps.sync_notes, require('notes.git').sync_notes, {
      desc = 'Sync notes with git',
      noremap = true,
      silent = true,
    })
  end
  if keymaps.move_note then
    vim.keymap.set('n', keymaps.move_note, function()
      require('notes.note').move()
    end, {
      desc = 'Move the current note to another folder',
      noremap = true,
      silent = true,
    })
  end
  if keymaps.capture then
    vim.keymap.set('n', keymaps.capture, function()
      vim.ui.input({ prompt = 'Capture: ' }, function(input)
        if input and input ~= '' then
          require('notes.note').capture(input)
        end
      end)
    end, {
      desc = "Capture text to today's note",
      noremap = true,
      silent = true,
    })
    vim.keymap.set('v', keymaps.capture, ":'<,'>NotesCapture<CR>", {
      desc = "Capture selected text to today's note",
      noremap = true,
      silent = true,
    })
  end
end

return M
