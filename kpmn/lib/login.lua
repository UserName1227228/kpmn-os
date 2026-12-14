-- ============================================================
--  /kpmn/lib/login.lua  -  пароль и экран входа KPMN-OS.
--  Пароль хранится в /kpmn/login.cfg как соль + многократный
--  SHA-256 (чистый Lua, карта данных не нужна). Это защита от
--  случайных людей у компьютера, а не от того, кто может вынуть
--  диск или загрузиться с другого носителя.
-- ============================================================
local computer, unicode = computer, unicode
local ui = require("ui")
local sys = require("sys")
local vfs = sys.vfs
local ulen, usub = unicode.len, unicode.sub

local login = { FILE = "/kpmn/login.cfg", ITER = 300 }

-- ---------- SHA-256 ----------
local K = {
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function rr(x, n) return ((x >> n) | (x << (32 - n))) & 0xffffffff end

function login.sha256(msg)
  local h0, h1, h2, h3 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
  local h4, h5, h6, h7 = 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
  local len = #msg
  msg = msg .. "\128" .. string.rep("\0", (55 - len) % 64) .. string.pack(">I8", len * 8)
  local w = {}
  for chunk = 1, #msg, 64 do
    for i = 0, 15 do w[i] = string.unpack(">I4", msg, chunk + i * 4) end
    for i = 16, 63 do
      local a, b = w[i - 15], w[i - 2]
      local s0 = rr(a, 7) ~ rr(a, 18) ~ (a >> 3)
      local s1 = rr(b, 17) ~ rr(b, 19) ~ (b >> 10)
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff
    end
    local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
    for i = 0, 63 do
      local t1 = (h + (rr(e, 6) ~ rr(e, 11) ~ rr(e, 25)) + ((e & f) ~ (~e & g)) + K[i + 1] + w[i]) & 0xffffffff
      local t2 = ((rr(a, 2) ~ rr(a, 13) ~ rr(a, 22)) + ((a & b) ~ (a & c) ~ (b & c))) & 0xffffffff
      h, g, f, e, d, c, b, a = g, f, e, (d + t1) & 0xffffffff, c, b, a, (t1 + t2) & 0xffffffff
    end
    h0, h1, h2, h3 = (h0 + a) & 0xffffffff, (h1 + b) & 0xffffffff, (h2 + c) & 0xffffffff, (h3 + d) & 0xffffffff
    h4, h5, h6, h7 = (h4 + e) & 0xffffffff, (h5 + f) & 0xffffffff, (h6 + g) & 0xffffffff, (h7 + h) & 0xffffffff
  end
  return string.format("%08x%08x%08x%08x%08x%08x%08x%08x", h0, h1, h2, h3, h4, h5, h6, h7)
end

local function stretch(pass, salt, iter)
  local h = login.sha256(salt .. pass)
  for _ = 2, iter do h = login.sha256(h .. salt .. pass) end
  return h
end

local function randomHex(n)
  local seed = math.floor((computer.uptime() or 0) * 1000003) + os.time()
  if os.clock then seed = seed + math.floor(os.clock() * 1000003) end
  math.randomseed(seed)
  local t = {}
  for i = 1, n do t[i] = string.format("%02x", math.random(0, 255)) end
  return table.concat(t)
end

-- ---------- хранение ----------
local function readCfg()
  local d = vfs.read(login.FILE)
  if not d then return nil end
  local c = {}
  for line in d:gmatch("[^\r\n]+") do
    local k, v = line:match("^(%w+)=(.*)$")
    if k then c[k] = v end
  end
  if c.salt and c.hash and #c.hash == 64 and tonumber(c.iter or "") then return c end
  return nil
end

function login.enabled() return readCfg() ~= nil end

function login.user()
  local c = readCfg()
  return c and c.user or ""
end

function login.setPassword(user, pass)
  user = tostring(user or ""):gsub("[\r\n=]", " ")
  if ulen(tostring(pass or "")) < 3 then return nil, "пароль короче 3 символов" end
  local salt = randomHex(8)
  local ok, err = vfs.write(login.FILE, string.format("user=%s\nsalt=%s\niter=%d\nhash=%s\n",
    user, salt, login.ITER, stretch(pass, salt, login.ITER)))
  if not ok then return nil, tostring(err) end
  return true
end

function login.verify(pass)
  local c = readCfg()
  if not c then return true end
  return stretch(tostring(pass or ""), c.salt, tonumber(c.iter)) == c.hash
end

function login.remove()
  return vfs.remove(login.FILE)
end

-- ---------- окно ввода пароля ----------
-- lines - строки над полем; msg - сообщение под ним. Возвращает пароль или nil (кнопка [X], если allowEsc).
function login.ask(title, lines, msg, allowEsc)
  local w = math.min(50, ui.W - 2)
  local h = #lines + 7
  local x, y = ui.place(w, h)
  local buf = ""
  ui.shadow(x, y, w, h)
  local function draw()
    ui.window(x, y, w, h, title, false, allowEsc and true or false)
    for i, l in ipairs(lines) do ui.set(x + 2, y + 1 + i, usub(l, 1, w - 4), ui.FG, ui.INK) end
    local fy = y + #lines + 3
    ui.set(x + 2, fy, ui.pad(string.rep("*", math.min(ulen(buf), w - 6)) .. "_", w - 4), ui.INK, ui.FG)
    if msg and msg ~= "" then ui.set(x + 2, fy + 2, usub(ui.pad(msg, w - 4), 1, w - 4), ui.ACC, ui.INK) end
  end
  draw()
  while true do
    local ev = ui.pull()
    if ev and ev.t == "key" then
      if ui.isEnter(ev) then return buf
      elseif ev.code == 1 and allowEsc then return nil
      elseif ev.code == 14 then buf = usub(buf, 1, ulen(buf) - 1)
      elseif ev.ch and ev.ch >= 32 and ev.ch ~= 127 then buf = buf .. unicode.char(ev.ch) end
      draw()
    end
  end
end

-- пауза после неверного пароля (секунды), события игнорируются
local function penalty(n, draw)
  local secs = math.min(2 * n, 20)
  local untilT = computer.uptime() + secs
  while computer.uptime() < untilT do
    draw(string.format("Неверный пароль. Подождите %d с", math.ceil(untilT - computer.uptime())))
    computer.pullSignal(0.5)
  end
end

-- блокирует, пока не введён верный пароль
function login.gate()
  if not login.enabled() then return true end
  local fails = 0
  local msg = ""
  while true do
    ui.clear()
    ui.set(2, 2, "KPMN-OS " .. sys.version(), ui.ACC, ui.BG)
    ui.set(2, 3, "Доступ ограничен", ui.FG, ui.BG)
    local p = login.ask("Вход в систему", { "Пользователь: " .. login.user(), "Введите пароль:" }, msg, false)
    if login.verify(p) then
      ui.clear()
      return true
    end
    fails = fails + 1
    msg = ""
    local w = math.min(50, ui.W - 2)
    local x, y = ui.place(w, 9)
    penalty(fails, function(m) ui.set(x + 2, y + 6, usub(ui.pad(m, w - 4), 1, w - 4), ui.ACC, ui.INK) end)
    msg = "Неверный пароль"
  end
end

login.lock = login.gate

return login
