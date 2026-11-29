---Headless smoke test: nvim --headless -u NONE -l tests/smoke.lua
---Uses a mock IM backend to verify save/restore logic and event wiring.
vim.opt.rtp:prepend(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h"))

local im_select = require("im_select")

local failures = 0
local function check(label, cond)
  if cond then
    print(("PASS %s"):format(label))
  else
    failures = failures + 1
    print(("FAIL %s"):format(label))
  end
end

---Build a mock backend. state.current is the "live" IM of the desktop.
local function mock(initial)
  local m = { current = initial or "keyboard-us", switches = {} }
  return m, {
    name = "mock",
    default_im = "keyboard-us",
    query = function()
      return m.current
    end,
    set = function(im)
      m.switches[#m.switches + 1] = im
      m.current = im
    end,
  }
end

-- 1. leave insert with Chinese active: saves pinyin, switches to keyboard-us
im_select.reset()
local m1, b1 = mock("pinyin")
im_select.setup({ backend = b1 })
im_select.save_and_default()
check("leave saves pinyin", im_select.state().saved == "pinyin")
check("leave switches to keyboard-us", m1.current == "keyboard-us")

-- 2. chained event while already default must NOT clobber the saved state
im_select.save_and_default() -- e.g. CmdlineLeave in normal mode, IM already English
check("no clobber of saved state", im_select.state().saved == "pinyin")
check("no redundant switch", #m1.switches == 1)

-- 3. entering insert restores pinyin exactly once
im_select.restore()
check("restore switches back to pinyin", m1.current == "pinyin")
check("saved state cleared", im_select.state().saved == nil)

-- 4. restore without a pending state is a no-op
m1.switches = {}
im_select.restore()
check("restore without state is a no-op", #m1.switches == 0)

-- 5. rapid Esc-then-i sequence ends in pinyin (the async-race regression test)
im_select.reset()
local m5, b5 = mock("pinyin")
im_select.setup({ backend = b5 })
im_select.save_and_default() -- Esc
im_select.restore() -- immediately back into insert
check("rapid Esc-i ends in pinyin", m5.current == "pinyin")

-- 6. user manually switched to English in normal mode: restore targets the saved IM
im_select.reset()
local m6, b6 = mock("pinyin")
im_select.setup({ backend = b6 })
im_select.save_and_default()
m6.current = "keyboard-us" -- user fiddled manually; still restore the saved one
im_select.restore()
check("restore after manual fiddling", m6.current == "pinyin")

-- 7. autocmds exist with ModeChanged patterns covering terminal mode
im_select.reset()
local _, b7 = mock("keyboard-us")
im_select.setup({ backend = b7 })
local patterns, events = {}, {}
for _, au in ipairs(vim.api.nvim_get_autocmds({ group = "im_select" })) do
  events[au.event] = true
  if au.event == "ModeChanged" then
    patterns[au.pattern] = true
  end
end
check("InsertLeave hooked", events["InsertLeave"] == true)
check("InsertEnter hooked", events["InsertEnter"] == true)
check("terminal-leave pattern t:*", patterns["t:*"] == true)
check("terminal-enter pattern *:t", patterns["*:t"] == true)

-- 8. real end-to-end through autocmd dispatch in a live insert transition
im_select.reset()
local m8, b8 = mock("pinyin")
im_select.setup({ backend = b8 })
vim.cmd("enew")
vim.api.nvim_feedkeys("i", "xt", false)
vim.api.nvim_exec_autocmds("InsertLeave", { group = "im_select" })
check("autocmd-driven leave switches", m8.current == "keyboard-us")
vim.api.nvim_exec_autocmds("InsertEnter", { group = "im_select" })
check("autocmd-driven enter restores", m8.current == "pinyin")

-- 9. phantom insert events in terminal buffers are ignored (desync regression)
im_select.reset()
local m9, b9 = mock("keyboard-us")
im_select.setup({ backend = b9 })
m9.current = "pinyin"
vim.cmd("enew")
vim.fn.termopen("cat") -- real terminal buffer: buftype cannot be faked
vim.api.nvim_exec_autocmds("InsertLeave", { group = "im_select" })
check("terminal InsertLeave ignored", m9.current == "pinyin" and im_select.state().saved == nil)
vim.cmd("enew") -- back to a normal buffer
vim.api.nvim_exec_autocmds("InsertLeave", { group = "im_select" })
check("normal-buffer InsertLeave still acts", m9.current == "keyboard-us" and im_select.state().saved == "pinyin")

im_select.reset()
print(failures == 0 and "ALL PASS" or ("FAILURES: " .. failures))
if failures == 0 then vim.cmd("qall!") else vim.cmd("cquit") end
