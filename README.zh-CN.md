<div align="center">
  <h1>vv-explorer.nvim</h1>
  <p><a href="./README.md">English</a> | 中文</p>
  <p><em>VSCode 风 Neovim 文件树 — 实时预览、终端内联图片渲染、fd 异步过滤与内置回收站</em></p>
  <p>
    <img src="https://img.shields.io/badge/Neovim-0.11+-57A143?style=flat-square&logo=neovim&logoColor=white" alt="Requires Neovim 0.11+" />
    <img src="https://img.shields.io/badge/Lua-2C2D72?style=flat-square&logo=lua&logoColor=white" alt="Lua" />
  </p>

  <video muted autoplay loop controls src="https://github.com/user-attachments/assets/d51c28c1-4d21-4d1e-9bba-12dbe13e6669" width="900" title="vv-explorer 演示"></video>

  <table>
    <tr>
      <td><img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-07-25/vv-explorer-filter.png" alt="异步过滤" width="440" /></td>
      <td><img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-07-25/vv-explorer-completion.png" alt="过滤补全" width="440" /></td>
    </tr>
    <tr>
      <td><img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-12-24/image-preview.jpg" alt="文件属性与终端内联图片预览" width="440" /></td>
      <td><img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-12-24/help-panel.png" alt="快捷键帮助" width="440" /></td>
    </tr>
  </table>

  <p>完整 Neovim 配置：<a href="https://github.com/beixiyo/dotfiles">dotfiles</a></p>
</div>

---

## 依赖

- **必须**：Neovim 0.11+、[vv-utils.nvim](https://github.com/beixiyo/vv-utils.nvim)、[vv-icons.nvim](https://github.com/beixiyo/vv-icons.nvim)
- **可选**：[mini.icons](https://github.com/echasnovski/mini.icons)（彩色图标）、[fd](https://github.com/sharkdp/fd)（`/` 过滤）、[Git](https://github.com/git/git)（状态与 `.gitignore`）
- **可选（内联图片）**：**Kitty** 或 **Ghostty** 终端（tmux 内需 `allow-passthrough on|all` + `*:RGB`）。PNG 零外部依赖原生直出；其他格式自动挑选首个已安装 CLI（`resvg` / `rsvg-convert` / `magick` / `ffmpeg` / macOS `sips`），非支持终端静默降级为属性页。

<details>
<summary>为什么要这个插件？（与 neo-tree / snacks.explorer 对比）</summary>

| | neo-tree / nvim-tree | snacks.explorer | vv-explorer |
|---|---|---|---|
| **点击交互** | 双击打开 | 双击打开 | **单击**展开/进入目录，文件走 `<CR>` / `l` |
| **实时预览** | 需额外配置或不支持 | 底部小窗预览 | `j`/`k` 即时切换防抖主窗预览，`<CR>` 固定 |
| **图片渲染** | 依赖外部插件 | 外部 / 受限 | 内置 Kitty 图形协议（`U+10EEEE`）+ 90% 交互式放大浮窗 |
| **过滤体验** | 无 / 基础 | picker 模糊匹配 | `fd` 异步索引 + fuzzy/glob/regex + 逐字高亮 + 祖先链保持 |
| **空目录折叠** | neo-tree 支持 | — | `a/b/c/` 单链合并，支持 `<C-l>`/`<C-h>` 逐段选中操作 |
| **回收站** | 依赖外部插件 | 系统回收站（无 UI） | 内置面板：恢复、异步目录统计、容量提醒 |
| **打包方式** | 插件 + plenary/nui | 全家桶同仓打包 | 拆分为独立小插件，按需安装、零第三方依赖 |

</details>

## 安装

```lua
{
  'beixiyo/vv-explorer.nvim',
  dependencies = {
    'beixiyo/vv-utils.nvim',
    'beixiyo/vv-icons.nvim',
    -- 可选：彩色文件/目录图标
    { 'echasnovski/mini.icons', opts = {} },
  },
  event = 'VimEnter', -- 仅 persist_open = true 需要启动期加载
  keys = { '<leader>e', '<leader>E' },
  ---@type VVExplorerOpts
  opts = {},
}
```

## 配置

所有选项及默认值（`git`、`diagnostics`、`directory_preview`、`image`、`execute`、`trash` 均支持直接写 `false` 禁用）：

```lua
---@type VVExplorerOpts
opts = {
  position = 'left',             -- 'left' | 'right'
  width = 32,                    -- 初始宽度；手动 resize 后由 vv-utils.state 持久化
  persist_open = false,          -- 跨 Neovim 会话恢复上次的打开/关闭状态
  hidden = false,                -- 显示 dotfile（'.' 切换）
  group_empty_dirs = true,       -- 单链空目录合并显示（如 a/b/c）
  symlink_target = 'direct',     -- 软链接指向：'direct'（一跳）| 'resolved'（最终目标）| false
  preview = true,                -- 光标移动时在主窗实时预览（不固定 buffer）
  preview_debounce_ms = 138,     -- 快速移动尾沿防抖毫秒数（0 = 始终立即）
  watch = true,                  -- libuv fs_event 自动刷新
  follow_file = true,            -- 切换 buffer 时自动在树中展开定位（不抢焦点）
  follow_file_debounce_ms = 0,   -- follow_file 的 BufEnter 防抖毫秒数
  select_move_down = true,       -- <Tab> 多选后光标自动下移一行
  yank_notify = false,           -- `Y` / 右键复制路径后是否弹出通知
  lsp_rename_timeout_ms = 5000,  -- 重命名 / 剪切粘贴时 LSP willRenameFiles 超时毫秒数
  cwd = nil,                     -- 根目录（nil = vim.fn.getcwd()）
  sync_cwd_on_cd = 'tab',        -- ']' / '[' 切根时同步 cwd：'tab'（tcd）| 'global'（cd）| false
  restore_main_win = nil,        -- 可选 fun(win: integer)，关闭属性页后的主窗恢复回调
  icon_rules = {},               -- 自定义图标规则（优先级高于 mini.icons 与内置默认）

  filter = {
    custom = {},                 -- 永久隐藏 glob，如 { 'node_modules', '.DS_Store' }
    max_results = 1000,          -- 最大结果数，防止渲染卡顿
    debounce_threshold = 5000,   -- 文件数达此阈值启用动态防抖（以下 0ms）
    debounce_max_ms = 500,       -- 动态防抖上限（毫秒）
  },

  git = {
    enabled = true,              -- 异步 git status 索引（非 git 仓库自动 no-op）
    show_ignored = false,        -- 显示 .gitignore 路径（'I' 切换）
  },

  diagnostics = {
    enabled = true,              -- 行尾显示 LSP 诊断图标与数量
  },

  binary = {
    intercept = true,            -- 拦截二进制文件显示属性页；o / gx 走系统默认程序
    extensions = {},             -- 扩展名覆盖（deep_extend；设 false 可放行）
  },

  directory_preview = {
    enabled = true,              -- 光标停在目录上时预览目录属性
    recursive = true,            -- 允许递归统计总大小与文件数
    scan_on_demand = true,       -- 大目录需按 ⇧K；false = 悬停即完整统计
    auto_scan_max_entries = 1000,-- 不超过此 entry 数自动显示总量（0 = 禁用）
    max_entries = 200000,        -- 递归统计上限（达到后显示为 "≥"）
    budget_ms = 8,               -- 单片扫描最长占用主循环的毫秒数
  },

  image = {
    enabled = true,              -- Kitty / Ghostty（含 tmux 透传）属性页内联渲染图片
    max_size_mb = 20,            -- 自动渲染/转码的最大源文件体积（MiB）
    max_width = false,           -- 最大列数（false = 跟随主窗可用宽度）
    max_height = false,          -- 最大行数（false = 跟随主窗可用高度）
    zoom = true,                 -- 点击图片弹 90% 放大浮窗（或传 { min_scale = 1.0, max_scale = 5.0 }）
  },

  execute = {
    enabled = true,              -- 按 'X' 执行光标文件（shebang 优先于扩展名）
    confirm = true,              -- 执行前弹确认框显示待运行命令
    run = nil,                   -- 可选自定义运行器 fun(cmd: string[], ctx: { path, cwd, runner })
    opts = {},                   -- 透传给 vv-utils.exec.resolve
  },

  trash = {
    enabled = true,              -- 删除时移入 ~/.local/share/vv-explorer/trash/
    max_items = 5000,            -- 超出上限自动清理最旧条目
    warn_size_mb = 500,          -- 打开 explorer 时超过此体积弹出提醒
    scan_on_open = true,         -- 启动时异步扫描回收站体积
  },

  clipboard = {
    conflict = 'prompt',         -- 粘贴冲突策略：'prompt' | 'overwrite' | 'increment'
  },

  global_mappings = {            -- 设 false 禁用全部全局键位
    toggle = '<leader>E',        -- 开关文件树
    reveal = '<leader>e',        -- 定位当前文件（已打开则关闭）
  },

  mappings = {},                 -- 树内 normal 键位（与默认合并；设 false 禁用对应键）
}
```

## 功能与配置示例

<details>
<summary><strong>图片与二进制预览</strong> — 内联渲染、交互放大浮窗、SVG 切换与放行配置</summary>

- **Kitty 图形协议（`U+10EEEE`）**：PNG 经 `t=f` 本地直读（SSH 自动切异步 `t=d` 分块），零外部依赖；其他格式异步转码并缓存至 `stdpath('cache')/vv-utils/images`：
  - SVG：`resvg` → `rsvg-convert` → `magick`/`convert`
  - WebP / AVIF：`magick`/`convert` → `ffmpeg`
  - JPEG / GIF / BMP / TIFF / ICO：`magick`/`convert` → `ffmpeg` → macOS `sips`
  - PSD / HEIC：`magick`/`convert`
- **交互式放大**：点击已渲染图片弹出 90% 居中浮窗，支持滚轮 / `+` / `-` 缩放、拖拽 / `hjkl` 平移、`0` 重置、`q` / `<Esc>` 关闭。
- **SVG 切换**：按 `gi`（或 `:VVExplorerToggleImage`）在 XML 源码与矢量图渲染之间切换。
- **外部打开**：`<CR>` / `l` 聚焦属性页；`o` / `gx` 使用系统默认程序打开。

<img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-12-24/image-zoom.jpg" alt="交互式图片放大浮窗" width="760" />

```lua
-- 关闭内置图片渲染，仅保留属性页
opts = { image = false }

-- 将图片 buffer 放行给外部插件（如 image.nvim）
opts = {
  binary = {
    extensions = {
      png = false, jpg = false, jpeg = false,
      gif = false, webp = false, avif = false,
    },
  },
}

-- 默认以图片预览 .svg，或彻底关闭二进制拦截
opts = { binary = { extensions = { svg = true, sketch = true } } }
-- opts = { binary = { intercept = false } }
```

</details>

<details>
<summary><strong>目录属性预览与主窗恢复</strong> — 真实磁盘统计与面板关闭清理</summary>

光标停在目录上时同步显示 `Items` 与 `Modified`；entry 数不超过 `auto_scan_max_entries` 时自动统计总量，大目录按 `⇧K` 触发。统计口径为真实磁盘占用（不套用 filter/`.gitignore`、不跟随 symlink），结果缓存至文件系统变更，移开光标或关闭面板立即取消在途任务。

关闭面板时会撤下临时属性页，主窗按顺序恢复：预览前原 buffer → `restore_main_win(win)` → 已安装的 [vv-dashboard](https://github.com/beixiyo/vv-dashboard.nvim) → 空白 buffer。

```lua
opts = {
  directory_preview = {
    recursive = false,         -- 仅浅层信息，不做递归统计
    -- auto_scan_max_entries = 0, -- 从不自动探测，始终等待 ⇧K
    -- scan_on_demand = false,    -- 悬停即自动递归统计
  },
  restore_main_win = function(win)
    require('my-dashboard').open() -- 回调时已聚焦到目标窗口与 tabpage
  end,
}
```

</details>

<details>
<summary><strong>异步过滤、跨实例剪贴板与回收站</strong></summary>

- **过滤（`/`）**：需安装 `fd`。按 `<S-Tab>` 切换 **fuzzy**（`matchfuzzypos`）→ **glob**（VS Code 简写、逗号组合、`!` 排除）→ **regex**（`vim.regex`）。
- **跨实例剪贴板（`y` / `x` / `p`）**：通过 `vv-utils.state` 跨 Neovim 共享，无过滤时 `<Esc>` 清除标记。目标冲突时（`prompt`）可选 `Ctrl+O`（覆盖）、`Ctrl+K`（保留两者 `name (copy)`）或 `q` / `<Esc>`（取消）。
- **回收站（`d` / `T`）**：移入 `~/.local/share/vv-explorer/trash/` 并异步补算目录体积，支持恢复面板（`:VVExplorerTrash`）。按 `D` 跳过回收站永久删除，设 `trash = false` 可完全禁用。

</details>

<details>
<summary><strong>执行文件（X）、自定义图标与拖拽复制</strong></summary>

**执行（`X`）** 按 **shebang > 扩展名** 解析运行器（默认覆盖 `sh/bash/zsh/fish`、`ts/tsx`、`js`、`py`、`lua`、`rb`、`pl`、`php` 等），执行前确认：

```lua
opts = {
  execute = {
    confirm = true,                -- 设 false 跳过确认弹窗
    run = function(cmd, ctx)       -- 默认开原生分屏终端
      require('tools.term').run(cmd, ctx.cwd)
    end,
    opts = {                       -- 透传给 vv-utils.exec.resolve
      runners = {
        ts = { { 'bun', 'run' }, { 'tsx' } },
        rb = { { 'ruby' } },
      },
    },
  },
  icon_rules = {                   -- 优先级：icon_rules > mini.icons > 内置默认
    { glob = '**/*.{test,spec}.{ts,tsx}', icon = '', hl = 'DiagnosticOk' },
    { glob = '.env*',                     icon = '', hl = 'WarningMsg' },
    { pattern = '^README',                icon = '', hl = 'Title', scope = 'file' }, -- 'file' | 'directory' | 'any'
  },
}
```

**拖拽复制**：从 Finder / 文件管理器拖入文件或目录即可安全复制（同名自动改为 `name (copy)`，绝不覆盖）：

- **Kitty ≥ 0.47（未套 tmux）**：按鼠标松手落点目录复制并实时高亮目标行（OSC 72）。
- **tmux / 其他终端**：自动降级为复制到光标目录（bracketed paste；可用 `require('vv-utils.drop').setup({ kitty_dnd = false })` 关闭 OSC 72）。

</details>

<details>
<summary><strong>外部集成：外部选择器与切根事件</strong></summary>

- **外部选择器**：在树窗内确认搜索结果后调用 `require('vv-explorer').prepare_open()` 清理临时预览并获取主窗口 ID（不可用时返回 `nil`）。
- **切根事件**：`]` / `[` 切根时广播 `VVExplorerRootChanged`，供持有独立根路径的面板（如 `vv-git`）同步：

```lua
vim.api.nvim_create_autocmd('User', {
  pattern = 'VVExplorerRootChanged',
  callback = function(args)
    local root = args.data.root
  end,
})
```

</details>

## 键位与命令

<details>
<summary><strong>树内键位</strong>（在树内按 <code>g?</code> 可随时查看帮助）</summary>

| 键 | 动作 | 说明 |
|---|---|---|
| `<CR>` / `l` / `→` | `open` | 打开文件 / 展开收起目录 |
| `h` / `←` | `close_node` | 收起目录 / 跳到父目录 |
| `↑` / `↓` | 移动 | 同 `k` / `j`（含首尾绕回） |
| 单击 | — | 展开/收起目录（文件走预览） |
| 右键 / `Y` | `yank_abs_path` | 复制绝对路径（多选时复制全部） |
| `<C-l>` / `<C-h>` | 折叠链选段 | 在合并目录链 `a/b/c` 中往深 / 往浅选段 |
| `]` / `[` | `cd_to` / `cd_up` | 设为根目录 / 返回上级 |
| `/` | `start_filter` | 打开异步过滤提示框 |
| `<Esc>` / `q` | `escape` / `__quit` | 清过滤 → 清选区与剪贴板 → 关树 |
| `.` / `<M-.>` | `toggle_hidden` | 切换 dotfile 显隐 |
| `I` / `<M-i>` | `toggle_gitignored` | 切换 `.gitignore` 显隐 |
| `gi` | `toggle_image_preview` | 切换 `.svg` 预览模式（XML 源码 ↔ 矢量图） |
| `R` | `refresh` | 强制刷新 |
| `<C-x>` / `<C-v>` | `open_split` / `open_vsplit` | 水平 / 垂直分屏打开 |
| `o` / `gx` | `system_open` | 用系统文件管理器 / 默认程序打开 |
| `X` | `execute` | 在终端中执行文件 |
| `a` / `r` | `create` / `rename` | 新建（尾随 `/` 为目录）/ 重命名 |
| `d` / `D` | `delete` / `force_delete` | 移入回收站 / 永久删除 |
| `y` / `x` / `p` | `copy` / `cut` / `paste` | 跨实例复制、剪切与粘贴 |
| `<Tab>` | `toggle_select` | 切换多选 |
| `⇧K` | `scan_directory` | 统计并缓存光标目录总大小 |
| `T` | `trash_panel` | 打开回收站面板 |
| `<C-e>` / `<C-y>` | 滚动预览 | 滚动主窗口预览 |
| `g?` | `help` | 打开键位帮助浮窗 |

**折叠空目录链选段**：`group_empty_dirs = true` 时 `test/n1/n2` 默认作用于最深段；按 `<C-h>` / `<C-l>` 高亮更浅 / 更深层级后，`a`/`d`/`D`/`r`/`y`/`x`/`p` 即作用于所选段（离开该行自动复位）。

</details>

<details>
<summary><strong>过滤提示框与回收站面板键位</strong></summary>

**过滤提示框**：`<S-Tab>` 切模式（`fuzzy` → `glob` → `regex`）· `<C-n>`/`<C-p>` 下/上一个匹配 · `<C-x>`/`<C-v>` 分屏打开 · `<CR>` 提交 · `<Esc>`/`q` 取消。

**回收站面板**：`r`/`<CR>` 恢复 · `d` 永久删除 · `D` 清空回收站 · `q`/`<Esc>` 关闭。

</details>

<details>
<summary><strong>命令与高亮组</strong></summary>

**命令**：`:VVExplorerToggle` · `:VVExplorerOpen` · `:VVExplorerClose` · `:VVExplorerReveal` · `:VVExplorerFocus` · `:VVExplorerTrash` · `:VVExplorerExecute` · `:VVExplorerToggleImage`

**高亮组**（均以 `default = true` 注册，`ColorScheme` 后自动重挂，默认链接标准组跟随主题）：

| 组 | 用途 | 默认链接 |
|---|---|---|
| `VVExplorerMatch` | 过滤模糊命中字符 | `Search` |
| `VVExplorerChainSelected` | 折叠链 `<C-l>`/`<C-h>` 选中段 | `CurSearch` |
| `VVExplorerDropTarget` | 拖拽经过时的目标目录行 | `PmenuSel` |
| `VVExplorerSymlink` | 有效软链接行尾 `→ target` | `Comment` |
| `VVExplorerSymlinkBroken` | 失效/成环软链接 | `DiagnosticError` |

</details>

<details>
<summary><strong>开发测试</strong></summary>

```sh
./tests/run.sh [literal-filter]
```

需 Unix-like 系统、Neovim 0.12+、Git 与 `vv-utils.nvim` 源码（完整套件另需 `rg`、`fd`、`vv-icons.nvim`、`vv-bufferline.nvim`；可通过 `VV_UTILS` / `VV_ICONS` / `VV_BUFFERLINE` / `NVIM_BIN` 覆盖）。详见 [共享测试说明](https://github.com/beixiyo/vv-utils.nvim/blob/main/dev/test/README.zh-CN.md)。

</details>

## License

MIT
