-- ============================================================
--  /kpmn/apps/editor.lua  -  текстовый редактор
--  Ctrl+S - сохранить, Ctrl+Q - выход, мышь и колесо работают.
--  Для .lua файлов подсвечиваются ключевые слова и комментарии.
-- ============================================================
local unicode = unicode
local ui = require("ui")
local sys = require("sys")
local vfs = sys.vfs
local usub, ulen = unicode.sub, unicode.len

local editor = {}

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
  if vfs.exists(path) then
    if vfs.isDir(path) then ui.message("Редактор", "Нельзя открыть папку.") return false end
    local d, e = vfs.read(path)
    if not d then ui.message("Ошибка", tostring(e)) return false end
    d = d:gsub("\r", ""):gsub("\t", "  ")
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

  local function draw()
    if y < top then top = y elseif y >= top + EH then top = y - EH + 1 end
    if x - 1 < left then left = x - 1 elseif x - left > TW then left = x - TW end

    ui.fill(1, 1, W, 1, " ", ui.INK, ui.ACC)
    local head = " KPMN-OS ПРАВКА  " .. path .. (dirty and " *" or "") .. (readonly and "  [ТОЛЬКО ЧТЕНИЕ]" or "")
    ui.set(1, 1, ui.pad(head, W), ui.INK, ui.ACC)

    for r = 1, EH do
      local idx = top + r - 1
      local ln = lines[idx]
      ui.set(1, r + 1, ui.pad(ln and tostring(idx) or "", GW - 1) .. "│", ui.DIM, ui.BG)
      local s = ln and usub(ln, left + 1, left + TW) or ""
      if highlight and ln and s ~= "" then
        local cls = colorize(ln)
        local cx0 = GW + 1
        local run, runc = "", nil
        local pos = cx0
        local count = ulen(s)
        for k = 1, count do
          local c = cls[left + k] or "n"
          local ch = usub(s, k, k)
          if c ~= runc and run ~= "" then
            ui.set(pos - ulen(run), r + 1, run, (runc == "k" and ui.ACC) or (runc == "c" and ui.DIM) or (runc == "s" and ui.ACC) or ui.FG, ui.BG)
            run = ""
          end
          runc = c
          run = run .. ch
          pos = pos + 1
        end
        if run ~= "" then
          ui.set(pos - ulen(run), r + 1, run, (runc == "k" and ui.ACC) or (runc == "c" and ui.DIM) or (runc == "s" and ui.ACC) or ui.FG, ui.BG)
        end
        ui.set(GW + 1 + count, r + 1, string.rep(" ", TW - count), ui.FG, ui.BG)
      else
        ui.set(GW + 1, r + 1, ui.pad(s, TW), ui.FG, ui.BG)
      end
    end

    local foot = (msg ~= "") and msg
      or (readonly and " Ctrl+Q выход   стр " .. y .. "/" .. #lines
        or (" Ctrl+S сохранить  Ctrl+Q выход   стр " .. y .. "/" .. #lines .. "  кол " .. x))
    ui.set(1, H, ui.pad(foot, W), ui.FG, ui.INK)

    local c = usub(lines[y], x, x)
    if c == "" then c = " " end
    ui.set(GW + x - left, y - top + 2, c, ui.BG, ui.FG)
    ui.col(ui.FG, ui.BG)
  end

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
  local function clampx() x = math.min(x, ulen(lines[y]) + 1) end

  ui.clear()
  while true do
    draw() msg = ""
    local ev = ui.pull()
    if ev and ev.t == "key" then
      local ch, code = ev.ch, ev.code
      if ch ~= 17 then quitwarn = false end
      local ln = lines[y]
      local len = ulen(ln)
      if ch == 17 then
        if dirty and not quitwarn then
          msg = " Есть несохранённые изменения! Ещё раз Ctrl+Q - выйти без сохранения"
          quitwarn = true
        else break end
      elseif ch == 19 and not readonly then
        local ok, err = vfs.write(path, table.concat(lines, "\n") .. "\n")
        if ok then dirty = false saved = true msg = " СОХРАНЕНО: " .. #lines .. " строк"
        else msg = " ОШИБКА: " .. tostring(err) end
      elseif code == 200 then if y > 1 then y = y - 1 clampx() end
      elseif code == 208 then if y < #lines then y = y + 1 clampx() end
      elseif code == 203 then
        if x > 1 then x = x - 1 elseif y > 1 then y = y - 1 x = ulen(lines[y]) + 1 end
      elseif code == 205 then
        if x <= len then x = x + 1 elseif y < #lines then y = y + 1 x = 1 end
      elseif code == 199 then x = 1
      elseif code == 207 then x = len + 1
      elseif code == 201 then y = math.max(1, y - EH) clampx()
      elseif code == 209 then y = math.min(#lines, y + EH) clampx()
      elseif readonly then
        -- только чтение: остальные клавиши игнорируем
      elseif code == 28 or code == 156 then
        local ind = ln:match("^ *")
        insnl()
        lines[y] = ind .. lines[y]
        x = #ind + 1
        dirty = true
      elseif code == 14 then
        if x > 1 then
          lines[y] = usub(ln, 1, x - 2) .. usub(ln, x)
          x = x - 1 dirty = true
        elseif y > 1 then
          local prev = lines[y - 1]
          x = ulen(prev) + 1
          lines[y - 1] = prev .. ln
          table.remove(lines, y)
          y = y - 1 dirty = true
        end
      elseif code == 211 then
        if x <= len then
          lines[y] = usub(ln, 1, x - 1) .. usub(ln, x + 1) dirty = true
        elseif y < #lines then
          lines[y] = ln .. lines[y + 1]
          table.remove(lines, y + 1) dirty = true
        end
      elseif code == 15 then
        instext("  ") dirty = true
      elseif ch and ch >= 32 and ch ~= 127 then
        instext(unicode.char(ch)) dirty = true
      end
    elseif ev and ev.t == "paste" and not readonly then
      local txt = tostring(ev.text or ""):gsub("\r", ""):gsub("\t", "  ")
      local first = true
      for part in (txt .. "\n"):gmatch("(.-)\n") do
        if not first then insnl() end
        first = false
        instext(part)
      end
      dirty = true
    elseif ev and ev.t == "touch" then
      if ev.y >= 2 and ev.y <= H - 1 and ev.x > GW then
        local ny = top + ev.y - 2
        if lines[ny] then
          y = ny
          x = math.min(left + ev.x - GW, ulen(lines[y]) + 1)
        end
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
