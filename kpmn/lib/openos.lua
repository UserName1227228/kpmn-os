-- ============================================================
--  /kpmn/lib/openos.lua  -  совместимость с программами OpenOS.
--  Эмулирует публичные библиотеки OpenOS (component, event, term,
--  filesystem, shell, io, os, serialization, text, keyboard,
--  colors, sides, internet, ...) поверх ядра KPMN-OS, чтобы
--  Lua-программы для OpenOS запускались без изменений.
--  Не поддерживаются: thread, rc, процессы и устройства /dev.
-- ============================================================
local component, computer, unicode = component, computer, unicode
local sys = require("sys")
local ui = require("ui")
local kterm = require("term")
local vfs = sys.vfs
local floor, huge = math.floor, math.huge
local pack, unpack = table.pack, table.unpack

local openos = {}
local sh = nil -- модуль оболочки (apps.shell), см. openos.bind
local current = { path = nil, name = nil }
local vars = { PATH = "/bin:/usr/bin:/home/bin:.", HOME = "/home", TMP = "/tmp",
  USER = "root", SHELL = "/bin/sh" }
local EXIT = {} -- метка для os.exit

local function cwd() return (sh and sh.cwd) or "/" end
local function abs(p) return vfs.norm(p, cwd()) end

function openos.bind(shellModule) sh = shellModule end
function openos.setCurrent(path)
  current.path = path
  current.name = path and vfs.basename(path):gsub("%.lua$", "") or nil
end
function openos.isExit(e) return type(e) == "table" and e.__exit == EXIT end
function openos.exitCode(e) return e.code end

-- ------------------------------------------------------------
--  Вывод (с разбором ANSI-последовательностей, как vt100 в OpenOS)
-- ------------------------------------------------------------
local ANSI = {
  [30] = 0x000000, [31] = 0xCC0000, [32] = 0x00AA00, [33] = 0xCCAA00,
  [34] = 0x3333CC, [35] = 0xAA00AA, [36] = 0x00AAAA, [37] = 0xCCCCCC,
  [90] = 0x555555, [91] = 0xFF5555, [92] = 0x55FF55, [93] = 0xFFFF55,
  [94] = 0x5555FF, [95] = 0xFF55FF, [96] = 0x55FFFF, [97] = 0xFFFFFF,
}

local function csi(params, cmd)
  local nums = {}
  for p in (params .. ";"):gmatch("([^;]*);") do nums[#nums + 1] = tonumber(p) end
  local gpu = ui.gpu
  if cmd == "m" then
    if #nums == 0 then nums[1] = 0 end
    for _, c in ipairs(nums) do
      if c == 0 or c == 27 then ui.col(ui.FG, ui.BG)
      elseif c == 7 then ui.col(ui.BG, ui.FG)
      elseif ANSI[c] then gpu.setForeground(ANSI[c])
      elseif ANSI[c - 10] then gpu.setBackground(ANSI[c - 10])
      elseif c == 39 then ui.sf(ui.FG)
      elseif c == 49 then ui.sb(ui.BG) end
    end
    return
  end
  local x, y = kterm.pos()
  local W, H = kterm.size()
  local n = nums[1] or 1
  if cmd == "J" then
    if (nums[1] or 0) == 2 then kterm.clear() end
  elseif cmd == "H" or cmd == "f" then
    local r, c = nums[1] or 1, nums[2] or 1
    kterm.setPos(math.max(1, math.min(W, c)), math.max(1, math.min(H, r)))
  elseif cmd == "K" then
    gpu.fill(x, y, W - x + 1, 1, " ")
  elseif cmd == "A" then kterm.setPos(x, math.max(1, y - n))
  elseif cmd == "B" then kterm.setPos(x, math.min(H, y + n))
  elseif cmd == "C" then kterm.setPos(math.min(W, x + n), y)
  elseif cmd == "D" then kterm.setPos(math.max(1, x - n), y)
  end
end

local function out(s)
  s = tostring(s)
  if not s:find("\27", 1, true) then kterm.put(s) return end
  local i, n = 1, #s
  while i <= n do
    local j = s:find("\27", i, true)
    if not j then kterm.put(s:sub(i)) break end
    if j > i then kterm.put(s:sub(i, j - 1)) end
    local params, cmd, e = s:match("^\27%[([%d;?]*)(%a)()", j)
    if params then
      pcall(csi, params, cmd)
      i = e
    else
      i = j + 1
    end
  end
end
openos.out = out

-- ------------------------------------------------------------
--  component, computer
-- ------------------------------------------------------------
local nc = component
local primaries, proxies = {}, {}
local C = {}

local function cached(addr)
  local p = proxies[addr]
  if p then return p end
  p = nc.proxy(addr)
  if p then proxies[addr] = p end
  return p
end

local function primaryAddr(t)
  if t == "gpu" and ui.gpu then return ui.gpu.address end
  if t == "screen" and ui.gpu then
    local ok, a = pcall(ui.gpu.getScreen)
    if ok and a then return a end
  end
  local a = primaries[t]
  if a and nc.type(a) == t then return a end
  return nc.list(t, true)()
end

function C.get(partial, t)
  partial = tostring(partial)
  for addr, ct in nc.list(t) do
    if addr:sub(1, #partial) == partial then return addr, ct end
  end
  return nil, "no such component"
end
function C.isAvailable(t) return primaryAddr(t) ~= nil end
function C.getPrimary(t)
  local a = primaryAddr(t)
  if not a then error("no primary '" .. tostring(t) .. "' available", 2) end
  return cached(a)
end
function C.setPrimary(t, addr)
  if addr == nil then primaries[t] = nil return end
  local full = C.get(addr, t)
  if full then primaries[t] = full end
end
function C.proxy(addr)
  local full = addr
  if type(addr) == "string" and #addr < 36 then full = C.get(addr) end
  if not full then return nil, "no such component" end
  return cached(full)
end
setmetatable(C, { __index = function(_, k)
  local v = nc[k]
  if v ~= nil then return v end
  if type(k) == "string" then
    local a = primaryAddr(k)
    if a then return cached(a) end
  end
  return nil
end })

local K = setmetatable({
  runlevel = function() return 1 end,
  shutdown = function(reboot) sys.shutdown(reboot) end,
}, { __index = computer })

-- ------------------------------------------------------------
--  keyboard
-- ------------------------------------------------------------
local keys = {
  ["1"]=0x02,["2"]=0x03,["3"]=0x04,["4"]=0x05,["5"]=0x06,["6"]=0x07,["7"]=0x08,["8"]=0x09,["9"]=0x0A,["0"]=0x0B,
  a=0x1E,b=0x30,c=0x2E,d=0x20,e=0x12,f=0x21,g=0x22,h=0x23,i=0x17,j=0x24,k=0x25,l=0x26,m=0x32,
  n=0x31,o=0x18,p=0x19,q=0x10,r=0x13,s=0x1F,t=0x14,u=0x16,v=0x2F,w=0x11,x=0x2D,y=0x15,z=0x2C,
  apostrophe=0x28,at=0x91,back=0x0E,backslash=0x2B,capital=0x3A,colon=0x92,comma=0x33,enter=0x1C,
  equals=0x0D,grave=0x29,lbracket=0x1A,lcontrol=0x1D,lmenu=0x38,lshift=0x2A,minus=0x0C,numlock=0x45,
  pause=0xC5,period=0x34,rbracket=0x1B,rcontrol=0x9D,rmenu=0xB8,rshift=0x36,scroll=0x46,semicolon=0x27,
  slash=0x35,space=0x39,stop=0x95,tab=0x0F,underline=0x93,
  up=0xC8,down=0xD0,left=0xCB,right=0xCD,home=0xC7,["end"]=0xCF,pageUp=0xC9,pageDown=0xD1,insert=0xD2,delete=0xD3,
  f1=0x3B,f2=0x3C,f3=0x3D,f4=0x3E,f5=0x3F,f6=0x40,f7=0x41,f8=0x42,f9=0x43,f10=0x44,f11=0x57,f12=0x58,
  f13=0x64,f14=0x65,f15=0x66,f16=0x67,f17=0x68,f18=0x69,f19=0x71,
  kana=0x70,kanji=0x94,convert=0x79,noconvert=0x7B,yen=0x7D,circumflex=0x90,ax=0x96,
  numpad0=0x52,numpad1=0x4F,numpad2=0x50,numpad3=0x51,numpad4=0x4B,numpad5=0x4C,numpad6=0x4D,
  numpad7=0x47,numpad8=0x48,numpad9=0x49,numpadmul=0x37,numpaddiv=0xB5,numpadsub=0x4A,
  numpadadd=0x4E,numpaddecimal=0x53,numpadcomma=0xB3,numpadenter=0x9C,numpadequals=0x8D,
}
do
  local rev = {}
  for name, code in pairs(keys) do rev[code] = name end
  for code, name in pairs(rev) do keys[code] = name end
end

local pressedCodes, pressedChars = {}, {}
local KB = { keys = keys }
function KB.isAltDown() return pressedCodes[0x38] or pressedCodes[0xB8] or false end
function KB.isControlDown() return pressedCodes[0x1D] or pressedCodes[0x9D] or false end
function KB.isShiftDown() return pressedCodes[0x2A] or pressedCodes[0x36] or false end
function KB.isControl(char)
  return type(char) == "number" and (char < 0x20 or (char >= 0x7F and char <= 0x9F))
end
function KB.isKeyDown(c)
  if type(c) == "string" then return pressedChars[utf8.codepoint(c)] or false end
  return pressedCodes[c] or false
end

-- ------------------------------------------------------------
--  event
-- ------------------------------------------------------------
local E = {}
local listeners, timers = {}, {}
local timerSeq = 0

function E.onError(err)
  pcall(out, "\n?ОШИБКА В ОБРАБОТЧИКЕ СОБЫТИЯ: " .. tostring(err) .. "\n")
end
E.push = function(...) return computer.pushSignal(...) end

function E.shouldInterrupt()
  return KB.isControlDown() and KB.isAltDown() and (pressedCodes[0x2E] or false)
end

function E.listen(name, cb)
  checkArg(1, name, "string")
  checkArg(2, cb, "function")
  for _, l in ipairs(listeners) do
    if l.name == name and l.cb == cb then return false end
  end
  listeners[#listeners + 1] = { name = name, cb = cb }
  return true
end

function E.ignore(name, cb)
  for i, l in ipairs(listeners) do
    if l.name == name and l.cb == cb then table.remove(listeners, i) return true end
  end
  return false
end

function E.timer(interval, cb, times)
  checkArg(1, interval, "number")
  checkArg(2, cb, "function")
  timerSeq = timerSeq + 1
  timers[timerSeq] = { interval = interval, cb = cb, times = times or 1,
    due = computer.uptime() + interval }
  return timerSeq
end

function E.cancel(id)
  if timers[id] then timers[id] = nil return true end
  return false
end

local function runTimers()
  local now = computer.uptime()
  local due = {}
  for id, t in pairs(timers) do
    if t.due <= now then due[#due + 1] = id end
  end
  table.sort(due)
  for _, id in ipairs(due) do
    local t = timers[id]
    if t then
      t.times = t.times - 1
      if t.times <= 0 then timers[id] = nil else t.due = now + t.interval end
      local ok, err = pcall(t.cb)
      if not ok then
        if err == "interrupted" then error(err, 0) end
        E.onError(err)
      end
    end
  end
end

local function dispatch(sig)
  local name = sig[1]
  if name == "key_down" then
    pressedCodes[sig[4]] = true
    pressedChars[sig[3]] = true
    if E.shouldInterrupt() then error("interrupted", 0) end
  elseif name == "key_up" then
    pressedCodes[sig[4]] = nil
    pressedChars[sig[3]] = nil
  end
  local snapshot = {}
  for i, l in ipairs(listeners) do snapshot[i] = l end
  for _, l in ipairs(snapshot) do
    if l.name == name then
      local ok, res = pcall(l.cb, unpack(sig, 1, sig.n))
      if not ok then
        if res == "interrupted" then error(res, 0) end
        E.onError(res)
      elseif res == false then
        E.ignore(l.name, l.cb)
      end
    end
  end
end

function E.pullFiltered(...)
  local a = pack(...)
  local seconds, filter
  if type(a[1]) == "function" then filter = a[1]
  else
    checkArg(1, a[1], "number", "nil")
    checkArg(2, a[2], "function", "nil")
    seconds, filter = a[1], a[2]
  end
  local deadline = seconds and (computer.uptime() + seconds) or huge
  repeat
    local closest = deadline
    for _, t in pairs(timers) do if t.due < closest then closest = t.due end end
    local wait = closest - computer.uptime()
    if wait < 0 then wait = 0 end
    local sig = pack(computer.pullSignal(wait))
    if sig.n > 0 and sig[1] ~= nil then
      dispatch(sig)
      if not filter or filter(unpack(sig, 1, sig.n)) then
        return unpack(sig, 1, sig.n)
      end
    end
    runTimers()
  until computer.uptime() >= deadline
  return nil
end

local function plainFilter(...)
  local f = pack(...)
  if f.n == 0 then return nil end
  return function(...)
    local s = pack(...)
    for i = 1, f.n do
      if f[i] ~= nil and f[i] ~= s[i] then return false end
    end
    return true
  end
end

function E.pull(...)
  local a = pack(...)
  if type(a[1]) == "string" then
    return E.pullFiltered(plainFilter(...))
  end
  checkArg(1, a[1], "number", "nil")
  checkArg(2, a[2], "string", "nil")
  return E.pullFiltered(a[1], plainFilter(select(2, ...)))
end

function E.pullMultiple(...)
  local a = pack(...)
  local seconds, set, i = nil, {}, 1
  if type(a[1]) == "number" then seconds = a[1] i = 2 end
  for k = i, a.n do set[a[k]] = true end
  return E.pullFiltered(seconds, function(name) return set[name] or false end)
end

function E.reset()
  listeners, timers, timerSeq = {}, {}, 0
  pressedCodes, pressedChars = {}, {}
end

-- ------------------------------------------------------------
--  filesystem
-- ------------------------------------------------------------
local FS = {}

local function segments(path)
  local parts = {}
  for seg in tostring(path):gmatch("[^/]+") do
    if seg == ".." then
      if #parts > 0 then parts[#parts] = nil end
    elseif seg ~= "." then parts[#parts + 1] = seg end
  end
  return parts
end
FS.segments = segments

function FS.canonical(path)
  local r = table.concat(segments(path), "/")
  if tostring(path):sub(1, 1) == "/" then return "/" .. r end
  return r
end

function FS.concat(...)
  local parts = pack(...)
  local s = {}
  for i = 1, parts.n do s[#s + 1] = tostring(parts[i]) end
  return FS.canonical(table.concat(s, "/"))
end

function FS.path(path)
  local p = FS.canonical(path)
  local d = p:match("^(.*/)[^/]*$")
  return d or ""
end

function FS.name(path)
  local s = segments(path)
  return s[#s] or ""
end

function FS.exists(p) return vfs.exists(abs(p)) end
function FS.isDirectory(p) return vfs.isDir(abs(p)) end
function FS.isLink() return false end
function FS.size(p) return vfs.size(abs(p)) end

function FS.list(p)
  local l = vfs.list(abs(p))
  if not l then return nil, "no such directory" end
  table.sort(l)
  local i = 0
  return function() i = i + 1 return l[i] end
end

function FS.makeDirectory(p)
  if vfs.exists(abs(p)) then return nil, "file or directory with that name already exists" end
  if vfs.mkdir(abs(p)) then return true end
  return nil, "cannot create directory"
end

function FS.remove(p)
  local a = abs(p)
  if not vfs.exists(a) then return nil, "no such file or directory" end
  if vfs.isSystemDir(a) then return nil, "cannot remove system directory" end
  return vfs.remove(a)
end

function FS.rename(a, b)
  local ok = vfs.rename(abs(a), abs(b))
  if ok then return true end
  return nil, "rename failed"
end

function FS.copy(a, b)
  local src, dst = abs(a), abs(b)
  if not vfs.exists(src) or vfs.isDir(src) then return nil, "no such file" end
  if vfs.isDir(dst) then dst = vfs.join(dst, vfs.basename(src)) end
  local ok, err = vfs.copyFile(src, dst)
  if ok then return true end
  return nil, err
end

function FS.get(p)
  local a = abs(p)
  local pr, inner = vfs.resolve(a)
  if not pr then return nil, "no such file system" end
  local mount = "/"
  local name = a:match("^(/mnt/[^/]+)")
  if name then mount = name elseif a == "/tmp" or a:sub(1, 5) == "/tmp/" then mount = "/tmp" end
  return pr, mount
end

function FS.proxy(addr) return C.proxy(addr) end

function FS.mounts()
  local list, i = vfs.mountInfo(), 0
  return function()
    i = i + 1
    local m = list[i]
    if m then return m.proxy, m.path end
  end
end

function FS.lastModified(p)
  local pr, inner = vfs.resolve(abs(p))
  if not pr then return 0 end
  local ok, t = pcall(pr.lastModified, inner)
  return ok and t or 0
end

function FS.realPath(p) return abs(p) end
function FS.mount() return nil, "mount не поддерживается в KPMN-OS" end
function FS.umount() return false end
function FS.link() return nil, "ссылки не поддерживаются" end

-- сырой поток: read(n) / write / seek / close
function FS.open(path, mode)
  mode = mode or "r"
  local a = abs(path)
  local pr, inner = vfs.resolve(a)
  if not pr then return nil, path .. ": no such file system" end
  local m = tostring(mode):gsub("b", ""):sub(1, 1)
  if m ~= "r" and m ~= "w" and m ~= "a" then return nil, "invalid mode" end
  if m == "r" and not vfs.exists(a) then return nil, path .. ": file not found" end
  local h, e = pr.open(inner, m)
  if not h then return nil, tostring(e or (path .. ": cannot open")) end
  local s = {}
  function s:read(n)
    n = n or 2048
    if n == huge or n == math.maxinteger then
      local parts = {}
      while true do
        local d = pr.read(h, 2048)
        if not d then break end
        parts[#parts + 1] = d
      end
      if #parts == 0 then return nil end
      return table.concat(parts)
    end
    return pr.read(h, n)
  end
  function s:write(d) return pr.write(h, tostring(d)) end
  function s:seek(whence, off) return pr.seek(h, whence or "cur", off or 0) end
  function s:close() return pr.close(h) end
  return s
end

-- ------------------------------------------------------------
--  io (буферизованные файлы, как в Lua)
-- ------------------------------------------------------------
local File = {}
File.__index = File
File.__name = "file"

local function newFile(pr, h, writable)
  return setmetatable({ pr = pr, h = h, buf = "", bpos = 1, eof = false,
    wbuf = {}, wsize = 0, writable = writable, closed = false }, File)
end

function File:_fill()
  if self.eof or not self.pr then return false end
  local d = self.pr.read(self.h, 4096)
  if not d then self.eof = true return false end
  if self.bpos > #self.buf then self.buf = d
  else self.buf = self.buf:sub(self.bpos) .. d end
  self.bpos = 1
  return true
end

function File:_flush()
  if self.wsize > 0 then
    local data = table.concat(self.wbuf)
    self.wbuf, self.wsize = {}, 0
    if not self.pr.write(self.h, data) then return nil, "write failed" end
  end
  return true
end

local function readOne(self, fmt)
  if type(fmt) == "number" then
    if self.bpos > #self.buf and not self:_fill() then return nil end
    if fmt == 0 then return "" end
    while #self.buf - self.bpos + 1 < fmt do
      if not self:_fill() then break end
    end
    local r = self.buf:sub(self.bpos, self.bpos + fmt - 1)
    self.bpos = self.bpos + #r
    return r
  end
  local c = tostring(fmt):gsub("^%*", ""):sub(1, 1)
  if c == "a" then
    while self:_fill() do end
    local r = self.buf:sub(self.bpos)
    self.buf, self.bpos = "", 1
    return r
  elseif c == "l" or c == "L" then
    while true do
      local nl = self.buf:find("\n", self.bpos, true)
      if nl then
        local line = self.buf:sub(self.bpos, c == "L" and nl or nl - 1)
        self.bpos = nl + 1
        return line
      end
      if not self:_fill() then
        if self.bpos > #self.buf then return nil end
        local line = self.buf:sub(self.bpos)
        self.buf, self.bpos = "", 1
        return line
      end
    end
  elseif c == "n" then
    while #self.buf - self.bpos + 1 < 64 and self:_fill() do end
    local s, e, tok = self.buf:find("^%s*([%+%-]?[%w%.]+)", self.bpos)
    if not s then return nil end
    self.bpos = e + 1
    return tonumber(tok)
  end
  error("bad argument #1 to 'read' (invalid format)", 3)
end

function File:read(...)
  if self.closed then error("attempt to use a closed file", 2) end
  local n = select("#", ...)
  if n == 0 then return readOne(self, "l") end
  local res = {}
  for i = 1, n do
    local v = readOne(self, (select(i, ...)))
    res[i] = v
    if v == nil then return unpack(res, 1, i) end
  end
  return unpack(res, 1, n)
end

function File:lines(...)
  local fmts = pack(...)
  if fmts.n == 0 then fmts = pack("l") end
  return function() return self:read(unpack(fmts, 1, fmts.n)) end
end

function File:write(...)
  if self.closed then error("attempt to use a closed file", 2) end
  for i = 1, select("#", ...) do
    local s = tostring((select(i, ...)))
    self.wbuf[#self.wbuf + 1] = s
    self.wsize = self.wsize + #s
  end
  if self.wsize >= 2048 then
    local ok, e = self:_flush()
    if not ok then return nil, e end
  end
  return self
end

function File:flush() return self:_flush() end
function File:setvbuf() return true end

function File:seek(whence, offset)
  if self.closed then error("attempt to use a closed file", 2) end
  self:_flush()
  whence = whence or "cur"
  offset = offset or 0
  if whence == "cur" then offset = offset - (#self.buf - self.bpos + 1) end
  self.buf, self.bpos, self.eof = "", 1, false
  return self.pr.seek(self.h, whence, offset)
end

function File:close()
  if self.closed then return true end
  self:_flush()
  self.closed = true
  if self.pr then pcall(self.pr.close, self.h) end
  return true
end

function File:__tostring()
  return self.closed and "file (closed)" or "file"
end

local IO = {}

function IO.open(path, mode)
  mode = mode or "r"
  checkArg(1, path, "string")
  if not tostring(mode):match("^[rwa]b?$") then
    error("bad argument #2 to 'open' (invalid mode)", 2)
  end
  local a = abs(path)
  local pr, inner = vfs.resolve(a)
  if not pr then return nil, path .. ": no such file system" end
  local m = mode:sub(1, 1)
  if m == "r" and (not vfs.exists(a) or vfs.isDir(a)) then return nil, path .. ": file not found" end
  local h, e = pr.open(inner, m)
  if not h then return nil, path .. ": " .. tostring(e or "cannot open") end
  return newFile(pr, h, m ~= "r")
end

-- стандартные потоки
local stdout = setmetatable({ stream = true }, { __index = File, __tostring = function() return "file (stdout)" end })
function stdout:write(...)
  for i = 1, select("#", ...) do out(tostring((select(i, ...)))) end
  return self
end
function stdout:flush() return true end
function stdout:close() return true end
function stdout:setvbuf() return true end
function stdout:seek() return nil, "Illegal seek" end

local stdin = newFile(nil, nil, false)
function stdin:_fill()
  local l = kterm.readline("")
  if self.bpos > #self.buf then self.buf = "" self.bpos = 1 end
  self.buf = self.buf:sub(self.bpos) .. tostring(l) .. "\n"
  self.bpos = 1
  return true
end
local rawRead = File.read
function stdin:read(...)
  local f = ...
  if f == "a" or f == "*a" then
    if self.bpos > #self.buf then self:_fill() end
    local r = self.buf:sub(self.bpos)
    self.buf, self.bpos = "", 1
    return r
  end
  return rawRead(self, ...)
end
function stdin:close() return true end

local curOut, curIn = stdout, stdin
IO.stdout, IO.stderr, IO.stdin = stdout, stdout, stdin

function IO.write(...) return curOut:write(...) end
function IO.read(...) return curIn:read(...) end
function IO.output(f)
  if f == nil then return curOut end
  if type(f) == "string" then
    local file, e = IO.open(f, "w")
    if not file then error(e, 2) end
    curOut = file
  else curOut = f end
  return curOut
end
function IO.input(f)
  if f == nil then return curIn end
  if type(f) == "string" then
    local file, e = IO.open(f, "r")
    if not file then error(e, 2) end
    curIn = file
  else curIn = f end
  return curIn
end
function IO.close(f) return (f or curOut):close() end
function IO.lines(path, ...)
  if path == nil then return curIn:lines(...) end
  local f, e = IO.open(path, "r")
  if not f then error(e, 2) end
  local fmts = pack(...)
  if fmts.n == 0 then fmts = pack("l") end
  return function()
    local r = pack(f:read(unpack(fmts, 1, fmts.n)))
    if r[1] == nil then f:close() return nil end
    return unpack(r, 1, r.n)
  end
end
function IO.type(o)
  if getmetatable(o) == File or (type(o) == "table" and o.stream) then
    return o.closed and "closed file" or "file"
  end
  return nil
end
function IO.popen() return nil, "io.popen не поддерживается в KPMN-OS" end
function IO.tmpfile() return nil, "io.tmpfile не поддерживается в KPMN-OS" end

-- ------------------------------------------------------------
--  os
-- ------------------------------------------------------------
local OS = setmetatable({}, { __index = os })

function OS.sleep(t)
  checkArg(1, t, "number", "nil")
  local deadline = computer.uptime() + (t or 0)
  repeat
    E.pull(math.max(0, deadline - computer.uptime()))
  until computer.uptime() >= deadline
end
function OS.getenv(k)
  if k == nil then
    local t = {}
    for a, b in pairs(vars) do t[a] = b end
    t.PWD = cwd()
    return t
  end
  if k == "PWD" then return cwd() end
  return vars[k]
end
function OS.setenv(k, v)
  checkArg(1, k, "string")
  vars[k] = v ~= nil and tostring(v) or nil
  return vars[k]
end
function OS.exit(code)
  error({ __exit = EXIT, code = code }, 0)
end
function OS.remove(p) return FS.remove(p) end
function OS.rename(a, b) return FS.rename(a, b) end
function OS.tmpname()
  return string.format("/tmp/lua_%06X", math.random(0, 0xFFFFFF))
end
function OS.execute(cmd)
  if cmd == nil then return true end
  if sh and sh.execLine then
    sh.execLine(tostring(cmd))
    return true, "exit", 0
  end
  return nil, "exit", 1
end

-- ------------------------------------------------------------
--  term / tty
-- ------------------------------------------------------------
local T = {}
function T.isAvailable() return ui.gpu ~= nil end
function T.gpu() return ui.gpu end
function T.screen() return primaryAddr("screen") end
function T.keyboard()
  local s = primaryAddr("screen")
  if not s then return nil end
  local ok, list = pcall(nc.invoke, s, "getKeyboards")
  if ok and type(list) == "table" then return list[1] end
  return nil
end
function T.clear() kterm.clear() end
function T.clearLine()
  local _, y = kterm.pos()
  local W = kterm.size()
  ui.gpu.fill(1, y, W, 1, " ")
  kterm.setPos(1, y)
end
function T.getCursor() return kterm.pos() end
function T.setCursor(x, y) kterm.setPos(floor(x), floor(y)) end
function T.getViewport()
  local w, h = kterm.size()
  local x, y = kterm.pos()
  return w, h, 0, 0, x, y
end
function T.setCursorBlink() end
function T.getCursorBlink() return true end
function T.bind() end
function T.write(v, wrap) out(tostring(v)) end
function T.pull(...) return E.pull(...) end
function T.read(a1, dobreak, hint, pwchar, filter)
  local opts = {}
  if type(a1) == "table" and (a1.dobreak ~= nil or a1.hint ~= nil or a1.pwchar ~= nil
      or a1.filter ~= nil or a1.history ~= nil) then
    opts.history, dobreak, hint, pwchar = a1.history, a1.dobreak, a1.hint, a1.pwchar
  else
    opts.history = a1
  end
  if type(hint) == "function" then opts.hint = hint end
  if type(pwchar) == "string" then opts.pw = unicode.sub(pwchar, 1, 1) end
  local line = kterm.readline("", opts)
  if dobreak == false then return line end
  return line .. "\n"
end
T.readKeyboard = nil

-- ------------------------------------------------------------
--  shell
-- ------------------------------------------------------------
local S = {}
local aliases = {}

function S.parse(...)
  local params = pack(...)
  local args, options, done = {}, {}, false
  for i = 1, params.n do
    local p = params[i]
    if not done and type(p) == "string" then
      if p == "--" then done = true
      elseif p:sub(1, 2) == "--" then
        local k, v = p:match("%-%-(.-)=(.*)")
        if not k then k, v = p:sub(3), true end
        options[k] = v
      elseif p:sub(1, 1) == "-" and p ~= "-" then
        for j = 2, #p do options[p:sub(j, j)] = true end
      else args[#args + 1] = p end
    else
      args[#args + 1] = p
    end
  end
  return args, options
end

function S.getWorkingDirectory() return cwd() end
function S.setWorkingDirectory(dir)
  checkArg(1, dir, "string")
  local a = abs(dir)
  if not vfs.isDir(a) then return nil, "not a directory" end
  if sh then sh.cwd = a end
  return true
end

function S.resolve(path, ext)
  local a = abs(path)
  if vfs.exists(a) then return a end
  if ext then
    if vfs.exists(a .. "." .. ext) then return a .. "." .. ext end
    return nil
  end
  return a
end

function S.getPath() return vars.PATH end
function S.setPath(p) vars.PATH = tostring(p) end
function S.getAlias(n) return aliases[n] end
function S.setAlias(n, v) aliases[n] = v end
function S.aliases()
  local k
  return function() k = next(aliases, k) if k then return k, aliases[k] end end
end

local function quote(a)
  a = tostring(a)
  if a:find("[%s\"]") or a == "" then return '"' .. a:gsub('"', "'") .. '"' end
  return a
end
function S.execute(cmd, env, ...)
  if not (sh and sh.execLine) then return false, "оболочка недоступна" end
  local parts = { tostring(cmd) }
  for i = 1, select("#", ...) do parts[#parts + 1] = quote((select(i, ...))) end
  sh.execLine(table.concat(parts, " "))
  return true
end

-- поиск программы по PATH (и в /bin, /usr/bin подключённых дисков)
function openos.findProgram(name)
  local function try(p)
    if vfs.exists(p) and not vfs.isDir(p) then return p end
    if vfs.exists(p .. ".lua") and not vfs.isDir(p .. ".lua") then return p .. ".lua" end
  end
  if name:find("/", 1, true) then return try(abs(name)) end
  for dir in vars.PATH:gmatch("[^:]+") do
    local d = (dir == ".") and cwd() or vfs.norm(dir, "/")
    local r = try(vfs.join(d, name))
    if r then return r end
  end
  local okm, mi = pcall(vfs.mountInfo)
  if okm then
    for _, m in ipairs(mi) do
      if not m.boot and not m.tmp then
        for _, sub in ipairs({ "/bin", "/usr/bin" }) do
          local r = try(vfs.join(m.path .. sub, name))
          if r then return r end
        end
      end
    end
  end
  return nil
end

-- ------------------------------------------------------------
--  serialization
-- ------------------------------------------------------------
local SER = {}
local KW = {}
for w in ("and break do else elseif end false for function goto if in local nil not or repeat return then true until while"):gmatch("%a+") do KW[w] = true end

function SER.serialize(value, pretty)
  local seen = {}
  local function ser(v, indent)
    local t = type(v)
    if t == "nil" then return "nil"
    elseif t == "boolean" then return v and "true" or "false"
    elseif t == "number" then
      if v ~= v then return "0/0"
      elseif v == huge then return "math.huge"
      elseif v == -huge then return "-math.huge" end
      return tostring(v)
    elseif t == "string" then
      return (string.format("%q", v):gsub("\\\n", "\\n"))
    elseif t == "table" then
      local mt = getmetatable(v)
      if pretty and mt and mt.__tostring then return tostring(v) end
      if seen[v] then
        if pretty then return "recursion" end
        error("tables with cycles are not supported")
      end
      seen[v] = true
      local items, n = {}, 0
      while v[n + 1] ~= nil do n = n + 1 items[n] = ser(v[n], indent .. "  ") end
      local keys = {}
      for k in pairs(v) do
        if not (math.type(k) == "integer" and k >= 1 and k <= n) then keys[#keys + 1] = k end
      end
      table.sort(keys, function(a, b)
        local ta, tb = type(a), type(b)
        if ta ~= tb then return ta < tb end
        if ta == "number" or ta == "string" then return a < b end
        return tostring(a) < tostring(b)
      end)
      for _, k in ipairs(keys) do
        local ks
        if type(k) == "string" and k:match("^[%a_][%w_]*$") and not KW[k] then ks = k
        else ks = "[" .. ser(k, indent .. "  ") .. "]" end
        items[#items + 1] = ks .. (pretty and " = " or "=") .. ser(v[k], indent .. "  ")
      end
      seen[v] = nil
      if #items == 0 then return "{}" end
      if pretty then
        return "{\n" .. indent .. "  " .. table.concat(items, ",\n" .. indent .. "  ") .. "\n" .. indent .. "}"
      end
      return "{" .. table.concat(items, ",") .. "}"
    end
    error("unsupported type: " .. t)
  end
  return ser(value, "")
end

function SER.unserialize(data)
  checkArg(1, data, "string")
  local f, err = load("return " .. data, "=data", nil, { math = { huge = huge } })
  if not f then return nil, err end
  local ok, res = pcall(f)
  if not ok then return nil, res end
  return res
end

-- ------------------------------------------------------------
--  text
-- ------------------------------------------------------------
local TX = {}
function TX.trim(s) return (tostring(s):match("^%s*(.-)%s*$")) end
function TX.escapeMatch(s) return (tostring(s):gsub("[%(%)%.%%%+%-%*%?%[%^%$]", "%%%1")) end
function TX.endswith(s, suffix) return suffix == "" or s:sub(-#suffix) == suffix end
function TX.padRight(v, n)
  v = tostring(v or "")
  if unicode.len(v) == 0 then return "" end
  return v .. string.rep(" ", math.max(0, n - unicode.len(v)))
end
function TX.padLeft(v, n)
  v = tostring(v or "")
  if unicode.len(v) == 0 then return "" end
  return string.rep(" ", math.max(0, n - unicode.len(v))) .. v
end
function TX.detab(v, w)
  w = w or 8
  return (tostring(v):gsub("(.-)\t", function(p)
    return p .. string.rep(" ", w - unicode.len(p) % w)
  end))
end
function TX.split(s, sep, plain)
  local res, pos = {}, 1
  sep = sep or "%s+"
  while true do
    local a, b = s:find(sep, pos, plain)
    if not a or b < a then res[#res + 1] = s:sub(pos) break end
    res[#res + 1] = s:sub(pos, a - 1)
    pos = b + 1
  end
  return res
end
function TX.tokenize(value)
  local tokens, cur, quote, esc, has = {}, "", nil, false, false
  for ch in tostring(value):gmatch(".") do
    if esc then cur = cur .. ch esc = false has = true
    elseif ch == "\\" then esc = true
    elseif quote then
      if ch == quote then quote = nil else cur = cur .. ch end
    elseif ch == '"' or ch == "'" then quote = ch has = true
    elseif ch:match("%s") then
      if has then tokens[#tokens + 1] = cur cur, has = "", false end
    else cur = cur .. ch has = true end
  end
  if has then tokens[#tokens + 1] = cur end
  return tokens
end
function TX.wrap(value, width, maxWidth)
  value = tostring(value)
  if unicode.len(value) <= width then return value, "" end
  local cut = unicode.sub(value, 1, width)
  local sp = cut:match("^.*()%s")
  if sp and sp > 1 then
    return (cut:sub(1, sp - 1)), (value:sub(sp + 1))
  end
  return cut, unicode.sub(value, width + 1)
end
function TX.wrappedLines(value, width, maxWidth)
  local rest = tostring(value)
  return function()
    if rest == "" then return nil end
    local line
    line, rest = TX.wrap(rest, width, maxWidth)
    return line
  end
end

-- ------------------------------------------------------------
--  colors, sides, uuid, internet, process, tty
-- ------------------------------------------------------------
local COL = {}
do
  local names = { "white", "orange", "magenta", "lightblue", "yellow", "lime", "pink", "gray",
    "silver", "cyan", "purple", "blue", "brown", "green", "red", "black" }
  for i, n in ipairs(names) do COL[n] = i - 1 COL[i - 1] = n end
  COL.lightBlue, COL.lightGray, COL.lightgray = 3, 8, 8
  COL.silver = 8
end

local SIDES = {
  [0] = "bottom", "top", "back", "front", "right", "left",
  bottom = 0, top = 1, back = 2, front = 3, right = 4, left = 5,
  down = 0, up = 1, north = 2, south = 3, west = 4, east = 5,
  negy = 0, posy = 1, negz = 2, posz = 3, negx = 4, posx = 5, forward = 3,
}

local UU = {}
function UU.next()
  local function h(n) local s = "" for _ = 1, n do s = s .. string.format("%x", math.random(0, 15)) end return s end
  return h(8) .. "-" .. h(4) .. "-4" .. h(3) .. "-" .. string.format("%x", math.random(8, 11)) .. h(3) .. "-" .. h(12)
end

local NET = {}
function NET.request(url, data, headers, method)
  checkArg(1, url, "string")
  local inet = C.internet
  if not inet then error("no primary internet card found", 2) end
  local post
  if type(data) == "table" then
    local t = {}
    for k, v in pairs(data) do
      t[#t + 1] = tostring(k) .. "=" .. tostring(v):gsub("[^%w%-_%.~]", function(c)
        return string.format("%%%02X", c:byte())
      end)
    end
    post = table.concat(t, "&")
    headers = headers or {}
    headers["Content-Type"] = headers["Content-Type"] or "application/x-www-form-urlencoded"
  elseif data ~= nil then
    post = tostring(data)
  end
  local req, reason = inet.request(url, post, headers, method)
  if not req then error(reason, 2) end
  return setmetatable({
    close = setmetatable({}, { __call = function() pcall(req.close) end }),
  }, {
    __call = function()
      while true do
        local d, why = req.read()
        if not d then
          pcall(req.close)
          if why then error(why, 2) end
          return nil
        elseif #d > 0 then return d end
        computer.pullSignal(0)
      end
    end,
    __index = req,
  })
end
function NET.open(address, port)
  local inet = C.internet
  if not inet then error("no primary internet card found", 2) end
  local fd, reason = inet.connect(address, port)
  if not fd then error(reason, 2) end
  local deadline = computer.uptime() + 10
  while true do
    local ok, done = pcall(fd.finishConnect)
    if ok and done then break end
    if not ok then error(done, 2) end
    if computer.uptime() > deadline then pcall(fd.close) error("connection timed out", 2) end
    computer.pullSignal(0.05)
  end
  local s = {}
  function s:write(...) for i = 1, select("#", ...) do fd.write(tostring((select(i, ...)))) end return self end
  function s:read(n)
    while true do
      local d, why = fd.read(n or math.huge)
      if d == nil then return nil, why end
      if d ~= "" then return d end
      computer.pullSignal(0.05)
    end
  end
  function s:close() pcall(fd.close) end
  return s
end

local PR = {}
function PR.running() return current.path end
function PR.info()
  return { path = current.path, command = current.name, data = { vars = vars, io = {} } }
end
function PR.load(path, env, init, name)
  local code, e = vfs.read(abs(path))
  if not code then return nil, e end
  return load(code, "=" .. (name or path), "bt", env)
end

-- ------------------------------------------------------------
--  Общая среда, package, require, loadfile
-- ------------------------------------------------------------
local G = setmetatable({}, { __index = _G })
local PKG = {
  loaded = {}, preload = {}, cpath = "", config = "/\n;\n?\n!\n-\n",
  path = "/lib/?.lua;/usr/lib/?.lua;/home/lib/?.lua;./?.lua;/lib/?/init.lua;/usr/lib/?/init.lua;/home/lib/?/init.lua;./?/init.lua",
}

function PKG.searchpath(name, path, sep, rep)
  name = tostring(name):gsub(sep and sep:gsub("%p", "%%%0") or "%.", rep or "/")
  local tried = {}
  for template in tostring(path):gmatch("[^;]+") do
    local p = vfs.norm((template:gsub("%?", (name:gsub("%%", "%%%%")))), cwd())
    if vfs.exists(p) and not vfs.isDir(p) then return p end
    tried[#tried + 1] = "\n\tno file '" .. p .. "'"
  end
  return nil, table.concat(tried)
end

local function loadfile_(path, mode, env)
  local a = abs(path)
  local code, e = vfs.read(a)
  if not code then return nil, tostring(e or (path .. ": file not found")) end
  code = code:gsub("^#![^\n]*", "")
  return load(code, "=" .. path, mode or "bt", env or G)
end

local function require_(name)
  checkArg(1, name, "string")
  local L = PKG.loaded
  if L[name] ~= nil then return L[name] end
  local loader, extra
  if PKG.preload[name] then
    loader, extra = PKG.preload[name], ":preload:"
  else
    local p, why = PKG.searchpath(name, PKG.path)
    if not p then
      local okm, mi = pcall(vfs.mountInfo)
      if okm then
        for _, m in ipairs(mi) do
          if not m.boot and not m.tmp then
            local p2 = PKG.searchpath(name, m.path .. "/lib/?.lua;" .. m.path .. "/usr/lib/?.lua;"
              .. m.path .. "/lib/?/init.lua")
            if p2 then p = p2 break end
          end
        end
      end
    end
    if not p then
      error("module '" .. name .. "' not found:\n\tno field package.preload['" .. name .. "']"
        .. tostring(why), 2)
    end
    local f, err = loadfile_(p, "bt", G)
    if not f then error("error loading module '" .. name .. "' from file '" .. p .. "':\n\t" .. tostring(err), 2) end
    loader, extra = f, p
  end
  local res = loader(name, extra)
  if res ~= nil then L[name] = res
  elseif L[name] == nil then L[name] = true end
  return L[name], extra
end

local function dofile_(path)
  local f, e = loadfile_(path)
  if not f then error(e, 2) end
  return f()
end

local function join(...)
  local t = {}
  for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end
  return table.concat(t, "\t")
end

local inited = false
local function init()
  if inited then return end
  inited = true
  PKG.loaded.component = C
  PKG.loaded.computer = K
  PKG.loaded.event = E
  PKG.loaded.filesystem = FS
  PKG.loaded.io = IO
  PKG.loaded.os = OS
  PKG.loaded.keyboard = KB
  PKG.loaded.term = T
  PKG.loaded.tty = setmetatable({ getViewport = T.getViewport, clear = T.clear,
    isAvailable = T.isAvailable, gpu = T.gpu, screen = T.screen, keyboard = T.keyboard },
    { __index = T })
  PKG.loaded.shell = S
  PKG.loaded.serialization = SER
  PKG.loaded.text = TX
  PKG.loaded.colors = COL
  PKG.loaded.sides = SIDES
  PKG.loaded.uuid = UU
  PKG.loaded.internet = NET
  PKG.loaded.process = PR
  PKG.loaded.package = PKG
  PKG.loaded.unicode = unicode
  for _, n in ipairs({ "string", "table", "math", "coroutine", "utf8", "debug", "bit32" }) do
    if _G[n] then PKG.loaded[n] = _G[n] end
  end
  PKG.loaded._G = G

  G.component, G.computer, G.io, G.os = C, K, IO, OS
  G.package, G.require = PKG, require_
  G.loadfile, G.dofile = loadfile_, dofile_
  G.print = function(...) out(join(...) .. "\n") end
  G.sleep = OS.sleep
  G._G = G
end

-- Подключить совместимость к среде программы env
function openos.extend(env)
  init()
  E.reset()
  getmetatable(env).__index = G
  env.component, env.computer = C, K
  env.io, env.os = IO, OS
  env.package, env.require = PKG, require_
  env.loadfile, env.dofile = loadfile_, dofile_
  env.print = G.print
  env.sleep = OS.sleep
  env.write = function(...) stdout:write(...) end
  -- программы OpenOS обращаются к _G.xxx как к общим глобальным
  env._G = env
  return env
end

function openos.dispose() E.reset() end

-- для проверок и расширения
openos.libs = PKG.loaded
openos.G = G
openos.parse = S.parse

return openos
