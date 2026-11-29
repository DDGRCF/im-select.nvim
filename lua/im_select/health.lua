local M = {}

function M.check()
  local health = vim.health or require("health")
  local start = health.start or health.report_start
  local ok = health.ok or health.report_ok
  local warn = health.warn or health.report_warn

  start("im-select.nvim")
  local state = require("im_select").state()
  if state.backend then
    ok(("active backend: `%s` (default IM `%s`)"):format(state.backend, state.default_im or "?"))
    local backend = nil
    for _, b in ipairs(require("im_select.backends").all) do
      if b.name == state.backend then
        backend = b
      end
    end
    if backend then
      local current = backend.query()
      if current ~= "" then
        ok(("current input method: `%s`"):format(current))
      else
        warn("backend query returned nothing — is the input method framework running?")
      end
    end
  else
    warn(
      "no usable input-method backend found",
      { "Linux: install fcitx5 (fcitx5-remote) or ibus", "macOS: install macism or im-select", "Windows/WSL: install im-select.exe" }
    )
  end
end

return M
