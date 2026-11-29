local backends = require("im_select.backends")

---@class im_select.Config
---@field default_im? string override the backend's default (ASCII) input method
---@field backend? string|table backend name, or a custom backend table
---@field default_events? (string|{[1]:string,[2]:string})[] events that switch to the default IM
---@field restore_events? (string|{[1]:string,[2]:string})[] events that restore the saved IM
---@field enabled? boolean start enabled (default true)

local M = {}

---Events are plain event names ("InsertLeave") or {event, pattern} tuples
---for events whose direction matters ("ModeChanged" needs t:* / *:t).
local defaults = {
  -- leaving an input context: remember the active IM, switch to ASCII
  default_events = {
    "InsertLeave",
    "CmdlineLeave",
    "VimEnter",
    { "ModeChanged", "t:*" }, -- leaving terminal mode (agent terminals!)
  },
  -- entering an input context: bring back what the user was typing with
  restore_events = {
    "InsertEnter",
    { "ModeChanged", "*:t" }, -- entering terminal mode
  },
  enabled = true,
  debug = false, -- true or a file path: log every event/query/switch for diagnosing state desyncs
}

local config = vim.deepcopy(defaults)
local backend = nil ---@type table?
local saved = nil ---@type string?
local group = nil ---@type integer?

---@param msg string
local function dlog(msg)
  if not config.debug then
    return
  end
  local path = type(config.debug) == "string" and config.debug or vim.fn.stdpath("state") .. "/im-select.log"
  local line = ("%.3f [%s] %s\n"):format(vim.uv.now() / 1000, vim.api.nvim_get_mode().mode, msg)
  pcall(vim.fn.writefile, { line }, path, "a")
end

---Resolve the backend from config, detecting once.
---@return table?
local function resolve_backend()
  if type(config.backend) == "table" then
    local b = config.backend
    if type(b.query) == "function" and type(b.set) == "function" and type(b.default_im) == "string" then
      return b
    end
    vim.notify("[im-select] custom backend needs query/set/default_im", vim.log.levels.ERROR)
    return nil
  end
  return backends.detect(type(config.backend) == "string" and config.backend or nil)
end

---The default IM for the active backend, honoring user override.
---@return string?
local function default_im()
  return config.default_im or backend and backend.default_im or nil
end

---Save the current IM (unless it already is the default) and switch to
---the default IM. The pending saved state is never clobbered by the
---default IM itself — that is what makes rapid transitions and chained
---events (InsertLeave followed by CmdlineLeave) safe.
function M.save_and_default()
  if not backend then
    return
  end
  local current = backend.query()
  if current == "" then
    dlog("default: query failed (dbus error?)")
    return
  end
  if current == default_im() then
    dlog(("default: already %s (saved=%s)"):format(current, tostring(saved)))
    return -- already ASCII; keep any pending saved state untouched
  end
  saved = current
  dlog(("default: save %s, switch to %s"):format(current, default_im()))
  backend.set(default_im())
end

---Restore the previously saved IM, if any. Runs synchronously: IM tools
---cost only a few milliseconds, and blocking here is what makes rapid
---Esc-then-i sequences deterministic — fire-and-forget async switching
---is the root cause of the wrong-state races in other implementations.
function M.restore()
  if not backend or not saved then
    dlog(("restore: no-op (backend=%s saved=%s)"):format(tostring(backend ~= nil), tostring(saved)))
    return
  end
  local current = backend.query()
  if current ~= saved then
    dlog(("restore: %s -> %s"):format(current, saved))
    backend.set(saved)
  else
    dlog(("restore: already %s"):format(current))
  end
  saved = nil
end

---@param spec string|{[1]:string,[2]:string}
---@param callback fun()
local function make_autocmd(spec, callback)
  local label = type(spec) == "string" and spec or (spec[1] .. ":" .. spec[2])
  local function wrapped()
    -- Terminal-mode entry borrows insert-mode machinery: pressing i in a
    -- terminal buffer fires a phantom InsertEnter/InsertLeave pair around the
    -- real ModeChanged transition. Acting on them produces a burst of
    -- opposite-direction IM switches within milliseconds, which fcitx/ibus
    -- cannot process reliably — the input context ends up deactivated while
    -- still reporting the IM as active (the "shift is dead until Ctrl+Space"
    -- desync). Terminal buffers have no real insert mode anyway, so insert
    -- events there are pure noise; ModeChanged covers them completely.
    if (label == "InsertEnter" or label == "InsertLeave") and vim.bo.buftype == "terminal" then
      dlog("event " .. label .. " (ignored: terminal buffer)")
      return
    end
    dlog("event " .. label)
    callback()
  end
  if type(spec) == "string" then
    vim.api.nvim_create_autocmd(spec, { group = group, callback = wrapped })
  else
    vim.api.nvim_create_autocmd(spec[1], { group = group, pattern = spec[2], callback = wrapped })
  end
end

---@param opts? im_select.Config
function M.setup(opts)
  config = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
  backend = resolve_backend()
  if group then
    vim.api.nvim_del_augroup_by_id(group)
    group = nil
  end
  if not backend then
    return -- no usable IM framework on this system; stay silent, health reports it
  end
  if not config.enabled then
    return
  end
  group = vim.api.nvim_create_augroup("im_select", { clear = true })
  for _, spec in ipairs(config.default_events) do
    make_autocmd(spec, M.save_and_default)
  end
  for _, spec in ipairs(config.restore_events) do
    make_autocmd(spec, M.restore)
  end
end

---Clear any pending saved state and forget the backend (used by tests).
function M.reset()
  saved = nil
  backend = nil
  if group then
    vim.api.nvim_del_augroup_by_id(group)
    group = nil
  end
end

---Introspection for :checkhealth and tests.
---@return {backend:string?,saved:string?,default_im:string?}
function M.state()
  return {
    backend = backend and backend.name or nil,
    saved = saved,
    default_im = default_im(),
  }
end

return M
