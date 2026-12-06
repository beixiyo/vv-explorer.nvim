-- 文件系统 mutation：创建、删除与 LSP 感知的重命名

local Tree = require('vv-explorer.tree')
local Render = require('vv-explorer.render')
local Preview = require('vv-explorer.preview')
local Fs = require('vv-utils.fs')
local Paths = require('vv-explorer.transfer.paths')
local Trash = require('vv-explorer.trash')
local Lsp = require('vv-explorer.lsp')
local Loading = require('vv-utils.loading')
local Text = require('vv-explorer.text')
local DialogLifecycle = require('vv-explorer.dialog_lifecycle')
local PermanentDelete = require('vv-explorer.permanent_delete')

local M = {}

local uv = vim.uv or vim.loop

local function stat_snapshot(path)
  local ok, stat = pcall(uv.fs_lstat, path)
  if not ok or not stat then return nil end

  local mtime = stat.mtime or {}
  return {
    dev = stat.dev,
    ino = stat.ino,
    type = stat.type,
    mode = stat.mode,
    size = stat.size,
    mtime_sec = mtime.sec,
    mtime_nsec = mtime.nsec,
  }
end

local function same_stat(first, second)
  if not first or not second then return first == second end

  return first.dev == second.dev
    and first.ino == second.ino
    and first.type == second.type
    and first.mode == second.mode
    and first.size == second.size
    and first.mtime_sec == second.mtime_sec
    and first.mtime_nsec == second.mtime_nsec
end

local function path_snapshot(path)
  local absolute = vim.fs.normalize(vim.fn.fnamemodify(path, ':p'))
  return {
    path = absolute,
    stat = stat_snapshot(absolute),
  }
end

local function target_is_unchanged(snapshot)
  return snapshot.stat ~= nil and same_stat(snapshot.stat, stat_snapshot(snapshot.path))
end

---@param Actions table
---@param H table
---@param context table
function M.attach(Actions, H, context)
  ---@param state table
  ---@param cursor_node table?
  ---@return string[]
  local function targets(state, cursor_node)
    local selected = H.selected_paths(state)
    if #selected > 0 then return selected end
    if cursor_node and cursor_node ~= state.root then return { cursor_node.path } end
    return {}
  end

  ---@param state table
  ---@param keys string[]
  ---@param preview_keys? string[]
  local function cleanup_deleted_bufs(state, keys, preview_keys)
    local deleted_paths = {}
    local preview_paths = {}

    for _, path in ipairs(keys) do
      deleted_paths[path] = true
      preview_paths[path] = true
    end
    for _, path in ipairs(preview_keys or {}) do
      preview_paths[path] = true
    end

    Preview.clear_if_deleted(state, preview_paths)
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_valid(buf) then
        local raw = vim.api.nvim_buf_get_name(buf)
        if raw == '' then goto continue end

        local name = vim.fs.normalize(raw):gsub('/+$', '')
        local deleted = deleted_paths[name]
        if not deleted then
          for path in pairs(deleted_paths) do
            if name:sub(1, #path + 1) == path .. '/' then
              deleted = true
              break
            end
          end
        end

        if deleted then
          for _, win in ipairs(vim.fn.win_findbuf(buf)) do
            if win ~= state.win and vim.api.nvim_win_is_valid(win) then
              vim.api.nvim_win_call(win, function() vim.cmd('enew') end)
            end
          end
          pcall(vim.api.nvim_buf_delete, buf, { force = true })
        end

        ::continue::
      end
    end
  end

  function Actions.create(state)
    H.ensure_state_fields(state)
    local node = H.node_under_cursor(state)
    local base = context.dir_context(state, node)
    local default = ''

    local row = H.row_under_cursor(state)
    if node and node.is_dir and row and row.group_chain and #row.group_chain > 1 then
      local chain = row.group_chain
      local parent = node.path
      for _ = 1, #chain do parent = vim.fs.dirname(parent) end
      base = parent

      local selection = state._chain_sel
      local line = vim.api.nvim_win_get_cursor(state.win)[1]
      local index = selection and selection.lnum == line and selection.idx or #chain
      local segments = {}
      for i = 1, index do segments[i] = chain[i] end
      default = table.concat(segments, '/') .. '/'
    end

    local relative = vim.fn.fnamemodify(base, ':.')
    if relative == '' then relative = '.' end

    vim.ui.input({
      prompt = 'New (' .. relative .. '/): ',
      default = default,
      completion = 'file',
    }, function(name)
      if not name or name == '' then return end

      local is_dir = name:sub(-1) == '/'
      local target = vim.fs.normalize(base .. '/' .. name:gsub('/$', ''))
      local ok, err = pcall(function()
        if is_dir then
          Fs.mkdir_p(target)
        else
          Fs.create_file(target)
        end
      end)
      if not ok then
        vim.notify('vv-explorer: ' .. tostring(err), vim.log.levels.ERROR)
        return
      end

      context.after_fs_change(state)
      Tree.expand_to(state.root, target)
      Render.render(state)
      H.focus_path(state, target)
      if not is_dir then Actions.open(state) end
      vim.notify('Created: ' .. vim.fn.fnamemodify(target, ':.'))
    end)
  end

  ---@param state table
  ---@param force boolean
  local function request_delete(state, force)
    H.ensure_state_fields(state)
    DialogLifecycle.cancel(state)
    local paths = targets(state, context.target_node(state))
    if #paths == 0 then return end

    local use_trash = not force and Trash.enabled()
    local verb = use_trash and 'Trash' or 'Delete'
    local snapshots = {}
    for _, path in ipairs(paths) do
      local snapshot = path_snapshot(path)
      if not snapshot.stat then
        vim.notify('vv-explorer: delete cancelled: target is no longer available: ' .. path, vim.log.levels.WARN)
        return
      end
      snapshots[#snapshots + 1] = snapshot
    end
    local delete_paths = vim.tbl_map(function(snapshot) return snapshot.path end, snapshots)

    -- 同一路径（或其祖先 / 后代）仍在异步删除中，再次删除只会与在途任务互相踩踏
    local function reject_busy()
      local busy = PermanentDelete.overlapping(state, delete_paths)
      if busy then
        vim.notify('vv-explorer: delete already in progress: ' .. vim.fn.fnamemodify(busy, ':.'), vim.log.levels.WARN)
      end
      return busy ~= nil
    end
    if reject_busy() then return end

    local function perform_delete()
      for _, snapshot in ipairs(snapshots) do
        if not target_is_unchanged(snapshot) then
          vim.notify('vv-explorer: delete cancelled: target changed while confirmation was open', vim.log.levels.WARN)
          return
        end
      end
      if reject_busy() then return end

      local resolved = {}
      local lexical = {}
      for _, snapshot in ipairs(snapshots) do
        resolved[snapshot.path] = Fs.realpath(snapshot.path):gsub('/+$', '')
        -- 软链接被删后，预览属性页记录的原始路径在 Fs.realpath 下只会解析到父目录 + 链接名，
        -- 与删前解析出的目标路径不同；同时记录链接自身的父解析路径，确保属性页能被撤下
        lexical[snapshot.path] = Paths.operation_path(snapshot.path):gsub('/+$', '')
      end

      ---@param deleted string[]
      ---@param failed string[]
      local function settle(deleted, failed)
        if #failed > 0 then
          vim.notify('vv-explorer: ' .. verb:lower() .. ' errors:\n' .. table.concat(failed, '\n'), vim.log.levels.ERROR)
        else
          local past = use_trash and 'Trashed' or 'Deleted'
          vim.notify(('%s %s'):format(past, Text.items(#deleted)))
        end

        if #deleted > 0 then
          local keys = {}
          local preview_keys = {}

          for _, path in ipairs(deleted) do
            keys[#keys + 1] = resolved[path]
            preview_keys[#preview_keys + 1] = lexical[path]
          end
          cleanup_deleted_bufs(state, keys, preview_keys)
        end
        context.after_fs_change(state)
      end

      if use_trash then
        local result = Trash.trash(delete_paths)
        settle(result.trashed, result.failed)
        return
      end

      -- 永久删除分片异步执行，不冻结 UI；首个失败即停止，帧持续到 settle 的刷新把项移除
      PermanentDelete.start(state, {
        paths = delete_paths,
        on_done = function(result)
          settle(result.deleted, result.err and { result.err } or {})
        end,
        on_cancel = function(result)
          vim.notify(
            ('vv-explorer: delete interrupted: explorer closed after deleting %s, the rest may be partially deleted')
              :format(Text.items(#result.deleted)),
            vim.log.levels.WARN
          )
        end,
      })
    end

    local value = #paths == 1 and vim.fn.fnamemodify(paths[1], ':.') or Text.items(#paths)
    DialogLifecycle.confirm(state, {
      title = verb .. (#paths == 1 and ' item?' or ' items?'),
      details = { { label = #paths == 1 and 'Path' or 'Items', value = value } },
      severity = use_trash and 'warn' or 'danger',
      confirm_label = verb,
      confirm_hl = use_trash and 'DiagnosticWarn' or 'DiagnosticError',
      on_confirm = perform_delete,
      on_stale = function()
        vim.notify('vv-explorer: delete cancelled: explorer context is no longer current', vim.log.levels.WARN)
      end,
    })
  end

  function Actions.delete(state) request_delete(state, false) end
  function Actions.force_delete(state) request_delete(state, true) end

  --- 取消在途的永久删除并停帧（面板关闭 / buffer wipe），幂等
  function Actions.cancel_delete(state) PermanentDelete.cancel_all(state) end

  function Actions.rename(state)
    H.ensure_state_fields(state)
    local node = context.target_node(state)
    if not node or node == state.root then return end

    local old_path = node.path
    vim.ui.input({ prompt = 'Rename: ', default = node.name }, function(new_name)
      if not new_name or new_name == '' or new_name == node.name then return end

      local new_path = vim.fs.normalize(vim.fs.dirname(old_path) .. '/' .. new_name)
      -- 目标上的过期 buffer 会污染 LSP 并让 sync_buffers 改名失败，发请求与改名前先关掉（见 Paths.close_stale_buffers）
      Paths.close_stale_buffers(new_path)
      local timeout_ms = state.opts.lsp_rename_timeout_ms

      ---@param pending? VVExplorerLspPendingEdits willRenameFiles 已应用但未保存的编辑
      local function finish(pending)
        local ok, err = pcall(Fs.rename, old_path, new_path)
        if not ok then
          if pending then pending.settle(false) end
          vim.notify('vv-explorer: ' .. tostring(err), vim.log.levels.ERROR)
          return
        end

        Fs.sync_buffers(old_path, new_path)
        if pending then pending.settle(true) end
        Lsp.did_rename(old_path, new_path)
        context.after_fs_change(state)
        Tree.expand_to(state.root, new_path)
        Render.render(state)
        H.focus_path(state, new_path)
      end

      if #Lsp.will_rename_clients() == 0 then
        finish()
        return
      end

      state._lsp_renaming = { [old_path] = true }
      Render.render(state)
      local loading = Loading.mark({
        buf = state.buf,
        get_pos = function() return Render.icon_slot_pos(state, old_path) end,
        pos = 'overlay',
        width = Render.ICON_SLOT_COLS,
      })

      Lsp.will_rename_async(old_path, new_path, timeout_ms, function(timed_out, pending)
        loading:stop()
        state._lsp_renaming = nil
        if timed_out then
          vim.notify(
            ('vv-explorer: LSP willRenameFiles timed out after %dms, proceeding anyway'):format(timeout_ms),
            vim.log.levels.WARN
          )
        end
        finish(pending)
      end)
    end)
  end
end

return M
