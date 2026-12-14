<div align="center">
  <h1>vv-explorer.nvim</h1>
  <p><a href="./README.md">English</a> | 中文</p>
  <video muted autoplay loop controls src="https://github.com/user-attachments/assets/d51c28c1-4d21-4d1e-9bba-12dbe13e6669" width="900" title="vv-explorer 演示"></video>
  <img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-07-25/vv-explorer.png" alt="vv-explorer 演示" width="600" />
  <table>
    <tr>
      <td><img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-07-25/vv-explorer-filter.png" alt="异步过滤" width="440" /></td>
      <td><img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-07-25/vv-explorer-completion.png" alt="过滤补全" width="440" /></td>
    </tr>
    <tr>
      <td><img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-07-25/vv-explorer-fileinfo.png" alt="目录信息" width="440" /></td>
      <td><img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-07-25/vv-explorer-help.png" alt="快捷键帮助" width="440" /></td>
    </tr>
  </table>
  <p>想要我的 Neovim 配置？查看 <a href="https://github.com/beixiyo/dotfiles">dotfiles</a></p>
  <em>VSCode 风的 Neovim 文件树 — 实时预览、fd 异步过滤、回收站、零第三方依赖</em>
  <p>
    <img src="https://img.shields.io/badge/Neovim-0.11+-57A143?style=flat-square&logo=neovim&logoColor=white" alt="Requires Neovim 0.11+" />
    <img src="https://img.shields.io/badge/Lua-2C2D72?style=flat-square&logo=lua&logoColor=white" alt="Lua" />
  </p>
</div>

---

## 依赖

- **必须**：[vv-utils.nvim](https://github.com/beixiyo/vv-utils.nvim) — 共享 fs/git/UI 工具库
- **必须**：[vv-icons.nvim](https://github.com/beixiyo/vv-icons.nvim) — 共享图标注册表
- **可选**：[mini.icons](https://github.com/echasnovski/mini.icons) — 彩色文件/目录图标
- **可选**：[fd](https://github.com/sharkdp/fd) — 仅 `/` 过滤功能需要
- **可选**：[Git](https://github.com/git/git) — 启用 Git 状态、忽略文件识别与 Git 感知过滤

## 为什么要这个插件

| | neo-tree / nvim-tree | snacks.explorer | vv-explorer |
|---|---|---|---|
| **打开方式** | 双击打开（默认）| 双击打开 | **单击**即展开 / 进入目录，符合直觉（文件仍走键盘 `<CR>` / `l`） |
| **实时预览** | 需额外配置或不支持 | 底部小窗预览，过小难看清 | `j`/`k` 移动即时切换文件防抖预览，`<CR>` 固定 |
| **过滤体验** | 无 / 基础 | picker 模糊匹配 | fd 异步索引 + 三模式（fuzzy / glob / regex）+ 逐字高亮 + 祖先链保持 |
| **空目录折叠** | neo-tree 支持 | — | 支持，`a/b/c/` 单链合并显示 |
| **回收站** | 依赖额外插件 | 系统回收站（`trash=true`，无面板 / 恢复 UI）| 内置面板：恢复、大小警告、浏览 UI |
| **打包方式** | 独立插件 + plenary / nui | 全家桶：与 dashboard / picker / notifier 等**同仓打包**，装一个带一堆 | 拆成独立小插件（vv-explorer / vv-utils / vv-icons），按需装、零第三方依赖 |
| **多 source** | buffers / git_status / ... | picker 多源（本就是 picker） | 只做文件树，全 repo picker 交给 Telescope / fzf |

## 安装

```lua
{
  'beixiyo/vv-explorer.nvim',
  dependencies = {
    'beixiyo/vv-utils.nvim',
    'beixiyo/vv-icons.nvim',
    -- 可选：彩色文件图标
    { 'echasnovski/mini.icons', opts = {} },
  },
  event = 'VimEnter', -- persist_open 要在未按快捷键时自动恢复，需要启动期加载
  keys = { '<leader>e', '<leader>E' },
  ---@type VVExplorerOpts
  opts = {},
}
```

## 配置

所有选项及默认值：

```lua
---@type VVExplorerOpts
opts = {
  position = 'left',           -- 'left' | 'right'
  width = 32,                  -- 初始宽度；手动 resize 后由 vv-utils.state 持久化
  persist_open = false,        -- 设 true 时在下次 Neovim 会话恢复上次的打开/关闭状态
  hidden = false,              -- 显示 dotfile（'.' 键切换）
  group_empty_dirs = true,     -- 单链目录合并
  symlink_target = 'direct',   -- 文件树软链接指向：'direct'（一跳）| 'resolved'（最终位置）| false
  preview = true,              -- 不打开自动预览
  watch = true,                -- libuv fs_event 自动刷新
  select_move_down = true,     -- Tab 多选后自动将光标下移一行
  yank_notify = false,         -- `Y` / 右键复制路径成功后是否提示；剪贴板出错始终报错
  cwd = nil,                   -- 根目录（nil = vim.fn.getcwd()）
  sync_cwd_on_cd = 'tab',      -- ']' / '[' 切根时同步 cwd：'tab'（tcd）| 'global'（cd）| false
  icon_rules = {},             -- 自定义图标规则

  filter = {
    custom = {},               -- 永久隐藏 glob，如 { 'node_modules', '.DS_Store' }
    max_results = 1000,        -- 最大搜索结果数，避免渲染卡死
    debounce_threshold = 5000, -- 文件数达到此阈值时开始动态防抖（以下 0ms）
    debounce_max_ms = 500,     -- 防抖延迟的最高封顶值（毫秒）
  },

  git = {
    enabled = true,            -- 异步 git status 索引（非 git 仓库自动 no-op）
    show_ignored = false,      -- 显示 .gitignore 命中的路径（'I' 键切换）
  },

  diagnostics = {
    enabled = true,            -- LSP 诊断行尾图标 + 数量（vv-icons + Diagnostic* 颜色）
  },

  binary = {
    intercept = true,          -- 预览文件属性；o/gx 使用系统默认程序
    extensions = {             -- 内容探测的扩展名覆盖（小写 key）
      -- 默认含：图片（png/jpg/gif/webp/…）、视频（mp4/mkv/mov/…）、
      -- 音频（mp3/wav/flac/…）、压缩包（zip/tar/gz/7z/…）、
      -- 编译产物（exe/dll/so/o/…）、字体（ttf/otf/woff/…）、
      -- 二进制文档（pdf/docx/xlsx/pptx/…）、数据库（sqlite/db）
    },
  },

  directory_preview = {
    enabled = true,            -- 光标停在目录上时预览目录属性
    recursive = true,          -- 允许递归统计总大小与文件数
    scan_on_demand = true,     -- 大目录需按 ⇧K；false = 预览时始终完整统计
    auto_scan_max_entries = 1000, -- 目录树不超过此 entry 数时自动显示总量；0 = 禁用
    max_entries = 200000,      -- 递归统计的 entry 上限，达到后显示为「至少」
    budget_ms = 8,             -- 递归统计单片最长占用主线程的毫秒数
  },

  trash = {
    enabled = true,            -- 删除时移入回收站而非真删
    max_items = 5000,          -- 回收站最大条目数，超出自动清理最旧的
    warn_size_mb = 500,        -- 打开 explorer 时若超过此大小则弹警告
    scan_on_open = true,       -- 启动时异步扫描回收站大小
  },

  clipboard = {
    conflict = 'prompt',       -- 'prompt' | 'overwrite' | 'increment'
  },

  global_mappings = {          -- 设 false 禁用全部全局键位
    toggle = '<leader>E',      -- 打开/关闭文件树（简单 Toggle）
    reveal = '<leader>e',      -- 定位当前文件（若已打开则 Toggle）
  },

  mappings = { ... },          -- 树内 buffer 键位（见下方键位表）
}
```

### 跨实例文件剪贴板

`y` / `x` 会把绝对路径保存到 `vv-utils.state`，因此可以在另一个 Neovim 实例中按 `p` 粘贴。已打开的 explorer 面板会订阅这份共享状态，所以另一个实例消费记录后，无需切换焦点便会移除复制标记。复制记录会在首次成功粘贴后或所属 Neovim 退出时清除；剪切记录只在对应路径移动成功后移除。没有激活过滤时，`<Esc>` 会清除共享剪贴板

目标已存在时，默认 `prompt` 策略打开包含三个固定动作的 Modal。界面文本统一使用英文：

- `Ctrl+O` — **Overwrite**：完整替换既有文件或目录
- `Ctrl+K` — **Keep Both**：依次生成 `name (copy)`、`name (copy 2)`
- `q` / `Esc` — **Cancel**：不修改文件系统

将 `clipboard.conflict` 设为 `overwrite` 或 `increment` 可以跳过 Modal，始终使用对应策略

批量复制只要有一项成功，就会清除整条复制记录，即使其他项失败；失败原因仍会提示。全部失败时保留记录。批量剪切部分成功时只保留失败项

### 过滤（`/` 键触发）

需要 [`fd`](https://github.com/sharkdp/fd) 外部命令。三种搜索模式通过 `<S-Tab>` 切换：

| 模式 | 引擎 | 说明 |
|------|------|------|
| **fuzzy** | `vim.fn.matchfuzzypos` | 逐字位置高亮（默认） |
| **glob** | `vv-utils.glob` + `vim.glob.to_lpeg` | VS Code 风格简写；支持任意深度路径、`./` 锚定、逗号组合与 `!` 排除 |
| **regex** | `vim.regex` | Vim 正则表达式 |

### 回收站

删除的文件移入 `~/.local/share/vv-explorer/trash/`，附带元数据（原始路径、时间、大小）用于恢复。按 `T` 或 `:VVExplorerTrash` 打开回收站面板

目录的大小在移入后异步统计再补写进元数据，移入本身不等待统计；统计完成前面板的大小列显示 `—`，算完后原地更新；统计中途退出 Neovim 的条目在下次打开面板时补跑

| 选项 | 默认值 | 说明 |
|------|--------|------|
| `trash.enabled` | `true` | `false` = 真删（不走回收站） |
| `trash.max_items` | `5000` | 超出时自动清理最旧条目 |
| `trash.warn_size_mb` | `500` | 打开 explorer 时异步扫描，超过则弹通知 |
| `trash.scan_on_open` | `true` | 是否启用启动时扫描 |

设 `trash = false` 可完全禁用回收站

### 二进制文件拦截

`<CR>` / `l` 和 `<C-x>` / `<C-v>` 只聚焦该视图，不额外创建分屏；`o` / `gx` 才使用系统默认程序打开文件

```lua
-- 放行图片（未来 nvim 原生支持图片预览时）
opts = {
  binary = {
    extensions = {
      png = false, jpg = false, jpeg = false,
      gif = false, webp = false, avif = false,
    },
  },
}

-- 完全关闭拦截
opts = { binary = { intercept = false } }

-- 增加自定义扩展名
opts = { binary = { extensions = { sketch = true } } }
```

`extensions` 走 `vim.tbl_deep_extend`，只需写要覆盖的 key，不必重写整张表

### 目录属性预览

光标停在目录上时，主窗显示该目录的属性，而不是保持上一个文件：

```
Directory

Path: ~/Documents/code/frontend
Items: 42 (38 dirs, 4 files)
Modified: 2026-08-07 14:22

Total size: 13.9 GiB (14,972,003,328 bytes)
Total files: 892,993
Total dirs: 142,035
```

`Items` 与 `Modified` 是同步读出来的，光标一停就有

默认会自动计算 entry 数不超过 `auto_scan_max_entries` 的小目录

大目录保留 `⇧K` 提示，等待手动计算

几个必须知道的口径：

- **不遵守 filter / gitignore**，统计的是磁盘真实占用，数字与 `du -sh` 对得上，包含 `node_modules`、`.git` 和被隐藏的文件
- **不跟随 symlink**，链接只算它自身的大小，指向祖先目录也不会成环
- 达到 `max_entries` 会停下并显示为 `≥`，避免在超大目录上无止境地遍历
- 光标移开目录、按 `<CR>` 打开文件、关闭面板都会**物理取消**在途统计，不是只丢弃结果
- 跑完的结果会缓存到下次文件系统变化（`watch` 的 fs_event 一触发就整体作废），回到同一目录不再重扫
- **关闭面板会把属性页一起撤下。** 属性页是一次性 scratch，不是你的内容，主窗不会停在一张过期的属性页上。恢复顺序依次是：预览链开始前主窗显示的 buffer → `restore_main_win` 放进去的内容 → 已安装的 [vv-dashboard](https://github.com/beixiyo/vv-dashboard.nvim) → 空白 buffer。二进制属性页同样适用

```lua
-- 只要浅层信息，不做递归统计
opts = { directory_preview = { recursive = false } }

-- 完全不自动探测，始终等待 ⇧K
opts = { directory_preview = { auto_scan_max_entries = 0 } }

-- 恢复旧行为：光标停在目录上就自动递归统计
opts = { directory_preview = { scan_on_demand = false } }

-- 完全关闭：光标停在目录上时主窗保持不变
opts = { directory_preview = false }

-- 装了 vv-dashboard 会自动接入；只有想交给别的东西时才需要配置
-- 回调执行时目标窗口已是当前窗口与 tabpage，「在当前窗口打开」类的回调会落在正确位置
-- 回调没换走内容时依次回退到 vv-dashboard 与空白 buffer
opts = {
  restore_main_win = function(win)
    require('my-dashboard').open()
  end,
}
```

### 执行文件（`X` 键）

按文件类型决定如何执行：**shebang > 扩展名优先级**（命令解析走 `vv-utils.exec.resolve`，取首个 `executable()` 的运行器）。默认 `confirm = true` 会先弹确认框显示将运行的命令

```lua
opts = {
  execute = {
    enabled = true,
    confirm = true,           -- 执行前确认（显示命令）；设 false 跳过
    -- 自定义运行器：默认开原生分屏终端；可改成浮动终端等
    run = function(cmd, ctx)  -- ctx = { path, cwd, runner }
      require('tools.term').run(cmd, ctx.cwd)
    end,
    -- 透传给 vv-utils.exec.resolve：增减扩展名 / 改优先级
    opts = {
      runners = {
        ts = { { 'bun', 'run' }, { 'tsx' } },  -- ts 优先 bun，其次 tsx
        rb = { { 'ruby' } },
      },
    },
  },
}
```

默认覆盖 `sh/bash/zsh/fish · ts/tsx/mts/cts · js/mjs/cjs · py · lua · rb · pl · php`，以及任何带可用 shebang 的文件

### 自定义图标规则

```lua
icon_rules = {
  { glob = '**/*.{test,spec}.{ts,tsx}', icon = '', hl = 'DiagnosticOk' },
  { glob = '.env*',                     icon = '', hl = 'WarningMsg' },
  { pattern = '^README',                icon = '', hl = 'Title', scope = 'file' },
}
```

`scope`：`'file'` / `'directory'` / `'any'`（默认）。优先级：icon_rules > mini.icons > 内置默认

### 外部选择器

从树窗发起搜索时，在确认打开后调用 `require('vv-explorer').prepare_open()`。它撤销临时预览并返回可复用的主窗口 ID；当前不在树窗或没有可用主窗时返回 `nil`。取消搜索时无需调用

### 对外事件

`]` / `[` 切根时广播此事件，供持有自己根路径的面板（vv-git 等）跟随 —— 这类面板在打开时就把根读进自己的状态，之后不再看 `getcwd()`，光靠 `sync_cwd_on_cd` 够不着它们：

```lua
vim.api.nvim_create_autocmd('User', {
  pattern = 'VVExplorerRootChanged',
  callback = function(args)
    local root = args.data.root
  end,
})
```

## 键位

### 树内

| 键 | 动作 | 说明 |
|----|------|------|
| `<CR>` / `l` / `→` | `open` | 打开文件 / 切换目录展开（`→` 同 `l`） |
| `↑` / `↓` | 移动 | 等同 `k` / `j`（上下，含首尾绕回） |
| 单击 | 展开/收起目录 | 文件不动，走预览 |
| 右键 | `yank_abs_path` | 复制绝对路径到剪贴板 |
| `h` / `←` | `close_node` | 关闭目录 / 跳到父目录（`←` 同 `h`） |
| `<C-l>` / `<C-h>` | 折叠链选段 | 折叠空目录链行上往深 / 往浅选中目标层级（见下方「折叠空目录链选段」） |
| `]` | `cd_to` | 进入：把光标目录设为根 |
| `[` | `cd_up` | 返回上级 |
| `/` | `start_filter` | 打开过滤提示框 |
| `<Esc>` | `escape` | 清 filter → 清选区 + 剪贴板标记（一起清）→ 关树 |
| `q` | `__quit` | 清 filter 或关树 |
| `.` / `<M-.>` | `toggle_hidden` | 切换 dotfile 显隐 |
| `I` / `<M-i>` | `toggle_gitignored` | 切换 gitignored 显隐 |
| `R` | `refresh` | 强制刷新 |
| `Y` | `yank_abs_path` | 复制绝对路径（多选时复制所有） |
| `<C-x>` | `open_split` | 水平分屏打开 |
| `<C-v>` | `open_vsplit` | 垂直分屏打开 |
| `o` / `gx` | `system_open` | 系统工具打开：目录→文件管理器，文件→默认程序 |
| `X` | `execute` | 按文件类型执行（确认后跑在终端） |
| `a` | `create` | 新建文件（尾随 `/` 为目录） |
| `d` | `delete` | 移入回收站（带确认）；回收站禁用时永久删除 |
| `D` | `force_delete` | 跳过回收站并永久删除（带确认） |
| `r` | `rename` | 重命名 |
| `y` | `copy_mark` | 标记复制 |
| `x` | `cut_mark` | 标记剪切 |
| `p` | `paste` | 粘贴到光标目录 |
| 拖拽 | — | 从文件管理器拖文件/文件夹进来复制（详见下方「拖拽落点」） |
| `<Tab>` | `toggle_select` | 切换多选 |
| `⇧K` | `scan_directory` | 计算并缓存光标目录的递归总量 |
| `T` | `trash_panel` | 打开回收站面板 |
| `<C-e>` / `<C-y>` | 滚动预览 | 滚动主窗口预览 |
| `g?` | `help` | 键位帮助浮窗 |

### 折叠空目录链选段（chain segment）

`group_empty_dirs = true` 时单链空目录（如 `test/n1/n2`）合并成一行，操作默认作用于**最深段**。用 `<C-l>` / `<C-h>` 往深 / 往浅选中某一层（高亮显示），之后 `a` / `d` / `D` / `r` / `y` / `x` / `p` 都作用于**所选层级**：

```
test/n1/n2   ← 默认（最深段）
test/n1      ← <C-h> 一次
test         ← 再一次
```

- 未选时 = 最深段（同原行为）；`a` 创建预填到所选层级，不用退格；光标离开该行自动复位
- 导航 `l` / `h` / `<CR>` / `←` / `→` 始终作用整行，不受选段影响
- 部分终端 `<C-h>` 被当 `<BS>`、往浅失效，属终端限制，可改用 `<C-l>`

### 拖拽落点（drag-and-drop）

从系统文件管理器（Finder 等）把**文件 / 文件夹**拖进 explorer 窗口即复制进来。支持多选、文件夹（递归复制）

两种模式，**按环境自动选择**：

| 环境 | 行为 |
|------|------|
| **kitty ≥ 0.47 且 nvim 不挂 tmux** | VSCode 风：按**鼠标松手的落点目录**复制，拖拽经过时**实时高亮**目标目录行（走 kitty DnD 协议 OSC 72） |
| **tmux / 其它终端** | 自动降级：复制到**键盘光标所在目录**、无高亮（走 bracketed paste）。tmux 不透传入站 OSC 72，这是 tmux 的限制，非本插件可绕过 |

- **安全**：目标已存在同名文件/目录时**自动改名** `xxx (copy)` / `xxx (copy 2)`，**绝不覆盖或删除**任何已存在内容
- **为何落点需脱 tmux**：落点坐标由终端经 OSC 72 上报，tmux 作为中间终端模拟器不转发该入站序列（kitty DnD 协议留有 `i=` 多路复用器字段，需 tmux 侧实现，目前尚无）。无坐标时退回光标目录方案
- 关闭落点协议、只保留粘贴回退：`require('vv-utils.drop').setup({ kitty_dnd = false })`

### 过滤提示框

| 键 | 动作 |
|----|------|
| `<S-Tab>` | 切换搜索模式（fuzzy → glob → regex） |
| `<C-n>` / `<C-p>` | 跳到下/上一个匹配 |
| `<C-x>` / `<C-v>` | 以 split / vsplit 打开匹配 |
| `<CR>` | 提交（跳到首个匹配） |
| `<Esc>` / `q` | 取消过滤 |

### 回收站面板

| 键 | 动作 |
|----|------|
| `r` / `<CR>` | 恢复到原路径 |
| `d` | 永久删除条目 |
| `D` | 清空回收站（带确认） |
| `q` / `<Esc>` | 关闭 |

## 命令

| 命令 | 说明 |
|------|------|
| `:VVExplorerToggle` | 打开/关闭文件树 |
| `:VVExplorerOpen` | 打开文件树 |
| `:VVExplorerClose` | 关闭文件树 |
| `:VVExplorerReveal` | 在树里定位当前文件 |
| `:VVExplorerFocus` | 聚焦到树窗口 |
| `:VVExplorerTrash` | 打开回收站面板 |

## 高亮组

所有高亮组都以 `default = true` 注册，`ColorScheme` 后自动重新挂载；在主题或配置里直接 `vim.api.nvim_set_hl(0, '<组名>', {...})` 即可覆盖。以下组不写死颜色，默认链接到标准组，跟随当前主题：

| 组 | 用途 | 默认链接 |
|----|------|----------|
| `VVExplorerMatch` | 过滤时模糊匹配命中的字符 | `Search` |
| `VVExplorerChainSelected` | 折叠空目录链中 `<C-l>` / `<C-h>` 选中的层级 | `CurSearch` |
| `VVExplorerDropTarget` | 拖拽经过时的落点目录行底色 | `PmenuSel` |
| `VVExplorerSymlink` | 树中有效软链接行尾的 `→ target` 指向 | `Comment` |
| `VVExplorerSymlinkBroken` | 树中失效/成环软链接的名称、图标与指向 | `DiagnosticError` |

## License

MIT

## 开发测试

```sh
./tests/run.sh [literal-filter]
```

要求 Unix-like 系统、Neovim 0.12+、Git、POSIX shell 和已有的 `vv-utils.nvim` 源码；可用 `VV_UTILS`、`NVIM_BIN` 覆盖发现与可执行文件。完整套件还需要 `rg`、`fd` 及已有的 `vv-icons.nvim` / `vv-bufferline.nvim` 源码（可用 `VV_ICONS` / `VV_BUFFERLINE` 覆盖）。Bufferline 是集成 fixture，不是生产必需依赖

共享入口使用隔离 child，不加载个人配置。依赖发现、CI 检出与隔离契约见 [共享测试说明](https://github.com/beixiyo/vv-utils.nvim/blob/main/dev/test/README.zh-CN.md)。Headless 不替代真实 TUI 验证；CI 需设置外层 job timeout
