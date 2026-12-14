-- ============================================================
--  /kpmn/apps/editor.lua  -  текстовый редактор
--  Ctrl+S сохранить, Ctrl+Q выход, Ctrl+F поиск (F3 / Ctrl+G - дальше),
--  Ctrl+Z отмена, Ctrl+L к строке, Ctrl+A всё, Ctrl+C/X/V буфер,
--  Shift+стрелки или мышь - выделение. Табы и переводы строк файла
--  сохраняются как есть. Для .lua подсвечивается синтаксис.
-- ============================================================
local unicode = unicode
local ui = require("ui")
local sys = require("sys")
local vfs = sys.vfs
local usub, ulen, ulower = unicode.sub, unicode.len, unicode.lower

local editor = { clipboard = "", lastFind = "" }

local KEYWORDS = {}
for w in ([[and break do else elseif end false for function goto if in local nil
not or repeat return then true until while]]):gmatch("%a+") do KEYWORDS[w] = true end

-- цвета символов строки: "n" обычный, "k" ключевое слово, "c" комментарий, "s" строка
local function colorize(line)
  local out = {}
  local chars = {}
  local len = ulen(line)
  for i = 1, len do chars[i] = usub(line, i, i) end
  local k = 1
  while k <= len do
    local c = chars[k]
    if c == "-" and chars[k + 1] == "-" then
      for j = k, len do out[j] = "c" end
      break
    elseif c == '"' or c == "'" then
      local j = k + 1
      while j <= len and chars[j] ~= c do
        if chars[j] == "\\" then j = j + 1 end
        j = j + 1
      end
      if j > len then j = len end
      for m = k, j do out[m] = "s" end
      k = j + 1
    elseif c:match("^[%a_]$") then
      local j = k
      local word = ""
      while j <= len and chars[j]:match("^[%w_]$") do word = word .. chars[j] j = j + 1 end
      local cl = KEYWORDS[word] and "k" or "n"
      for m = k, j - 1 do out[m] = cl end
      k = j
    else
      out[k] = "n"
      k = k + 1
    end
  end
  return out
end

-- открыть файл. opts.readonly - только просмотр
function editor.open(path, opts)
  opts = opts or {}
  local readonly = opts.readonly
  local W, H = ui.W, ui.H
  local lines = { "" }
  local crlf, endsNL, hasTabs = false, true, false
  if vfs.exists(path) then
    if vfs.isDir(path) then ui.message("Редактор", "Нельзя открыть папку.") return false end
    local d, e = vfs.read(path)
    if not d then ui.message("Ошибка", tostring(e)) return false end
    crlf = d:find("\r\n", 1, true) ~= nil
    hasTabs = d:find("\t", 1, true) ~= nil
    endsNL = (d == "") or d:sub(-1) == "\n"
    d = d:gsub("\r", "")
    lines = {}
    for l in (d .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = l end
    if #lines > 1 and lines[#lines] == "" then lines[#lines] = nil end
  end
  local highlight = path:match("%.lua$") ~= nil

  local x, y, top, left = 1, 1, 1, 0
  local dirty, msg, quitwarn = false, "", false
  local EH = H - 2
  local GW = 5 -- ширина поля номеров строк
  local TW = W - GW
  local saved = false
  local anc = nil           -- якорь выделения {x, y}
  local shift = false
  local hist, lastKind, lastY = {}, nil, nil
  local dragFrom = nil
  local exitX = W - 9          -- кнопки в заголовке (Esc в Minecraft закрывает экран)
  local saveX = W - 18

  local function tryQuit()
    if dirty and not quitwarn then
      msg = " Есть несохранённые изменения! Нажмите [Выход] или Ctrl+Q ещё раз - выйти без сохранения"
      quitwarn = true
      return false
    end
    return true
  end

  -- ---------- выделение ----------
  local function selection()
    if not anc or (anc.x == x and anc.y == y) then return nil end
    if anc.y < y or (anc.y == y and anc.x < x) then return anc.y, anc.x, y, x end
    return y, x, anc.y, anc.x
  end

  local function getText(y1, x1, y2, x2)
    if y1 == y2 then return usub(lines[y1], x1, x2 - 1) end
    local t = { usub(lines[y1], x1) }
    for i = y1 + 1, y2 - 1 do t[#t + 1] = lines[i] end
    t[#t + 1] = usub(lines[y2], 1, x2 - 1)
    return table.concat(t, "\n")
  end

  local function deleteRange(y1, x1, y2, x2)
    lines[y1] = usub(lines[y1], 1, x1 - 1) .. usub(lines[y2], x2)
    for _ = y1 + 1, y2 do table.remove(lines, y1 + 1) end
    y, x, anc = y1, x1, nil
  end

  -- ---------- отмена ----------
  local function push()
    local snap = {}
    for i = 1, #lines do snap[i] = lines[i] end
    hist[#hist + 1] = { lines = snap, x = x, y = y }
    if #hist > 40 then table.remove(hist, 1) end
  end
  local function edit(kind)
    if not (kind == "type" and lastKind == "type" and lastY == y) then push() end
    lastKind, lastY = kind, y
    dirty = true
  end
  local function undo()
    local h = table.remove(hist)
    if not h then msg = " Отменять нечего" return end
    lines, x, y, anc = h.lines, h.x, h.y, nil
    lastKind = nil
    dirty = true
    msg = " Отменено (осталось шагов: " .. #hist .. ")"
  end

  -- ---------- правка ----------
  local function insnl()
    local ln = lines[y]
    lines[y] = usub(ln, 1, x - 1)
    table.insert(lines, y + 1, usub(ln, x))
    y = y + 1 x = 1
  end
  local function instext(s)
    local ln = lines[y]
    lines[y] = usub(ln, 1, x - 1) .. s .. usub(ln, x)
    x = x + ulen(s)
  end
  local function insertText(txt)
    txt = txt:gsub("\r", "")
    local first = true
    for part in (txt .. "\n"):gmatch("(.-)\n") do
      if not first then insnl() end
      first = false
      instext(part)
    end
  end
  local function clampx() x = math.min(x, ulen(lines[y]) + 1) end
  local function dropSel()
    local y1, x1, y2, x2 = selection()
    if not y1 then anc = nil return false end
    edit("sel")
    deleteRange(y1, x1, y2, x2)
    return true
  end

  -- ---------- поиск ----------
  local function findNext()
    local q = editor.lastFind
    if q == "" then msg = " Сначала Ctrl+F" return end
    local lq = ulower(q)
    for pass = 0, #lines do
      local idx = ((y - 1 + pass) % #lines) + 1
      local line = ulower(lines[idx])
      local from = (pass == 0) and x or 1
      local b = #usub(line, 1, from - 1) + 1
      local s = line:find(lq, b, true)
      if s then
        local cx = ulen(line:sub(1, s - 1)) + 1
        y, anc = idx, { x = cx, y = idx }
        x = cx + ulen(q)
        msg = " Найдено: " .. q .. "   (F3 - дальше)"
        return
      end
    end
    msg = " Не найдено: " .. q
  end

  -- ---------- отрисовка ----------
  local function draw()
    if y < top then top = y elseif y >= top + EH then top = y - EH + 1 end
    if x - 1 < left then left = x - 1 elseif x - left > TW then left = x - TW end

    ui.fill(1, 1, W, 1, " ", ui.INK, ui.ACC)
    local head = " KPMN-OS ПРАВКА  " .. path .. (dirty and " *" or "") .. (readonly and "  [ТОЛЬКО ЧТЕНИЕ]" or "")
    ui.set(1, 1, ui.pad(head, saveX - 2), ui.INK, ui.ACC)
    if not readonly then ui.set(saveX, 1, "[ Сохр ]", ui.ACC, ui.INK) end
    ui.set(exitX, 1, "[ Выход ]", ui.ACC, ui.INK)

    local sy1, sx1, sy2, sx2 = selection()
    for r = 1, EH do
      local idx = top + r - 1
      local ln = lines[idx]
      ui.set(1, r + 1, ui.pad(ln and tostring(idx) or "", GW - 1) .. "│", ui.DIM, ui.BG)
      local s = ln and usub(ln, left + 1, left + TW) or ""
      if highlight and ln and s ~= "" then
        local cls = colorize(ln)
        local run, runc = "", nil
        local pos = GW + 1
        local count = ulen(s)
        local function flush()
          if run ~= "" then
            ui.set(pos - ulen(run), r + 1, run, (runc == "k" and ui.ACC) or (runc == "c" and ui.DIM) or (runc == "s" and ui.ACC) or ui.FG, ui.BG)
            run = ""
          end
        end
        for k = 1, count do
          local c = cls[left + k] or "n"
          local ch = usub(s, k, k)
          if ch == "\t" then ch = "»" end
          if c ~= runc then flush() end
          runc = c
          run = run .. ch
          pos = pos + 1
        end
        flush()
        ui.set(GW + 1 + count, r + 1, string.rep(" ", TW - count), ui.FG, ui.BG)
      else
        ui.set(GW + 1, r + 1, ui.pad((s:gsub("\t", "»")), TW), ui.FG, ui.BG)
      end
      -- подсветка выделения
      if sy1 and ln and idx >= sy1 and idx <= sy2 then
        local a = (idx == sy1) and sx1 or 1
        local b = (idx == sy2) and (sx2 - 1) or (ulen(ln) + 1)
        local from, to = math.max(a, left + 1), math.min(b, left + TW)
        if to >= from then
          local seg = usub(ln, from, to)
          seg = (seg:gsub("\t", "»")) .. string.rep(" ", (to - from + 1) - ulen(seg))
          ui.set(GW + from - left, r + 1, seg, ui.BG, ui.FG)
        end
      end
    end

    local pos = "стр " .. y .. "/" .. #lines .. "  кол " .. x
    local foot = (msg ~= "") and msg
      or (readonly and (" Ctrl+Q выход  Ctrl+F поиск   " .. pos)
        or (" ^S сохр  ^Q выход  ^F поиск  ^Z отмена  ^L строка   " .. pos))
    ui.set(1, H, ui.pad(foot, W), ui.FG, ui.INK)

    local c = usub(lines[y], x, x)
    if c == "" then c = " " elseif c == "\t" then c = "»" end
    ui.set(GW + x - left, y - top + 2, c, ui.BG, ui.FG)
    ui.col(ui.FG, ui.BG)
  end

  local function moving()
    if shift then if not anc then anc = { x = x, y = y } end else anc = nil end
  end

  local function save()
    local nl = crlf and "\r\n" or "\n"
    local out = table.concat(lines, nl) .. (endsNL and nl or "")
    local ok, err = vfs.write(path, out)
    if ok then dirty = false saved = true msg = " СОХРАНЕНО: " .. #lines .. " строк"
    else msg = " ОШИБКА: " .. tostring(err) end
  end

  ui.clear()
  while true do
    draw() msg = ""
    local ev = ui.pull()
    if ev and ev.t == "other" and ev.name == "key_up" and (ev.c == 42 or ev.c == 54) then
      shift = false
    elseif ev and ev.t == "key" then
      local ch, code = ev.ch, ev.code
      if code == 42 or code == 54 then
        shift = true
      elseif code == 29 or code == 157 or code == 56 or code == 184 then
        -- Ctrl / Alt сами по себе
      else
        if ch ~= 17 then quitwarn = false end
        local ln = lines[y]
        local len = ulen(ln)
        if ch == 17 then
          if tryQuit() then break end
        elseif ch == 19 and not readonly then save()
        elseif ch == 6 then
          local q = ui.input("Поиск", "Что искать:", editor.lastFind, 40)
          if q and q ~= "" then editor.lastFind = q findNext() end
        elseif ch == 7 or code == 61 then findNext()
        elseif ch == 12 then
          local v = ui.input("К строке", "Номер строки (1-" .. #lines .. "):", "", 12)
          local n = tonumber(v or "")
          if n then y = math.max(1, math.min(#lines, math.floor(n))) x = 1 anc = nil end
        elseif ch == 1 then
          anc = { x = 1, y = 1 }
          y = #lines x = ulen(lines[y]) + 1
        elseif ch == 3 then
          local y1, x1, y2, x2 = selection()
          if y1 then editor.clipboard = getText(y1, x1, y2, x2) msg = " Скопировано символов: " .. ulen(editor.clipboard) end
        elseif ch == 24 and not readonly then
          local y1, x1, y2, x2 = selection()
          if y1 then
            editor.clipboard = getText(y1, x1, y2, x2)
            edit("sel") deleteRange(y1, x1, y2, x2)
            msg = " Вырезано символов: " .. ulen(editor.clipboard)
          end
        elseif ch == 22 and not readonly then
          if editor.clipboard ~= "" then
            dropSel() edit("paste") insertText(editor.clipboard)
          end
        elseif ch == 26 and not readonly then undo()
        elseif code == 200 then moving() if y > 1 then y = y - 1 clampx() end
        elseif code == 208 then moving() if y < #lines then y = y + 1 clampx() end
        elseif code == 203 then
          moving()
          if x > 1 then x = x - 1 elseif y > 1 then y = y - 1 x = ulen(lines[y]) + 1 end
        elseif code == 205 then
          moving()
          if x <= len then x = x + 1 elseif y < #lines then y = y + 1 x = 1 end
        elseif code == 199 then moving() x = 1
        elseif code == 207 then moving() x = len + 1
        elseif code == 201 then moving() y = math.max(1, y - EH) clampx()
        elseif code == 209 then moving() y = math.min(#lines, y + EH) clampx()
        elseif readonly then
          -- только чтение: остальные клавиши игнорируем
        elseif code == 28 or code == 156 then
          dropSel()
          edit("enter")
          ln = lines[y]
          local ind = ln:match("^[ \t]*")
          insnl()
          lines[y] = ind .. lines[y]
          x = ulen(ind) + 1
        elseif code == 14 then
          if not dropSel() then
            ln = lines[y]
            if x > 1 then
              edit("back")
              lines[y] = usub(ln, 1, x - 2) .. usub(ln, x)
              x = x - 1
            elseif y > 1 then
              edit("back")
              local prev = lines[y - 1]
              x = ulen(prev) + 1
              lines[y - 1] = prev .. ln
              table.remove(lines, y)
              y = y - 1
            end
          end
        elseif code == 211 then
          if not dropSel() then
            if x <= len then
              edit("del")
              lines[y] = usub(ln, 1, x - 1) .. usub(ln, x + 1)
            elseif y < #lines then
              edit("del")
              lines[y] = ln .. lines[y + 1]
              table.remove(lines, y + 1)
            end
          end
        elseif code == 15 then
          dropSel() edit("tab")
          instext(hasTabs and "\t" or "  ")
        elseif ch and ch >= 32 and ch ~= 127 then
          dropSel()
          edit("type")
          instext(unicode.char(ch))
        end
      end
    elseif ev and ev.t == "paste" and not readonly then
      dropSel() edit("paste")
      insertText(tostring(ev.text or ""))
    elseif ev and ev.t == "touch" and ev.y == 1 then
      if ev.x >= exitX and ev.x < exitX + 9 then
        if tryQuit() then break end
      elseif not readonly and ev.x >= saveX and ev.x < saveX + 8 then
        save()
      end
    elseif ev and (ev.t == "touch" or ev.t == "drag") then
      if ev.y >= 2 and ev.y <= H - 1 and ev.x > GW then
        local ny = math.min(#lines, top + ev.y - 2)
        local nx = math.min(left + ev.x - GW, ulen(lines[ny]) + 1)
        if ev.t == "touch" then
          dragFrom = { x = nx, y = ny }
          anc = nil
        elseif dragFrom and not anc then
          anc = dragFrom
        end
        y, x = ny, nx
      end
    elseif ev and ev.t == "scroll" then
      local d = (ev.dir or 0) > 0 and -3 or 3
      y = math.max(1, math.min(#lines, y + d))
      clampx()
    end
  end
  ui.clear()
  return saved
end

return editor
