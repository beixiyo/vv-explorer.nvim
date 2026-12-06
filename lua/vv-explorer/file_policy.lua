-- 文件类型策略：把 vv-explorer 配置适配为 vv-utils 的内容探测接口

local FileProbe = require('vv-utils.fs.file_probe')

local uv = vim.uv or vim.loop

local M = {}

---@param path string
---@param config VVExplorerBinaryConfig?
---@return VVFsFileInfo?
function M.binary_info(path, config)
  if not config or not config.intercept then return nil end
  local info = FileProbe.inspect(path, { extensions = config.extensions })
  return info.binary and info or nil
end

---@param path string
---@param config VVExplorerBinaryConfig?
---@return boolean
function M.is_binary(path, config)
  return M.binary_info(path, config) ~= nil
end

---失效软链接（目标不存在或成环）的属性信息；其余路径返回 nil
---@param path string
---@return VVFsFileInfo?
function M.broken_symlink_info(path)
  local clean = vim.fs.normalize(path)
  if clean ~= '/' then clean = clean:gsub('/+$', '') end
  local lstat = uv.fs_lstat(clean)
  if not lstat or lstat.type ~= 'link' then return nil end
  if uv.fs_stat(clean) ~= nil then return nil end
  return FileProbe.inspect(clean)
end

return M
