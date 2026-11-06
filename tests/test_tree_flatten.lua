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

return T
