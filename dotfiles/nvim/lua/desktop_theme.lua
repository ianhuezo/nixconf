local M = {}
local file = vim.fn.expand('~/.config/nvim/palette.json')

local groups = {
  CursorLineNr = { fg = '09', bold = true },
  TelescopeNormal = { bg = '00' },
  TelescopeBorder = { fg = '0B', bg = '00' },
  TelescopePromptNormal = { bg = '01' },
  TelescopePromptBorder = { fg = '0B', bg = '01' },
  TelescopePromptTitle = { fg = '00', bg = '0B', bold = true },
  TelescopePromptPrefix = { fg = '0D', bg = '01' },
  TelescopeResultsNormal = { bg = '00' },
  TelescopeResultsBorder = { fg = '0C', bg = '00' },
  TelescopeResultsTitle = { fg = '00', bg = '0C', bold = true },
  TelescopePreviewNormal = { bg = '01' },
  TelescopePreviewBorder = { fg = '0E', bg = '01' },
  TelescopePreviewTitle = { fg = '00', bg = '0E', bold = true },
  TelescopeSelection = { fg = '05', bg = '02', bold = true },
  TelescopeSelectionCaret = { fg = '0D', bg = '02' },
  TelescopeMatching = { fg = '0B', bold = true },
  TelescopePromptCounter = { fg = '04' },
  ['@function'] = { fg = '0D', bold = true },
  ['@method'] = { fg = '0D', italic = true },
  ['@variable'] = { fg = '0C' },
  ['@property'] = { fg = '0E' },
}

local tabs = {
  fill = { bg = '00' },
  background = { fg = '04', bg = '01' },
}

for name, s in pairs({
  Buffer = { '04', '05', { bold = true, italic = false } },
  Tab = { '04', '0D', { bold = true } },
  TabSeparator = { '00', '00' },
  Separator = { '00', '00' },
  Indicator = { '03', '0D' },
  Modified = { '09', '09' },
  CloseButton = { '03', '08' },
  Numbers = { '04', '0D', { bold = true } },
  Diagnostic = { '03', '04' },
  Error = { '08', '08' },
  ErrorDiagnostic = { '08', '08' },
  Warning = { '0A', '0A' },
  WarningDiagnostic = { '0A', '0A' },
  Info = { '0C', '0C' },
  InfoDiagnostic = { '0C', '0C' },
  Hint = { '0B', '0B' },
  HintDiagnostic = { '0B', '0B' },
  Duplicate = { '03', '04', { italic = true }, { italic = true } },
  Pick = { '08', '08', { bold = true }, { bold = true } },
}) do
  local key = name:gsub('%u', '_%0'):sub(2):lower()
  tabs[key] = vim.tbl_extend('force', { fg = s[1], bg = '01' }, s[4] or {})
  tabs[key .. '_visible'] = tabs[key]
  tabs[key .. '_selected'] = vim.tbl_extend('force', { fg = s[2], bg = '00' }, s[3] or {})
end

local function nudge(hex)
  local n = tonumber(hex:sub(2), 16)
  return string.format('#%06x', n % 16 == 15 and n - 15 or n + 1)
end

function M.apply(palette)
  local p = {}
  for k, v in pairs(palette) do
    p[k] = nudge(v)
  end
  local function resolve(spec)
    local hl = vim.tbl_extend('force', {}, spec)
    hl.fg = spec.fg and p['base' .. spec.fg]
    hl.bg = spec.bg and p['base' .. spec.bg]
    return hl
  end
  require('base16-colorscheme').setup(p)
  vim.g.colors_name = 'desktop_theme'
  for name, spec in pairs(groups) do
    vim.api.nvim_set_hl(0, name, resolve(spec))
  end
  local ok, bufferline = pcall(require, 'bufferline.config')
  if ok and bufferline.get() then
    bufferline.get().user.highlights = vim.tbl_map(resolve, tabs)
    for _, name in ipairs(vim.fn.getcompletion('BufferLine', 'highlight')) do
      vim.api.nvim_set_hl(0, name, {})
    end
  end
  vim.api.nvim_exec_autocmds('ColorScheme', { pattern = 'desktop_theme' })
end

function M.load()
  local ok, palette = pcall(function()
    return vim.json.decode(table.concat(vim.fn.readfile(file), '\n'))
  end)
  M.apply(ok and palette or vim.g.desktop_theme_fallback)
end

function M.setup()
  M.load()
  vim.uv.new_fs_event():start(vim.fs.dirname(file), {}, vim.schedule_wrap(function(_, name)
    if name == 'palette.json' then
      M.load()
    end
  end))
end

return M
