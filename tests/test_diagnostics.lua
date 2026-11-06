local H = dofile('tests/helpers.lua')
local T, child = H.new_set()

local function run(case)
  child.lua_func(function()
    function diagnostic_fixture()
      local root = vim.fn.tempname()
      vim.fn.mkdir(root, 'p')
      local path = root .. '/target.lua'
      vim.fn.writefile({ 'return true' }, path)
      vim.cmd.edit(vim.fn.fnameescape(path))
      local buf = vim.api.nvim_get_current_buf()
      local namespace = vim.api.nvim_create_namespace('diagnostics-fixture')
      local fixture = { collections = 0, renders = 0 }
      local diagnostics = require('vv-explorer.diagnostics')
      local shared = require('vv-utils.diagnostics')
      local render = require('vv-explorer.render')
      local collect, draw = shared.collect_by_path, render.render
      -- 只观测调用；采集、树渲染和调度均执行真实生产实现
      shared.collect_by_path = function()
        fixture.collections = fixture.collections + 1
        return collect()
      end
      render.render = function(state)
        fixture.state = state
        fixture.renders = fixture.renders + 1
        return draw(state)
      end
      local explorer = require('vv-explorer')
      explorer.setup({
        cwd = root, preview = false, watch = false, follow_file = false,
        git = false, trash = false, global_mappings = false,
      })
      explorer.open()
      fixture.explorer, fixture.diagnostics = explorer, diagnostics
      function fixture.set(severities)
        local items = {}
        for _, severity in ipairs(severities) do
          items[#items + 1] = { lnum = 0, col = 0, severity = severity, message = '诊断夹具' }
        end
        vim.diagnostic.set(namespace, buf, items)
      end
      function fixture.drain()
        local done = false
        vim.schedule(function() done = true end)
        assert(vim.wait(1000, function() return done end), '诊断队列必须及时完成')
      end
      function fixture.expect(counts)
        assert(vim.deep_equal(fixture.state.diagnostics, { [path] = counts }),
          '诊断快照必须只有最新文件与严重级别计数：' .. vim.inspect(fixture.state.diagnostics))
        local symbol = diagnostics.symbol_for(counts)
        local row = assert(fixture.state.path_to_row[path]) - 1
        local marks = vim.api.nvim_buf_get_extmarks(fixture.state.buf,
          vim.api.nvim_get_namespaces()['vv-explorer'], { row, 0 }, { row, -1 }, { details = true })
        local found = false
        for _, mark in ipairs(marks) do
          for _, chunk in ipairs(mark[4].virt_text or {}) do
            if chunk[1] == symbol.glyph and chunk[2] == symbol.hl then found = true end
          end
        end
        assert(found, '真实树行必须渲染最新诊断的严重级别徽标与总数')
      end
      return fixture
    end
  end)
  child.lua_func(case)
end

T['首次刷新与诊断突发合并且后续突发显示最新内容'] = function()
  run(function()
    local f = diagnostic_fixture()
    local renders = f.renders
    f.set({ 1 })
    f.set({ 2, 2 })
    f.set({ 3, 3, 3 })
    assert(f.collections == 0, 'attach 与事件必须保持异步调度')
    f.drain()
    f.expect({ [3] = 3 })
    assert(f.collections == 1 and f.renders == renders + 1,
      '首次刷新与同批诊断事件必须只采集并重画一次')

    f.set({ 4 })
    f.set({ 1, 1, 2 })
    f.drain()
    f.expect({ [1] = 2, [2] = 1 })
    assert(f.collections == 2 and f.renders == renders + 2,
      '下一批诊断仍必须刷新一次，不能丢失末次内容')
  end)
end

T['detach 后排队回调不得恢复诊断或重画仍有效的窗口'] = function()
  run(function()
    local f = diagnostic_fixture()
    local renders = f.renders
    f.set({ 1 })
    f.diagnostics.detach(f.state)
    f.diagnostics.detach(f.state)
    f.set({ 2, 2 })
    f.drain()
    assert(f.state.diagnostics == nil, 'detach 后旧回调不得重新发布诊断快照')
    assert(f.collections == 0 and f.renders == renders, 'detach 后不得采集或重画')
  end)
end

T['同一 state detach 后重新 attach 只由新队列发布最新诊断'] = function()
  run(function()
    local f = diagnostic_fixture()
    local renders = f.renders
    f.set({ 1 })
    f.diagnostics.detach(f.state)
    f.diagnostics.attach(f.state)
    f.set({ 2, 2 })
    f.drain()
    f.expect({ [2] = 2 })
    assert(f.collections == 1 and f.renders == renders + 1,
      '旧 attach 队列必须失效，不能干扰同 state 新队列')
  end)
end

T['重复 attach 释放旧队列且保留当前诊断快照'] = function()
  run(function()
    local f = diagnostic_fixture()
    f.set({ 1 })
    f.diagnostics.refresh(f.state)
    f.expect({ [1] = 1 })
    local snapshot, renders = f.state.diagnostics, f.renders
    f.diagnostics.attach(f.state)
    assert(f.state.diagnostics == snapshot, '重复 attach 不应擦除已有快照')
    f.set({ 4, 4 })
    f.drain()
    f.expect({ [4] = 2 })
    assert(f.collections == 2 and f.renders == renders + 1,
      '重复 attach 只能保留新队列；显式 refresh 仍须同步完成')
  end)
end

T['隐藏面板不采集诊断且重开同步补齐真实树徽标'] = function()
  run(function()
    local f = diagnostic_fixture()
    f.set({ 1 })
    f.drain()
    f.expect({ [1] = 1 })
    local state, buf = f.state, f.state.buf
    local snapshot = vim.deepcopy(state.diagnostics)
    local collections, renders = f.collections, f.renders
    f.set({ 2 })
    f.explorer.close()
    f.set({ 3, 3, 3 })
    f.drain()
    f.diagnostics.refresh(state)
    assert(f.collections == collections and f.renders == renders,
      '已排队刷新和隐藏期间事件及显式 refresh 均不得采集或重画')
    assert(vim.deep_equal(state.diagnostics, snapshot),
      '隐藏期间应保留上次快照')
    f.explorer.open()
    assert(f.state == state and f.state.buf == buf, '重开必须复用同一面板 state 与 buffer')
    f.expect({ [3] = 3 })
    assert(f.collections == collections + 1, '重开必须在返回前同步补齐诊断')
  end)
end

return T
