---Input-method backend detection and platform adapters.
---
---A backend is a table with:
---  name       string                       identifier for diagnostics
---  default_im string                       the IM considered "ASCII / normal-mode"
---  available  fun():boolean                whether the backend can be used
---  query      fun():string                 current IM name/identifier ("" on failure)
---  set        fun(im:string)               synchronously activate the given IM

local M = {}

local function system(cmd)
  local out = vim.fn.system(cmd)
  if vim.v.shell_error ~= 0 then
    return ""
  end
  return vim.trim(type(out) == "string" and out or "")
end

---@param bin string
local function executable(bin)
  return vim.fn.executable(bin) == 1
end

-- ordered by preference per platform
M.all = {
  {
    name = "fcitx5",
    default_im = "keyboard-us",
    available = function()
      return executable("fcitx5-remote")
    end,
    query = function()
      return system({ "fcitx5-remote", "-n" })
    end,
    set = function(im)
      system({ "fcitx5-remote", "-s", im })
    end,
  },
  {
    name = "ibus",
    default_im = "xkb:us::eng",
    available = function()
      return executable("ibus") and system({ "ibus", "engine" }) ~= ""
    end,
    query = function()
      return system({ "ibus", "engine" })
    end,
    set = function(im)
      system({ "ibus", "engine", im })
    end,
  },
  {
    name = "macism",
    default_im = "com.apple.keylayout.ABC",
    available = function()
      return executable("macism")
    end,
    query = function()
      return system({ "macism" })
    end,
    set = function(im)
      system({ "macism", im })
    end,
  },
  {
    name = "im-select",
    default_im = vim.fn.has("win32") == 1 and "1033" or "com.apple.keylayout.ABC",
    available = function()
      return executable("im-select")
    end,
    query = function()
      return system({ "im-select" })
    end,
    set = function(im)
      system({ "im-select", im })
    end,
  },
  {
    -- Windows / WSL helper binary
    name = "im-select.exe",
    default_im = "1033",
    available = function()
      return executable("im-select.exe")
    end,
    query = function()
      return system({ "im-select.exe" })
    end,
    set = function(im)
      system({ "im-select.exe", im })
    end,
  },
}

---Platforms a backend applies to. fcitx5/ibus are Linux-only; macism is
---macOS-only; im-select ships for macOS/Windows/WSL.
---@param backend table
---@return boolean
local function platform_matches(backend)
  if backend.name == "fcitx5" or backend.name == "ibus" then
    return vim.fn.has("macunix") == 0 and vim.fn.has("win32") == 0 and vim.fn.has("wsl") == 0
  elseif backend.name == "macism" then
    return vim.fn.has("macunix") == 1
  elseif backend.name == "im-select" then
    return vim.fn.has("macunix") == 1
  elseif backend.name == "im-select.exe" then
    return vim.fn.has("win32") == 1 or vim.fn.has("wsl") == 1
  end
  return false
end

---Find the first usable backend, or nil when none is available.
---@param preferred? string backend name to try first
---@return table?
function M.detect(preferred)
  local candidates = vim.tbl_filter(platform_matches, M.all)
  if preferred then
    for _, backend in ipairs(candidates) do
      if backend.name == preferred then
        return backend.available() and backend or nil
      end
    end
    return nil
  end
  for _, backend in ipairs(candidates) do
    if backend.available() then
      return backend
    end
  end
  return nil
end

return M
