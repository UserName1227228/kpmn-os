-- ============================================================
--  /kpmn/lib/term.lua  -  текстовый терминал (для оболочки
--  и запускаемых программ): вывод, прокрутка, ввод строки с
--  историей, курсором и вставкой.
-- ============================================================
local computer, unicode = computer, unicode
local ui = require("ui")
local usub, ulen = unicode.sub, unicode.len
local floor = math.floor

local term = {}
local gpu = ui.gpu
local W, H = ui.W, ui.H
local cx, cy, scrolled = 1, 1, 0
term.history = {}

local function fg(c) ui.sf(c) end
local function bg(c) ui.sb(c) end

-- программы (в т.ч. из OpenOS) могут менять разрешение: подстраиваемся
local function sync()
  local w, h = gpu.getResolution()
  if w ~= W or h ~= H then
    W, H = w, h
    if cx > W then cx = W end
    if cy > H then cy = H end
  end
end
term.sync = sync

function term.size() sync() return W, H end
function term.pos() return cx, cy end
function term.setPos(x, y) cx, cy = x, y end

function term.clear()
  sync()
  bg(ui.BG) fg(ui.FG)
  gpu.fill(1, 1, W, H, " ")
  cx, cy = 1, 1
end

local function scroll()
  gpu.copy(1, 2, W, H - 1, 0, -1)
  bg(ui.BG) fg(ui.FG)
  gpu.fill(1, H, W, 1, " ")
  scrolled = scrolled + 1
end

function term.newline()
  cx = 1
  if cy >= H then scroll() else cy = cy + 1 end
end
local newline = term.newline

function term.put(s)
  if term.sink then term.sink(tostring(s)) return end -- вывод перехвачен (конвейер, >)
  sync()
  s = tostring(s):gsub("\r", ""):gsub("\t", "    ")
  local first = true
  for line in (s .. "\n"):gmatch("(.-)\n") do
    if not first then newline() end
    first = false
    while true do
      if cx > W then newline() end
      local room = W - cx + 1
      local seg = usub(line, 1, room)
      if seg ~= "" then
        gpu.set(cx, cy, seg)
        cx = cx + ulen(seg)
      end
      line = usub(line, room + 1)
      if line == "" then break end
      newline()
    end
  end
end
local put = term.put

function term.println(s)
  put((s == nil and "" or tostring(s)) .. "\n")
end
local println = term.println

-- текст акцентным (зелёным) цветом
function term.acc(s)
  fg(ui.ACC) put(s) fg(ui.FG)
end

function term.waitkey()
  while true do
    local e, _, ch, code = computer.pullSignal()
    if e == "key_down" then return ch, code end
  end
end

function term.confirm(q)
  put(q .. " (Д/Н)? ")
  local ch = term.waitkey()
  local c = (ch and ch >= 32) and unicode.lower(unicode.char(ch)) or ""
  local yes = (c == "y" or c == "д")
  println(yes and "Д" or "Н")
  return yes
end

function term.paged(lines)
  if term.sink then
    for _, l in ipairs(lines) do println(l) end
    return
  end
  local n = 0
  for _, l in ipairs(lines) do
    println(l)
    n = n + math.max(1, math.ceil(ulen(l) / W))
    if n >= H - 2 then
      fg(ui.ACC) put("-- ЛЮБАЯ КЛАВИША (Q - ПРЕРВАТЬ) --") fg(ui.FG)
      local k = term.waitkey()
      cx = 1
      bg(ui.BG)
      gpu.fill(1, cy, W, 1, " ")
      if k == 113 or k == 81 then return end
      n = 0
    end
  end
end

-- ввод строки: история, стрелки, Home/End, вставка, мигающий курсор
-- opts: history (таблица), pw (символ вместо вводимых), hint(строка, позиция) -> список
function term.readline(prompt, opts)
  opts = opts or {}
  sync()
  local history = opts.history or term.history
  local pw = opts.pw
  fg(ui.ACC) put(prompt or "") fg(ui.FG)
  local sx, sy = cx, cy
  local buf, pos, hist, lastlen = "", 0, #history + 1, 0
  local tabList, tabIdx = nil, 0

  local function draw()
    local before = scrolled
    cx, cy = sx, sy
    local pad = math.max(0, lastlen - ulen(buf)) + 1
    local shown = pw and string.rep(pw, ulen(buf)) or buf
    put(shown .. string.rep(" ", pad))
    sy = sy - (scrolled - before)
    lastlen = ulen(buf)
  end
  local function curpos()
    local off = (sx - 1) + pos
    return off % W + 1, sy + floor(off / W)
  end
  local function cur(on)
    local x, y = curpos()
    if y > H then return end
    local ch = gpu.get(x, y)
    if on then bg(ui.FG) fg(ui.BG) end
    gpu.set(x, y, ch or " ")
    bg(ui.BG) fg(ui.FG)
  end
  local function insert(s)
    buf = usub(buf, 1, pos) .. s .. usub(buf, pos + 1)
    pos = pos + ulen(s)
  end

  draw() cur(true)
  local blink = true
  while true do
    local e, _, a, b = computer.pullSignal(0.5)
    if e == nil then
      blink = not blink
      cur(blink)
    elseif e == "key_down" or e == "clipboard" then
      if e == "key_down" then
        local ch, code = a, b
        if ch ~= 9 then tabList = nil end
        if code == 28 or code == 156 then
          draw()
          local off = (sx - 1) + ulen(buf)
          cx, cy = off % W + 1, sy + floor(off / W)
          if cy > H then cy = H end
          newline()
          if buf ~= "" and not pw and buf ~= history[#history] then history[#history + 1] = buf end
          return buf
        elseif code == 14 then
          if pos > 0 then buf = usub(buf, 1, pos - 1) .. usub(buf, pos + 1) pos = pos - 1 end
        elseif code == 211 then
          if pos < ulen(buf) then buf = usub(buf, 1, pos) .. usub(buf, pos + 2) end
        elseif code == 203 then
          if pos > 0 then pos = pos - 1 end
        elseif code == 205 then
          if pos < ulen(buf) then pos = pos + 1 end
        elseif code == 199 then pos = 0
        elseif code == 207 then pos = ulen(buf)
        elseif code == 200 then
          if hist > 1 then hist = hist - 1 buf = history[hist] pos = ulen(buf) end
        elseif code == 208 then
          if hist < #history then hist = hist + 1 buf = history[hist] pos = ulen(buf)
          elseif hist == #history then hist = #history + 1 buf = "" pos = 0 end
        elseif ch == 9 and opts.hint then
          -- Tab: подставляет первый вариант, повторный Tab листает остальные
          if not tabList then
            local ok, list = pcall(opts.hint, buf, pos + 1)
            if ok and type(list) == "table" and #list > 0 then tabList, tabIdx = list, 0 end
          end
          if tabList then
            tabIdx = tabIdx % #tabList + 1
            buf = tostring(tabList[tabIdx])
            pos = ulen(buf)
          end
        elseif ch == 3 then
          buf, pos = "", 0
        elseif ch and ch >= 32 and ch ~= 127 then
          insert(unicode.char(ch))
        end
      else
        insert((tostring(a or "")):match("^[^\r\n]*"))
      end
      draw() cur(true) blink = true
    end
  end
end

return term
