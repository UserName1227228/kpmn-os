-- MyNuke OpenMining: Менеджер майнинг рига
-- Нужно: майнинг риг рядом с компьютером (или кабелем), экран и видеокарта 2+ уровня (80x25).
-- Управление: мышь (кнопки) или клавиши S - старт, X - стоп, N - ник, Q - выход.

local component = require("component")
local event     = require("event")
local term      = require("term")
local unicode   = require("unicode")
local keyboard  = require("keyboard")

if not component.isAvailable("mining_rig") then
  io.stderr:write("Майнинг риг не найден. Поставьте его вплотную к компьютеру или подключите кабелем.\n")
  return
end
local rig = component.mining_rig
local gpu = component.gpu

local W, H = 80, 25
local mw, mh = gpu.maxResolution()
if mw < W or mh < H then
  io.stderr:write("Нужны экран и видеокарта не ниже 2 уровня (разрешение 80x25).\n")
  return
end
gpu.setResolution(W, H)

local C = {
  bg = 0x0F1419, panel = 0x1A222B, head = 0x14532D, acc = 0x2ECC71,
  txt = 0xE6EDF3, dim = 0x7F8C8D, red = 0xE74C3C, yel = 0xF1C40F,
  btn = 0x2D3A47, input = 0x000000,
}

local NICK_FILE = "/home/.mynuke_nick"

-- ---------- вспомогательные функции ----------
local function fill(x, y, w, h, bg)
  gpu.setBackground(bg)
  gpu.fill(x, y, w, h, " ")
end

local function clip(s, w)
  s = tostring(s)
  if unicode.len(s) > w then return unicode.sub(s, 1, w - 1) .. "…" end
  return s
end

local function put(x, y, s, fg, bg)
  if bg then gpu.setBackground(bg) end
  gpu.setForeground(fg or C.txt)
  gpu.set(x, y, tostring(s))
end

local function fmt(n)
  n = tonumber(n) or 0
  if n == math.floor(n) then return tostring(math.floor(n)) end
  return string.format("%.2f", n)
end

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

local function loadNick()
  local f = io.open(NICK_FILE, "r")
  if not f then return "" end
  local s = f:read("*l") or ""
  f:close()
  return trim(s)
end

local function saveNick(n)
  local f = io.open(NICK_FILE, "w")
  if f then f:write(n) f:close() end
end

-- ---------- состояние ----------
local nick = loadNick()
local st, stErr, balance, balErr
local msg, msgColor = "Готово к работе.", C.dim
local buttons = {}
local frame = 0

local function setMsg(text, color) msg, msgColor = text, color or C.dim end

local function refresh()
  local ok, a, b = pcall(rig.mining_status)
  if ok and type(a) == "table" then
    st, stErr = a, nil
    if nick == "" and a.player and a.player ~= "" then nick = a.player end
  else
    st, stErr = nil, tostring(ok and b or a)
  end
  local ok2, bal, e2
  if nick ~= "" then ok2, bal, e2 = pcall(rig.mybalance, nick)
  else ok2, bal, e2 = pcall(rig.mybalance) end
  if ok2 and type(bal) == "number" then balance, balErr = bal, nil
  else balance, balErr = nil, tostring(ok2 and e2 or bal) end
end

-- ---------- действия ----------
local function ask(x, y, w)
  fill(x, y, w, 1, C.input)
  gpu.setForeground(C.txt)
  gpu.setBackground(C.input)
  term.setCursor(x, y)
  term.setCursorBlink(true)
  local s = term.read({ dobreak = false })
  term.setCursorBlink(false)
  if not s then return nil end
  return trim((s:gsub("[\r\n]", "")))
end

local function editNick()
  local s = ask(11, 3, 24)
  if s and s ~= "" then
    nick = s
    saveNick(nick)
    setMsg("Ник сохранён: " .. nick, C.acc)
  end
end

local function doStart()
  if nick == "" then setMsg("Сначала укажите ник игрока (кнопка «Ник»).", C.yel) return end
  local ok, a, b = pcall(rig.mining_start, nick)
  if ok and a then setMsg("Майнинг запущен на счёт " .. nick .. ".", C.acc)
  else setMsg("Ошибка: " .. tostring(ok and b or a), C.red) end
end

local function doStop()
  local ok, a, b = pcall(rig.mining_stop)
  if ok and a then setMsg("Майнинг остановлен.", C.yel)
  elseif ok and a == false then setMsg("Майнинг и так не был запущен.", C.dim)
  else setMsg("Ошибка: " .. tostring(ok and b or a), C.red) end
end

local running = true

-- ---------- отрисовка ----------
local function button(x, y, w, h, label, bg, fn)
  fill(x, y, w, h, bg)
  local lx = x + math.floor((w - unicode.len(label)) / 2)
  put(lx, y + math.floor(h / 2), label, C.txt, bg)
  buttons[#buttons + 1] = { x = x, y = y, w = w, h = h, fn = fn }
end

local function bar(x, y, w, value, max, color)
  local n = math.min(w, math.floor(w * value / math.max(max, 1) + 0.5))
  put(x, y, string.rep("█", n), color, C.panel)
  put(x + n, y, string.rep("░", w - n), C.dim, C.panel)
end

local function draw()
  buttons = {}
  frame = frame + 1
  fill(1, 1, W, H, C.bg)

  -- шапка
  fill(1, 1, W, 1, C.head)
  put(2, 1, "MyNuke OpenMining  ·  Менеджер рига", C.txt, C.head)
  put(W - 1, 1, ({ "|", "/", "-", "\\" })[frame % 4 + 1], C.acc, C.head)

  -- игрок и баланс
  put(2, 3, "Игрок:", C.dim, C.bg)
  fill(10, 3, 25, 1, C.panel)
  if nick ~= "" then put(11, 3, clip(nick, 23), C.txt, C.panel)
  else put(11, 3, "нажмите для ввода ника", C.dim, C.panel) end
  buttons[#buttons + 1] = { x = 10, y = 3, w = 25, h = 1, fn = editNick }

  put(40, 3, "Баланс:", C.dim, C.bg)
  if balance then put(48, 3, fmt(balance) .. " MyCoin", C.yel, C.bg)
  else put(48, 3, "—", C.dim, C.bg) end

  -- панель статуса
  fill(2, 5, W - 2, 5, C.panel)
  if st then
    local running_ = st.running and true or false
    put(4, 5, "Состояние:", C.dim, C.panel)
    if running_ then put(15, 5, "● РАБОТАЕТ", C.acc, C.panel)
    else put(15, 5, "● ОСТАНОВЛЕН", C.red, C.panel) end

    put(4, 6, "Энергия:", C.dim, C.panel)
    if st.powered then put(15, 6, "достаточно", C.acc, C.panel)
    else put(15, 6, "не хватает!", C.red, C.panel) end

    put(4, 7, "Видеокарт:", C.dim, C.panel)
    put(15, 7, tostring(st.cardCount or 0) .. " / 8", C.txt, C.panel)

    put(4, 8, "Майнит для:", C.dim, C.panel)
    put(16, 8, clip((st.player and st.player ~= "") and st.player or "—", 20), C.txt, C.panel)

    local cpm = tonumber(st.coinsPerMinute) or 0
    put(40, 5, "Доход в минуту:", C.dim, C.panel)
    put(56, 5, fmt(cpm), C.yel, C.panel)
    put(40, 6, "Доход в час:", C.dim, C.panel)
    put(56, 6, fmt(cpm * 60), C.yel, C.panel)
    put(40, 7, "Доход в сутки:", C.dim, C.panel)
    put(56, 7, fmt(cpm * 60 * 24), C.yel, C.panel)
    put(40, 8, "Энергия/тик:", C.dim, C.panel)
    put(56, 8, fmt(st.powerPerTick), C.txt, C.panel)
    put(40, 9, "Шум:", C.dim, C.panel)
    local noise = tonumber(st.noise) or 0
    local nColor = noise >= 30 and C.red or (noise >= 12 and C.yel or C.acc)
    bar(56, 9, 14, noise, 50, nColor)
    put(71, 9, fmt(noise), C.txt, C.panel)
  else
    put(4, 6, "Нет связи с ригом: " .. clip(stErr or "?", 60), C.red, C.panel)
  end

  -- таблица карт
  fill(2, 11, W - 2, 1, C.head)
  put(3, 11, "Слот", C.txt, C.head)
  put(9, 11, "Видеокарта", C.txt, C.head)
  put(36, 11, "Источник", C.txt, C.head)
  put(47, 11, "Ур.", C.txt, C.head)
  put(52, 11, "MyCoin/мин", C.txt, C.head)
  put(64, 11, "Энерг.", C.txt, C.head)
  put(73, 11, "Шум", C.txt, C.head)
  local cards = (st and st.cards) or {}
  for i = 1, 8 do
    local y = 11 + i
    local bg = (i % 2 == 0) and C.panel or C.bg
    fill(2, y, W - 2, 1, bg)
    local c = cards[i]
    if c then
      put(3, y, tostring(c.slot or i), C.dim, bg)
      put(9, y, clip(c.name or "?", 26), C.txt, bg)
      put(36, y, c.source == "opencomputers" and "OpenComputers" or "MyNuke", C.dim, bg)
      put(47, y, tostring(c.tier or "?"), C.acc, bg)
      put(52, y, fmt(c.coinsPerMinute), C.yel, bg)
      put(64, y, fmt(c.powerPerTick), C.txt, bg)
      put(73, y, fmt(c.noise), C.txt, bg)
    else
      put(3, y, tostring(i), C.dim, bg)
      put(9, y, "— пусто —", C.dim, bg)
    end
  end

  -- кнопки
  button(2, 21, 18, 3, "▶ Старт (S)", 0x1E8449, doStart)
  button(22, 21, 18, 3, "■ Стоп (X)", 0xA93226, doStop)
  button(42, 21, 18, 3, "✎ Ник (N)", C.btn, editNick)
  button(62, 21, 17, 3, "Выход (Q)", C.btn, function() running = false end)

  -- сообщение
  put(2, 25, clip(msg, W - 3), msgColor, C.bg)
end

-- ---------- главный цикл ----------
local function hit(x, y)
  for _, b in ipairs(buttons) do
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then
      b.fn()
      return true
    end
  end
end

refresh()
draw()
while running do
  local e, _, a, b, c = event.pull(2)
  if e == "touch" then
    hit(a, b)
  elseif e == "key_down" then
    local code = b
    if code == keyboard.keys.s then doStart()
    elseif code == keyboard.keys.x then doStop()
    elseif code == keyboard.keys.n then editNick()
    elseif code == keyboard.keys.q then running = false end
  elseif e == "interrupted" then
    running = false
  end
  if running then refresh() draw() end
end
 
fill(1, 1, W, H, 0x000000)
gpu.setForeground(0xFFFFFF)
term.setCursor(1, 1)
term.clear()
