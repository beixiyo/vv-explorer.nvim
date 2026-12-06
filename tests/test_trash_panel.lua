local H = dofile('tests/helpers.lua')
local T, child = H.new_set()

T["大量回收站条目固定标题和页脚，关闭取消统计"] = function()
  child.lua_func(function()
    -- 回收站面板在大量条目下仍应固定显示标题和操作提示

    local entries = {}
    for index = 1, 100 do
      entries[index] = {
        basename = ('file-%03d.txt'):format(index),
        original_path = ('/tmp/source/file-%03d.txt'):format(index),
        trashed_at = 1700000000 + index,
        size_bytes = index,
        trash_path = ('/tmp/trash/file-%03d.txt'):format(index),
        meta_path = ('/tmp/trash/file-%03d.json'):format(index),
      }
    end

    local cancelled = false
    local store = {
      list = function() return entries end,
      scan_size = function(_, callback)
        callback(5050)
        return { cancel = function() cancelled = true end }
      end,
      on_size = function() return function() end end,
      ensure_sizes = function() end,
    }

    local Panel = require('vv-explorer.trash.panel')
    Panel.setup()
    Panel.open(store)

    local window = vim.api.nvim_get_current_win()
    local buffer = vim.api.nvim_win_get_buf(window)
    local config = vim.api.nvim_win_get_config(window)
    local lines = vim.api.nvim_buf_get_lines(buffer, 0, -1, false)

    local function chunks_text(chunks)
      local parts = {}
      for _, chunk in ipairs(chunks or {}) do
        parts[#parts + 1] = chunk[1]
      end
      return table.concat(parts)
    end

    assert(#lines == #entries, '正文应只包含可滚动的回收站条目，标题与操作提示不占正文行')
    assert(config.height <= math.max(1, vim.o.lines - 4), '大量条目不应让浮窗越过屏幕边界')
    assert(chunks_text(config.title):find('100 items', 1, true), '边框标题应固定显示条目数')
    assert(chunks_text(config.title):find('4.9 KB', 1, true), '异步大小统计应更新边框标题')

    local footer_before = chunks_text(config.footer)
    vim.api.nvim_win_set_cursor(window, { #entries, 0 })
    local footer_after = chunks_text(vim.api.nvim_win_get_config(window).footer)
    assert(footer_before:find('↵/r Restore', 1, true), '边框 footer 应同时列出恢复的两个键：' .. footer_before)
    assert(vim.fn.maparg(']]', 'n', false, true).buffer ~= 1, '单分组面板不应绑定分组跳转键')
    assert(footer_after == footer_before, '滚动到最后一项后 footer 仍应固定可见')

    vim.api.nvim_win_close(window, true)
    assert(cancelled, '关闭面板应取消大小扫描生命周期')
  end)
end

T["恢复与再次打开都原地刷新，光标跟随原条目，关闭时取消确认框"] = function()
  child.lua_func(function()
    -- 刷新不再关窗重开：同一个 buffer 原地重绘，光标按条目跟随；关闭面板收起未决的确认框

    local closed_confirms = 0
    package.preload['vv-utils.confirm'] = function()
      return {
        open = function()
          return { close = function() closed_confirms = closed_confirms + 1 end }
        end,
      }
    end

    local Store = require('vv-explorer.trash.store')
    local Panel = require('vv-explorer.trash.panel')
    Panel.setup()

    local temporary = vim.fn.tempname()
    local source = temporary .. '/source'
    vim.fn.mkdir(source, 'p')
    local store = Store.new({ enabled = true, max_items = 10, warn_size_mb = 500 }, temporary .. '/trash')

    -- 移入时间按秒排序，逐个移入并等过一秒，保证顺序稳定：最近移入的排最前
    local function trash(name)
      vim.fn.writefile({ name }, source .. '/' .. name)
      store:trash({ source .. '/' .. name })
      vim.wait(1100, function() return false end, 50)
    end
    trash('oldest.txt')
    trash('middle.txt')
    trash('newest.txt')

    local function line_of(name)
      for index, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
        if line:find(name, 1, true) then return index end
      end
    end
    local function press(lhs)
      vim.api.nvim_feedkeys(vim.keycode(lhs), 'x', false)
    end

    Panel.open(store)
    local window = vim.api.nvim_get_current_win()
    local buffer = vim.api.nvim_get_current_buf()
    assert(line_of('newest.txt') == 1, '最近移入的条目应排在第一行')

    -- 光标放到最旧的条目上，然后在面板外再移入一个文件，再次打开面板
    vim.api.nvim_win_set_cursor(window, { line_of('oldest.txt'), 0 })
    vim.fn.writefile({ 'later' }, source .. '/later.txt')
    store:trash({ source .. '/later.txt' })
    Panel.open(store)
    assert(vim.api.nvim_get_current_win() == window, '再次打开应聚焦已有面板，不叠第二个浮窗')
    assert(vim.api.nvim_get_current_buf() == buffer, '再次打开应原地刷新同一个 buffer')
    assert(line_of('later.txt'), '原地刷新应列出新移入的条目')
    assert(vim.api.nvim_win_get_cursor(window)[1] == line_of('oldest.txt'), '上方插入条目后光标仍应跟着原条目')
    local cursor_text = vim.api.nvim_get_current_line()
    assert(vim.api.nvim_win_get_cursor(window)[2] == cursor_text:find('oldest.txt', 1, true) - 1, '光标应停在名字上')

    -- 恢复光标所在的中间条目：文件回到原路径，面板原地删去该行
    vim.api.nvim_win_set_cursor(window, { line_of('middle.txt'), 0 })
    press('r')
    assert(vim.fn.filereadable(source .. '/middle.txt') == 1, 'r 应把文件恢复到原路径')
    assert(vim.api.nvim_get_current_buf() == buffer, '恢复后应原地刷新，不重开面板')
    assert(not line_of('middle.txt'), '恢复后条目应从面板消失')
    assert(#store:list() == 3, '恢复只应移出一个条目')
    assert(vim.api.nvim_win_get_height(window) == 3, '窗口高度应随条目数收缩到 3 行')
    local title = table.concat(vim.tbl_map(function(chunk) return chunk[1] end, vim.api.nvim_win_get_config(window).title))
    assert(title:find('3 items', 1, true), '边框标题应随刷新更新条目数：' .. title)

    -- 确认框未决时关闭面板，确认框应一并收起
    press('d')
    assert(closed_confirms == 0, '前置条件：确认框仍在等待')
    press('q')
    assert(closed_confirms == 1, '关闭面板应收起未决的确认框')
    assert(not vim.api.nvim_win_is_valid(window), 'q 应关闭面板')

    vim.fn.delete(temporary, 'rf')
  end)
end

return T
