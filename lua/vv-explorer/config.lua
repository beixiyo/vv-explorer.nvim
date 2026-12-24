-- vv-explorer 配置结构、默认值与归一化

local M = {}

---@class VVExplorerFilterConfig
---@field custom string[] 永久隐藏的 glob 列表（独立于 `.` toggle），如 {'node_modules', '.DS_Store'} @default {}
---@field max_results integer 最大搜索结果数，避免渲染卡死 @default 1000
---@field debounce_threshold integer 文件数达到此阈值时开始动态防抖（默认 5000，以下 0ms） @default 5000
---@field debounce_max_ms integer 防抖延迟的最高封顶值（毫秒，默认 500） @default 500

---@class VVExplorerGitConfig
---@field enabled boolean 启用 git 状态索引（走 `git status --porcelain --ignored`，非 git 仓库自动 no-op） @default true
---@field show_ignored boolean 是否显示 .gitignore 命中的路径（`I` 键切换） @default false

---@class VVExplorerDiagnosticsConfig
---@field enabled boolean 订阅 LSP 诊断并在行尾显示 vv-icons 诊断图标和数量 @default true

---@class VVExplorerGlobalMappings
---@field toggle string|false 打开/关闭文件树的全局键位（false 禁用） @default '<leader>E'
---@field reveal string|false 展开到并高亮当前 buffer 对应文件的全局键位 @default '<leader>e'

---@class VVExplorerBinaryConfig
---@field intercept boolean 拦截二进制文件：预览显示文件属性，`o`/`gx` 使用系统默认程序 @default true
---@field extensions table<string, boolean> 内容探测的扩展名覆盖（小写 key，显式 false 可按文本处理） @default { png = true, jpg = true, ... }

---@class VVExplorerDirectoryPreviewConfig
---@field enabled boolean 光标停在目录上时预览目录属性（直接子项数量、修改时间） @default true
---@field recursive boolean 允许递归统计总大小与文件数；分片进行，光标移开即取消 @default true
---@field scan_on_demand boolean 大目录仅按 scan_directory 映射时完整统计；false 时预览目录即不限量自动统计 @default true
---@field auto_scan_max_entries integer 按需模式下自动探测的 entry 上限；不超过上限时直接显示总量，0 表示禁用 @default 1000
---@field max_entries integer 递归统计的 entry 上限，达到后显示为「至少」而不是最终值 @default 200000
---@field budget_ms integer 递归统计单片最长占用主线程的毫秒数 @default 8

---@class VVExplorerImageConfig
---@field enabled boolean 在支持 Kitty 图形协议占位符的终端（Kitty / Ghostty，含 tmux）渲染图片预览 @default true
---@field max_size_mb number 自动渲染与转码的最大原始文件体积（MiB）；超出时只显示文件属性 @default 20
---@field max_width integer|false 图片渲染的最大列数；`false` 表示不额外封顶，跟随主窗口可用宽度 @default false
---@field max_height integer|false 图片渲染的最大行数；`false` 表示不额外封顶，跟随主窗口可用高度 @default false
---@field zoom boolean|VVImageZoomConfig 点击预览图片时弹出 90% 居中放大浮窗；传表可配置 `min_scale`（默认 1.0=100%）、`max_scale`（默认 5.0=500%）、`ratio` 等，`false` 禁用
--- @default true

---@class VVExplorerExecuteConfig
---@field enabled boolean 启用 `X` 执行光标文件 @default true
---@field confirm boolean 执行前弹分层确认浮窗（路径、命令与操作键分色显示） @default true
---@field run fun(cmd:string[], ctx:table)? 自定义运行器（ctx 含 path/cwd/runner）；缺省用原生分屏终端 @default nil
---@field opts VVExecConfig? 透传给 vv-utils.exec.resolve（运行器优先级 / shebang 等） @default {}

---@class VVExplorerTrashConfig
---@field enabled boolean 启用回收站 @default true
---@field max_items integer 回收站最大项目数 @default 5000
---@field warn_size_mb integer 打开面板时触发容量提醒的阈值 @default 500
---@field scan_on_open boolean 打开 explorer 时检查回收站容量 @default true

---@class VVExplorerClipboardConfig
---@field conflict 'prompt'|'overwrite'|'increment' 目标已存在时的处理策略 @default 'prompt'

---@class VVExplorerConfig
---@field position 'left'|'right' @default 'left'
---@field width integer 初始宽度；`vv-explorer/panel` 状态里存有合法的持久化宽度时以持久化值为准 @default 32
---@field persist_open boolean 跨 Neovim 会话恢复上次的打开状态 @default false
---@field hidden boolean 显示 dotfile（`.` 开头） @default false
---@field group_empty_dirs boolean 单链 dir 合并显示 @default true
---@field symlink_target 'direct'|'resolved'|false 文件树软链接行尾指向模式：`'direct'` 只跟一跳，`'resolved'` 显示最终目标位置，`false` 不显示指向 @default 'direct'
---@field preview boolean VSCode 风单击预览 @default true
---@field preview_debounce_ms integer 连续移动间隔阈值及尾沿防抖延迟（毫秒）；单步立即预览，0 = 始终立即 @default 138
---@field restore_main_win fun(win:integer)? explorer 关闭或 suspend 时若未确认预览（文件 / 目录 / 二进制属性）仍挂在原主窗，且预览开始前的 buffer 已失效，调用它把该窗口交还中性内容。回调在 win 所在窗口与 tabpage 的上下文中执行；缺省、报错或未能换走目标 buffer 时依次回退到 vv-dashboard（装了才用）与空白 buffer @default nil
---@field watch boolean libuv fs_event 自动刷新 @default true
---@field follow_file boolean 切换 buffer 时自动在树中展开并高亮对应文件（不抢焦点） @default true
---@field follow_file_debounce_ms integer follow_file BufEnter 防抖延迟（毫秒），用于快速 buffer 切换场景；0 = 不防抖 @default 0
---@field cwd string? 默认根目录；nil 表示打开时取 `vim.fn.getcwd()` @default nil
---@field sync_cwd_on_cd 'tab'|'global'|false `]`/`[` 切根时把 cwd 同步到新根，让 telescope / grep / `:terminal` / vv-git 跟随；`'tab'` = `tcd`（只影响 explorer 所在 tab），`'global'` = `cd`（整个 nvim），`false` = 不动 cwd @default 'tab'
---@field icon_rules VVExplorerIconRule[] 给出时整体替换默认列表 @default {}
---@field filter VVExplorerFilterConfig @default { custom = {}, max_results = 1000, debounce_threshold = 5000, debounce_max_ms = 500 }
---@field git VVExplorerGitConfig 输入可简写为布尔值，见 `VVExplorerOpts` @default { enabled = true, show_ignored = false }
---@field diagnostics VVExplorerDiagnosticsConfig 输入可简写为布尔值，见 `VVExplorerOpts` @default { enabled = true }
---@field binary VVExplorerBinaryConfig @default { intercept = true, extensions = { ... } }
---@field directory_preview VVExplorerDirectoryPreviewConfig 目录属性预览；`enabled = false` 时光标停在目录上不改变主窗。输入可简写为布尔值，见 `VVExplorerOpts` @default { enabled = true, recursive = true, scan_on_demand = true, auto_scan_max_entries = 1000, max_entries = 200000, budget_ms = 8 }
---@field image VVExplorerImageConfig 图片预览；不支持的终端或超出 `max_size_mb` 时静默退回二进制属性页。输入可简写为布尔值，见 `VVExplorerOpts` @default { enabled = true, max_size_mb = 20, max_width = false, max_height = false }
---@field execute VVExplorerExecuteConfig `X` 按文件类型执行光标文件。输入可简写为布尔值，见 `VVExplorerOpts` @default { enabled = true, confirm = true, opts = {} }
---@field trash VVExplorerTrashConfig 输入可简写为布尔值，见 `VVExplorerOpts` @default { enabled = true, max_items = 5000, warn_size_mb = 500, scan_on_open = true }
---@field clipboard VVExplorerClipboardConfig 跨 Neovim 实例共享的文件剪贴板 @default { conflict = 'prompt' }
---@field yank_notify boolean `Y` / 右键复制路径成功后是否 notify；剪贴板写入失败由 Neovim 照常报错，不受影响 @default false
---@field select_move_down boolean 多选时 Tab 切换选中后自动将光标下移一行 @default true
---@field lsp_rename_timeout_ms integer rename 与本实例 cut 粘贴时 willRenameFiles 请求的超时毫秒数（cut 粘贴整批只发一次请求，只计时一次），超时后继续执行文件移动 @default 5000
---@field global_mappings VVExplorerGlobalMappings|false 全局快捷键（整个 nvim 范围）；设 false 禁用所有 @default { toggle = '<leader>E', reveal = '<leader>e' }
---@field mappings table<string, string|false|fun(state:table)> 树 buffer 内的 normal 模式键位表，与默认表按键合并；value 可为内置 action 名、false 禁用该键、或自定义函数（接收 state） @default { ... }

---运行时依赖，不属于用户配置，不进入 `VVExplorerOpts`
---@class VVExplorerDeps
---@field state? VVStateHandle 面板持久状态容器（打开意图、宽度）；缺省注册 `vv-explorer/panel`

-- 输入类型：由 Config 派生，嵌套表各自 partial
-- git / diagnostics / directory_preview / image / execute / trash 额外接受布尔简写：
--   false = 禁用（等价于 `{ enabled = false }`，其余字段取默认值）
--   true  = 整表取默认值（与不写相同）
---@class (partial) VVExplorerFilterOpts: VVExplorerFilterConfig
---@class (partial) VVExplorerGitOpts: VVExplorerGitConfig
---@class (partial) VVExplorerDiagnosticsOpts: VVExplorerDiagnosticsConfig
---@class (partial) VVExplorerGlobalMappingsOpts: VVExplorerGlobalMappings
---@class (partial) VVExplorerBinaryOpts: VVExplorerBinaryConfig
---@class (partial) VVExplorerDirectoryPreviewOpts: VVExplorerDirectoryPreviewConfig
---@class (partial) VVExplorerImageOpts: VVExplorerImageConfig
---@class (partial) VVExplorerExecuteOpts: VVExplorerExecuteConfig
---@class (partial) VVExplorerTrashOpts: VVExplorerTrashConfig
---@class (partial) VVExplorerClipboardOpts: VVExplorerClipboardConfig
---@class (partial) VVExplorerOpts: VVExplorerConfig
---@field filter? VVExplorerFilterOpts
---@field git? VVExplorerGitOpts|boolean
---@field diagnostics? VVExplorerDiagnosticsOpts|boolean
---@field binary? VVExplorerBinaryOpts
---@field directory_preview? VVExplorerDirectoryPreviewOpts|boolean
---@field image? VVExplorerImageOpts|boolean
---@field execute? VVExplorerExecuteOpts|boolean
---@field trash? VVExplorerTrashOpts|boolean
---@field clipboard? VVExplorerClipboardOpts
---@field global_mappings? VVExplorerGlobalMappingsOpts|false

---@type VVExplorerConfig
local defaults = {
  position = 'left',
  width = 32,
  persist_open = false,
  hidden = false,
  group_empty_dirs = true,
  symlink_target = 'direct',
  preview = true,
  preview_debounce_ms = 138,
  watch = true,
  follow_file = true,
  follow_file_debounce_ms = 0,
  select_move_down = true,
  yank_notify = false,
  lsp_rename_timeout_ms = 5000,
  cwd = nil,
  sync_cwd_on_cd = 'tab',
  icon_rules = {},
  filter = { custom = {}, max_results = 1000, debounce_threshold = 5000, debounce_max_ms = 500 },
  git = { enabled = true, show_ignored = false },
  diagnostics = { enabled = true },
  binary = {
    intercept = true,
    extensions = {
      -- image
      png = true, jpg = true, jpeg = true, gif = true, webp = true, avif = true,
      bmp = true, ico = true, tiff = true, tif = true, psd = true, raw = true,
      heic = true, heif = true, svgz = true,
      -- video
      mp4 = true, mkv = true, avi = true, mov = true, wmv = true, flv = true, webm = true,
      -- audio
      mp3 = true, wav = true, flac = true, aac = true, ogg = true, wma = true, m4a = true,
      -- archive
      zip = true, tar = true, gz = true, tgz = true, bz2 = true, tbz2 = true, xz = true, txz = true,
      ['7z'] = true, rar = true, zst = true, lz4 = true, lzma = true,
      jar = true, war = true, ear = true,
      deb = true, rpm = true, dmg = true, iso = true, apk = true, ipa = true,
      -- compiled / object
      exe = true, dll = true, so = true, dylib = true, o = true, a = true, class = true, pyc = true,
      wasm = true, bin = true,
      -- font
      ttf = true, otf = true, woff = true, woff2 = true, eot = true,
      -- document (binary)
      pdf = true, doc = true, docx = true, xls = true, xlsx = true, ppt = true, pptx = true,
      -- database
      sqlite = true, db = true,
    },
  },
  directory_preview = {
    enabled = true,
    recursive = true,
    scan_on_demand = true,
    auto_scan_max_entries = 1000,
    max_entries = 200000,
    budget_ms = 8,
  },
  image = {
    enabled = true,
    max_size_mb = 20,
    max_width = false,
    max_height = false,
    zoom = true,
  },
  execute = {
    enabled = true,
    confirm = true,
    opts = {},
  },
  trash = {
    enabled = true,
    max_items = 5000,
    warn_size_mb = 500,
    scan_on_open = true,
  },
  clipboard = {
    conflict = 'prompt',
  },
  global_mappings = {
    toggle = '<leader>E',
    reveal = '<leader>e',
  },
  mappings = {
    ['<C-e>'] = 'scroll_preview_down',
    ['<C-y>'] = 'scroll_preview_up',
    ['<S-k>'] = 'scan_directory',
    ['<CR>'] = 'open',
    ['l'] = 'open',
    ['gf'] = 'open',
    ['o'] = 'system_open',
    ['<LeftRelease>'] = function(state)
      local Actions = require('vv-explorer.actions')
      local node = Actions.node_under_cursor(state)
      if node and node.is_dir then Actions.open(state) end
    end,
    ['<RightMouse>'] = function(state)
      -- 焦点在面板时右键点别的窗口也会先进这里：交还给鼠标所在窗口，否则会复制错误行的路径
      if require('vv-utils.mouse').redispatch_outside(state.win, '<RightMouse>') then return end
      local pos = vim.fn.getmousepos()
      if pos.line > 0 then
        pcall(vim.api.nvim_win_set_cursor, state.win, { pos.line, 0 })
      end
      require('vv-explorer.actions').yank_abs_path(state)
    end,
    ['h'] = 'close_node',
    ['<Right>'] = 'open',
    ['<Left>'] = 'close_node',
    ['<C-l>'] = 'chain_select_deeper',
    ['<C-h>'] = 'chain_select_shallower',
    ['.'] = 'toggle_hidden',
    ['<M-.>'] = 'toggle_hidden',
    ['I'] = 'toggle_gitignored',
    ['<M-i>'] = 'toggle_gitignored',
    ['gi'] = 'toggle_image_preview',
    ['R'] = 'refresh',
    ['Y'] = 'yank_abs_path',
    [']'] = 'cd_to',
    ['['] = 'cd_up',
    ['/'] = 'start_filter',
    ['<Esc>'] = 'escape',
    ['q'] = '__quit',
    ['g?'] = 'help',
    ['<C-x>'] = 'open_split',
    ['<C-v>'] = 'open_vsplit',
    ['gx'] = 'system_open',
    ['X'] = 'execute',
    ['a'] = 'create',
    ['d'] = 'delete',
    ['D'] = 'force_delete',
    ['r'] = 'rename',
    ['y'] = 'copy_mark',
    ['x'] = 'cut_mark',
    ['p'] = 'paste',
    ['<Tab>'] = 'toggle_select',
    ['T'] = 'trash_panel',
  },
}

---@param value any
---@return boolean
function M.is_valid_width(value)
  return type(value) == 'number' and value > 0 and value % 1 == 0
end

-- 接受布尔简写的子表：false 禁用、true 取默认，归一化后一律为完整子表
local SWITCHABLE_KEYS = { 'git', 'diagnostics', 'directory_preview', 'image', 'execute', 'trash' }

---把用户输入合并为完整配置；只在 API 边界调用一次，返回值不与 defaults 共享引用
---@param opts? VVExplorerOpts
---@return VVExplorerConfig
function M.resolve(opts)
  local config = vim.tbl_deep_extend('force', vim.deepcopy(defaults), opts or {})

  for _, key in ipairs(SWITCHABLE_KEYS) do
    local default_section = defaults[key] --[[@as table]]
    if config[key] == false then
      config[key] = vim.tbl_extend('force', vim.deepcopy(default_section), { enabled = false })
    elseif config[key] == true then
      config[key] = vim.deepcopy(default_section)
    end
  end

  local conflict = config.clipboard.conflict
  if conflict ~= 'prompt' and conflict ~= 'overwrite' and conflict ~= 'increment' then
    error("vv-explorer: clipboard.conflict must be 'prompt', 'overwrite', or 'increment'")
  end

  if type(config.yank_notify) ~= 'boolean' then
    error('vv-explorer: yank_notify must be a boolean')
  end

  local symlink_target = config.symlink_target
  if symlink_target ~= 'direct' and symlink_target ~= 'resolved' and symlink_target ~= false then
    error("vv-explorer: symlink_target must be 'direct', 'resolved', or false")
  end

  if type(config.image.enabled) ~= 'boolean' then
    error('vv-explorer: image.enabled must be a boolean')
  end
  if type(config.image.max_size_mb) ~= 'number' or config.image.max_size_mb <= 0 then
    error('vv-explorer: image.max_size_mb must be a positive number')
  end
  if config.image.max_width ~= false and not M.is_valid_width(config.image.max_width) then
    error('vv-explorer: image.max_width must be a positive integer or false')
  end
  if config.image.max_height ~= false and not M.is_valid_width(config.image.max_height) then
    error('vv-explorer: image.max_height must be a positive integer or false')
  end
  if type(config.image.zoom) ~= 'boolean' and type(config.image.zoom) ~= 'table' then
    error('vv-explorer: image.zoom must be a boolean or table')
  end
  if type(config.image.zoom) == 'table' then
    local ok, err = pcall(require('vv-utils.image').zoom.resolve_config, config.image.zoom)
    if not ok then
      local detail = tostring(err):gsub('^.-vv%-utils%.image%.zoom:%s*', '')
      error('vv-explorer: image.zoom: ' .. detail)
    end
  end

  return config
end

return M
