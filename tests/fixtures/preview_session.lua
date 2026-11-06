return function(opts)
  local F = {}
  F.root = vim.fn.tempname()
  vim.fn.mkdir(F.root .. '/dir/nested', 'p')
  for _, name in ipairs({ 'A.txt', 'B.txt', 'C.txt', 'D.txt', 'E.txt', 'image.png' }) do
    vim.fn.writefile({ name, 'second', 'third' }, F.root .. '/' .. name)
  end
  vim.cmd.edit(vim.fn.fnameescape(F.root .. '/B.txt'))
  F.main, F.base = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
  vim.api.nvim_win_set_cursor(F.main, { 2, 0 })
  F.view = vim.fn.winsaveview()
  F.explorer = require('vv-explorer')
  F.explorer.setup(vim.tbl_deep_extend('force', {
    cwd = F.root, group_empty_dirs = false, preview_debounce_ms = 0, watch = false, follow_file = false,
    git = false, diagnostics = false, trash = false, global_mappings = false,
  }, opts or {}))
  F.explorer.open()
  F.tree = vim.api.nvim_get_current_win()
  F.tree_buf = vim.api.nvim_get_current_buf()
  function F.shown() return vim.api.nvim_win_get_buf(F.main) end
  function F.name() return vim.fn.fnamemodify(vim.api.nvim_buf_get_name(F.shown()), ':t') end
  function F.position(name)
    for row = 1, vim.api.nvim_buf_line_count(F.tree_buf) do
      vim.api.nvim_win_set_cursor(F.tree, { row, 0 })
      if F.explorer.get_node_path() == F.root .. '/' .. name then return row end
    end
    error('树中未找到夹具节点：' .. name)
  end
  function F.move(name)
    vim.api.nvim_set_current_win(F.tree)
    F.position(name)
    -- 同步触发真实 CursorMoved 注册链，计时断言不依赖 RPC / redraw 速度。
    vim.api.nvim_exec_autocmds('CursorMoved', { buffer = F.tree_buf })
  end
  function F.key(lhs)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(lhs, true, false, true), 'xt', false)
  end
  return F
end
