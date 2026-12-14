-- ============================================================
--  /kpmn/apps/pkgman.lua  -  окно менеджера пакетов
-- ============================================================
local unicode = unicode
local ui = require("ui")
local sys = require("sys")
local pkg = require("pkg")
local usub, ulen = unicode.sub, unicode.len

local pkgman = {}

local function mark(p, db)
  local e = db[p.name]
  if not e then return "[ ]" end
  if sys.cmpVersion(p.version, e.version) > 0 then return "[+]" end
  return "[*]"
end

local function doInstall(p)
  local ok, err = pkg.install(p, function(frac, label)
    ui.progress("Пакет " .. p.name .. " " .. p.version, label, frac)
  end)
  if ok then ui.message("Готово", "Пакет «" .. p.name .. "» установлен. Запуск: команда " .. p.name .. " в терминале или кнопка R здесь.")
  else ui.message("Ошибка установки", tostring(err)) end
end

function pkgman.open()
  if not sys.net.available() then
    ui.message("Пакеты", "Нет интернет-карты. Установите её в компьютер и включите HTTP в конфиге OpenComputers.")
    return false
  end
  ui.progress("Пакеты", "Загрузка списка пакетов...", 0.4)
  local list, warns = pkg.fetchIndex()
  if not list then ui.message("Пакеты", tostring(warns)) return false end
  local db = pkg.installed()
  local w = math.min(72, ui.W - 2)
  local vis = math.max(3, math.min(#list, ui.H - 11))
  local h = vis + 7
  local x, y = ui.place(w, h)
  local sel, top = 1, 1
  local function draw()
    ui.window(x, y, w, h, "Менеджер пакетов", false)
    if sel < top then top = sel elseif sel > top + vis - 1 then top = sel - vis + 1 end
    for r = 1, vis do
      local p = list[top + r - 1]
      local row = y + 1 + r
      if p then
        local line = ui.pad(mark(p, db) .. " " .. p.name, 22) .. ui.pad(p.version, 8) .. (p.title or "")
        line = usub(ui.pad(line, w - 4), 1, w - 4)
        if top + r - 1 == sel then ui.set(x + 2, row, line, ui.INK, ui.FG) else ui.set(x + 2, row, line, ui.FG, ui.INK) end
      else
        ui.set(x + 2, row, string.rep(" ", w - 4), ui.FG, ui.INK)
      end
    end
    local p = list[sel]
    ui.set(x + 2, y + vis + 2, usub(ui.pad(p.desc or "", w - 4), 1, w - 4), ui.DIM, ui.INK)
    local e = db[p.name]
    local st = not e and "не установлен" or (pkg.needsUpdate(p, db) and ("установлена " .. e.version .. ", есть новее") or "установлен")
    ui.set(x + 2, y + vis + 3, usub(ui.pad(st .. (#warns > 0 and ("   замечаний в списке: " .. #warns) or ""), w - 4), 1, w - 4), ui.ACC, ui.INK)
    ui.set(x + 2, y + vis + 5, usub(ui.pad("Enter уст./обнов.  R запуск  Del удалить  U обновить все  [X] выход", w - 4), 1, w - 4), ui.DIM, ui.INK)
  end
  ui.clear()
  ui.shadow(x, y, w, h)
  draw()
  while true do
    local ev = ui.pull()
    if ev and ev.t == "key" then
      local p = list[sel]
      local ch = ev.ch and ev.ch >= 32 and unicode.lower(unicode.char(ev.ch)) or ""
      if ev.code == 200 then sel = (sel - 2) % #list + 1
      elseif ev.code == 208 then sel = sel % #list + 1
      elseif ev.code == 201 then sel = math.max(1, sel - vis)
      elseif ev.code == 209 then sel = math.min(#list, sel + vis)
      elseif ev.code == 1 then return true
      elseif ui.isEnter(ev) then
        if not db[p.name] or pkg.needsUpdate(p, db) then doInstall(p) db = pkg.installed()
        else ui.message("Пакет", "«" .. p.name .. "» уже установлен (версия " .. db[p.name].version .. "). Запуск: R.") end
        ui.clear() ui.shadow(x, y, w, h)
      elseif ev.code == 211 then
        if db[p.name] and ui.confirm("Удаление", "Удалить пакет «" .. p.name .. "» и его файлы?", false) then
          local ok, err = pkg.remove(p.name)
          if not ok then ui.message("Ошибка", tostring(err)) end
          db = pkg.installed()
        end
      elseif ch == "r" or ch == "к" then
        local path = pkg.find(p.name)
        if path then
          require("apps.shell").runProgram(path)
          ui.clear() ui.shadow(x, y, w, h)
        else ui.message("Запуск", "Пакет не установлен.") end
      elseif ch == "u" or ch == "г" then
        local n, fail = 0, nil
        for _, q in ipairs(list) do
          if pkg.needsUpdate(q, db) then
            local ok, err = pkg.install(q, function(f, l) ui.progress("Обновление " .. q.name, l, f) end)
            if ok then n = n + 1 else fail = q.name .. ": " .. tostring(err) break end
          end
        end
        db = pkg.installed()
        ui.message("Обновление", fail and ("Остановлено. " .. fail) or (n == 0 and "Все установленные пакеты актуальны." or ("Обновлено пакетов: " .. n)))
        ui.clear() ui.shadow(x, y, w, h)
      end
      draw()
    end
  end
end

return pkgman
