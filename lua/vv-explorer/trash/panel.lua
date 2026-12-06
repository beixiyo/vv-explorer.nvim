-- 回收站浮动面板

local M = {}

local Confirm = require('vv-utils.confirm')
local Rows = require('vv-utils.ui_rows')
local UIView = require('vv-utils.ui_view')

local uv = vim.uv or vim.loop

-- 浮窗正文宽度（列），原目录列按剩余宽度截断；终端更窄时由 ui_window 收到屏幕内。高度按内容
local WIDTH = 80
-- 名字列的最大显示宽度，剩余宽度留给原路径
local NAME_MAX_WIDTH = 32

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

local entry_fields = {
  'trash_name',
  'trash_path',
  'meta_path',
  'original_path',
  'trashed_at',
  'size_bytes',
  'basename',
}

local function entry_snapshot(entry)
  return {
    entry = vim.deepcopy(entry),
    trash_stat = stat_snapshot(entry.trash_path),
    meta_stat = stat_snapshot(entry.meta_path),
  }
end

local function same_entry(first, second, ignore_size)
  for _, field in ipairs(entry_fields) do
    if first[field] ~= second[field] and not (ignore_size and field == 'size_bytes') then return false end
  end
  return true
end

-- 目录大小在移入后才异步补写进 meta：快照时大小未知的条目，补写只改 size_bytes 与 meta 的 stat，
-- 不算「条目已变」；原路径、移入时间仍从 meta 读出比对，meta 被换掉或删掉照样识别
local function same_entry_snapshot(snapshot, entry)
  local sizing = snapshot.entry.size_bytes == nil
  return same_entry(snapshot.entry, entry, sizing)
    and same_stat(snapshot.trash_stat, stat_snapshot(entry.trash_path))
    and (sizing or same_stat(snapshot.meta_stat, stat_snapshot(entry.meta_path)))
end

local function find_live_entry(store, snapshot)
  for _, entry in ipairs(store:list()) do
    if same_entry_snapshot(snapshot, entry) then return entry end
  end
end

local function find_live_entries(store, snapshots)
  local entries = store:list()
  if #entries ~= #snapshots then return nil end

  local found = {}
  for _, snapshot in ipairs(snapshots) do
    local match
    for index, entry in ipairs(entries) do
      if not found[index] and same_entry_snapshot(snapshot, entry) then
        found[index] = true
        match = entry
        break
      end
    end
    if not match then return nil end
  end

  local live = {}
  for index, entry in ipairs(entries) do
    if found[index] then live[#live + 1] = entry end
  end
  return live
end

local function format_size(bytes)
  if not bytes or bytes < 0 then return '—' end
  if bytes < 1024 then return bytes .. ' B' end
  if bytes < 1024 * 1024 then return string.format('%.1f KB', bytes / 1024) end
  if bytes < 1024 * 1024 * 1024 then return string.format('%.1f MB', bytes / (1024 * 1024)) end
  return string.format('%.1f GB', bytes / (1024 * 1024 * 1024))
end

local function panel_title(count, bytes)
  local summary = tostring(count) .. (count == 1 and ' item' or ' items')
  if bytes then summary = summary .. ' · ' .. format_size(bytes) end
  return {
    { ' 󰆴 Trash ', 'VVTrashTitle' },
    { '· ' .. summary .. ' ', 'VVViewMuted' },
  }
end

local function resolve_icon(basename)
  local mini_icons = _G.MiniIcons
  if mini_icons then
    local glyph, highlight = mini_icons.get('file', basename)
    if glyph then return glyph, highlight end
  end
  return '', 'VVTrashName'
end

---条目行：图标 + 名字 / 原目录 / 移入时间 / 大小，按列对齐；原目录按剩余宽度截断
---@param entries VVExplorerTrashEntry[]
---@param width integer 窗口正文宽度
---@return VVUIViewItem[]
local function entry_items(entries, width)
  local cells, name_offsets = {}, {}
  local name_width = 0

  for index, entry in ipairs(entries) do
    local icon, icon_highlight = resolve_icon(entry.basename)
    name_offsets[index] = #icon + 1
    local name = Rows.truncate({ { icon, icon_highlight }, { ' ' }, { entry.basename, 'VVTrashName' } }, NAME_MAX_WIDTH)
    name_width = math.max(name_width, Rows.width(name))
    cells[index] = {
      name,
      { { vim.fn.fnamemodify(entry.original_path, ':~:h'), 'VVTrashPath' } },
      { { os.date('%m-%d %H:%M', entry.trashed_at), 'VVTrashDate' } },
      { { format_size(entry.size_bytes), 'VVTrashSize' } },
    }
  end

  -- ui_view 左侧留 2 列，日期 11 列，大小最长 9 列（如 1023.9 KB），列间各 2 列
  local path_width = math.max(8, width - 2 - name_width - 11 - 9 - 3 * 2 - 1)
  local lines = Rows.table(cells, { max_widths = { nil, path_width }, align = { nil, nil, nil, 'right' } })

  local items = {}
  for index, entry in ipairs(entries) do
    items[index] = {
      id = entry.trash_path,
      row = lines[index],
      -- name_offset：名字相对条目内容起始列的字节偏移（跳过图标）
      data = { entry = entry, name_offset = name_offsets[index] },
    }
  end
  return items
end

function M.setup()
  require('vv-utils.hl').register('vv-explorer.trash.hl', {
    VVTrashTitle = { link = 'Title' },
    VVTrashName = { fg = '#c0caf5', bold = true },
    VVTrashPath = { link = 'Comment' },
    VVTrashDate = { fg = '#7aa2f7' },
    VVTrashSize = { fg = '#9ece6a' },
    VVTrashEmpty = { fg = '#565f89', italic = true },
  })
end

---当前打开的面板；再次打开同一 store 时聚焦并刷新它，不叠第二个浮窗
---@type { view: VVUIViewHandle, store: VVExplorerTrashStore, reload: fun() }?
local current

---@param store VVExplorerTrashStore
function M.open(store)
  if current and current.view.is_open() then
    if current.store == store then
      vim.api.nvim_set_current_win(current.view.win)
      current.reload()
      return
    end
    current.view.close()
  end

  local entries = store:list() ---@type VVExplorerTrashEntry[] 当前显示的条目，每次刷新重读
  local total_bytes ---@type integer? 整个回收站目录的大小，扫描完成前未知

  local view ---@type VVUIViewHandle

  local confirm_handle
  local function cancel_confirmation()
    if not confirm_handle then return end
    local handle = confirm_handle
    confirm_handle = nil
    handle.close()
  end

  local function open_confirmation(opts)
    cancel_confirmation()

    local handle
    local finished = false
    local on_confirm = opts.on_confirm
    local on_cancel = opts.on_cancel
    opts.on_confirm = function()
      finished = true
      if confirm_handle == handle then confirm_handle = nil end
      if on_confirm then on_confirm() end
    end
    opts.on_cancel = function()
      finished = true
      if confirm_handle == handle then confirm_handle = nil end
      if on_cancel then on_cancel() end
    end

    handle = Confirm.open(opts)
    if not handle then return end
    if finished then
      handle.close()
      return handle
    end
    confirm_handle = handle
    return handle
  end

  ---光标停在名字上：ui_view 把光标放在条目内容起始列，也就是图标上
  local function snap_cursor()
    if not view.is_open() or vim.api.nvim_get_current_win() ~= view.win then return end
    local item = view.item()
    if not item then return end

    local line, col = view.pos_of(item.id)
    local cursor = vim.api.nvim_win_get_cursor(view.win)
    if cursor[1] ~= line then return end
    local target = col + item.data.name_offset
    if cursor[2] ~= target then pcall(vim.api.nvim_win_set_cursor, view.win, { line, target }) end
  end

  ---按条目 id 原地重绘
  local function refresh()
    if not view.is_open() then return end
    view.refresh()
    snap_cursor()
  end

  local size_scan
  local function scan_total()
    if size_scan then size_scan.cancel() end
    total_bytes = nil
    size_scan = store:scan_size(function(bytes)
      total_bytes = bytes
      refresh()
    end)
  end

  ---回收站内容被本面板改动后：重绘，并重新统计总大小、补跑缺失的目录大小
  local function reload()
    if not view.is_open() then return end
    scan_total()
    refresh()
    -- 上次扫描中途退出 Neovim 的条目没有大小，打开面板时补跑
    store:ensure_sizes(entries)
  end

  local unsubscribe_size

  ---@param item VVUIViewItem?
  local function restore(_, item)
    if not item then return end
    local ok, destination = pcall(store.restore, store, item.data.entry)
    if not ok then
      vim.notify(tostring(destination), vim.log.levels.WARN)
      return
    end
    vim.notify('Restored: ' .. vim.fn.fnamemodify(destination, ':.'))
    reload()
  end

  ---@param item VVUIViewItem?
  local function delete(_, item)
    if not item then return end

    local entry = item.data.entry
    local snapshot = entry_snapshot(entry)
    open_confirmation({
      title = 'Permanently delete?',
      details = { { label = 'File', value = entry.basename } },
      severity = 'danger',
      confirm_label = 'Delete',
      on_confirm = function()
        local live = find_live_entry(store, snapshot)
        if not live then
          vim.notify('vv-explorer: permanent delete cancelled: trash entry changed while confirmation was open', vim.log.levels.WARN)
          return
        end

        local ok, err = pcall(store.delete_entry, store, live)
        if not ok then
          vim.notify('vv-explorer: permanent delete failed: ' .. tostring(err), vim.log.levels.ERROR)
          return
        end
        vim.notify('Permanently deleted: ' .. live.basename)
        reload()
      end,
    })
  end

  local function empty()
    local snapshots = vim.tbl_map(entry_snapshot, entries)
    open_confirmation({
      title = 'Empty entire trash?',
      message = 'This cannot be undone.',
      severity = 'danger',
      confirm_label = 'Empty',
      on_confirm = function()
        local live_entries = find_live_entries(store, snapshots)
        if not live_entries then
          vim.notify('vv-explorer: empty trash cancelled: trash entries changed while confirmation was open', vim.log.levels.WARN)
          return
        end

        local failed = {}
        for _, entry in ipairs(live_entries) do
          local ok, err = pcall(store.delete_entry, store, entry)
          if not ok then failed[#failed + 1] = tostring(err) end
        end
        if #failed > 0 then
          vim.notify('vv-explorer: empty trash errors:\n' .. table.concat(failed, '\n'), vim.log.levels.ERROR)
        end
        vim.notify('Trash emptied')
        reload()
      end,
    })
  end

  view = UIView.open({
    width = WIDTH,
    height = 'content',
    filetype = 'vv-explorer-trash',
    desc_prefix = 'vv-explorer',
    expand_key = false,
    section_keys = false,
    page = function(handle)
      entries = store:list()
      local title = panel_title(#entries, total_bytes)
      if #entries == 0 then
        return { title = title, sections = {}, empty = { { 'Trash is empty', 'VVTrashEmpty' } } }
      end
      return {
        title = title,
        sections = { { id = 'entries', items = entry_items(entries, vim.api.nvim_win_get_width(handle.win)) } },
      }
    end,
    actions = {
      { key = { '<CR>', 'r' }, desc = 'Restore', hint = 'all', run = restore },
      { key = 'd', desc = 'Delete', run = delete },
      { key = 'D', desc = 'Empty', run = empty },
    },
    -- q / <Esc> / :q / 关窗等全部关闭路径都会走到这里，只触发一次
    on_close = function()
      cancel_confirmation()
      if size_scan then size_scan.cancel() end
      if unsubscribe_size then unsubscribe_size() end
      if current and current.view == view then current = nil end
    end,
  })

  current = { view = view, store = store, reload = reload }

  vim.api.nvim_create_autocmd('CursorMoved', { buffer = view.buf, callback = snap_cursor })
  -- 目录大小补写完成后按条目 id 原地重绘，不重开面板（不打断确认框、不丢光标）
  unsubscribe_size = store:on_size(function() refresh() end)

  scan_total()
  snap_cursor()
  store:ensure_sizes(entries)
end

return M
