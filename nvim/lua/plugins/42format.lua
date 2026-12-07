-- Variables to store the original settings
local M = {}

local function get_original_settings()
  if not vim.b._format42_original then
    vim.b._format42_original = {
      expandtab = vim.bo.expandtab,
      tabstop = vim.bo.tabstop,
      shiftwidth = vim.bo.shiftwidth,
    }
  end
  return vim.b._format42_original
end

-- Alternate settings
local alternate_settings = {
  expandtab = false,
  tabstop = 4,
  shiftwidth = 4,
}

local function settings_match(original, current)
  return original.expandtab == current.expandtab
    and original.tabstop == current.tabstop
    and original.shiftwidth == current.shiftwidth
end

local function toggle_indent_settings()
  local original_settings = get_original_settings()
  local current_settings = {
    expandtab = vim.bo.expandtab,
    tabstop = vim.bo.tabstop,
    shiftwidth = vim.bo.shiftwidth,
  }

  local status_string = "42format "
  if settings_match(original_settings, current_settings) then
    -- Switch to alternate settings
    vim.bo.expandtab = alternate_settings.expandtab
    vim.bo.tabstop = alternate_settings.tabstop
    vim.bo.shiftwidth = alternate_settings.shiftwidth
    status_string = status_string
      .. "on - expandtab: "
      .. tostring(vim.bo.expandtab)
      .. ", tabstop: "
      .. vim.bo.tabstop
      .. ", shiftwidth: "
      .. vim.bo.shiftwidth
  else
    -- Switch back to original settings
    vim.bo.expandtab = original_settings.expandtab
    vim.bo.tabstop = original_settings.tabstop
    vim.bo.shiftwidth = original_settings.shiftwidth
    status_string = status_string
      .. "off - expandtab: "
      .. tostring(vim.bo.expandtab)
      .. ", tabstop: "
      .. vim.bo.tabstop
      .. ", shiftwidth: "
      .. vim.bo.shiftwidth
  end

  print(status_string)
end

-- Map F3 key to toggle the indent settings
vim.api.nvim_create_user_command("Toggle42format", toggle_indent_settings, {})
vim.api.nvim_set_keymap("n", "<F3>", ":Toggle42format<CR>", { noremap = true, silent = true })

return M
