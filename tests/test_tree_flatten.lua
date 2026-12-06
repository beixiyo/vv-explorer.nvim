local H = dofile('tests/helpers.lua')
local T, child = H.new_set()

local function setup_tree()
  child.lua([=[
    local Tree = require('vv-explorer.tree')
    local root = vim.env.VV_TEST_TMP .. '/tree'
    for _, dir in ipairs({ 'branch', 'bundle/one/two', 'empty', '.tracked' }) do
      vim.fn.mkdir(root .. '/' .. dir, 'p')
    end
    for _, file in ipairs({
      'branch/Alpha.txt', 'branch/zeta.txt', 'bundle/one/two/main.lua',
      'bundle/one/two/.hidden', 'bundle/one/two/ignored.txt',
      'bundle/one/two/skip.tmp', '.tracked/visible.txt', 'visible.txt',
    }) do
      vim.fn.writefile({ file }, root .. '/' .. file)
    end
    local state = {
      root = Tree.new_root(root),
      buf = vim.api.nvim_create_buf(false, true),
      win = vim.api.nvim_get_current_win(),
      opts = require('vv-explorer.config').resolve({ filter = { custom = { '*.tmp' } } }),
      git = {
        is_ignored = function(path) return vim.fs.basename(path) == 'ignored.txt' end,
        is_tracked = function(path) return path == root .. '/.tracked' end,
      },
    }
    vim.api.nvim_win_set_buf(state.win, state.buf)
    for _, file in ipairs({ 'branch/Alpha.txt', 'bundle/one/two/main.lua', '.tracked/visible.txt' }) do
      assert(Tree.expand_to(state.root, root .. '/' .. file), '必须展开真实磁盘中的文件祖先')
    end
    TreeFixture = { state = state, root = root }
  ]=])
end

T['展开目录只过滤一次子项，同时保留分组、排序、可见性和渲染映射'] = function()
  setup_tree()
  child.lua_func(function()
    local Tree = require('vv-explorer.tree')
    local Render = require('vv-explorer.render')
    local state, root = TreeFixture.state, TreeFixture.root
    local flatten, ignored = Tree.flatten, state.git.is_ignored
    local inside_flatten, visits = false, {}
    Tree.flatten = function(...)
      inside_flatten = true
      local rows = flatten(...)
      inside_flatten = false
      return rows
    end
    state.git.is_ignored = function(path)
      if inside_flatten then visits[path] = (visits[path] or 0) + 1 end
      return ignored(path)
    end
    Render.render(state)

    local actual = {}
    local lines = vim.api.nvim_buf_get_lines(state.buf, 0, -1, false)
    for index, row in ipairs(state.rows) do
      actual[#actual + 1] = { row.display_name, row.depth, row.has_children }
      assert(state.path_to_row[row.node.path] == index + 1, '每个节点必须指向实际渲染行')
      assert(lines[index + 1]:sub(state.name_cols[index + 1] + 1) == row.display_name,
        'buffer 行内容必须与真实树节点一致')
    end
    assert(vim.deep_equal(actual, {
      { '.tracked', 0, true }, { 'visible.txt', 1, false },
      { 'branch', 0, true }, { 'Alpha.txt', 1, false }, { 'zeta.txt', 1, false },
      { 'bundle/one/two', 0, true }, { 'main.lua', 1, false },
      { 'empty', 0, false }, { 'visible.txt', 0, false },
    }), '目录优先排序、tracked隐藏目录、过滤和单链合并必须保持：' .. vim.inspect(actual))
    local grouped = state.path_to_row[root .. '/bundle/one/two']
    assert(state.path_to_row[root .. '/bundle'] == grouped
      and state.path_to_row[root .. '/bundle/one'] == grouped, '分组祖先必须映射到同一实际行')
    local marks = vim.api.nvim_buf_get_extmarks(state.buf,
      vim.api.nvim_get_namespaces()['vv-explorer'], 0, -1, { details = true })
    assert(#marks > #state.rows, '实际 buffer 必须包含名称和图标高亮')

    -- 先验证最终树和 UI，再捕获同帧重复工作；不使用墙钟阈值
    for path, count in pairs(visits) do
      assert(count == 1, '同次 flatten 不应为 has_children 和展开内容重复过滤：' .. path .. ' 次数=' .. count)
    end
    assert(visits[root .. '/bundle/one/two/ignored.txt'] == 1,
      '被过滤子项也必须经过当前策略，不能靠漏算减少工作')
  end)
end

T['下次绘制读取当前过滤策略，磁盘刷新后重建分组与光标映射'] = function()
  setup_tree()
  child.lua_func(function()
    local Tree = require('vv-explorer.tree')
    local Render = require('vv-explorer.render')
    local state, root = TreeFixture.state, TreeFixture.root
    local tip = root .. '/bundle/one/two'
    Render.render(state)
    assert(not state.path_to_row[tip .. '/.hidden'] and not state.path_to_row[tip .. '/skip.tmp']
      and not state.path_to_row[tip .. '/ignored.txt'], '初始策略必须隐藏对应文件')

    state.opts.hidden = true
    state.opts.filter.custom = {}
    state.opts.git.show_ignored = true
    state.opts.group_empty_dirs = false
    Render.render(state)
    for _, name in ipairs({ '.hidden', 'skip.tmp', 'ignored.txt', 'main.lua' }) do
      assert(state.path_to_row[tip .. '/' .. name], '下一帧必须读取新策略：' .. name)
    end
    assert(state.path_to_row[root .. '/bundle'] < state.path_to_row[root .. '/bundle/one']
      and state.path_to_row[root .. '/bundle/one'] < state.path_to_row[tip], '关闭分组必须恢复独立目录行')

    state.opts.hidden = false
    state.opts.git.show_ignored = false
    state.opts.group_empty_dirs = true
    state.git.is_ignored = function(path) return path == tip .. '/main.lua' end
    state.git.is_tracked = function() return false end
    Render.render(state)
    assert(not state.path_to_row[tip .. '/main.lua'] and state.path_to_row[tip .. '/ignored.txt'],
      '更换 Git 判断后必须重算，不得复用上一帧过滤列表')
    assert(not state.path_to_row[root .. '/.tracked'], 'tracked 更新后隐藏目录必须消失')

    local selected = root .. '/branch/zeta.txt'
    vim.api.nvim_win_set_cursor(state.win, { state.path_to_row[selected], 0 })
    assert(vim.uv.fs_unlink(root .. '/branch/Alpha.txt'))
    vim.fn.writefile({ 'external new child' }, root .. '/branch/Beta.txt')
    vim.fn.mkdir(root .. '/bundle/other', 'p')
    Tree.refresh(state.root)
    Render.render_stable(state)
    assert(not Tree.find(state.root, root .. '/branch/Alpha.txt')
      and Tree.find(state.root, root .. '/branch/Beta.txt'), '刷新必须发布磁盘增删后的真实树')
    assert(not state.path_to_row[root .. '/branch/Alpha.txt']
      and state.path_to_row[root .. '/branch/Beta.txt'], '实际 UI 必须移除旧文件并显示新文件')
    local line = state.path_to_row[root .. '/branch/Beta.txt']
    assert(vim.api.nvim_buf_get_lines(state.buf, line - 1, line, false)[1]
      :sub(state.name_cols[line] + 1) == 'Beta.txt', '新增文件必须写入真实 buffer')
    assert(state.path_to_row[root .. '/bundle'] ~= state.path_to_row[tip],
      '外部新增目录打断单链后必须拆开原分组')
    assert(vim.api.nvim_win_get_cursor(state.win)[1] == state.path_to_row[selected],
      '树重建后必须保留仍存在文件的光标位置')
  end)
end

T['软链接节点在文件树显示指向并高亮失效链接，且环路软链接目录不触发死循环'] = function()
  child.lua_func(function()
    local Tree = require('vv-explorer.tree')
    local Render = require('vv-explorer.render')
    local root = vim.env.VV_TEST_TMP .. '/symlink-tree'
    vim.fn.mkdir(root .. '/real_dir/child', 'p')
    vim.fn.mkdir(root .. '/wrapper', 'p')
    vim.fn.writefile({ 'hello' }, root .. '/real.txt')

    assert(vim.uv.fs_symlink('real.txt', root .. '/file_link'))
    assert(vim.uv.fs_symlink('../real_dir', root .. '/wrapper/dir_link'))
    assert(vim.uv.fs_symlink('missing_target', root .. '/broken_link'))
    assert(vim.uv.fs_symlink('.', root .. '/loop_dir'))

    local home_target = vim.uv.os_homedir() .. '/sample-symlink-target'
    assert(vim.uv.fs_symlink(home_target, root .. '/home_link'))

    local state = {
      root = Tree.new_root(root),
      buf = vim.api.nvim_create_buf(false, true),
      win = vim.api.nvim_get_current_win(),
      opts = require('vv-explorer.config').resolve({ group_empty_dirs = true }),
    }
    vim.api.nvim_win_set_buf(state.win, state.buf)
    Tree.expand_to(state.root, root .. '/wrapper/dir_link')
    Render.render(state)

    -- 包装目录内仅有软链接目录时不得折叠跨过软链接边界
    assert(state.path_to_row[root .. '/wrapper'] ~= state.path_to_row[root .. '/wrapper/dir_link'],
      'group_empty_dirs 不应把软链接目录折叠进父目录行')
    assert(state.path_to_row[root .. '/loop_dir'], '自指环路软链接目录应正常渲染且不死循环')

    local ns = vim.api.nvim_get_namespaces()['vv-explorer']
    local function row_virt(path)
      local lnum = assert(state.path_to_row[path], '缺少节点行：' .. path)
      local marks = vim.api.nvim_buf_get_extmarks(state.buf, ns, { lnum - 1, 0 }, { lnum - 1, -1 }, { details = true })
      for _, mark in ipairs(marks) do
        if mark[4].virt_text then return mark[4].virt_text end
      end
    end

    local file_virt = assert(row_virt(root .. '/file_link'), '文件软链接应渲染 inline virt_text')
    assert(file_virt[1][1] == ' → real.txt' and file_virt[1][2] == 'VVExplorerSymlink',
      '有效文件软链接应显示指向与普通高亮：' .. vim.inspect(file_virt))

    local dir_virt = assert(row_virt(root .. '/wrapper/dir_link'), '目录软链接应渲染 inline virt_text')
    assert(dir_virt[1][1] == ' → ../real_dir' and dir_virt[1][2] == 'VVExplorerSymlink',
      '有效目录软链接应显示指向与普通高亮：' .. vim.inspect(dir_virt))

    local broken_virt = assert(row_virt(root .. '/broken_link'), '失效软链接应渲染 inline virt_text')
    assert(broken_virt[1][1] == ' → missing_target' and broken_virt[1][2] == 'VVExplorerSymlinkBroken',
      '失效软链接应显示指向与错误高亮：' .. vim.inspect(broken_virt))

    local home_virt = assert(row_virt(root .. '/home_link'), '指向 $HOME 下的软链接应渲染 inline virt_text')
    assert(home_virt[1][1] == ' → ~/sample-symlink-target',
      '$HOME 绝对软链接目标应折叠为 ~：' .. vim.inspect(home_virt))

    -- 真实 buffer 文本仍只含文件名，不污染真实列
    local lines = vim.api.nvim_buf_get_lines(state.buf, 0, -1, false)
    local fl = state.path_to_row[root .. '/file_link']
    assert(lines[fl]:sub(state.name_cols[fl] + 1) == 'file_link', 'buffer 真实行文不得掺入软链接后缀')

    -- 多级软链接与 symlink_target = 'direct' | 'resolved' | false
    assert(vim.uv.fs_symlink('file_link', root .. '/chain_link'))
    assert(vim.uv.fs_symlink('broken_link', root .. '/broken_chain'))
    assert(vim.uv.fs_symlink('cycle_b', root .. '/cycle_a'))
    assert(vim.uv.fs_symlink('cycle_a', root .. '/cycle_b'))
    Tree.refresh(state.root)
    Render.render(state)

    local direct_chain = assert(row_virt(root .. '/chain_link'))
    assert(direct_chain[1][1] == ' → file_link', '默认 direct 模式应只跟一跳：' .. vim.inspect(direct_chain))

    state.opts.symlink_target = 'resolved'
    Render.render(state)
    local real_root = vim.fs.normalize(assert(vim.uv.fs_realpath(root)))
    local resolved_chain = assert(row_virt(root .. '/chain_link'))
    assert(resolved_chain[1][1] == ' → ' .. real_root .. '/real.txt',
      'resolved 模式应显示最终文件位置：' .. vim.inspect(resolved_chain))
    local resolved_broken = assert(row_virt(root .. '/broken_chain'))
    assert(resolved_broken[1][1] == ' → ' .. real_root .. '/missing_target'
      and resolved_broken[1][2] == 'VVExplorerSymlinkBroken',
      'resolved 模式对多级失效软链接应显示最终缺失位置：' .. vim.inspect(resolved_broken))
    local resolved_cycle = assert(row_virt(root .. '/cycle_a'))
    assert(resolved_cycle[1][1] == ' → cycle_b (loop)'
      and resolved_cycle[1][2] == 'VVExplorerSymlinkBroken',
      'resolved 模式对成环软链接应标明 (loop)：' .. vim.inspect(resolved_cycle))

    state.opts.symlink_target = false
    Render.render(state)
    assert(row_virt(root .. '/chain_link') == nil, 'symlink_target=false 时不应渲染软链接指向')
    assert(row_virt(root .. '/broken_link') == nil, 'symlink_target=false 时失效软链接也不应渲染后缀')
    local broken_row = state.path_to_row[root .. '/broken_link']
    local broken_marks = vim.api.nvim_buf_get_extmarks(state.buf, ns, { broken_row - 1, 0 }, { broken_row - 1, -1 }, { details = true })
    local has_broken_hl = false
    for _, mark in ipairs(broken_marks) do
      if mark[4].hl_group == 'VVExplorerSymlinkBroken' then has_broken_hl = true end
    end
    assert(has_broken_hl, 'symlink_target=false 时失效软链接名称仍应保留错误色高亮')

    local ok = pcall(require('vv-explorer.config').resolve, { symlink_target = 'invalid' })
    assert(not ok, '非法 symlink_target 应在配置边界报错')
  end)
end

return T
