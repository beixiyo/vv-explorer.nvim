-- actions 子模块间共享的辅助函数

local Path = require('vv-utils.path')
local Render = require('vv-explorer.render')
local Tree = require('vv-explorer.tree')
local FilePolicy = require('vv-explorer.file_policy')
local Fs = require('vv-utils.fs')

local H = {}

-- 把一个「真实路径形」的 file 映射回「树内可达」的符号链接形路径，供 Tree.expand_to 使用
--
-- 场景：用户经符号链接目录打开文件（`linkdir/bar.txt`），`nvim_buf_get_name` 返回解析形
-- （`/external/realdir/bar.txt`，可能完全在 root 之外）。直接 `expand_to(root, 解析形)` 因
-- 不在 root 下而失败，导致 reveal 无法展开、光标停在 root。此函数遍历已知树节点，找出某个
-- 节点真实路径恰为 file 真实路径前缀者，用「该节点的树内路径 + 剩余段」拼出树内路径
--
-- 仅扫描已 scan 的节点（懒加载下顶层目录已在 root.children 里），命中即按需深入
---@param state table
---@param file string
---@return string in_tree_path  无法映射时回退 normalize(file)
function H.to_tree_path(state, file)
  local root = state.root
  if not root then return Path.norm(file) end

  local file_real = Fs.realpath(file)
  local root_real = Fs.realpath(root.path)

  local norm = Path.norm(file)
  if Path.relative(root.path, norm) then return norm end
  local relative = Path.relative(root_real, file_real)
  if relative then return Path.resolve(root.path, relative) end

  -- 真实路径在 root 之外：找出树内某节点其真实路径是 file_real 的前缀
  local best
  local function visit(node)
    if not node.is_dir then return end
    local nr = Fs.realpath(node.path)
    if Path.relative(nr, file_real) then
      -- 选最长前缀（最深匹配），拼接剩余段后构造树内路径
      if not best or #Fs.realpath(best.path) < #nr then best = node end
    end
    for _, c in pairs(node.children or {}) do visit(c) end
  end
  visit(root)

  if best then
    local nr = Fs.realpath(best.path)
    local rest = Path.relative(nr, file_real)
    if rest then return Path.resolve(best.path, rest) end
  end

  return norm
end

-- 展开树使 file 可见（容忍符号链接解析形 file），返回是否成功
---@param state table
---@param file string
---@return boolean
function H.expand_to_file(state, file)
  if not state.root then return false end
  return Tree.expand_to(state.root, H.to_tree_path(state, file))
end

-- 在 state.path_to_row 中为 file 找到目标行号（用于 reveal / follow_file 定位光标）
--
-- 难点：`path_to_row` 的 key 是树节点路径（`Path.norm`，**不解析符号链接**），
-- 而 follow/reveal 传入的 file 多来自 `nvim_buf_get_name`（Vim 已把符号链接**解析**成
-- 真实路径）。symlink 场景下两者字符串不等 → 直查 miss → 需在真实路径空间比对
--
-- `strict`：
--   * false（默认）→ 直查 miss 时沿父目录**祖先回溯**，找到最近可见祖先行
--   * true → 只认 file **自身**那一行（含 symlink 解析、group_empty_dirs 合并到上层
--     的中间目录），定位不到就返回 nil，**绝不回溯到祖先**。reveal/follow 用它，
--     避免「隐藏/被过滤的文件落在某可见祖先行 → 光标强制跳到别处」（group_empty_dirs
--     已把链上每个目录都写进 path_to_row，故合并目录仍走直查命中，无需回溯）
--
-- 精确命中保留树中大小写和符号链接；仅在未命中时比较路径键，再查真实路径
---@param state table
---@param file string
---@param strict? boolean  true 时只匹配 file 自身，不回溯祖先（reveal/follow 用）
---@return integer? lnum
function H.find_row(state, file, strict)
  local map = state.path_to_row
  if not map then return nil end

  local normalized = Path.norm(file)
  if map[normalized] then return map[normalized] end

  -- path_to_row 还要提供实际操作路径，不能把原始 key 换成小写
  local function lookup(key_for, target)
    local rows = {}
    for original, row in pairs(map) do
      local key = key_for(original)
      if not rows[key] or #original < rows[key].length then
        rows[key] = { lnum = row, length = #original }
      end
    end

    local current = key_for(target)
    while current ~= '' do
      if rows[current] then return rows[current].lnum end
      if strict or Path.is_root(current) then break end
      local parent = vim.fs.dirname(current)
      if parent == current then break end
      current = parent
    end
  end

  local row = lookup(Path.key, normalized)
  if row then return row end
  -- 普通文件未展开或被过滤时，不对整棵树逐个做 realpath
  if strict and state.root and Path.relative(state.root.path, normalized)
      and Fs.real_key(file) == Path.key(normalized) then return nil end
  return lookup(Fs.real_key, file)
end

H.EMPTY_MATCHED = { abs = {}, rels = {}, positions = {}, total_count = 0 }

-- 统一失效过滤索引：清空全树索引及其派生缓存，并复位「正在构建」标志
--
-- 凡是会改变「可见文件集合」的操作（切根 cd_to/cd_up、增删改、切 hidden/gitignored、
-- refresh）都必须调它，否则旧索引（旧 root 的绝对路径 / 旧配置的路径集）会被
-- ensure_filter_index / refilter 复用，导致用「新 root + 旧 rels」拼出磁盘上不存在
-- 的错误绝对路径。集中一处清，避免每个入口各写一遍、漏字段
--
-- index_building 一并复位为 false：否则某次构建中途切根，残留 true 会让
-- ensure_filter_index 误判「仍在 building」而永不重建（卡 building）
---@param state table
function H.invalidate_filter_index(state)
  local f = state.filter

  if not f then return end
  if f.index_scope then f.index_scope:cancel() end

  f.index = nil
  f.index_rels = nil
  f.index_root = nil
  f.is_dir_map = nil
  f.index_building = false
end

---@param path string
---@param opts VVExplorerConfig
---@return boolean
function H.is_binary(path, opts)
  return FilePolicy.is_binary(path, opts.binary)
end

---@param path string
---@return boolean
function H.is_broken_symlink(path)
  return FilePolicy.broken_symlink_info(path) ~= nil
end

---@param state table
function H.ensure_state_fields(state)
  state.selection = state.selection or {}
  state.clipboard = state.clipboard or nil
end

---@param state table
---@return string[]
function H.selected_paths(state)
  local out = {}
  for p in pairs(state.selection or {}) do out[#out + 1] = p end
  table.sort(out)
  return out
end

---@param state table
---@param path string?
function H.focus_path(state, path)
  if not path or not state.win or not vim.api.nvim_win_is_valid(state.win) then return end
  local lnum = H.find_row(state, path, true)
  if lnum then
    pcall(vim.api.nvim_win_set_cursor, state.win, { lnum, 0 })
  end
end

-- 把 buffer 行号映射到树节点。过滤模式与普通模式行↔节点偏移不同（普通模式行 1 为 root，
-- rows 从行 2 起；过滤模式无 root 行，rows 从行 1 起），与 render / render_filter 对齐
---@param state table
---@param lnum integer  1-based buffer 行号
---@return table?
function H.node_at_line(state, lnum)
  local f = state.filter
  if f and f.active and (f.query or '') ~= '' then
    local row = state.rows and state.rows[lnum]
    return row and row.node or nil
  end
  if lnum == 1 then return state.root end
  local row = state.rows and state.rows[lnum - 1]
  return row and row.node or nil
end

---@param state table
---@return table?
function H.node_under_cursor(state)
  if not vim.api.nvim_win_is_valid(state.win) then return nil end
  local lnum = vim.api.nvim_win_get_cursor(state.win)[1]
  return H.node_at_line(state, lnum)
end

-- 把 buffer 行号映射到 flatten 行（含 group_chain / display_name，供折叠链选层用）
-- 行↔row 偏移与 node_at_line 对齐：过滤模式 rows 从行 1 起，普通模式行 1 为 root、rows 从行 2 起
---@param state table
---@param lnum integer  1-based buffer 行号
---@return table?
function H.row_at_line(state, lnum)
  local f = state.filter
  if f and f.active and (f.query or '') ~= '' then
    return state.rows and state.rows[lnum]
  end
  if lnum == 1 then return nil end
  return state.rows and state.rows[lnum - 1]
end

---@param state table
---@return table?
function H.row_under_cursor(state)
  if not vim.api.nvim_win_is_valid(state.win) then return nil end
  local lnum = vim.api.nvim_win_get_cursor(state.win)[1]
  return H.row_at_line(state, lnum)
end

-- 在 explorer 窗内执行 split-like 命令打开 path，并把新窗口 chrome 拉回全局默认
---@param state table
---@param cmd string
---@param path string
function H.open_in_explorer_split(state, cmd, path)
  vim.api.nvim_set_current_win(state.win)
  vim.cmd(cmd .. ' ' .. vim.fn.fnameescape(path))
  require('vv-utils.ui_window').show_chrome(vim.api.nvim_get_current_win())
end

---@param state table
function H.render(state) Render.render(state) end

return H
