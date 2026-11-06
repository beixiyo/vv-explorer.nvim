local H = dofile('tests/helpers.lua')
local T, child = H.new_set()

T['metadata 刷盘失败返回错误和两条精确路径，payload 与新建原路径均保留'] = function()
  child.lua_func(function()
    local Fs = require('vv-utils.fs')
    local Store = require('vv-explorer.trash.store')
    local root = vim.fn.tempname()
    local store = Store.new({ enabled = true, max_items = 1 }, root .. '/trash')
    local source = root .. '/source.bin'
    local bytes = 'original\0payload\n'
    Fs.write_all(source, bytes)

    -- 真实 write_all 已写临时文件，再注入 fsync 失败；不是伪造 trash 返回值
    local fsync = vim.uv.fs_fsync
    vim.uv.fs_fsync = function()
      vim.fn.writefile({ 'external replacement' }, source, 'b')
      return nil, 'EIO: injected metadata fsync failure'
    end
    local ok, result = pcall(store.trash, store, { source })
    vim.uv.fs_fsync = fsync
    assert(ok, result)
    local entry = assert(store:list()[1], '失败后 payload 必须仍在回收站')
    assert(Fs.read_all(entry.trash_path) == bytes, '写 metadata 失败不能丢失或改写 payload 字节')
    assert(Fs.read_all(source) == 'external replacement', '不得自动搬回覆盖外部新建的原路径')
    assert(not Fs.exists(entry.meta_path), '失败的原子写入不应发布 metadata')
    assert(#result.trashed == 0 and #result.failed == 1, 'metadata 失败不得加入 trashed 成功集合')
    local message = result.failed[1]
    assert(message:find(source, 1, true), '错误必须提供精确原路径')
    assert(message:find(entry.trash_path, 1, true), '错误必须提供精确保留位置')
    assert(message:find('metadata', 1, true) and message:find('retained', 1, true), '错误必须说明恢复信息失败且 payload 已保留')
    assert(message:find('EIO', 1, true), '错误必须保留底层写失败原因')
  end)
end

T['混合批次仅正常条目成功且可恢复，失败 payload 不被后续成功触发的淘汰删除'] = function()
  child.lua_func(function()
    local Fs = require('vv-utils.fs')
    local Store = require('vv-explorer.trash.store')
    local root = vim.fn.tempname()
    local store = Store.new({ enabled = true, max_items = 1 }, root .. '/trash')
    local bad, good = root .. '/bad.bin', root .. '/good.bin'
    Fs.write_all(bad, 'bad\0bytes')
    Fs.write_all(good, 'good\0bytes')
    local write_all = Fs.write_all
    Fs.write_all = function(path, content, opts)
      if path:sub(-10) == '.meta.json' and vim.json.decode(content).original_path == bad then
        error('injected metadata write failure')
      end
      return write_all(path, content, opts)
    end
    local ok, result = pcall(store.trash, store, { bad, good })
    Fs.write_all = write_all
    assert(ok, result)
    local entries = store:list()
    local failed_entry, good_entry
    for _, entry in ipairs(entries) do
      if entry.original_path == good then good_entry = entry else failed_entry = entry end
    end
    assert(failed_entry and good_entry, '混合批次必须保留两份实际 payload')
    local good_meta = Fs.read_all(good_entry.meta_path)
    -- 跨越 schedule 边界，确实执行本批成功项调度的自动淘汰
    local settled = false
    vim.schedule(function() settled = true end)
    assert(vim.wait(1000, function() return settled end), '自动淘汰调度必须完成')
    assert(Fs.exists(failed_entry.trash_path), '成功项触发自动淘汰不能删除失败 payload')
    assert(Fs.read_all(failed_entry.trash_path) == 'bad\0bytes', '失败 payload 字节必须保留')
    assert(Fs.read_all(good_entry.meta_path) == good_meta, '失败项不得破坏成功项 metadata')
    assert(vim.deep_equal(result.trashed, { good }) and #result.failed == 1, '混合结果仅将完整成功项加入 trashed')
    assert(not Fs.exists(bad) and not Fs.exists(good), '缩小版修复不自动搬回源路径')
    assert(store:restore(good_entry) == good and Fs.read_all(good) == 'good\0bytes', '成功项必须保持现有恢复契约')
    assert(Fs.read_all(failed_entry.trash_path) == 'bad\0bytes', '恢复成功项不能误删失败 payload')
  end)
end

T['重新加载后自动限额只计算有效 metadata，孤儿和损坏记录保留且仍可显式删除'] = function()
  child.lua_func(function()
    local Fs = require('vv-utils.fs')
    local Store = require('vv-explorer.trash.store')
    local root = vim.fn.tempname()
    local trash = root .. '/trash'
    Store.new({ enabled = true, max_items = 1 }, trash)
    local records = {
      { name = 'missing' },
      { name = 'broken', raw = '{broken json' },
      { name = 'no-path', raw = vim.json.encode({ trashed_at = 3 }) },
      { name = 'relative-path', raw = vim.json.encode({ original_path = 'relative.txt', trashed_at = 3 }) },
      { name = 'no-time', raw = vim.json.encode({ original_path = root .. '/no-time' }) },
    }
    for _, record in ipairs(records) do
      Fs.write_all(trash .. '/' .. record.name, record.name .. '\0bytes')
      if record.raw then Fs.write_all(trash .. '/' .. record.name .. '.meta.json', record.raw) end
    end
    for index, name in ipairs({ 'old', 'new' }) do
      Fs.write_all(trash .. '/' .. name, name .. '\0bytes')
      Fs.write_all(trash .. '/' .. name .. '.meta.json', vim.json.encode({
        original_path = root .. '/' .. name, trashed_at = index,
      }))
    end
    package.loaded['vv-explorer.trash.store'] = nil
    local reloaded = require('vv-explorer.trash.store').new({ enabled = true, max_items = 1 }, trash)
    reloaded:enforce_max_items()
    for _, record in ipairs(records) do
      local path = trash .. '/' .. record.name
      assert(Fs.exists(path), '自动限额不得删除缺有效 metadata 的 payload：' .. record.name)
      assert(Fs.read_all(path) == record.name .. '\0bytes', '保留项字节不得变化：' .. record.name)
      if record.raw then assert(Fs.read_all(path .. '.meta.json') == record.raw, '不得改写或删除既有无效 metadata') end
    end
    assert(not Fs.exists(trash .. '/old') and not Fs.exists(trash .. '/old.meta.json'), '正常有效旧条目仍须按限额淘汰')
    assert(Fs.read_all(trash .. '/new') == 'new\0bytes', '孤儿不得占用正常有效条目的限额')
    local entries = reloaded:list()
    assert(#entries == #records + 1, 'list 仍包含孤儿，而限额只计算有效条目')
    local orphan
    for _, entry in ipairs(entries) do if entry.trash_name == 'missing' then orphan = entry end end
    reloaded:delete_entry(assert(orphan))
    assert(not Fs.exists(trash .. '/missing'), '用户显式删除孤儿的既有能力必须保留')
  end)
end

T['非对象及字段类型错误的 metadata 不使自动淘汰崩溃或删除 payload'] = function()
  child.lua_func(function()
    local Fs = require('vv-utils.fs')
    local Store = require('vv-explorer.trash.store')
    local root = vim.fn.tempname()
    local store = Store.new({ enabled = true, max_items = 0 }, root .. '/trash')
    local invalid = {
      'false', 'null', '42', '[]',
      vim.json.encode({ original_path = 42, trashed_at = 1 }),
      vim.json.encode({ original_path = root .. '/source', trashed_at = 'bad' }),
    }
    for index, raw in ipairs(invalid) do
      local path = root .. '/trash/item-' .. index
      Fs.write_all(path, 'payload-' .. index)
      Fs.write_all(path .. '.meta.json', raw)
    end
    store:enforce_max_items()
    assert(#store:list() == #invalid, '所有无效 metadata 条目都必须保留且可列出')
    for index, raw in ipairs(invalid) do
      local path = root .. '/trash/item-' .. index
      assert(Fs.read_all(path) == 'payload-' .. index, '无效 metadata 不能导致 payload 丢失')
      assert(Fs.read_all(path .. '.meta.json') == raw, '不能盲删外部写入的无效 metadata')
    end
  end)
end

T['删除调用方透传 metadata 失败位置并保留失败项 buffer，不假报成功'] = function()
  child.lua_func(function()
    local Fs = require('vv-utils.fs')
    local pending
    package.loaded['vv-utils.confirm'] = { open = function(opts)
      pending = opts
      return { close = function() end }
    end }
    local Trash = require('vv-explorer.trash')
    Trash.setup({ enabled = true, max_items = 1 })
    local root = vim.fn.tempname()
    local source = root .. '/source.bin'
    Fs.write_all(source, 'caller\0payload')
    vim.cmd.edit(vim.fn.fnameescape(source))
    local source_buf = vim.api.nvim_get_current_buf()
    local tree_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_win_set_buf(0, tree_buf)
    local state = {
      buf = tree_buf, win = vim.api.nvim_get_current_win(), root = { path = root },
      cursor_node = { path = source, name = 'source.bin' }, selection = {},
    }
    local Actions = {}
    local refreshed = false
    require('vv-explorer.actions.mutations').attach(Actions, {
      selected_paths = function() return {} end,
      ensure_state_fields = function() end,
    }, {
      target_node = function() return state.cursor_node end,
      after_fs_change = function() refreshed = true end,
    })
    local notices = {}
    vim.notify = function(message, level) notices[#notices + 1] = { message = message, level = level } end
    Actions.delete(state)
    assert(pending, '真实调用方必须先要求确认')
    local fsync = vim.uv.fs_fsync
    vim.uv.fs_fsync = function() return nil, 'EIO: injected metadata failure' end
    local ok, err = pcall(pending.on_confirm)
    vim.uv.fs_fsync = fsync
    assert(ok, err)
    local entry = assert(Trash.list()[1])
    assert(Fs.read_all(entry.trash_path) == 'caller\0payload', '调用方错误提示期间 payload 必须仍完整保留')
    assert(#notices == 1 and notices[1].level == vim.log.levels.ERROR, 'metadata 失败必须走现有 ERROR 通知，而非成功提示')
    assert(notices[1].message:find(source, 1, true) and notices[1].message:find(entry.trash_path, 1, true), '调用方通知不能丢失原路径和保留位置')
    assert(vim.api.nvim_buf_is_valid(source_buf), '失败项不能按成功集合清理 buffer')
    assert(refreshed, '失败后仍需刷新树以反映已发生的搬移')
  end)
end

T['原始相对路径和不完整 UNC 在重载后不取得自动淘汰资格'] = function()
  child.lua_func(function()
    local Fs = require('vv-utils.fs')
    local Store = require('vv-explorer.trash.store')
    local root = vim.fn.tempname()
    local trash = root .. '/trash'
    Store.new({ enabled = true, max_items = 0 }, trash)
    -- HOME 已由 child 隔离为绝对路径：展开这些值会误授予自动删除资格。
    local paths = {
      '~/lost', '$HOME/lost', '${HOME}/lost', 'relative/lost', './lost', '../lost',
      'C:lost', 'C:', '\\lost', '//', '//server', '//server/',
      '\\\\', '\\\\server', '\\\\server\\',
    }
    local metadata = {}
    for index, path in ipairs(paths) do
      local payload = trash .. '/item-' .. index
      metadata[index] = vim.json.encode({ original_path = path, trashed_at = 1 })
      Fs.write_all(payload, 'retained\0' .. index)
      Fs.write_all(payload .. '.meta.json', metadata[index])
    end
    package.loaded['vv-explorer.trash.store'] = nil
    local store = require('vv-explorer.trash.store').new({ enabled = true, max_items = 0 }, trash)
    store:enforce_max_items()
    for index, path in ipairs(paths) do
      local payload = trash .. '/item-' .. index
      assert(Fs.exists(payload), '原始非绝对路径不能取得自动删除资格：' .. path)
      assert(Fs.read_all(payload) == 'retained\0' .. index, '保护项字节必须保留：' .. path)
      assert(Fs.read_all(payload .. '.meta.json') == metadata[index], '无效路径记录不得被改写或删除：' .. path)
    end
    local entries = store:list()
    assert(#entries == #paths, '重载后所有无效路径项仍须可列出')
    for _, entry in ipairs(entries) do
      assert(not entry.metadata_valid, '原始非绝对路径不能标为有效 metadata')
    end
  end)
end

T['POSIX 盘符绝对路径与完整 UNC 原文保留并参与限额，不在本机尝试 Windows 恢复'] = function()
  child.lua_func(function()
    local Fs = require('vv-utils.fs')
    local Store = require('vv-explorer.trash.store')
    local root = vim.fn.tempname()
    local trash = root .. '/trash'
    local store = Store.new({ enabled = true, max_items = 0 }, trash)
    -- Windows 路径仅作为 metadata：实际 payload 全在隔离的本机临时目录。
    local paths = {
      '/work/lost', '/', '///work/lost', '/work/$HOME/lost',
      'C:/work/lost', 'C:\\work\\lost', 'C:/', 'C:\\',
      '//server/share/lost', '//server/share', '\\\\server\\share\\lost', '\\\\server\\share',
    }
    local expected = {}
    for index, path in ipairs(paths) do
      local name = 'item-' .. index
      expected[name] = path
      Fs.write_all(trash .. '/' .. name, 'eligible\0' .. index)
      Fs.write_all(trash .. '/' .. name .. '.meta.json', vim.json.encode({ original_path = path, trashed_at = index }))
    end
    local entries = store:list()
    assert(#entries == #paths, '所有合法记录必须可列出')
    for _, entry in ipairs(entries) do
      assert(entry.original_path == expected[entry.trash_name], '合法绝对路径原文必须保留：' .. expected[entry.trash_name])
      assert(entry.metadata_valid, '合法绝对路径必须保留限额资格：' .. entry.original_path)
    end
    store:enforce_max_items()
    assert(#store:list() == 0, '有效 metadata 在零限额时仍须全部淘汰')
    for name in pairs(expected) do
      assert(not Fs.exists(trash .. '/' .. name), '有效 payload 必须按限额淘汰')
      assert(not Fs.exists(trash .. '/' .. name .. '.meta.json'), '有效 metadata 必须随 payload 清理')
    end
  end)
end

return T
