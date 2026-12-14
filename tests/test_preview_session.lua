local T, child = dofile('tests/helpers.lua').new_set()

T['外部选择器确认时复用目录属性窗，关闭树不撤销打开结果'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    F.move('dir')
    assert(vim.bo[F.shown()].buftype == 'nofile', '目录应显示属性页')
    local win = F.explorer.prepare_open()
    assert(win == F.main and F.shown() == F.base, '应结算预览并返回原编辑窗')
    vim.api.nvim_set_current_win(win)
    vim.cmd.edit(vim.fn.fnameescape(F.root .. '/C.txt'))
    F.explorer.close()
    assert(F.name() == 'C.txt' and vim.fn.winnr('$') == 1, '打开结果应保留且不额外分屏')
  end)
end

T['真实 jk 与 q 关闭将连续文件预览还原到原文件及视图'] = function()
  child.lua([[F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')(); F.position('B.txt')]])
  child.type_keys('j')
  child.lua([[assert(vim.wait(1000, function() return F.name() == 'C.txt' end), '真实 j 必须触发 C 预览')]])
  child.type_keys('j')
  child.lua([[assert(vim.wait(1000, function() return F.name() == 'D.txt' end), '第二次 j 必须触发 D 预览')]])
  child.type_keys('k')
  child.lua([[assert(vim.wait(1000, function() return F.name() == 'C.txt' end), '真实 k 必须触发 C 预览')]])
  child.type_keys('q')
  child.lua([[
    assert(not F.explorer.is_open(), 'q 必须关闭面板')
    assert(F.shown() == F.base, '仅 jk 预览后 q 必须回到 B')
    assert(vim.deep_equal(vim.api.nvim_win_call(F.main, vim.fn.winsaveview), F.view), '恢复 B 必须恢复原视图')
  ]])
end

T['已固定 A 的悬停不丢 B 基线且公开 toggle 与 reveal 同样撤销'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    local bl = require('vv-bufferline')
    bl.setup({})
    local a = vim.fn.bufadd(F.root .. '/A.txt')
    vim.fn.bufload(a)
    vim.bo[a].buflisted = true
    bl.clear_preview(F.main, a, { promote = true })
    assert(bl.has(F.main, a), '前置：A 必须是当前窗口固定标签')
    F.move('A.txt')
    assert(F.shown() == a, '必须真正悬停到已固定 A')
    F.move('C.txt')
    F.explorer.toggle()
    assert(F.shown() == F.base, '经过已固定 A 的预览链不能把恢复基线改成 A')
    assert(vim.api.nvim_buf_is_valid(a) and vim.bo[a].buflisted, '固定 A 不能被删除')
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    F.move('A.txt')
    F.explorer.reveal()
    assert(F.shown() == F.base, 'leader e 的 reveal 关闭也必须从已固定 A 回 B')
  end)
end

for _, key in ipairs({ 'l', '<CR>' }) do
  T['确认 ' .. key .. ' 保留目标并使后续预览回到新基线'] = function()
    child.lua('confirm_key = ' .. vim.inspect(key))
    child.lua_func(function()
      local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
      F.move('C.txt')
      F.key(confirm_key)
      assert(F.name() == 'C.txt' and vim.bo[F.shown()].buflisted, '确认必须固定 C')
      F.explorer.close()
      assert(F.name() == 'C.txt', '关闭不能撤销确认的 C')
      F.explorer.open()
      F.tree = vim.api.nvim_get_current_win()
      F.move('D.txt')
      F.explorer.close()
      assert(F.name() == 'C.txt', '新会话必须以确认的 C 为基线')
    end)
  end
end

T['编辑晋升的 C 保留数据且后续 D 预览回到 C'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    F.move('C.txt')
    local c = F.shown()
    vim.api.nvim_set_current_win(F.main)
    F.key('i用户修改<Esc>')
    F.explorer.close()
    assert(F.shown() == c and vim.bo[c].modified, '编辑后关闭必须保留 C 和修改')
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    F.move('D.txt')
    F.explorer.close()
    assert(F.shown() == c, '修改晋升后的 C 必须成为新的恢复基线')
    assert(vim.api.nvim_buf_get_lines(c, 0, 1, false)[1]:find('用户修改', 1, true), '用户数据不能丢失')
  end)
end

T['外部 edit 后关闭不抢占用户窗口，重新预览以外部文件为基线'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    F.move('C.txt')
    vim.api.nvim_win_call(F.main, function() vim.cmd.edit(vim.fn.fnameescape(F.root .. '/E.txt')) end)
    F.explorer.close()
    assert(F.name() == 'E.txt', '关闭不能覆盖外部 edit')
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    F.move('D.txt')
    F.explorer.close()
    assert(F.name() == 'E.txt', '外部 edit 后的新会话应恢复 E')
  end)
end

T['目录与二进制穿插文件预览仍回 B 并取消目录扫描'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')({ directory_preview = { scan_on_demand = false } })
    F.move('C.txt')
    F.move('dir')
    local dir_buf = F.shown()
    assert(vim.b[dir_buf].vv_explorer_dir_info, '必须挂载目录属性页')
    F.move('image.png')
    assert(not vim.api.nvim_buf_is_valid(dir_buf), '旧目录属性页应被清理')
    F.move('D.txt')
    F.move('dir')
    local Dir = require('vv-explorer.preview.dir')
    local _, scope = next(Dir.scope)
    assert(scope, '前置：必须启动目录扫描')
    F.explorer.close()
    assert(F.shown() == F.base, '目录/二进制/文件链关闭必须回 B')
    assert(next(Dir.scanning) == nil, '关闭必须取消目录扫描')
    vim.wait(200)
    assert(F.shown() == F.base, '旧扫描回调不能复活预览')
  end)
end

T['suspend 也撤销预览而恢复回调开启独立会话'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    F.move('C.txt')
    local resume = F.explorer.suspend({ focus = true })
    assert(F.shown() == F.base, '临时隐藏必须撤销未确认 C')
    vim.api.nvim_win_call(F.main, function() vim.cmd.edit(vim.fn.fnameescape(F.root .. '/E.txt')) end)
    resume()
    F.tree = vim.api.nvim_get_current_win()
    F.move('D.txt')
    F.explorer.close()
    assert(F.name() == 'E.txt', '恢复面板的新会话不得沿用旧 B 基线')
  end)
end

T['原 B 失效沿自定义恢复与空白兜底，不改别的窗口或 tab'] = function()
  child.lua_func(function()
    local calls = 0
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')({
      restore_main_win = function(win)
        assert(vim.api.nvim_get_current_win() == win, '恢复回调必须在目标窗上下文')
        calls = calls + 1
      end,
    })
    F.move('C.txt')
    vim.api.nvim_buf_delete(F.base, { force = true })
    vim.cmd.tabnew()
    local other_win, other_buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
    F.explorer.close()
    assert(calls == 1, '原 B 失效时必须调用既有 restore_main_win')
    assert(vim.api.nvim_buf_get_name(F.shown()) == '', '回调不换内容且无 dashboard 时必须空白兜底')
    assert(vim.api.nvim_win_get_buf(other_win) == other_buf, '不得改写其它 tab')
    assert(vim.api.nvim_get_current_win() == other_win, '关闭不得抢其它 tab 焦点')
  end)
end

T['原主窗消失不在另一编辑窗恢复 B，跨 tab 可见预览不被删除'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    F.move('C.txt')
    local c = F.shown()
    vim.cmd.tabnew()
    local other = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(other, c)
    vim.api.nvim_set_current_win(F.tree)
    vim.cmd('rightbelow vsplit ' .. vim.fn.fnameescape(F.root .. '/E.txt'))
    local extra = vim.api.nvim_get_current_win()
    vim.api.nvim_win_close(F.main, true)
    F.explorer.close()
    assert(vim.fn.fnamemodify(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(extra)), ':t') == 'E.txt', '原窗失效不得恢复到其它 split')
    assert(vim.api.nvim_buf_is_valid(c) and vim.api.nvim_win_get_buf(other) == c, '另一 tab 可见的 C 必须保留')
  end)
end

T['生产 CursorMoved 首次同步、长间隔同步、快速连切仅尾项且关闭重开取消旧任务'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')({ preview_debounce_ms = 138 })
    local P = require('vv-explorer.preview')
    local shown, original = {}, P.preview_file
    P.preview_file = function(state, path)
      shown[#shown + 1] = { name = vim.fn.fnamemodify(path, ':t'), at = vim.uv.hrtime() / 1e6 }
      return original(state, path)
    end
    F.move('C.txt')
    assert(#shown == 1 and F.name() == 'C.txt', '首次 CursorMoved 应同步预览，不等待 138ms timer')
    vim.wait(240)
    F.move('D.txt')
    assert(#shown == 2 and F.name() == 'D.txt', '长间隔单步仍须同步预览')
    F.move('A.txt')
    F.move('C.txt')
    F.move('E.txt')
    assert(#shown == 2, '快速 burst 的中间项不得立即预览')
    assert(vim.wait(1000, function() return #shown == 3 end), '尾沿必须交付末项')
    assert(shown[3].name == 'E.txt', '尾沿只能预览最后 E')
    vim.wait(240)
    assert(#shown == 3, '不得重复交付尾项')
    F.move('C.txt')
    F.move('D.txt')
    F.explorer.close()
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    vim.wait(240)
    assert(F.shown() == F.base and #shown == 4, '关闭前排队的 D 不得在重开后复活')
    F.move('A.txt')
    assert(#shown == 5 and F.name() == 'A.txt', '重开后的首次移动须同步预览')
  end)
end

T['零阈值连续 CursorMoved 全部同步预览'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    for _, name in ipairs({ 'C.txt', 'D.txt', 'A.txt' }) do
      F.move(name)
      assert(F.name() == name, '零阈值每次必须同步预览：' .. name)
    end
    F.explorer.close()
    assert(F.shown() == F.base, '零阈值也必须撤销会话')
  end)
end

T['回到原 B 不走空白兜底，未 listed 的基线也不被链内清理'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    vim.bo[F.base].buflisted = false
    F.move('C.txt')
    F.move('B.txt')
    F.move('D.txt')
    assert(vim.api.nvim_buf_is_valid(F.base), '链内回访不能删除未 listed 的恢复基线')
    F.move('B.txt')
    F.explorer.close()
    assert(F.shown() == F.base, '关闭时已经回到 B 就不能换成空白兜底')
  end)
end

T['无 bufferline 时悬停 listed A 同样回 B 且不删 A'] = function()
  child.lua_func(function()
    vim.opt.runtimepath:remove(vim.env.VV_BUFFERLINE)
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    local a = vim.fn.bufadd(F.root .. '/A.txt')
    vim.fn.bufload(a)
    vim.bo[a].buflisted = true
    F.move('A.txt')
    assert(F.shown() == a, '前置：必须预览已 listed A')
    F.explorer.close()
    assert(F.shown() == F.base, '没有 bufferline 也必须恢复 B')
    assert(vim.api.nvim_buf_is_valid(a) and vim.bo[a].buflisted, '不能删除 listed A')
  end)
end

T['同会话确认及编辑后继续预览只撤销后续悬停'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    F.move('C.txt')
    F.key('l')
    F.move('D.txt')
    F.explorer.close()
    assert(F.name() == 'C.txt', '确认后同会话继续悬停也必须回 C，不得回 B')
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    F.move('A.txt')
    local a = F.shown()
    vim.api.nvim_set_current_win(F.main)
    F.key('i修改<Esc>')
    F.move('D.txt')
    F.explorer.close()
    assert(F.shown() == a and vim.bo[a].modified, '编辑后同会话继续预览应回到已修改 A')
  end)
end

T['关闭后已经排进 schedule 的尾沿回调也不能越过重开会话'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')({ preview_debounce_ms = 138 })
    F.move('C.txt')
    local queued, schedule = {}, vim.schedule
    vim.schedule = function(fn) queued[#queued + 1] = fn end
    F.move('D.txt')
    vim.wait(240)
    vim.schedule = schedule
    assert(#queued > 0, '前置：真实 timer 必须已向 schedule 队列交付回调')
    F.explorer.close()
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    F.position('E.txt')
    for _, fn in ipairs(queued) do fn() end
    assert(F.shown() == F.base, '旧队列回调不能借新 state.win 预览 E')
    F.move('A.txt')
    assert(F.name() == 'A.txt', '旧回调被丢弃后新会话仍可立即预览')
  end)
end

T['关闭撤销 removed 预览不复活分组，确认其它文件也不顺手晋升它'] = function()
  child.lua_func(function()
    local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
    local bl, State = require('vv-bufferline'), require('vv-bufferline.state')
    bl.setup({})
    local a = vim.fn.bufadd(F.root .. '/A.txt')
    vim.fn.bufload(a)
    vim.bo[a].buflisted = true
    vim.api.nvim_win_call(F.main, function() vim.cmd.split() end)
    local other
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if win ~= F.main and win ~= F.tree then other = win end
    end
    assert(other, '前置：需要第二编辑窗口')
    vim.api.nvim_win_set_buf(other, a)
    State.add(other, a)
    State.detach(F.main, a)
    vim.api.nvim_set_current_win(F.main)
    F.move('A.txt')
    assert(State.is_preview(F.main, a) and State.is_removed(F.main, a), '悬停不得复原 removed 分组')
    F.explorer.close()
    assert(F.shown() == F.base, '关闭应回 B')
    assert(State.is_removed(F.main, a) and not bl.has(F.main, a), '关闭不得晋升已移除 A')
    assert(vim.api.nvim_win_get_buf(other) == a and bl.has(other, a), '另一窗口的固定 A 必须保留')
    vim.api.nvim_set_current_win(F.main)
    F.explorer.open()
    F.tree = vim.api.nvim_get_current_win()
    -- 多窗场景显式聚焦目标编辑窗，再返回树，避免假设分屏遍历顺序
    vim.api.nvim_set_current_win(F.main)
    F.move('A.txt')
    F.position('C.txt')
    F.key('l')
    assert(F.name() == 'C.txt' and bl.has(F.main, F.shown()), 'l 必须确认当前 C：' .. vim.inspect({
      shown = F.name(), member = bl.has(F.main, F.shown()), current = vim.api.nvim_get_current_win(),
      main = F.main, tree = F.tree, node = F.explorer.get_node_path(), sessions = require('vv-explorer.preview.mount').session,
    }))
    assert(State.is_removed(F.main, a) and not bl.has(F.main, a), '确认 C 不得顺手晋升旧悬停 A')
    F.explorer.close()
    assert(F.name() == 'C.txt', '确认后关闭保留 C')
  end)
end

for _, scenario in ipairs({ '正常恢复', '原 B 失效', '恢复写入失败', '原窗关闭', '外部 edit', '窗口锁定' }) do
  T['非 removed 跨分屏悬停关闭不新增标签：' .. scenario] = function()
    child.lua('revision_scenario = ' .. vim.inspect(scenario))
    child.lua_func(function()
      local F = dofile(vim.env.VV_TEST_REPO .. '/tests/fixtures/preview_session.lua')()
      local bl, State = require('vv-bufferline'), require('vv-bufferline.state')
      bl.setup({})
      vim.api.nvim_win_call(F.main, function() vim.cmd.split() end)
      local other
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if win ~= F.main and win ~= F.tree then other = win end
      end
      assert(other, '前置：需要第二编辑窗口')
      -- 只在另一个真实 split 显式打开 A，不能给主窗设置 removed 绕过 render 自动纳入分组
      vim.api.nvim_set_current_win(other)
      vim.cmd.edit(vim.fn.fnameescape(F.root .. '/A.txt'))
      local a = vim.api.nvim_get_current_buf()
      assert(vim.bo[a].buflisted and bl.has(other, a), '前置：另一分屏必须固定且 listed A')
      assert(not bl.has(F.main, a) and not State.is_removed(F.main, a), '前置：主窗从未纳入或移除 A')
      vim.api.nvim_set_current_win(F.main)
      F.move('A.txt')
      assert(F.shown() == a and State.is_preview(F.main, a), 'A 必须真正挂载为主窗预览')
      assert(not bl.has(F.main, a) and not State.is_removed(F.main, a), '悬停不得新增 A 标签或伪造 removed')

      local set_buf = vim.api.nvim_win_set_buf
      local failures = 0
      if revision_scenario == '原 B 失效' then
        vim.api.nvim_buf_delete(F.base, { force = true })
      elseif revision_scenario == '恢复写入失败' then
        vim.api.nvim_win_set_buf = function(win, buf)
          if win == F.main and buf == F.base then
            failures = failures + 1
            error('夹具：原 B 恢复失败，必须继续已有兜底')
          end
          return set_buf(win, buf)
        end
      elseif revision_scenario == '原窗关闭' then
        vim.api.nvim_win_close(F.main, true)
      elseif revision_scenario == '外部 edit' then
        vim.api.nvim_win_call(F.main, function() vim.cmd.edit(vim.fn.fnameescape(F.root .. '/E.txt')) end)
      elseif revision_scenario == '窗口锁定' then
        vim.wo[F.main].winfixbuf = true
      end
      F.explorer.close()
      vim.api.nvim_win_set_buf = set_buf
      assert(not F.explorer.is_open(), '公开 close 必须关闭树')
      assert(vim.api.nvim_buf_is_valid(a) and vim.api.nvim_win_get_buf(other) == a and bl.has(other, a),
        '关闭不得删除或改写另一 split 的固定 A')
      if revision_scenario == '原窗关闭' then
        assert(not vim.api.nvim_win_is_valid(F.main), '不得重建原窗或改用其它窗恢复')
      else
        if revision_scenario == '正常恢复' then
          assert(F.shown() == F.base, '关闭必须恢复 B')
        elseif revision_scenario == '外部 edit' then
          assert(F.name() == 'E.txt', '关闭不得抢回外部 edit')
        elseif revision_scenario == '窗口锁定' then
          assert(F.shown() == a and vim.wo[F.main].winfixbuf, '恢复全部失败时不得强制换窗或删除可见 A')
        else
          assert(vim.api.nvim_buf_get_name(F.shown()) == '', '失效或写入失败须沿用空白兜底')
          if revision_scenario == '恢复写入失败' then assert(failures == 1, '必须实际执行失败路径') end
        end
        assert(not bl.has(F.main, a), '关闭不得把非 removed 悬停 A 新增到主窗标签组')
        assert(not State.is_preview(F.main, a) and not State.is_removed(F.main, a), '结算必须释放 preview，不能伪造 removed')
      end
    end)
  end
end

return T
