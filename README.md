<div align="center">
  <h1>vv-explorer.nvim</h1>
  <p>English | <a href="./README.zh-CN.md">中文</a></p>
  <p><em>A VS Code-style Neovim file tree with live preview, inline image rendering, async fd filtering, and built-in trash</em></p>
  <p>
    <img src="https://img.shields.io/badge/Neovim-0.11+-57A143?style=flat-square&logo=neovim&logoColor=white" alt="Requires Neovim 0.11+" />
    <img src="https://img.shields.io/badge/Lua-2C2D72?style=flat-square&logo=lua&logoColor=white" alt="Lua" />
  </p>

  <video muted autoplay loop controls src="https://github.com/user-attachments/assets/d51c28c1-4d21-4d1e-9bba-12dbe13e6669" width="900" title="vv-explorer demo"></video>

  <table>
    <tr>
      <td><img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-07-25/vv-explorer-filter.png" alt="Asynchronous filter" width="440" /></td>
      <td><img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-07-25/vv-explorer-completion.png" alt="Filter completion" width="440" /></td>
    </tr>
    <tr>
      <td><img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-12-24/image-preview.jpg" alt="Inline image and file info preview" width="440" /></td>
      <td><img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-12-24/help-panel.png" alt="Keymap help" width="440" /></td>
    </tr>
  </table>

  <p>Full Neovim setup: <a href="https://github.com/beixiyo/dotfiles">dotfiles</a></p>
</div>

---

## Requirements

- **Required**: Neovim 0.11+, [vv-utils.nvim](https://github.com/beixiyo/vv-utils.nvim), [vv-icons.nvim](https://github.com/beixiyo/vv-icons.nvim)
- **Optional**: [mini.icons](https://github.com/echasnovski/mini.icons) (colored icons), [fd](https://github.com/sharkdp/fd) (`/` filtering), [Git](https://github.com/git/git) (status & `.gitignore`)
- **Optional (inline images)**: **Kitty** or **Ghostty** (in tmux: `allow-passthrough on|all` + `*:RGB`). PNG works natively with zero external tools; other formats auto-pick the first installed CLI (`resvg` / `rsvg-convert` / `magick` / `ffmpeg` / macOS `sips`). Unsupported terminals silently degrade to the metadata sheet.

<details>
<summary>Why vv-explorer? (Comparison with neo-tree / snacks.explorer)</summary>

| | neo-tree / nvim-tree | snacks.explorer | vv-explorer |
|---|---|---|---|
| **Click behavior** | Double-click | Double-click | **Single click** expands/enters directories; files open via `<CR>` / `l` |
| **Live preview** | Extra setup or unsupported | Small bottom preview | `j`/`k` switches debounced main-window preview; `<CR>` pins it |
| **Inline images** | External plugin | External / limited | Built-in Kitty graphics protocol (`U+10EEEE`) + 90% interactive zoom modal |
| **Filtering** | None / basic | Picker fuzzy match | Async `fd` index + fuzzy/glob/regex + char highlights + ancestor chains |
| **Empty-dir grouping** | neo-tree only | — | `a/b/c/` merged with `<C-l>`/`<C-h>` segment selection |
| **Trash** | External plugin | System trash (no UI) | Built-in restore panel, async dir sizing, and size warnings |
| **Packaging** | Plugin + plenary/nui | All-in-one suite | Modular (`vv-explorer` / `vv-utils` / `vv-icons`), zero third-party deps |

</details>

## Installation

```lua
{
  'beixiyo/vv-explorer.nvim',
  dependencies = {
    'beixiyo/vv-utils.nvim',
    'beixiyo/vv-icons.nvim',
    -- Optional: colored file/directory icons
    { 'echasnovski/mini.icons', opts = {} },
  },
  event = 'VimEnter', -- Needed only when persist_open = true
  keys = { '<leader>e', '<leader>E' },
  ---@type VVExplorerOpts
  opts = {},
}
```

## Configuration

All options and defaults (`git`, `diagnostics`, `directory_preview`, `image`, `execute`, `trash` also accept `false` to disable):

```lua
---@type VVExplorerOpts
opts = {
  position = 'left',             -- 'left' | 'right'
  width = 32,                    -- Initial width; manual resize is persisted via vv-utils.state
  persist_open = false,          -- Restore previous open/closed state across Neovim sessions
  hidden = false,                -- Show dotfiles (toggle with '.')
  group_empty_dirs = true,       -- Merge single-child directory chains (e.g. a/b/c)
  symlink_target = 'direct',     -- Symlink suffix: 'direct' (1 hop) | 'resolved' (final) | false
  preview = true,                -- Live preview in main window without opening buffer
  preview_debounce_ms = 138,     -- Trailing debounce during fast cursor movement (0 = immediate)
  watch = true,                  -- Auto-refresh via libuv fs_event
  follow_file = true,            -- Auto-reveal active buffer in tree without stealing focus
  follow_file_debounce_ms = 0,   -- Debounce for follow_file on BufEnter
  select_move_down = true,       -- Move cursor down one row after <Tab> selection
  yank_notify = false,           -- Notify after `Y` / right-click copies path
  lsp_rename_timeout_ms = 5000,  -- Timeout for LSP willRenameFiles on rename / cut-paste
  cwd = nil,                     -- Root directory (nil = vim.fn.getcwd())
  sync_cwd_on_cd = 'tab',        -- Sync cwd on ']' / '[': 'tab' (tcd) | 'global' (cd) | false
  restore_main_win = nil,        -- Optional fun(win: integer) fallback when closing preview sheets
  icon_rules = {},               -- Custom icon rules (overrides mini.icons and built-in defaults)

  filter = {
    custom = {},                 -- Permanently hidden globs, e.g. { 'node_modules', '.DS_Store' }
    max_results = 1000,          -- Result cap to prevent rendering stalls
    debounce_threshold = 5000,   -- Enable dynamic debounce above this file count (0 ms below)
    debounce_max_ms = 500,       -- Max dynamic debounce delay (ms)
  },

  git = {
    enabled = true,              -- Async git status index (no-op outside Git repos)
    show_ignored = false,        -- Show .gitignore paths (toggle with 'I')
  },

  diagnostics = {
    enabled = true,              -- Trailing LSP diagnostic icon + count
  },

  binary = {
    intercept = true,            -- Show metadata sheet instead of raw bytes; open externally via o/gx
    extensions = {},             -- Deep-merged extension overrides (set false to pass through)
  },

  directory_preview = {
    enabled = true,              -- Show directory attributes when hovering a directory
    recursive = true,            -- Allow recursive size & count scans
    scan_on_demand = true,       -- Require ⇧K for large trees; false = always scan on hover
    auto_scan_max_entries = 1000,-- Auto-scan trees up to this many entries (0 = disable)
    max_entries = 200000,        -- Cap for recursive scans (shown as "≥" when hit)
    budget_ms = 8,               -- Max ms per scan slice on main loop
  },

  image = {
    enabled = true,              -- Inline image rendering on Kitty / Ghostty (incl. tmux passthrough)
    max_size_mb = 20,            -- Max source size (MiB) for auto rendering/transcoding
    max_width = false,           -- Max columns (false = follow main window width)
    max_height = false,          -- Max rows (false = follow main window height)
    zoom = true,                 -- Click image for 90% zoom modal (or { min_scale = 1.0, max_scale = 5.0 })
  },

  execute = {
    enabled = true,              -- Run file under cursor with 'X' (shebang > extension)
    confirm = true,              -- Show command confirmation dialog before running
    run = nil,                   -- Optional fun(cmd: string[], ctx: { path, cwd, runner })
    opts = {},                   -- Forwarded to vv-utils.exec.resolve
  },

  trash = {
    enabled = true,              -- Move deleted items to ~/.local/share/vv-explorer/trash/
    max_items = 5000,            -- Auto-prune oldest entries beyond this limit
    warn_size_mb = 500,          -- Notify on explorer open when trash exceeds this size
    scan_on_open = true,         -- Check trash size asynchronously on open
  },

  clipboard = {
    conflict = 'prompt',         -- Paste conflict policy: 'prompt' | 'overwrite' | 'increment'
  },

  global_mappings = {            -- Set false to disable all global mappings
    toggle = '<leader>E',        -- Toggle file tree
    reveal = '<leader>e',        -- Reveal current file (toggles if already open)
  },

  mappings = {},                 -- Tree-buffer normal mappings (merged with defaults; false disables)
}
```

## Features & Examples

<details>
<summary><strong>Image &amp; Binary Preview</strong> — inline rendering, zoom lightbox, SVG toggle &amp; overrides</summary>

- **Kitty Graphics Protocol (`U+10EEEE`)**: PNG renders natively via `t=f` (chunked `t=d` over SSH). Other formats transcode asynchronously to `stdpath('cache')/vv-utils/images`:
  - SVG: `resvg` → `rsvg-convert` → `magick`/`convert`
  - WebP / AVIF: `magick`/`convert` → `ffmpeg`
  - JPEG / GIF / BMP / TIFF / ICO: `magick`/`convert` → `ffmpeg` → macOS `sips`
  - PSD / HEIC: `magick`/`convert`
- **Interactive Zoom**: Click any rendered image to open a centered 90% lightbox modal (scroll / `+` / `-` zoom, drag / `hjkl` pan, `0` reset, `q` / `<Esc>` close).
- **SVG Toggle**: Press `gi` (or `:VVExplorerToggleImage`) to switch `.svg` between XML source and rendered vector preview.
- **External Open**: `<CR>` / `l` focuses the sheet; `o` / `gx` opens with the system default app.

<img src="https://github.com/beixiyo/vv-explorer.nvim/releases/download/assets-2026-12-24/image-zoom.jpg" alt="Interactive image zoom modal" width="760" />

```lua
-- Keep metadata sheet only, disable inline image rendering
opts = { image = false }

-- Pass image buffers to an external plugin (e.g. image.nvim)
opts = {
  binary = {
    extensions = {
      png = false, jpg = false, jpeg = false,
      gif = false, webp = false, avif = false,
    },
  },
}

-- Preview .svg as an image by default, or disable binary interception completely
opts = { binary = { extensions = { svg = true, sketch = true } } }
-- opts = { binary = { intercept = false } }
```

</details>

<details>
<summary><strong>Directory Preview &amp; Window Restore</strong> — disk usage stats &amp; closing behavior</summary>

Hovering a directory shows synchronous `Items` and `Modified`, auto-scans totals up to `auto_scan_max_entries`, and lets you press `⇧K` for larger trees. Scans report real disk usage (ignoring filters/`.gitignore`, not following symlinks), cache until filesystem changes, and cancel immediately when leaving or closing.

Closing the panel clears throwaway attribute sheets and restores the main window in order: previous buffer → `restore_main_win(win)` → [vv-dashboard](https://github.com/beixiyo/vv-dashboard.nvim) (if installed) → empty buffer.

```lua
opts = {
  directory_preview = {
    recursive = false,         -- Shallow metadata only
    -- auto_scan_max_entries = 0, -- Never auto-scan; always wait for ⇧K
    -- scan_on_demand = false,    -- Always scan recursively on hover
  },
  restore_main_win = function(win)
    require('my-dashboard').open() -- Called with `win` focused in its tabpage
  end,
}
```

</details>

<details>
<summary><strong>Filtering, Shared Clipboard & Trash</strong></summary>

- **Filtering (`/`)**: Requires `fd`. Press `<S-Tab>` to cycle **fuzzy** (`matchfuzzypos`) → **glob** (VS Code shorthand, `,` lists, `!` exclusions) → **regex** (`vim.regex`).
- **Cross-Instance Clipboard (`y` / `x` / `p`)**: Shared across Neovim instances via `vv-utils.state`; `<Esc>` clears marks when no filter is active. On conflict (`prompt`), choose `Ctrl+O` (Overwrite), `Ctrl+K` (Keep Both `name (copy)`), or `q` / `<Esc>` (Cancel).
- **Trash (`d` / `T`)**: Moves deleted items to `~/.local/share/vv-explorer/trash/` with async directory sizing and restore UI (`:VVExplorerTrash`). Use `D` to permanently delete, or `trash = false` to disable.

</details>

<details>
<summary><strong>Execute Files (X), Custom Icons & Drag-and-Drop</strong></summary>

**Execute (`X`)** resolves runners by **shebang > extension** (`sh/bash/zsh/fish`, `ts/tsx`, `js`, `py`, `lua`, `rb`, `pl`, `php`, etc.) and confirms before running:

```lua
opts = {
  execute = {
    confirm = true,                -- Set false to skip confirmation dialog
    run = function(cmd, ctx)       -- Default opens a native split terminal
      require('tools.term').run(cmd, ctx.cwd)
    end,
    opts = {                       -- Forwarded to vv-utils.exec.resolve
      runners = {
        ts = { { 'bun', 'run' }, { 'tsx' } },
        rb = { { 'ruby' } },
      },
    },
  },
  icon_rules = {                   -- Priority: icon_rules > mini.icons > built-in
    { glob = '**/*.{test,spec}.{ts,tsx}', icon = '', hl = 'DiagnosticOk' },
    { glob = '.env*',                     icon = '', hl = 'WarningMsg' },
    { pattern = '^README',                icon = '', hl = 'Title', scope = 'file' }, -- 'file' | 'directory' | 'any'
  },
}
```

**Drag-and-drop**: Drop files/folders from Finder/file manager into the tree to copy safely (conflicts auto-rename to `name (copy)`, never overwrite):

- **Kitty ≥ 0.47 (outside tmux)**: drops into the hovered mouse target directory with live row highlight (OSC 72).
- **tmux / other terminals**: falls back to cursor directory via bracketed paste (disable OSC 72 via `require('vv-utils.drop').setup({ kitty_dnd = false })`).

</details>

<details>
<summary><strong>Integration: External Pickers & Root-Change Event</strong></summary>

- **External pickers**: When confirming a pick from inside the tree window, call `require('vv-explorer').prepare_open()` to clear temporary preview and get the target main window ID (returns `nil` if unavailable).
- **Root-change event**: `]` / `[` broadcasts `VVExplorerRootChanged` so sibling panels (e.g. `vv-git`) can sync their root:

```lua
vim.api.nvim_create_autocmd('User', {
  pattern = 'VVExplorerRootChanged',
  callback = function(args)
    local root = args.data.root
  end,
})
```

</details>

## Keymaps & Commands

<details>
<summary><strong>Tree Keymaps</strong> (press <code>g?</code> in tree for live help)</summary>

| Key | Action | Description |
|---|---|---|
| `<CR>` / `l` / `→` | `open` | Open file / toggle directory |
| `h` / `←` | `close_node` | Close directory / jump to parent |
| `↑` / `↓` | Move | Same as `k` / `j` (with wraparound) |
| Single click | — | Expand/collapse directory (files stay on preview) |
| Right click / `Y` | `yank_abs_path` | Copy absolute path(s) to clipboard |
| `<C-l>` / `<C-h>` | Chain segment | Select deeper / shallower segment in grouped `a/b/c` chains |
| `]` / `[` | `cd_to` / `cd_up` | Set hovered directory as root / go to parent |
| `/` | `start_filter` | Open async filter prompt |
| `<Esc>` / `q` | `escape` / `__quit` | Clear filter → clear selection & clipboard → close tree |
| `.` / `<M-.>` | `toggle_hidden` | Toggle dotfiles |
| `I` / `<M-i>` | `toggle_gitignored` | Toggle `.gitignore` entries |
| `gi` | `toggle_image_preview` | Toggle `.svg` preview (XML source ↔ vector image) |
| `R` | `refresh` | Force refresh |
| `<C-x>` / `<C-v>` | `open_split` / `open_vsplit` | Open in horizontal / vertical split |
| `o` / `gx` | `system_open` | Open with system file manager / default app |
| `X` | `execute` | Execute file in terminal |
| `a` / `r` | `create` / `rename` | Create file (trailing `/` = dir) / rename |
| `d` / `D` | `delete` / `force_delete` | Move to trash / permanently delete |
| `y` / `x` / `p` | `copy` / `cut` / `paste` | Cross-instance copy, cut, and paste |
| `<Tab>` | `toggle_select` | Toggle multi-selection |
| `⇧K` | `scan_directory` | Calculate and cache hovered directory size |
| `T` | `trash_panel` | Open trash panel |
| `<C-e>` / `<C-y>` | Scroll preview | Scroll main-window preview |
| `g?` | `help` | Open keymap help popup |

**Grouped empty-directory chains**: With `group_empty_dirs = true`, operations on `test/n1/n2` target the deepest segment by default. Press `<C-h>` / `<C-l>` to highlight a shallower / deeper segment for `a`/`d`/`D`/`r`/`y`/`x`/`p` (leaving the row resets selection).

</details>

<details>
<summary><strong>Filter Prompt & Trash Panel Keymaps</strong></summary>

**Filter prompt**: `<S-Tab>` cycle mode (`fuzzy` → `glob` → `regex`) · `<C-n>`/`<C-p>` next/prev match · `<C-x>`/`<C-v>` split/vsplit · `<CR>` submit · `<Esc>`/`q` cancel.

**Trash panel**: `r`/`<CR>` restore · `d` permanently delete · `D` empty trash · `q`/`<Esc>` close.

</details>

<details>
<summary><strong>Commands & Highlights</strong></summary>

**Commands**: `:VVExplorerToggle` · `:VVExplorerOpen` · `:VVExplorerClose` · `:VVExplorerReveal` · `:VVExplorerFocus` · `:VVExplorerTrash` · `:VVExplorerExecute` · `:VVExplorerToggleImage`

**Highlight groups** (all registered with `default = true`, re-applied after `ColorScheme`, linked to standard groups):

| Group | Purpose | Default link |
|---|---|---|
| `VVExplorerMatch` | Fuzzy-matched characters | `Search` |
| `VVExplorerChainSelected` | Selected segment in grouped chain (`<C-l>`/`<C-h>`) | `CurSearch` |
| `VVExplorerDropTarget` | Drag-and-drop target row | `PmenuSel` |
| `VVExplorerSymlink` | Trailing `→ target` hint | `Comment` |
| `VVExplorerSymlinkBroken` | Broken/cyclic symlink | `DiagnosticError` |

</details>

<details>
<summary><strong>Development & Tests</strong></summary>

```sh
./tests/run.sh [literal-filter]
```

Requires Unix-like OS, Neovim 0.12+, Git, and `vv-utils.nvim` (full suite also needs `rg`, `fd`, `vv-icons.nvim`, `vv-bufferline.nvim`; override paths via `VV_UTILS`, `VV_ICONS`, `VV_BUFFERLINE`, `NVIM_BIN`). See the [shared test guide](https://github.com/beixiyo/vv-utils.nvim/blob/main/dev/test/README.md).

</details>

## License

MIT
