local Fs = require('vv-utils.fs')
local Path = require('vv-utils.path')
-- VSCode 风「单击预览」buffer 行为
--   ① 树里光标移到文件 A → 主窗口自动打开 A 作为「动态预览」
--   ② 光标继续移到文件 B → 删 A、打开 B（同一时刻最多一个动态预览）
--   ③ 用户按 <CR>/l 打开文本文件 → 当前预览升级为「固定」（清空追踪）
--   ④ 用户在动态 buffer 里编辑 → 自动升级为固定（不能删用户改了的东西）
--   ⑤ 光标移到目录 → 主窗显示目录属性（见 dir.lua）
--
-- 边界（已处理）：
--   • 主窗口已显示该文件 → 跳过 :edit
--   • 没有可用主窗口（浮窗模式或只有树） → 跳过
--   • 旧预览被另一窗口共用 → 不删
--   • 旧预览处于 modified → 不删
--
-- 模块划分：
--   main_win  哪个窗口是编辑区（与预览无关，actions / init 也直接用）
--   mount     预览追踪、挂载与旧 buffer 清理，含 vv-bufferline 适配
--   info_buf  属性视图的 scratch buffer
--   dir       目录统计的编排与缓存
-- 本文件是公共 facade：文件预览、提交/丢弃结算与面板生命周期

local Dir = require('vv-explorer.preview.dir')
local FilePolicy = require('vv-explorer.file_policy')
local FileProbe = require('vv-utils.fs.file_probe')
local Image = require('vv-explorer.preview.image')
local InfoBuf = require('vv-explorer.preview.info_buf')
local MainWin = require('vv-explorer.preview.main_win')
local Mount = require('vv-explorer.preview.mount')
local UtilImage = require('vv-utils.image')

local M = {}

-- state -> cancel fn（debounce timer 清理，state gc 后自动释放引用）
M._cancel = setmetatable({}, { __mode = 'k' })

-- 子模块持有的状态与能力经 facade 转发，调用方不必知道内部划分
-- 转发的是同一个 table 引用，不是拷贝
M._preview = Mount.preview
M._preview_win = Mount.preview_win
M._last_editor_win = MainWin.last_editor_win
M._dir_scope = Dir.scope
M._dir_cache = Dir.cache

M.prepare_main_win = MainWin.prepare_main_win
M.remember_editor_win = MainWin.remember_editor_win
M.setup_editor_history = MainWin.setup_editor_history
M.find_main_win = MainWin.find_main_win

M.preview_dir = Dir.preview
M.scan_dir = Dir.scan

M.cancel_dir_scan = Dir.cancel_scan
M.invalidate_dir_cache = Dir.invalidate_cache

---@param state table
---@param path string
function M.preview_file(state, path)
  local abs = Path.norm(vim.fn.fnamemodify(path, ':p'))

  local broken_info = FilePolicy.broken_symlink_info(abs)
  if not broken_info and vim.fn.filereadable(path) == 0 then return end
  Dir.cancel_scan(state)

  local info = broken_info or FilePolicy.binary_info(abs, state.opts.binary)
  local svg_meta
  if not info
    and state.image_view == true
    and state.opts.image
    and state.opts.image.enabled
    and UtilImage.is_image_ext(abs)
  then
    svg_meta = UtilImage.inspect(abs)
    if svg_meta then
      info = FileProbe.inspect(abs)
    end
  end

  local main = MainWin.find_main_win(state.win, state)
  if not main then return end
  if not vim.api.nvim_win_is_valid(main) then return end

  local cur_buf = vim.api.nvim_win_get_buf(main)
  local cur_buf_name = vim.api.nvim_buf_get_name(cur_buf)
  local target_key = Path.key(abs)
  if broken_info and Path.key(InfoBuf.symlink_path(cur_buf)) == target_key then return end
  if info and not broken_info and Path.key(InfoBuf.binary_path(cur_buf)) == target_key then return end
  if not info and not InfoBuf.is_info(cur_buf) and Path.key(cur_buf_name) == target_key then return end

  local target
  local image_meta
  local is_fixed = false
  local was_listed = false
  if broken_info then
    target = InfoBuf.create_symlink(broken_info, path, abs)
  elseif info then
    target, image_meta = Image.create_info_buf(info, path, abs, svg_meta)
  else
    -- 用 bufadd + bufload，保留焦点在树窗口；窗口换 buf 不动焦点
    target = vim.fn.bufadd(path)
    if target == 0 then return end
    -- 固定与否是 window-local 语义：同一个 buf 可能在下方 split 是固定的，
    -- 但在上方 split 已被 <leader>bd 从分组移除，此时 explorer preview 不应重新加入
    is_fixed = Mount.is_fixed_for_win(main, target)
    was_listed = vim.bo[target].buflisted
  end

  Mount.mount(state, main, target, {
    cur_buf = cur_buf,
    is_fixed = is_fixed,
    was_listed = was_listed,
    scratch = info ~= nil,
    after_mount = function()
      Image.clear(state)
      if info and not broken_info and image_meta then
        Image.attach_preview(state, main, target, info, path, abs, image_meta)
      end

      -- nvim_win_set_buf 会触发 BufWinEnter 但不触发 BufEnter；
      -- 仅对放行给外部插件（如 binary.extensions.png = false + image.nvim）的图片文件
      -- 补发 BufLeave/BufWinEnter，普通文件不补发以避免触发 LSP attach / auto-save 等重操作
      if not info and (UtilImage.is_image_ext(abs) or UtilImage.is_image_ext(cur_buf_name)) then
        pcall(vim.api.nvim_win_call, main, function()
          if vim.api.nvim_buf_is_valid(cur_buf) then
            vim.api.nvim_exec_autocmds('BufLeave', { buffer = cur_buf })
          end
          if vim.api.nvim_buf_is_valid(target) then
            vim.api.nvim_exec_autocmds('BufWinEnter', { buffer = target })
          end
        end)
      end

      -- filetype 检测必须在 buffer 进入窗口之后：
      -- render-markdown 等插件在 FileType 时调 buf.win(buf) 取窗口句柄，
      -- 若 buffer 还没有归属窗口则初始渲染会被跳过
      if vim.bo[target].filetype == '' then
        local ft = vim.filetype.match({ buf = target, filename = path })
        if ft then vim.bo[target].filetype = ft end
      end
    end,
  })
end

-- 把会话窗口还给预览开始前的内容；窗口已不归会话掌控（用户在里面打开了别的东西）时不动
---@param state table
---@param session VVExplorerPreviewSession?
local function restore_session_window(state, session)
  if not Mount.owns_window(session) then return end
  local win, buf, restore_buf = session.win, session.buf, session.restore_buf
  if vim.bo[buf].modified then
    vim.bo[buf].buflisted = true
    Mount.clear_bufferline(win, buf, true)
    return
  end

  -- 四级兜底，命中即止：
  --   ① 预览链开始前主窗真正显示的 buffer（用户手头正开着的文件）
  --   ② state.opts.restore_main_win 自定义策略
  --   ③ vv-dashboard（可选依赖，装了才用）
  --   ④ 空白 buffer：原 buffer 失效时也撤下未确认预览
  if restore_buf and vim.api.nvim_buf_is_valid(restore_buf) then
    if pcall(vim.api.nvim_win_set_buf, win, restore_buf) then
      pcall(vim.api.nvim_win_call, win, function() vim.fn.winrestview(session.view) end)
      return
    end
  end

  -- 二、三级都在 win 的窗口与 tabpage 上下文中执行：restore_main_win 和 vv-dashboard
  -- 都是「在当前窗口打开」的语义，不切上下文就会把内容推到用户当前所在的另一个 tab
  local restore = state.opts.restore_main_win
  pcall(vim.api.nvim_win_call, win, function()
    -- ② 用户自定义策略优先，它比内置适配更清楚该显示什么；报错也不能中断后续兜底
    if restore then
      pcall(restore, win)
      if vim.api.nvim_win_get_buf(win) ~= buf then return end
    end

    -- ③ 内置可选适配：装了 vv-dashboard 就交还给它，比空白 buffer 更像「回到起点」
    MainWin.restore_with_dashboard(win)
  end)

  -- ④ 回调未接管时沿用空白兜底，不保留未确认预览
  if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
    MainWin.replace_with_blank(win)
  end
end

-- 属性页（目录统计 / 二进制信息）不是用户内容，脱离预览会话后没有任何入口会再替换它：
-- 会话在别处结算（分屏打开、提交到另一个窗口、所属路径被删除）时，先把它占着的窗口还回去，
-- 否则它会一直留在那个窗口里
---@param state table
local function evict_info(state)
  local session = Mount.session[state]
  if Mount.owns_window(session) and InfoBuf.is_info(session.buf) then
    restore_session_window(state, session)
  end
end

-- 丢弃当前预览：不升级、不复原。用于「没有主窗 / 在别处（分屏）打开」的场景
---@param state table
function M.discard(state)
  if M._cancel[state] then M._cancel[state]() end
  Dir.cancel_scan(state)
  Image.clear(state)
  evict_info(state)
  Mount.drop(state, Mount.preview[state], Mount.preview_win[state])
  Mount.reset(state)
end

-- 撤销未确认的会话，只恢复仍由自己掌控的原窗口；外部 edit / 已修改内容不抢回
---@param state table
function M.restore(state)
  local session = Mount.session[state]
  local dynamic, dynamic_win = Mount.preview[state], Mount.preview_win[state]
  Dir.cancel_scan(state)
  Image.clear(state)
  if M._cancel[state] then M._cancel[state]() end
  Mount.reset(state)

  restore_session_window(state, session)
  -- clear_preview 会同步刷新 bufferline；必须先换走悬停内容，否则已 listed 的
  -- 跨分屏预览会在 preview 标记撤销后被当成当前固定标签纳入原窗口
  Mount.drop(state, dynamic, dynamic_win)
end

-- 保留属性页专用入口；面板关闭使用完整的会话结算
---@param state table
function M.discard_info_preview(state)
  local buf = Mount.preview[state]
  if buf and (not vim.api.nvim_buf_is_valid(buf) or InfoBuf.is_info(buf)) then
    M.restore(state)
  end
end

---@param state table
function M.close(state)
  M.restore(state)
  M.detach(state)
end

-- 结算一次「在 win 里显式打开文件」：win 当前显示的 buffer 即提交目标
-- 必须在 win 已经切到目标文件「之后」调用——这样：
--   ① 指向其他文件的陈旧预览被丢弃且不会被 render 复原（win 已不显示它）；
--   ② 已从分组删除（removed）的 buffer 不会因「顺手 promote 上一个预览」而复活
---@param state table
---@param win integer
function M.commit(state, win)
  if M._cancel[state] then M._cancel[state]() end
  Dir.cancel_scan(state)

  if not vim.api.nvim_win_is_valid(win) then
    return M.discard(state)
  end

  local committed = vim.api.nvim_win_get_buf(win)
  local pv = Mount.preview[state]

  -- 陈旧预览（指向另一个 buffer）→ 丢弃，绝不升级
  if pv and pv ~= committed then
    Image.clear(state)
    evict_info(state)
    Mount.drop(state, pv, Mount.preview_win[state])
  end

  -- 提交目标：纳入所在窗口的 bufferline 分组（promote=true 会清掉 removed 标记）
  if vim.api.nvim_buf_is_valid(committed) then
    vim.bo[committed].buflisted = true
    Mount.clear_bufferline(win, committed, true)
  end

  Mount.reset(state)
end

-- 删除列表可能包含逻辑路径和真实路径，匹配时保留符号链接的删除语义
---@param state table
---@param path_set table<string, boolean>
function M.clear_if_deleted(state, path_set)
  Dir.invalidate_cache(state)

  local buf = Mount.preview[state]
  if not buf or not vim.api.nvim_buf_is_valid(buf) then return end
  local raw = InfoBuf.source_path(buf) or vim.api.nvim_buf_get_name(buf)
  if raw == '' then return end
  local key = Fs.real_key(raw)
  for item in pairs(path_set) do
    if Path.key(item) == key then
      Image.clear(state)
      evict_info(state)
      Mount.clear_bufferline(Mount.preview_win[state], buf, false)
      Mount.reset(state)
      break
    end
  end
end

-- 用户在动态预览里编辑 → 升级为固定，不能再被预览系统删掉
---@param state table
---@param buf integer
local function promote_on_modify(state, buf)
  vim.bo[buf].buflisted = true
  local session = Mount.session[state]
  Mount.clear_bufferline(session and session.win or Mount.preview_win[state], buf, true)
  if M._cancel[state] then M._cancel[state]() end
  Mount.reset(state)
end

---@param state table
function M.attach(state)
  local aug = vim.api.nvim_create_augroup('vv-explorer.preview.' .. state.buf, { clear = true })

  local cancel_pending
  local function do_preview()
    if M._cancel[state] ~= cancel_pending or state._skip_preview then return end
    if vim.api.nvim_get_current_win() ~= state.win then return end
    local node = require('vv-explorer.actions').node_under_cursor(state)
    if not node then return end
    if node.is_dir then
      Dir.preview(state, node.path)
    else
      M.preview_file(state, node.path)
    end
  end

  local debounce_ms = state.opts.preview_debounce_ms
  local last_move_ms, debounced, cancel_timer
  local sequence = 0
  cancel_pending = function()
    sequence = sequence + 1
    last_move_ms = nil
    if cancel_timer then cancel_timer() end
    debounced, cancel_timer = nil, nil
  end
  M._cancel[state] = cancel_pending

  local function callback()
    if M._cancel[state] ~= cancel_pending or state._skip_preview then return end
    if vim.api.nvim_get_current_win() ~= state.win then return end
    local now = vim.uv.hrtime() / 1e6
    local idle = last_move_ms == nil or now - last_move_ms > debounce_ms
    last_move_ms = now
    sequence = sequence + 1
    -- 与 vv-git 相同：普通单步立即，快速连续移动才尾沿防抖
    -- 序号同时拦住已从 uv timer 排进 schedule 队列的旧回调
    if debounce_ms > 0 and not idle then
      if not debounced then
        debounced, cancel_timer = require('vv-utils.timer').debounce(function(request)
          if request == sequence then do_preview() end
        end, debounce_ms)
      end
      debounced(sequence)
    else
      do_preview()
    end
  end

  vim.api.nvim_create_autocmd('CursorMoved', {
    group = aug,
    buffer = state.buf,
    callback = callback,
  })

  Image.attach_events(state)

  -- BufModifiedSet 在 0.13 中被移除，原因是它只在 redraw 时对当前 buffer 触发，
  -- 导致 :wa 写入非当前 buffer 时事件延迟/丢失。0.13 改用 OptionSet modified，
  -- 触发更及时且对所有 buffer 一致
  -- 见 https://github.com/neovim/neovim/pull/35610 (merged 2026-04-27, milestone 0.13)
  if vim.fn.exists('##BufModifiedSet') == 1 then
    vim.api.nvim_create_autocmd('BufModifiedSet', {
      group = aug,
      callback = function(args)
        if Mount.session[state] and Mount.session[state].buf == args.buf then
          local ok, modified = pcall(function() return vim.bo[args.buf].modified end)
          if ok and modified then promote_on_modify(state, args.buf) end
        end
      end,
    })
  else
    vim.api.nvim_create_autocmd('OptionSet', {
      group = aug,
      pattern = 'modified',
      callback = function(args)
        -- OptionSet 的 args.buf 对 buffer-local 选项（如 modified）指向实际被改变的 buffer，
        -- 相当于 Vimscript 的 expand('<abuf>')，比 nvim_get_current_buf() 更准确
        local buf = (args.buf and args.buf > 0) and args.buf or vim.api.nvim_get_current_buf()
        if Mount.session[state] and Mount.session[state].buf == buf and vim.bo[buf].modified then
          promote_on_modify(state, buf)
        end
      end,
    })
  end
end

---@param state table
function M.detach(state)
  pcall(vim.api.nvim_del_augroup_by_name, 'vv-explorer.preview.' .. state.buf)
  Image.clear(state)
  Mount.clear_bufferline(Mount.preview_win[state], Mount.preview[state], false)
  Mount.reset(state)
  if M._cancel[state] then
    pcall(M._cancel[state])
    M._cancel[state] = nil
  end

  Dir.detach(state)
end

return M
