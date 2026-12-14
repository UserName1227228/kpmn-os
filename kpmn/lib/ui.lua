-- ============================================================
--  /kpmn/lib/ui.lua  -  оформление в духе RedOS и КПМН:
--  темы, окна с двойной рамкой, выпадающие меню, диалоги.
-- ============================================================
local component, computer, unicode = component, computer, unicode
local usub, ulen = unicode.sub, unicode.len
local floor = math.floor

local ui = { W = 80, H = 25, depth = 8, theme = "red" }
ui.closeZone = nil -- {x, y, w}: кнопка [X] верхнего окна; касание = нажатие Esc (в Minecraft Esc закрывает экран)
local gpu
local pal = false

-- ------------------------------------------------------------
--  Темы: цвета берутся из библиотеки themes (встроенные + файлы
--  /kpmn/themes/*.txt). На 2-м и 3-м уровне видеокарты цвета роли
--  кладутся в палитру (точные цвета, без округления до 240 оттенков).
-- ------------------------------------------------------------
function ui.themeList()
  local ok, themes = pcall(require, "themes")
  if ok then return themes.list() end
  return { "red" }
end

function ui.themeTitle(name)
  local ok, themes = pcall(require, "themes")
  if ok then return themes.title(name) end
  return tostring(name)
end

local function loadTheme(name)
  local ok, themes = pcall(require, "themes")
  if ok then
    local ok2, t, w = pcall(themes.get, name)
    if ok2 and t then return t, themes end
  end
  return { bg = 0xC60C30, fg = 0xFFFFFF, acc = 0xFFE066, ink = 0x000000,
           dim = 0xFFC9D0, shade = 0x000000, laurel = 0x8BC040 }, nil
end

local ROLES = { "bg", "fg", "acc", "ink", "dim", "shade", "laurel" }

function ui.setTheme(name)
  local t = loadTheme(name)
  ui.theme = tostring(name or "red")
  ui.themeData = t
  local depth = gpu.getDepth()
  ui.depth = depth
  pal = false
  if depth == 1 then
    ui.BG, ui.FG, ui.ACC, ui.INK, ui.DIM = 0x000000, 0xFFFFFF, 0xFFFFFF, 0x000000, 0xFFFFFF
    ui.SHADE, ui.LAUREL = 0x000000, 0xFFFFFF
  else
    local ok = pcall(function()
      for i, r in ipairs(ROLES) do
        if gpu.getPaletteColor(i - 1) ~= t[r] then gpu.setPaletteColor(i - 1, t[r]) end
      end
    end)
    if ok then
      pal = true
      ui.BG, ui.FG, ui.ACC, ui.INK, ui.DIM, ui.SHADE, ui.LAUREL = 0, 1, 2, 3, 4, 5, 6
    else
      ui.BG, ui.FG, ui.ACC, ui.INK, ui.DIM = t.bg, t.fg, t.acc, t.ink, t.dim
      ui.SHADE, ui.LAUREL = t.shade, t.laurel
    end
  end
  ui.pal = pal
end

-- "ШИРИНАxВЫСОТА" -> числа, не больше возможностей видеокарты и экрана
function ui.parseRes(spec)
  local w, h = tostring(spec or ""):match("^(%d+)x(%d+)$")
  w, h = tonumber(w), tonumber(h)
  if not w or not h then w, h = 80, 25 end
  local mw, mh = gpu.maxResolution()
  return math.max(1, math.min(w, mw)), math.max(1, math.min(h, mh))
end

function ui.setRes(spec)
  local w, h = ui.parseRes(spec)
  pcall(gpu.setResolution, w, h)
  ui.W, ui.H = gpu.getResolution()
end

function ui.init(theme, res)
  local ga = component.list("gpu")()
  local sa = component.list("screen")()
  if not (ga and sa) then error("нет видеокарты или экрана", 0) end
  gpu = component.proxy(ga)
  gpu.bind(sa)
  ui.gpu = gpu
  ui.setRes(res)
  ui.baseDepth = gpu.getDepth()
  ui.setTheme(theme or "red")
end

-- вернуть экран в состояние ОС (после программ, менявших разрешение/цвета)
function ui.restore()
  pcall(function()
    local w, h = gpu.getResolution()
    if w ~= ui.W or h ~= ui.H then gpu.setResolution(ui.W, ui.H) end
    if ui.baseDepth and gpu.getDepth() ~= ui.baseDepth then gpu.setDepth(ui.baseDepth) end
  end)
  ui.setTheme(ui.theme)
  ui.col(ui.FG, ui.BG)
end

local function sf(c) gpu.setForeground(c, pal) end
local function sb(c) gpu.setBackground(c, pal) end
ui.sf, ui.sb = sf, sb

function ui.col(f, b)
  if f then sf(f) end
  if b then sb(b) end
end

function ui.set(x, y, s, f, b)
  if f then sf(f) end
  if b then sb(b) end
  gpu.set(x, y, s)
end

function ui.fill(x, y, w, h, ch, f, b)
  if w < 1 or h < 1 then return end
  if f then sf(f) end
  if b then sb(b) end
  gpu.fill(x, y, w, h, ch or " ")
end

function ui.clear()
  ui.closeZone = nil
  ui.fill(1, 1, ui.W, ui.H, " ", ui.FG, ui.BG)
end

function ui.pad(s, w)
  s = tostring(s)
  local l = ulen(s)
  if l >= w then return usub(s, 1, w) end
  return s .. string.rep(" ", w - l)
end

function ui.center(s, w)
  s = tostring(s)
  local l = ulen(s)
  if l >= w then return usub(s, 1, w) end
  local left = floor((w - l) / 2)
  return string.rep(" ", left) .. s .. string.rep(" ", w - l - left)
end

-- обрезка слева с многоточием: "…/длинный/путь"
function ui.clipLeft(s, w)
  s = tostring(s)
  local l = ulen(s)
  if l <= w then return s end
  if w <= 1 then return usub(s, l - w + 1) end
  return "…" .. usub(s, l - w + 2)
end

function ui.wrap(text, w)
  local out = {}
  for para in (tostring(text) .. "\n"):gmatch("(.-)\n") do
    if para == "" then
      out[#out + 1] = ""
    else
      local line = ""
      for word in para:gmatch("%S+") do
        if line == "" then line = word
        elseif ulen(line) + 1 + ulen(word) <= w then line = line .. " " .. word
        else out[#out + 1] = line line = word end
        while ulen(line) > w do
          out[#out + 1] = usub(line, 1, w)
          line = usub(line, w + 1)
        end
      end
      if line ~= "" then out[#out + 1] = line end
    end
  end
  return out
end

-- ------------------------------------------------------------
--  События
-- ------------------------------------------------------------
function ui.pull(timeout)
  local e, a, b, c, d = computer.pullSignal(timeout)
  if e == nil then return nil end
  if e == "key_down" then return { t = "key", ch = b, code = c }
  elseif e == "touch" or e == "drag" or e == "drop" then
    local z = ui.closeZone
    if e == "touch" and z and c == z.y and b >= z.x and b < z.x + z.w then
      return { t = "key", ch = 0, code = 1, close = true } -- кнопка [X] = Esc
    end
    return { t = e, x = b, y = c, btn = d }
  elseif e == "scroll" then return { t = "scroll", x = b, y = c, dir = d }
  elseif e == "clipboard" then return { t = "paste", text = b }
  end
  return { t = "other", name = e, a = a, b = b, c = c, d = d }
end

function ui.isEnter(ev) return ev.code == 28 or ev.code == 156 end

-- символ нажатой клавиши в нижнем регистре (или nil)
function ui.keychar(ev)
  if ev.ch and ev.ch >= 32 and ev.ch ~= 127 then
    return unicode.lower(unicode.char(ev.ch))
  end
  return nil
end

-- ------------------------------------------------------------
--  Рамки, окна, кнопки
-- ------------------------------------------------------------
function ui.shadow(x, y, w, h)
  if ui.depth == 1 then return end
  sf(ui.DIM) sb(ui.SHADE)
  for r = y + 1, math.min(y + h, ui.H) do
    for c = x + w, math.min(x + w + 1, ui.W) do
      local ch = gpu.get(c, r)
      gpu.set(c, r, ch or " ")
    end
  end
  if y + h <= ui.H then
    for c = x + 2, math.min(x + w - 1, ui.W) do
      local ch = gpu.get(c, y + h)
      gpu.set(c, y + h, ch or " ")
    end
  end
end

-- окно: чёрная подложка, зелёная рамка в стиле RedOS, заголовок в рамке
-- closable: рисовать кнопку [X] справа в заголовке (по умолчанию - если есть заголовок).
-- Касание кнопки приходит из ui.pull как нажатие Esc (в Minecraft настоящий Esc закрывает экран).
function ui.window(x, y, w, h, title, shadow, closable)
  if closable == nil then closable = (title ~= nil and title ~= "") end
  if shadow ~= false then ui.shadow(x, y, w, h) end
  ui.fill(x, y, w, h, " ", ui.FG, ui.INK)
  sf(ui.ACC) sb(ui.INK)
  local tt
  if title and title ~= "" then
    tt = " " .. title .. " "
    if ulen(tt) > w - 4 then tt = usub(tt, 1, w - 4) end
  end
  -- под кнопку нужно место справа; заголовок центрируется в оставшейся части
  local canX = closable and w >= 14 and (not tt or w - 8 - ulen(tt) >= 0)
  local top, tx
  if tt then
    local reserve = canX and 4 or 0
    local left = math.max(0, floor((w - 4 - reserve - ulen(tt)) / 2))
    local right = w - 4 - ulen(tt) - left
    top = "╒" .. string.rep("═", left) .. "╡" .. string.rep(" ", ulen(tt)) .. "╞" .. string.rep("═", right) .. "╕"
    tx = x + 2 + left
  else
    top = "╒" .. string.rep("═", w - 2) .. "╕"
  end
  gpu.set(x, y, top)
  if h > 2 then
    gpu.fill(x, y + 1, 1, h - 2, "│")
    gpu.fill(x + w - 1, y + 1, 1, h - 2, "│")
  end
  gpu.set(x, y + h - 1, "└" .. string.rep("─", w - 2) .. "┘")
  if tt then
    sf(ui.FG)
    gpu.set(tx, y, tt)
  end
  ui.closeZone = nil
  if canX then
    sf(ui.INK) sb(ui.ACC)
    gpu.set(x + w - 5, y, "[X]")
    sb(ui.INK)
    ui.closeZone = { x = x + w - 5, y = y, w = 3 }
  end
  sf(ui.FG)
end

function ui.button(x, y, label, selected)
  local s = "[ " .. label .. " ]"
  if selected then ui.set(x, y, s, ui.INK, ui.FG)
  else ui.set(x, y, s, ui.FG, ui.INK) end
  return ulen(s)
end

local function place(w, h)
  local x = floor((ui.W - w) / 2) + 1
  local y = floor((ui.H - h) / 2) + 1
  if x < 1 then x = 1 end
  if y < 1 then y = 1 end
  return x, y
end
ui.place = place

local function inBox(ev, x, y, w, h)
  return ev.x >= x and ev.x < x + w and ev.y >= y and ev.y < y + h
end
ui.inBox = inBox

-- ------------------------------------------------------------
--  Диалоги
-- ------------------------------------------------------------
local function textSize(title, text, minw)
  local maxw = math.min(56, ui.W - 6)
  local lines = ui.wrap(text, maxw - 4)
  local w = math.max(minw or 14, ulen(title or "") + 10)
  for _, l in ipairs(lines) do w = math.max(w, ulen(l) + 4) end
  if w > ui.W - 2 then w = ui.W - 2 end
  return lines, w
end

function ui.message(title, text)
  local lines, w = textSize(title, text, 16)
  local h = #lines + 5
  local x, y = place(w, h)
  ui.window(x, y, w, h, title)
  for i, l in ipairs(lines) do
    ui.set(x + 2, y + 1 + i, usub(l, 1, w - 4), ui.FG, ui.INK)
  end
  local bx = x + floor((w - 8) / 2)
  local by = y + h - 2
  ui.button(bx, by, "OK", true)
  while true do
    local ev = ui.pull()
    if ev then
      if ev.t == "key" then
        if ui.isEnter(ev) or ev.code == 1 or ev.ch == 32 then return end
      elseif ev.t == "touch" then
        if inBox(ev, bx, by, 8, 1) then return end
      end
    end
  end
end

function ui.confirm(title, text, defYes)
  local lines, w = textSize(title, text, 24)
  local h = #lines + 5
  local x, y = place(w, h)
  local sel = defYes and 1 or 2
  local by = y + h - 2
  local bxYes = x + floor(w / 2) - 9
  local bxNo = x + floor(w / 2) + 2
  ui.shadow(x, y, w, h)
  local function draw()
    ui.window(x, y, w, h, title, false)
    for i, l in ipairs(lines) do
      ui.set(x + 2, y + 1 + i, usub(l, 1, w - 4), ui.FG, ui.INK)
    end
    ui.button(bxYes, by, "Да ", sel == 1)
    ui.button(bxNo, by, "Нет", sel == 2)
  end
  draw()
  while true do
    local ev = ui.pull()
    if ev then
      if ev.t == "key" then
        if ui.isEnter(ev) then return sel == 1
        elseif ev.code == 1 then return false
        elseif ev.code == 203 or ev.code == 205 or ev.code == 15 then
          sel = 3 - sel draw()
        else
          local c = ui.keychar(ev)
          if c == "y" or c == "д" then return true
          elseif c == "n" or c == "н" then return false end
        end
      elseif ev.t == "touch" then
        if inBox(ev, bxYes, by, 8, 1) then return true
        elseif inBox(ev, bxNo, by, 8, 1) then return false end
      end
    end
  end
end

-- ввод строки; возвращает строку или nil (отмена: кнопка [X] или «Отмена»)
function ui.input(title, label, default, width)
  local fw = math.min(width or 40, ui.W - 10)
  local w = fw + 4
  local h = 7
  local x, y = place(w, h)
  local buf = tostring(default or "")
  local pos, off = ulen(buf), 0
  ui.shadow(x, y, w, h)
  ui.window(x, y, w, h, title, false)
  ui.set(x + 2, y + 1, usub(tostring(label or ""), 1, w - 4), ui.FG, ui.INK)
  local okx, cx, by = x + 2, x + 10, y + 5
  ui.button(okx, by, "OK", false)
  ui.button(cx, by, "Отмена", false)
  local function draw()
    if pos - off > fw - 1 then off = pos - fw + 1 end
    if pos < off then off = pos end
    local vis = usub(buf, off + 1, off + fw)
    ui.set(x + 2, y + 3, ui.pad(vis, fw), ui.INK, ui.FG)
    local ch = usub(buf, pos + 1, pos + 1)
    if ch == "" then ch = " " end
    ui.set(x + 2 + pos - off, y + 3, ch, ui.FG, ui.INK)
  end
  local function insert(s)
    buf = usub(buf, 1, pos) .. s .. usub(buf, pos + 1)
    pos = pos + ulen(s)
  end
  draw()
  while true do
    local ev = ui.pull()
    if ev then
      if ev.t == "key" then
        local code = ev.code
        if ui.isEnter(ev) then return buf
        elseif code == 1 then return nil
        elseif code == 14 then
          if pos > 0 then buf = usub(buf, 1, pos - 1) .. usub(buf, pos + 1) pos = pos - 1 end
        elseif code == 211 then
          if pos < ulen(buf) then buf = usub(buf, 1, pos) .. usub(buf, pos + 2) end
        elseif code == 203 then if pos > 0 then pos = pos - 1 end
        elseif code == 205 then if pos < ulen(buf) then pos = pos + 1 end
        elseif code == 199 then pos = 0
        elseif code == 207 then pos = ulen(buf)
        elseif ev.ch and ev.ch >= 32 and ev.ch ~= 127 then insert(unicode.char(ev.ch))
        end
        draw()
      elseif ev.t == "paste" then
        insert((tostring(ev.text or "")):match("^[^\r\n]*"))
        draw()
      elseif ev.t == "touch" then
        if inBox(ev, okx, by, 6, 1) then return buf
        elseif inBox(ev, cx, by, 10, 1) then return nil end
      end
    end
  end
end

-- выбор из списка кнопок; опционально флажок "для всех"
-- возвращает номер и состояние флажка, либо nil (кнопка [X])
function ui.choice(title, text, options, allLabel)
  local lines, w = textSize(title, text or "", 26)
  for _, o in ipairs(options) do w = math.max(w, ulen(o) + 10) end
  if allLabel then w = math.max(w, ulen(allLabel) + 10) end
  if w > ui.W - 2 then w = ui.W - 2 end
  local n = #lines
  local optStart = (n > 0) and (n + 3) or 2
  local nextRow = optStart + #options
  local boxRow
  if allLabel then boxRow = nextRow + 1 nextRow = nextRow + 2 end
  local h = nextRow + 2
  local x, y = place(w, h)
  local sel, all = 1, false
  local total = #options + (allLabel and 1 or 0)
  ui.shadow(x, y, w, h)
  local function draw()
    ui.window(x, y, w, h, title, false)
    for i, l in ipairs(lines) do
      ui.set(x + 2, y + 1 + i, usub(l, 1, w - 4), ui.FG, ui.INK)
    end
    for i, o in ipairs(options) do
      local s = ui.center(o, w - 6)
      if i == sel then ui.set(x + 3, y + optStart + i - 1, s, ui.INK, ui.FG)
      else ui.set(x + 3, y + optStart + i - 1, s, ui.FG, ui.INK) end
    end
    if allLabel then
      local s = (all and "[x] " or "[ ] ") .. allLabel
      if sel == total then ui.set(x + 3, y + boxRow, ui.pad(s, w - 6), ui.INK, ui.FG)
      else ui.set(x + 3, y + boxRow, ui.pad(s, w - 6), ui.FG, ui.INK) end
    end
  end
  draw()
  while true do
    local ev = ui.pull()
    if ev then
      if ev.t == "key" then
        if ev.code == 200 then sel = (sel - 2) % total + 1 draw()
        elseif ev.code == 208 or ev.code == 15 then sel = sel % total + 1 draw()
        elseif ev.code == 1 then return nil
        elseif ui.isEnter(ev) or ev.ch == 32 then
          if allLabel and sel == total then all = not all draw()
          elseif ui.isEnter(ev) then return sel, all end
        end
      elseif ev.t == "touch" then
        for i = 1, #options do
          if inBox(ev, x + 3, y + optStart + i - 1, w - 6, 1) then return i, all end
        end
        if allLabel and inBox(ev, x + 3, y + boxRow, w - 6, 1) then
          sel = total all = not all draw()
        end
      end
    end
  end
end

-- выпадающее меню (как в RedOS). Возвращает номер пункта
-- либо nil, причина ("esc"/"left"/"right"/"click"), событие
function ui.dropdown(x, y, items, sel)
  local n = #items
  local w = 8
  for _, it in ipairs(items) do
    if it ~= "-" then w = math.max(w, ulen(it) + 4) end
  end
  local h = n + 2
  if x + w - 1 > ui.W then x = ui.W - w + 1 end
  if x < 1 then x = 1 end
  sel = sel or 1
  local function isSep(i) return items[i] == "-" end
  local guard = 0
  while isSep(sel) and guard < n do sel = sel % n + 1 guard = guard + 1 end
  ui.shadow(x, y, w, h)
  local function draw()
    ui.window(x, y, w, h, nil, false)
    for i, it in ipairs(items) do
      local row = y + i
      if it == "-" then
        ui.set(x, row, "├" .. string.rep("╌", w - 2) .. "┤", ui.ACC, ui.INK)
      else
        local s = " " .. ui.pad(it, w - 4) .. " "
        if i == sel then ui.set(x + 1, row, s, ui.INK, ui.FG)
        else ui.set(x + 1, row, s, ui.FG, ui.INK) end
      end
    end
  end
  draw()
  while true do
    local ev = ui.pull()
    if ev then
      if ev.t == "key" then
        local c = ev.code
        if c == 200 then
          repeat sel = (sel - 2) % n + 1 until not isSep(sel)
          draw()
        elseif c == 208 then
          repeat sel = sel % n + 1 until not isSep(sel)
          draw()
        elseif ui.isEnter(ev) then return sel
        elseif c == 1 then return nil, "esc"
        elseif c == 203 then return nil, "left"
        elseif c == 205 then return nil, "right" end
      elseif ev.t == "touch" then
        if ev.x > x and ev.x < x + w - 1 and ev.y > y and ev.y < y + h - 1 then
          local i = ev.y - y
          if not isSep(i) then return i end
        else
          return nil, "click", ev
        end
      end
    end
  end
end

function ui.progress(title, text, frac)
  frac = math.max(0, math.min(1, frac or 0))
  local w = math.min(56, ui.W - 4)
  local h = 6
  local x, y = place(w, h)
  ui.window(x, y, w, h, title, false, false)
  ui.set(x + 2, y + 2, ui.pad(text or "", w - 4), ui.FG, ui.INK)
  local bw = w - 10
  local n = floor(frac * bw)
  if n > 0 then ui.set(x + 2, y + 3, string.rep("█", n), ui.ACC, ui.INK) end
  if bw - n > 0 then ui.set(x + 2 + n, y + 3, string.rep("░", bw - n), ui.DIM, ui.INK) end
  ui.set(x + 3 + bw, y + 3, string.format("%3d%%", floor(frac * 100)), ui.FG, ui.INK)
end

-- ждать любую клавишу (или касание)
function ui.waitAny()
  while true do
    local ev = ui.pull()
    if ev and (ev.t == "key" or ev.t == "touch") then return ev end
  end
end

-- диалоги временные: после закрытия возвращаем кнопку [X] окна под ними
for _, name in ipairs({ "message", "confirm", "input", "choice" }) do
  local f = ui[name]
  ui[name] = function(...)
    local prev = ui.closeZone
    local r = table.pack(f(...))
    ui.closeZone = prev
    return table.unpack(r, 1, r.n)
  end
end

return ui
