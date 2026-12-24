local T, child = dofile('tests/helpers.lua').new_set()

-- 构造合法最小 PNG（IHDR 指定任意宽高，IDAT 为 1×1 空像素块，足够通过头解析与体积构造）
local make_png_code = [=[
  local bit = require('bit')
  local function u32be(n)
    return string.char(
      bit.band(bit.rshift(n, 24), 0xFF),
      bit.band(bit.rshift(n, 16), 0xFF),
      bit.band(bit.rshift(n, 8), 0xFF),
      bit.band(n, 0xFF)
    )
  end
  function write_fake_png(target_path, width, height, pad_bytes)
    local header = '\137PNG\r\n\26\n'
      .. u32be(13) .. 'IHDR'
      .. u32be(width) .. u32be(height)
      .. '\8\6\0\0\0'
      .. '\31\21\196\137'
    local body = string.rep('A', pad_bytes or 32)
    local tail = '\0\0\0\0IEND\174B`\130'
    local fh = assert(io.open(target_path, 'wb'))
    fh:write(header .. body .. tail)
    fh:close()
  end
]=]

T['原生 PNG 在 tmux 透传模式下渲染占位网格，切走与关闭时释放终端显存并恢复基线'] = function()
  child.lua(make_png_code)
  child.lua_func(function()
    local sent = {}
    local Terminal = require('vv-utils.image.terminal')
    Terminal._configure_for_test({
      cap = { supported = true, tmux = true, remote = false },
      cell_size = { width = 10, height = 20 },
      send = function(seq) sent[#sent + 1] = seq end,
    })

    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    write_fake_png(F.root .. '/photo.png', 160, 80)
    F.explorer.close()
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    F.tree_buf = vim.api.nvim_get_current_buf()

    F.move('photo.png')
    local info_buf = F.shown()
    assert(vim.b[info_buf].vv_explorer_binary_info == true, '图片预览必须复用二进制 InfoBuf 身份')

    local lines = vim.api.nvim_buf_get_lines(info_buf, 0, -1, false)
    local text = table.concat(lines, '\n')
    assert(text:find('Type: PNG image', 1, true), '缺少 PNG 类型信息')
    assert(text:find('Dimensions: 160 × 80', 1, true), '缺少同步解析的像素宽高')

    -- 160x80 px / 10x20 cell = 16 列 × 4 行占位符
    local placeholder = vim.fn.nr2char(0x10EEEE)
    local grid_rows = 0
    for _, line in ipairs(lines) do
      if line:find(placeholder, 1, true) then
        grid_rows = grid_rows + 1
        assert(vim.api.nvim_strwidth(line) == 16, '占位行显示宽度应为 16 格，实际：' .. vim.api.nvim_strwidth(line))
      end
    end
    assert(grid_rows == 4, '占位网格行数应为 4，实际：' .. grid_rows)

    assert(#sent == 2, '本地 PNG 应只发送 1 条 t=f 传输与 1 条 U=1 虚拟放置')
    assert(sent[1]:find('^\027Ptmux;\027\027_G') ~= nil, 'tmux 模式必须包裹 DCS 透传前缀')
    local img_id = tonumber(sent[1]:match('a=t,q=2,f=100,t=f,i=(%d+);'))
    assert(img_id and img_id >= 1 and img_id <= 0xFFFFFF, '图像 ID 必须位于 24 位非零区间')
    assert(sent[2]:find(('a=p,q=2,U=1,C=1,i=%d,p=1,c=16,r=4'):format(img_id), 1, true), '虚拟放置必须显式携带 p=1 以支持原地尺寸覆盖')

    -- 校验占位行的前景色与 24 位 img_id 完全一致
    local ns = vim.api.nvim_get_namespaces()['vv-utils.image-placeholder']
    local marks = vim.api.nvim_buf_get_extmarks(info_buf, ns, 0, -1, { details = true })
    assert(#marks == 4, '每行占位符应挂载一个高亮 extmark')
    local hl = vim.api.nvim_get_hl(0, { name = marks[1][4].hl_group, link = false })
    assert(hl.fg == img_id, ('高亮前景色 %s 必须等于 img_id %s'):format(tostring(hl.fg), tostring(img_id)))

    -- 移到普通文件立即发 d=I 清理显存
    F.move('C.txt')
    assert(#sent == 3 and sent[3]:find(('a=d,q=2,d=I,i=%d'):format(img_id), 1, true),
      '离开图片预览时必须发送 d=I 释放终端图片')

    -- 再次悬停图片后按 q 关闭面板：同样释放显存并回到会话前的 B.txt 与原光标位置
    F.move('photo.png')
    local second_id = tonumber(sent[4]:match('i=(%d+)'))
    assert(second_id, '二次进入图片应重新分配图像 ID')
    F.explorer.close()
    assert(sent[#sent]:find(('a=d,q=2,d=I,i=%d'):format(second_id), 1, true),
      '关闭面板时必须清理当前预览图片')
    assert(F.shown() == F.base, '关闭面板必须恢复基线 B.txt')
    assert(vim.deep_equal(vim.api.nvim_win_call(F.main, vim.fn.winsaveview), F.view), '恢复基线必须还原视口')
  end)
end

T['WinResized 只调整虚拟放置不重传文件，VimResized 重传恢复清屏且 ColorScheme 保持前景色'] = function()
  child.lua(make_png_code)
  child.lua_func(function()
    vim.o.columns = 120
    vim.o.lines = 40

    local sent = {}
    local Terminal = require('vv-utils.image.terminal')
    Terminal._configure_for_test({
      cap = { supported = true, tmux = false, remote = false },
      cell_size = { width = 10, height = 20 },
      send = function(seq) sent[#sent + 1] = seq end,
    })

    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    write_fake_png(F.root .. '/wide.png', 1600, 800)
    F.explorer.close()
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    F.tree_buf = vim.api.nvim_get_current_buf()

    F.move('wide.png')
    assert(#sent == 2, '初始渲染应发送 t=f 与 U=1')
    local initial_place = sent[2]

    -- 在主窗右侧开新分屏把主窗挤窄，触发 WinResized
    vim.api.nvim_win_call(F.main, function()
      vim.cmd('rightbelow 50vnew')
    end)
    vim.api.nvim_exec_autocmds('WinResized', {})
    assert(#sent == 3, '窗口缩放只应补发一条 a=p 更新尺寸，不应重新发送 a=t 数据')
    assert(sent[3]:find('^' .. vim.pesc('\027_Ga=p,q=2,U=1')) and sent[3] ~= initial_place,
      '窗口变窄后必须缩小虚拟放置列数')

    local wininfo = vim.fn.getwininfo(F.main)[1]
    local inner_w = wininfo.width - wininfo.textoff
    local placeholder = vim.fn.nr2char(0x10EEEE)
    for _, line in ipairs(vim.api.nvim_buf_get_lines(F.shown(), 0, -1, false)) do
      if line:find(placeholder, 1, true) then
        assert(vim.api.nvim_strwidth(line) < inner_w, '缩放后的占位行宽度必须严格小于窗口内宽以防 wrap 折行')
      end
    end

    -- 模拟配色方案重载清空高亮表
    local ns = vim.api.nvim_get_namespaces()['vv-utils.image-placeholder']
    local marks = vim.api.nvim_buf_get_extmarks(F.shown(), ns, 0, -1, { details = true })
    local group_name = marks[1][4].hl_group
    local img_id = tonumber(sent[1]:match('i=(%d+)'))
    vim.cmd('highlight clear ' .. group_name)
    vim.api.nvim_exec_autocmds('ColorScheme', {})
    local restored_hl = vim.api.nvim_get_hl(0, { name = group_name, link = false })
    assert(restored_hl.fg == img_id, 'ColorScheme 后必须重挂 img_id 前景色')

    -- 模拟终端整体缩放（Ghostty / 透明 Kitty 会清屏销毁图片）：必须重发 a=t + a=p
    local before_vim_resize = #sent
    vim.api.nvim_exec_autocmds('VimResized', {})
    assert(#sent == before_vim_resize + 2, 'VimResized 必须重发传输与放置两条序列')
    assert(sent[before_vim_resize + 1]:find('a=t,q=2,f=100,t=f', 1, true), 'VimResized 必须重传图像数据')
  end)
end

T['SSH 远端模式异步按 4KB 分块直传且每块独立包裹 tmux DCS'] = function()
  child.lua(make_png_code)
  child.lua_func(function()
    local sent = {}
    local Terminal = require('vv-utils.image.terminal')
    Terminal._configure_for_test({
      cap = { supported = true, tmux = true, remote = true },
      cell_size = { width = 10, height = 20 },
      send = function(seq) sent[#sent + 1] = seq end,
    })

    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    -- > 4500 字节原始数据，base64 后超过 6000 字节，必拆分为至少 2 个 4096 块
    write_fake_png(F.root .. '/remote.png', 100, 100, 5000)
    F.explorer.close()
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    F.tree_buf = vim.api.nvim_get_current_buf()

    F.move('remote.png')
    assert(vim.wait(1000, function() return #sent >= 3 end), 'SSH 异步分块传输未在预期时间内完成')

    assert(sent[1]:find('^\027Ptmux;\027\027_Ga=t,q=2,f=100,t=d,i=%d+,m=1;') ~= nil,
      '首块必须使用 t=d 且 m=1 并独立包裹 tmux DCS')
    assert(sent[2]:find('^\027Ptmux;\027\027_Gm=0;') ~= nil,
      '末块必须使用 m=0 并独立包裹 tmux DCS')
    assert(sent[3]:find('a=p,q=2,U=1', 1, true) ~= nil,
      '分块传输完成后必须发送虚拟放置')
  end)
end

T['非 PNG 异步转码命中磁盘缓存，且快速移开物理终止在途转码子进程'] = function()
  child.lua(make_png_code)
  child.lua_func(function()
    local bin_dir = vim.env.VV_TEST_TMP .. '/fake-bin'
    vim.fn.mkdir(bin_dir, 'p')
    local count_file = vim.env.VV_TEST_TMP .. '/convert-count'
    local pid_file = vim.env.VV_TEST_TMP .. '/slow-pid'
    local template_png = vim.env.VV_TEST_TMP .. '/template.png'
    write_fake_png(template_png, 80, 40)

    -- 构造可控的假 magick：文件名含 slow 时写 PID 并挂起等待信号；普通文件复制合法 PNG 并计数
    local script = bin_dir .. '/magick'
    vim.fn.writefile({
      '#!/bin/sh',
      'src="$1"',
      'for last; do dst="$last"; done',
      'dst="${dst#PNG:}"',
      'case "$src" in',
      '  *slow.gif*)',
      '    echo "$$" > ' .. vim.fn.shellescape(pid_file),
      '    exec sleep 30',
      '    ;;',
      'esac',
      'cnt=0',
      '[ -f ' .. vim.fn.shellescape(count_file) .. ' ] && cnt=$(cat ' .. vim.fn.shellescape(count_file) .. ')',
      'echo $((cnt + 1)) > ' .. vim.fn.shellescape(count_file),
      'cp ' .. vim.fn.shellescape(template_png) .. ' "$dst"',
    }, script)
    vim.uv.fs_chmod(script, tonumber('755', 8))
    vim.env.PATH = bin_dir .. ':' .. vim.env.PATH
    require('vv-utils.image.source')._reset_converter_cache_for_test()

    local sent = {}
    local Terminal = require('vv-utils.image.terminal')
    Terminal._configure_for_test({
      cap = { supported = true, tmux = false, remote = false },
      cell_size = { width = 10, height = 20 },
      send = function(seq) sent[#sent + 1] = seq end,
    })

    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    -- 写入真实 GIF89a 文件头（80×40）
    local gif_bytes = 'GIF89a' .. string.char(80, 0, 40, 0) .. string.rep('\0', 16)
    for _, name in ipairs({ 'fast.gif', 'slow.gif' }) do
      local fh = assert(io.open(F.root .. '/' .. name, 'wb'))
      fh:write(gif_bytes)
      fh:close()
    end

    F.explorer.close()
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    F.tree_buf = vim.api.nvim_get_current_buf()

    -- 1. 首次预览 fast.gif：异步转码一次并渲染
    F.move('fast.gif')
    assert(vim.wait(2000, function() return #sent >= 2 end), 'GIF 异步转码未完成渲染')
    assert(vim.trim(table.concat(vim.fn.readfile(count_file), '')) == '1', '首次预览应调用一次转码器')

    -- 2. 切走再回到 fast.gif：命中磁盘缓存，不再启动子进程
    F.move('B.txt')
    local before_revisit = #sent
    F.move('fast.gif')
    assert(#sent == before_revisit + 2, '命中缓存后应同步完成发送')
    assert(vim.trim(table.concat(vim.fn.readfile(count_file), '')) == '1', '命中磁盘缓存不得再次调用转码器')

    -- 3. 悬停 slow.gif 启动慢进程，随后立刻切到目录：子进程必须被物理杀掉且不残留 .tmp.png
    F.move('slow.gif')
    assert(vim.wait(2000, function() return vim.fn.filereadable(pid_file) == 1 end), '慢转码进程未启动')
    local slow_pid = tonumber(vim.trim(table.concat(vim.fn.readfile(pid_file), '')))
    assert(slow_pid and slow_pid > 0, '未能读取慢转码 PID')

    F.move('dir')
    assert(vim.wait(2000, function()
      return vim.uv.kill(slow_pid, 0) == nil
    end), '切走光标后在途转码子进程必须被物理终止')

    local cache_dir = vim.fn.stdpath('cache') .. '/vv-utils/images'
    for name in vim.fs.dir(cache_dir) do
      assert(not name:find('%.tmp%.png$'), '取消转码后不得残留临时文件：' .. name)
    end
  end)
end

T['终端不支持图形协议时静默保留含像素尺寸的属性页'] = function()
  child.lua(make_png_code)
  child.lua_func(function()
    local sent = {}
    local Terminal = require('vv-utils.image.terminal')
    Terminal._configure_for_test({
      cap = { supported = false, tmux = false, remote = false },
      send = function(seq) sent[#sent + 1] = seq end,
    })

    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    write_fake_png(F.root .. '/big.png', 320, 200, 4096)
    F.explorer.close()
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    F.tree_buf = vim.api.nvim_get_current_buf()

    F.move('big.png')
    local text = table.concat(vim.api.nvim_buf_get_lines(F.shown(), 0, -1, false), '\n')
    assert(#sent == 0, '不支持的终端不得发送任何图形转义序列')
    assert(text:find('Dimensions: 320 × 200', 1, true), '降级属性页仍应展示图像像素尺寸')
  end)
end

T['image = false 布尔简写禁用图片渲染但保留属性页'] = function()
  child.lua(make_png_code)
  child.lua_func(function()
    local sent = {}
    local Terminal = require('vv-utils.image.terminal')
    Terminal._configure_for_test({
      cap = { supported = true, tmux = false, remote = false },
      send = function(seq) sent[#sent + 1] = seq end,
    })

    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')({
      image = false,
    })
    assert(F.explorer.get_config().image.enabled == false, 'image = false 必须归一化为 enabled = false')
    write_fake_png(F.root .. '/big.png', 320, 200, 4096)
    F.explorer.close()
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    F.tree_buf = vim.api.nvim_get_current_buf()

    F.move('big.png')
    assert(#sent == 0, 'image = false 时不得发送任何图形转义序列')
  end)
end

T['超出 max_size_mb 时不传输图片并在属性页给出提示'] = function()
  child.lua(make_png_code)
  child.lua_func(function()
    local sent = {}
    local Terminal = require('vv-utils.image.terminal')
    Terminal._configure_for_test({
      cap = { supported = true, tmux = false, remote = false },
      send = function(seq) sent[#sent + 1] = seq end,
    })

    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')({
      image = { max_size_mb = 0.001 },
    })
    write_fake_png(F.root .. '/big.png', 320, 200, 4096)
    F.explorer.close()
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    F.tree_buf = vim.api.nvim_get_current_buf()

    F.move('big.png')
    local over_text = table.concat(vim.api.nvim_buf_get_lines(F.shown(), 0, -1, false), '\n')
    assert(#sent == 0, '超限图片不得触发传输')
    assert(over_text:find('Hint: Image exceeds', 1, true), '超限图片应在属性页显示提示文案')
  end)
end

T['image.zoom 支持点击预览图片弹出放大 Modal 并自定义 min_scale/max_scale，设为 false 时禁用'] = function()
  child.lua(make_png_code)
  local click_pos = child.lua_func(function()
    vim.o.columns = 120
    vim.o.lines = 40
    vim.o.mouse = 'a'

    local Terminal = require('vv-utils.image.terminal')
    Terminal._configure_for_test({
      cap = { supported = true, tmux = false, remote = false },
      cell_size = { width = 10, height = 20 },
      send = function() end,
    })

    _G.F_ZOOM = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')({
      image = {
        zoom = { min_scale = 0.8, max_scale = 3.5 },
      },
    })
    write_fake_png(_G.F_ZOOM.root .. '/zoomable.png', 200, 120)
    _G.F_ZOOM.explorer.close()
    _G.F_ZOOM.explorer.open()
    _G.F_ZOOM.tree = vim.api.nvim_get_current_win()
    _G.F_ZOOM.tree_buf = vim.api.nvim_get_current_buf()
    _G.F_ZOOM.move('zoomable.png')
    vim.cmd('redraw!')

    local placeholder = vim.fn.nr2char(0x10EEEE)
    local info_buf = _G.F_ZOOM.shown()
    local grid_lnum
    for idx, line in ipairs(vim.api.nvim_buf_get_lines(info_buf, 0, -1, false)) do
      if line:find(placeholder, 1, true) then
        grid_lnum = idx
        break
      end
    end
    assert(grid_lnum, '预览区未找到图片占位网格')
    local sp = vim.fn.screenpos(_G.F_ZOOM.main, grid_lnum, 2)
    return { row = sp.row - 1, col = sp.col - 1 }
  end)

  child.api.nvim_input_mouse('left', 'press', '', 0, click_pos.row, click_pos.col)
  child.api.nvim_input_mouse('left', 'release', '', 0, click_pos.row, click_pos.col)
  child.lua_func(function()
    local Image = require('vv-utils.image')
    assert(vim.wait(300, function() return Image.zoom.current() ~= nil end), '点击预览图片应打开放大 Modal')
    local vp = assert(Image.zoom.current().viewport())
    assert(vp.min_percent == 80 and vp.max_percent == 350,
      'vv-explorer image.zoom 配置的 min_scale/max_scale 必须透传生效：' .. vim.inspect(vp))
  end)
  child.type_keys('q')
  child.lua_func(function()
    assert(require('vv-utils.image').zoom.current() == nil, '按 q 应关闭放大 Modal')
  end)
end

T['image.zoom = false 时点击预览图片不弹出放大 Modal'] = function()
  child.lua(make_png_code)
  local disabled_pos = child.lua_func(function()
    vim.o.columns = 120
    vim.o.lines = 40
    vim.o.mouse = 'a'

    local Terminal = require('vv-utils.image.terminal')
    Terminal._configure_for_test({
      cap = { supported = true, tmux = false, remote = false },
      cell_size = { width = 10, height = 20 },
      send = function() end,
    })

    _G.F_NO_ZOOM = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')({
      image = { zoom = false },
    })
    write_fake_png(_G.F_NO_ZOOM.root .. '/plain.png', 200, 120)
    _G.F_NO_ZOOM.explorer.close()
    _G.F_NO_ZOOM.explorer.open()
    _G.F_NO_ZOOM.tree = vim.api.nvim_get_current_win()
    _G.F_NO_ZOOM.tree_buf = vim.api.nvim_get_current_buf()
    _G.F_NO_ZOOM.move('plain.png')
    vim.cmd('redraw!')

    local placeholder = vim.fn.nr2char(0x10EEEE)
    local grid_lnum
    for idx, line in ipairs(vim.api.nvim_buf_get_lines(_G.F_NO_ZOOM.shown(), 0, -1, false)) do
      if line:find(placeholder, 1, true) then
        grid_lnum = idx
        break
      end
    end
    local sp = vim.fn.screenpos(_G.F_NO_ZOOM.main, grid_lnum, 2)
    return { row = sp.row - 1, col = sp.col - 1 }
  end)

  child.api.nvim_input_mouse('left', 'press', '', 0, disabled_pos.row, disabled_pos.col)
  child.api.nvim_input_mouse('left', 'release', '', 0, disabled_pos.row, disabled_pos.col)
  child.lua_func(function()
    vim.wait(60, function() return false end)
    assert(require('vv-utils.image').zoom.current() == nil, 'image.zoom = false 时点击预览图片不得弹出放大 Modal')
  end)
end

T['SVG 默认按 XML 源码预览，按 gi 或 :VVExplorerToggleImage 切换矢量图渲染，且图形模式下 <CR> 仍进入源码编辑'] = function()
  child.lua(make_png_code)
  child.lua_func(function()
    local bin_dir = vim.env.VV_TEST_TMP .. '/fake-svg-bin'
    vim.fn.mkdir(bin_dir, 'p')
    local template_png = vim.env.VV_TEST_TMP .. '/svg_out.png'
    write_fake_png(template_png, 120, 60)

    local rsvg = bin_dir .. '/rsvg-convert'
    vim.fn.writefile({
      '#!/bin/sh',
      'while [ $# -gt 0 ]; do',
      '  if [ "$1" = "-o" ]; then dst="$2"; shift 2; else shift; fi',
      'done',
      'cp ' .. vim.fn.shellescape(template_png) .. ' "$dst"',
    }, rsvg)
    vim.uv.fs_chmod(rsvg, tonumber('755', 8))
    vim.env.PATH = bin_dir .. ':' .. vim.env.PATH
    require('vv-utils.image.source')._reset_converter_cache_for_test()

    local sent = {}
    local Terminal = require('vv-utils.image.terminal')
    Terminal._configure_for_test({
      cap = { supported = true, tmux = false, remote = false },
      cell_size = { width = 10, height = 20 },
      send = function(seq) sent[#sent + 1] = seq end,
    })

    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    vim.fn.writefile({
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 60">',
      '  <rect width="120" height="60" fill="#38bdf8"/>',
      '</svg>',
    }, F.root .. '/icon.svg')
    F.explorer.close()
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    F.tree_buf = vim.api.nvim_get_current_buf()

    -- 1. 默认：停在 icon.svg 上展示 XML 文本源码，不发任何终端图形序列
    F.move('icon.svg')
    local xml_text = table.concat(vim.api.nvim_buf_get_lines(F.shown(), 0, -1, false), '\n')
    assert(xml_text:find('<svg xmlns=', 1, true) ~= nil and #sent == 0,
      '默认模式下 .svg 必须作为 XML 源码预览：\n' .. xml_text)

    -- 2. 按 gi 切换为 SVG 矢量图预览（首帧由 viewBox 解析出 120 × 60，随后渲染 U+10EEEE 占位符）
    F.key('gi')
    local placeholder = vim.fn.nr2char(0x10EEEE)
    assert(vim.wait(2000, function()
      local t = table.concat(vim.api.nvim_buf_get_lines(F.shown(), 0, -1, false), '\n')
      return t:find(placeholder, 1, true) ~= nil
    end), '按 gi 后 .svg 应切换为矢量图渲染预览')
    local img_text = table.concat(vim.api.nvim_buf_get_lines(F.shown(), 0, -1, false), '\n')
    assert(img_text:find('Type: SVG image', 1, true) ~= nil
      and img_text:find('Dimensions: 120 × 60', 1, true) ~= nil,
      'SVG 图形预览应展示 SVG image 类型与 viewBox 宽高：\n' .. img_text)

    -- 3. 执行 :VVExplorerToggleImage 切回 XML 源码，并释放终端 SVG 显存
    local before_off = #sent
    vim.cmd('VVExplorerToggleImage')
    local back_xml = table.concat(vim.api.nvim_buf_get_lines(F.shown(), 0, -1, false), '\n')
    assert(back_xml:find('<svg xmlns=', 1, true) ~= nil,
      ':VVExplorerToggleImage 应切回 XML 源码预览：\n' .. back_xml)
    assert(#sent > before_off and sent[#sent]:find('a=d,q=2,d=I,i=', 1, true) ~= nil,
      '切回源码预览时必须发送 d=I 释放 SVG 终端显存')

    -- 4. 再次按 gi 切到图形预览后按 <CR>：仍必须在主窗打开真实可编辑的 icon.svg 源码文件
    F.key('gi')
    assert(vim.wait(2000, function()
      local t = table.concat(vim.api.nvim_buf_get_lines(F.shown(), 0, -1, false), '\n')
      return t:find(placeholder, 1, true) ~= nil
    end), '二次按 gi 应命中缓存渲染矢量图')
    F.key('<CR>')
    assert(vim.api.nvim_get_current_win() == F.main, '按 <CR> 应聚焦主编辑窗')
    assert(vim.bo[F.shown()].modifiable == true and vim.fn.fnamemodify(vim.api.nvim_buf_get_name(F.shown()), ':t') == 'icon.svg',
      '图形预览模式下按 <CR> 仍必须打开真实可编辑的 icon.svg 源码')
  end)
end

T['关闭目录预览时，途经目录再回到原图不应丢失占位行'] = function()
  child.lua(make_png_code)
  child.lua_func(function()
    require('vv-utils.image').terminal._configure_for_test({
      cap = { supported = true, tmux = false, remote = false },
      send = function() end,
    })
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')({ directory_preview = false })
    write_fake_png(F.root .. '/image.png', 100, 60)
    F.move('image.png')
    local ns = vim.api.nvim_get_namespaces()['vv-utils.image-placeholder']
    local function visible()
      return #vim.api.nvim_buf_get_extmarks(F.shown(), ns, 0, -1, {}) > 0
    end
    assert(visible())
    F.move('dir')
    F.move('image.png')
    assert(visible())
    F.explorer.close()
  end)
end

T['图片放行给外部插件时，切换到文本会通知旧图片离开'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')({
      binary = { extensions = { png = false } },
    })
    F.move('image.png')
    local left = false
    vim.api.nvim_create_autocmd('BufLeave', {
      buffer = F.shown(),
      callback = function() left = true end,
    })
    F.move('C.txt')
    assert(left)
    F.explorer.close()
  end)
end

return T
