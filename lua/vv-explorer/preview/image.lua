-- 图片预览薄适配层：把 vv-explorer 的单槽 InfoBuf 会话对接到 vv-utils.image

local FileFormat = require('vv-utils.fs.file_format')
local InfoBuf = require('vv-explorer.preview.info_buf')
local UtilImage = require('vv-utils.image')

local M = {}

-- state -> VVImageHandle（weak key，单槽持有当前活动图片预览）
M.active = setmetatable({}, { __mode = 'k' })

---组装带图像具体类型与像素尺寸（Dimensions: W × H）的文件属性行
---@param info VVFsFileInfo
---@param display_path string
---@param width? integer
---@param height? integer
---@param image_kind? string
---@return string[]
function M.format_meta_lines(info, display_path, width, height, image_kind)
  return FileFormat.lines(info, {
    display_path = display_path,
    kind = image_kind,
    dimensions = (width and height) and { width = width, height = height } or nil,
  })
end

---@param state table
function M.clear(state)
  local handle = M.active[state]
  if not handle then return end
  M.active[state] = nil
  handle:close()
end

---创建二进制/矢量图属性页（若可同步读取图片像素宽高则直接写入首帧文本，避免后续行跳动）
---@param info VVFsFileInfo
---@param display_path string
---@param abs string
---@param pre_meta? VVImageMeta
---@return integer buf
---@return VVImageMeta? meta
function M.create_info_buf(info, display_path, abs, pre_meta)
  local meta = pre_meta or UtilImage.inspect(abs)
  if not meta then
    return InfoBuf.create_binary(info, display_path, abs), nil
  end

  local buf = InfoBuf.create()
  InfoBuf.write(buf, M.format_meta_lines(info, display_path, meta.width, meta.height, meta.kind))
  vim.b[buf].vv_explorer_binary_info = true
  vim.b[buf].vv_explorer_binary_path = abs
  return buf, meta
end

---在二进制属性页挂入主窗口后启动图片渲染（不支持/禁用/超限时保持属性页）
---@param state table
---@param win integer
---@param buf integer
---@param info VVFsFileInfo
---@param display_path string
---@param abs string
---@param meta? VVImageMeta
function M.attach_preview(state, win, buf, info, display_path, abs, meta)
  M.clear(state)
  if not meta then return end

  local cfg = state.opts and state.opts.image
  if not cfg or not cfg.enabled then return end

  local max_bytes = cfg.max_size_mb * 1024 * 1024
  if info.size and info.size > max_bytes then
    local lines = M.format_meta_lines(info, display_path, meta.width, meta.height, meta.kind)
    lines[#lines + 1] = ''
    lines[#lines + 1] = ('Hint: Image exceeds %.4g MiB limit; press o to open externally'):format(cfg.max_size_mb)
    InfoBuf.write(buf, lines, { hint_line = #lines })
    return
  end

  local zoom_opt = false
  if cfg.zoom ~= false then
    zoom_opt = type(cfg.zoom) == 'table' and vim.deepcopy(cfg.zoom) or {}
    if zoom_opt.max_size_bytes == nil then
      zoom_opt.max_size_bytes = max_bytes
    end
  end

  M.active[state] = UtilImage.mount({
    buf = buf,
    win = win,
    src = abs,
    meta = meta,
    max_width = cfg.max_width,
    max_height = cfg.max_height,
    max_size_bytes = max_bytes,
    zoom_on_click = zoom_opt,
    reserved_rows = function(resolved)
      local header = M.format_meta_lines(info, display_path, resolved.width, resolved.height, resolved.kind)
      return #header + 1
    end,
    check_owner = function(target_buf)
      return InfoBuf.binary_path(target_buf) == abs
    end,
    render = function(ctx)
      local lines = M.format_meta_lines(info, display_path, ctx.meta.width, ctx.meta.height, ctx.meta.kind)
      lines[#lines + 1] = ''
      local start_row = #lines
      vim.list_extend(lines, ctx.grid_lines)
      InfoBuf.write(ctx.buf, lines)
      return start_row
    end,
  })
end

---面板挂载时预热异步终端/tmux 能力探测（窗口缩放与清屏重绘由 vv-utils.image 按活动句柄托管）
---@param state table
function M.attach_events(state)
  if state.opts and state.opts.image and state.opts.image.enabled then
    UtilImage.probe(function() end)
  end
end

return M
