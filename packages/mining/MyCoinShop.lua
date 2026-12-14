-- MyNuke OpenMining: Магазин за MyCoin
-- Нужно: антенна MyCoin рядом с компьютером (или кабелем), экран и видеокарта 2+ уровня (80x25).
-- Мышь: клик по товару - выбор, кнопки количества, «КУПИТЬ».
-- Клавиши: ↑/↓ выбор, ←/→ страницы, Enter купить, F поиск, R обновить, Q выход.

local component = require("component")
local event     = require("event")
local term      = require("term")
local unicode   = require("unicode")
local keyboard  = require("keyboard")

if not component.isAvailable("mycoin_antenna") then
  io.stderr:write("Антенна MyCoin не найдена. Поставьте её вплотную к компьютеру или подключите кабелем.\n")
  return
end
local ant = component.mycoin_antenna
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
  btn = 0x2D3A47, sel = 0x1F4E79, input = 0x000000,
}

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

-- ---------- состояние ----------
local PER = 16                 -- строк в списке
local items, view = {}, {}     -- все товары / отфильтрованные
local cur, qty = 1, 1
local filter = ""
local balance, owner = nil, "?"
local msg, msgColor = "Выберите товар из списка.", C.dim
local buttons = {}
local running = true

local function setMsg(t, col) msg, msgColor = t, col or C.dim end

local function applyFilter()
  view = {}
  local f = unicode.lower(filter)
  for _, it in ipairs(items) do
    if f == "" or unicode.lower(it.name):find(f, 1, true) or unicode.lower(it.item):find(f, 1, true) then
      view[#view + 1] = it
    end
  end
  if cur > #view then cur = math.max(#view, 1) end
  if cur < 1 then cur = 1 end
end

local function loadItems()
  local ok, t, e = pcall(ant.kriptoshop_list)
  if not ok or type(t) ~= "table" then
    items = {}
    applyFilter()
    setMsg("Не удалось получить список: " .. tostring(ok and e or t), C.red)
    return
  end
  local keys = {}
  for k in pairs(t) do if type(k) == "number" then keys[#keys + 1] = k end end
  table.sort(keys)
  items = {}
  for _, k in ipairs(keys) do
    local it = t[k]
    local id = tostring(it.item or it.id or "?")
    if it.meta and tonumber(it.meta) and tonumber(it.meta) ~= 0 then id = id .. "@" .. it.meta end
    items[#items + 1] = {
      idx = k,
      name = tostring(it.name or it.item or "?"),
      item = id,
      price = tonumber(it.price) or 0,
    }
  end
  applyFilter()
end

local function loadOwner()
  local ok, o = pcall(ant.kriptoshop_owner)
  owner = (ok and o and tostring(o)) or "не назначен"
end

local function refreshBalance()
  local ok, b = pcall(ant.mybalance)
  balance = (ok and type(b) == "number") and b or nil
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

local function setQty(n) qty = math.max(1, math.min(9999, math.floor(n))) end

local function editQty()
  local s = ask(62, 10, 10)
  local n = s and tonumber(s)
  if n then setQty(n) end
end

local function editFilter()
  local s = ask(10, 3, 30)
  if s then
    filter = s
    cur = 1
    applyFilter()
    setMsg(filter == "" and "Фильтр сброшен." or ("Найдено товаров: " .. #view), C.dim)
  end
end

local function move(d) if #view > 0 then cur = math.max(1, math.min(#view, cur + d)) end end

local function buy()
  local it = view[cur]
  if not it then setMsg("Сначала выберите товар.", C.yel) return end
  local p, ok, spent = pcall(ant.kriptoshop_buy, it.idx, qty)
  if p and ok then
    setMsg("Куплено: " .. it.name .. " × " .. qty .. " за " .. fmt(spent) .. " MyCoin.", C.acc)
  else
    setMsg("Ошибка: " .. tostring(p and spent or ok), C.red)
  end
  refreshBalance()
end

-- ---------- отрисовка ----------
local function button(x, y, w, h, label, bg, fn)
  fill(x, y, w, h, bg)
  local lx = x + math.floor((w - unicode.len(label)) / 2)
  put(lx, y + math.floor(h / 2), label, C.txt, bg)
  buttons[#buttons + 1] = { x = x, y = y, w = w, h = h, fn = fn }
end

local function draw()
  buttons = {}
  fill(1, 1, W, H, C.bg)

  -- шапка
  fill(1, 1, W, 1, C.head)
  put(2, 1, "MyNuke OpenMining  ·  Магазин MyCoin", C.txt, C.head)
  put(W - 22, 1, "Владелец: " .. clip(owner, 11), C.txt, C.head)

  -- поиск
  put(2, 3, "Поиск:", C.dim, C.bg)
  fill(10, 3, 31, 1, C.panel)
  if filter ~= "" then put(11, 3, clip(filter, 29), C.txt, C.panel)
  else put(11, 3, "нажмите для ввода (F)", C.dim, C.panel) end
  buttons[#buttons + 1] = { x = 10, y = 3, w = 31, h = 1, fn = editFilter }

  -- список
  fill(1, 4, 46, 1, C.head)
  put(2, 4, "№", C.txt, C.head)
  put(8, 4, "Товар", C.txt, C.head)
  put(38, 4, "Цена", C.txt, C.head)
  local pages = math.max(1, math.ceil(#view / PER))
  local page = math.ceil(math.max(cur, 1) / PER)
  for r = 1, PER do
    local pos = (page - 1) * PER + r
    local it = view[pos]
    local y = 4 + r
    local bg = (pos == cur and it) and C.sel or ((r % 2 == 0) and C.panel or C.bg)
    fill(1, y, 46, 1, bg)
    if it then
      put(2, y, tostring(it.idx), C.dim, bg)
      put(8, y, clip(it.name, 28), C.txt, bg)
      local price = fmt(it.price)
      put(46 - unicode.len(price), y, price, C.yel, bg)
    end
  end
  if #view == 0 then put(8, 8, "Ничего не найдено", C.dim, C.bg) end

  -- страницы
  button(2, 21, 8, 3, "◄", C.btn, function() move(-PER) end)
  put(12, 22, "стр. " .. page .. " / " .. pages, C.txt, C.bg)
  button(38, 21, 8, 3, "►", C.btn, function() move(PER) end)

  -- правая панель
  fill(48, 3, 32, 19, C.panel)
  put(49, 3, "Выбранный товар", C.dim, C.panel)
  local it = view[cur]
  if it then
    put(49, 5, clip(it.name, 30), C.acc, C.panel)
    put(49, 6, clip(it.item, 30), C.dim, C.panel)
    put(49, 8, "Цена за 1 шт.:", C.dim, C.panel)
    put(64, 8, fmt(it.price), C.yel, C.panel)

    put(49, 10, "Количество:", C.dim, C.panel)
    fill(62, 10, 10, 1, C.input)
    put(63, 10, tostring(qty), C.txt, C.input)
    buttons[#buttons + 1] = { x = 62, y = 10, w = 10, h = 1, fn = editQty }

    button(49, 12, 7, 3, "-10", C.btn, function() setQty(qty - 10) end)
    button(57, 12, 7, 3, "-1", C.btn, function() setQty(qty - 1) end)
    button(65, 12, 7, 3, "+1", C.btn, function() setQty(qty + 1) end)
    button(73, 12, 6, 3, "+10", C.btn, function() setQty(qty + 10) end)

    local total = it.price * qty
    put(49, 16, "Итого:", C.dim, C.panel)
    put(64, 16, fmt(total) .. " MyCoin", C.yel, C.panel)
    put(49, 17, "Ваш баланс:", C.dim, C.panel)
    put(64, 17, balance and (fmt(balance) .. " MyCoin") or "—", C.txt, C.panel)
    local enough = balance and balance >= total
    if balance then
      put(49, 18, "После покупки:", C.dim, C.panel)
      put(64, 18, fmt(balance - total), enough and C.acc or C.red, C.panel)
    end
    button(49, 19, 30, 3, "КУПИТЬ (Enter)", enough and 0x1E8449 or 0x5D6D7E, buy)
  else
    put(49, 6, "Список пуст", C.dim, C.panel)
  end

  button(48, 22, 15, 3, "Обновить (R)", C.btn, function()
    loadItems() loadOwner() refreshBalance()
    setMsg("Список обновлён: " .. #items .. " товаров.", C.dim)
  end)
  button(64, 22, 15, 3, "Выход (Q)", C.btn, function() running = false end)

  put(2, 25, clip(msg .. "   [товар попадает в инвентарь антенны]", W - 3), msgColor, C.bg)
end
 
-- ---------- главный цикл ----------
local function hit(x, y)
  for i = #buttons, 1, -1 do
    local b = buttons[i]
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h then
      b.fn()
      return true
    end
  end
  -- клик по списку
  if x >= 1 and x <= 46 and y >= 5 and y < 5 + PER then
    local page = math.ceil(math.max(cur, 1) / PER)
    local pos = (page - 1) * PER + (y - 4)
    if view[pos] then cur = pos qty = 1 end
  end
end
 
loadItems()
loadOwner()
refreshBalance()
draw()
while running do
  local e, _, a, b = event.pull(3)
  if e == "touch" then
    hit(a, b)
  elseif e == "key_down" then
    local k = b
    if k == keyboard.keys.up then move(-1)
    elseif k == keyboard.keys.down then move(1)
    elseif k == keyboard.keys.left then move(-PER)
    elseif k == keyboard.keys.right then move(PER)
    elseif k == keyboard.keys.enter then buy()
    elseif k == keyboard.keys.f then editFilter()
    elseif k == keyboard.keys.r then loadItems() loadOwner() refreshBalance()
    elseif k == keyboard.keys.q then running = false end
  elseif e == "interrupted" then
    running = false
  end
  if running then
    if not e then refreshBalance() end
    draw()
  end
end
 
fill(1, 1, W, H, 0x000000)
gpu.setForeground(0xFFFFFF)
term.setCursor(1, 1)
term.clear()
 
