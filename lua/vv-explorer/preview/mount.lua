-- 预览追踪与挂载：谁是当前的动态预览、怎么把它挂进主窗、旧 buffer 何时能删
--
-- 「追踪」是 buf + 所属窗口一对：同一个 buffer 可能在下方 split 是固定标签、在上方
-- split 只是预览，因此固定与否是 window-local 语义，不能用全局 buflisted 表达
--
-- vv-bufferline 是可选依赖，全部交互经本模块的适配函数，缺失时退回 buflisted

local M = {}

-- state -> bufnr (weak key，state gc 后自动清理)
M.preview = setmetatable({}, { __mode = 'k' })

-- state -> winid。preview buffer 可能已经因其他 split 而 listed，此时需要
-- 让 vv-bufferline 按窗口跳过追踪，不能再靠全局 buflisted 表达 preview/fixed
M.preview_win = setmetatable({}, { __mode = 'k' })

-- 会话恢复独立于可删除动态 buffer 槽：悬停已固定文件也必须记住原窗口与视图。
---@class VVExplorerPreviewSession
---@field win integer
---@field tab integer
---@field buf integer 当前仍由本会话挂载的 buffer（含已固定文件）
---@field restore_buf integer
---@field view table
---@type table<table, VVExplorerPreviewSession>
M.session = setmetatable({}, { __mode = 'k' })

---@param state table
function M.reset(state)
  M.preview[state] = nil
  M.preview_win[state] = nil
  M.session[state] = nil
end

---@param session VVExplorerPreviewSession?
---@return boolean
function M.owns_window(session)
  return session ~= nil
    and vim.api.nvim_win_is_valid(session.win)
    and vim.api.nvim_win_get_tabpage(session.win) == session.tab
    and vim.api.nvim_win_get_buf(session.win) == session.buf
end

-- 删除 buffer 会影响所有 tab；任何窗口仍显示它都必须保留。
---@param buf integer
---@param tree_win integer?
---@return boolean
local function is_visible_elsewhere(buf, tree_win)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if win ~= tree_win and vim.api.nvim_win_get_buf(win) == buf then return true end
  end
  return false
end

local function bufferline()
  local ok, mod = pcall(require, 'vv-bufferline')
  if ok and type(mod) == 'table' then return mod end
end

---@param win integer
---@param buf integer
---@return boolean
function M.is_fixed_for_win(win, buf)
  local bl = bufferline()
  if bl and type(bl.has) == 'function' then
    return bl.has(win, buf)
  end

  return vim.bo[buf].buflisted
end

---@param win integer?
---@param buf integer?
---@param promote? boolean
function M.clear_bufferline(win, buf, promote)
  if not win or not buf then return end

  local bl = bufferline()
  if bl and type(bl.clear_preview) == 'function' then
    bl.clear_preview(win, buf, { promote = promote })
  end
end

---@param win integer
---@param buf integer
function M.mark_bufferline(win, buf)
  local bl = bufferline()
  if bl and type(bl.mark_preview) == 'function' then
    bl.mark_preview(win, buf)
  end
end

---@class VVExplorerPreviewMountOptions
---@field cur_buf integer 挂载前主窗显示的 buffer
---@field is_fixed boolean target 在该窗口已是固定 buffer，不纳入预览追踪
---@field was_listed boolean 挂载前 target 是否已 listed
---@field scratch boolean target 是本次新建的 scratch，挂载失败时需要删除
---@field after_mount? fun() 换 buf 成功后、清理旧 buffer 前执行

-- 把 target 挂到主窗并结算预览追踪与旧 buffer 清理。文件预览和目录预览的差异只在
-- 「target 怎么来」，挂载与清理是同一套语义，不能各写一遍
---@param state table
---@param main integer
---@param target integer
---@param opts VVExplorerPreviewMountOptions
---@return boolean mounted
function M.mount(state, main, target, opts)
  local old = M.preview[state]
  local old_win = M.preview_win[state]

  local session = M.session[state]
  if not M.owns_window(session) or session.win ~= main or vim.bo[opts.cur_buf].modified then
    session = {
      win = main,
      tab = vim.api.nvim_win_get_tabpage(main),
      buf = opts.cur_buf,
      restore_buf = opts.cur_buf,
      view = vim.api.nvim_win_call(main, vim.fn.winsaveview),
    }
  end

  if old and (old ~= target or opts.is_fixed) then
    M.clear_bufferline(old_win, old, false)
  end

  if not opts.is_fixed and not opts.was_listed then
    vim.bo[target].buflisted = false
  end
  if not vim.api.nvim_buf_is_loaded(target) then
    vim.fn.bufload(target)
  end

  if not opts.is_fixed then
    M.mark_bufferline(main, target)
  end

  local ok = pcall(vim.api.nvim_win_set_buf, main, target)
  if not ok then
    M.clear_bufferline(main, target, false)
    if opts.scratch and vim.api.nvim_buf_is_valid(target) then
      pcall(vim.api.nvim_buf_delete, target, { force = true })
    end
    return false
  end

  session.buf = target
  M.session[state] = session

  -- 固定 buf 不放入可删除槽，但仍属于未确认预览会话
  if opts.is_fixed then
    M.preview[state], M.preview_win[state] = nil, nil
  else
    M.preview[state], M.preview_win[state] = target, main
  end

  if opts.after_mount then opts.after_mount() end

  -- 被 displace 的 cur_buf 若是空 [No Name]（startup buffer / `:enew` 残留）→ wipe
  -- 不影响有内容/有名/被修改的 buffer；dashboard 等 bufhidden=wipe 的 buf 走自己的清理
  require('vv-utils.bufdelete').wipe_if_throwaway(opts.cur_buf)

  -- 双重保险：即使 bufferline 在 nvim_win_set_buf 期间把 old 重新 list 了，也不删
  if old and old ~= target and old ~= session.restore_buf
     and vim.api.nvim_buf_is_valid(old)
     and not vim.bo[old].modified
     and not vim.bo[old].buflisted
     and not is_visible_elsewhere(old, state.win) then
    pcall(vim.api.nvim_buf_delete, old, { force = false })
  end

  return true
end

-- 丢弃一个预览 buffer：清掉 bufferline 预览态（不升级、不复原），并在它确属一次性
-- 预览（未改、未 list、别处不可见）时清理掉，避免遗留隐藏 buffer
---@param state table
---@param buf integer?
---@param win integer?
function M.drop(state, buf, win)
  M.clear_bufferline(win, buf, false)
  if buf and vim.api.nvim_buf_is_valid(buf)
     and not vim.bo[buf].modified
     and not vim.bo[buf].buflisted
     and not is_visible_elsewhere(buf, state.win) then
    pcall(vim.api.nvim_buf_delete, buf, { force = false })
  end
end

return M
