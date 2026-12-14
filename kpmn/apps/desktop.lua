-- ============================================================
--  /kpmn/apps/desktop.lua  -  главный экран KPMN-OS.
--  Интерфейс RedOS: верхние вкладки 1-4 с выпадающими меню,
--  список файлов, буфер обмена с диалогом конфликтов, окна с
--  двойной рамкой. Сверху - оформление КПМН, снизу - полоса
--  F-клавиш как в Norton Commander.
-- ============================================================
local component, computer, unicode = component, computer, unicode
local ui = require("ui")
local sys = require("sys")
local vfs = sys.vfs
local editor = require("apps.editor")
local shell = require("apps.shell")
local settings = require("apps.settings")
local installer = require("apps.installer")
local ulen, usub = unicode.len, unicode.sub
local floor = math.floor

local desktop = {}

local cfg
local W, H
local PER, sizeX, sizeW, typeX, typeW, nameW
local path = "/"
local entries = {}
local sel, top = 1, 1
local clip = nil     -- { items = { {path, name, dir} ... }, cut = bool }
local marked = {}    -- отмеченные имена в текущей папке
local quitAction = nil
local tabX = {}

local TABS = { "Редактор", "Буфер", "Настройки", "Система" }
local FKEYS = { "Справ", "Имя", "Просм", "Правка", "Копир", "Встав", "Папка", "Удал", "Меню", "Сист" }

-- размеры колонок зависят от разрешения экрана
local function layout()
  W, H = ui.W, ui.H
  PER = math.max(3, H - 6)
  sizeW = 12
  sizeX = W - sizeW
  typeW = 11
  typeX = (W >= 50) and (sizeX - typeW - 1) or nil
  nameW = (typeX and (typeX - 3) or (sizeX - 3))
end

-- ------------------------------------------------------------
--  Вспомогательное
-- ------------------------------------------------------------
local function sure(title, text)
  if cfg.sure then return true end
  return ui.confirm(title, text, false)
end

local function fullPath(e) return vfs.join(path, e.name) end

local function lowerSort(list)
  local keys = {}
  for _, n in ipairs(list) do keys[n] = unicode.lower(n) end
  table.sort(list, function(a, b) return keys[a] < keys[b] end)
end

local function typeOf(e)
  if e.up then return "" end
  if path == "/mnt" then return "Диск" end
  if path == "/" and e.dir then
    if e.name == "mnt" then return "Диски" end
    if e.name == "tmp" then return "Память" end
  end
  if e.dir then
    if e.name:sub(1, 1) == "." then return "Скрытая" end
    return "Папка"
  end
  local ext = e.name:match("%.([^.]+)$")
  if ext then ext = ext:lower() end
  if ext == "lua" then return "Программа" end
  if ext == "txt" or ext == "md" or ext == "cfg" then return "Текст" end
  if e.name:sub(1, 1) == "." then return "Скрытый" end
  return "Файл"
end

local function sizeOf(e)
  if e.up then return "<ВВЕРХ>" end
  if path == "/mnt" then
    local l = vfs.label(fullPath(e))
    return l and ui.clipLeft(l, sizeW) or "-"
  end
  if e.dir then
    if e.count == nil then
      local l = vfs.list(fullPath(e))
      e.count = l and #l or 0
    end
    return e.count == 0 and "пусто" or (e.count .. " эл.")
  end
  if e.size == nil then e.size = vfs.size(fullPath(e)) end
  return e.size == 0 and "пусто" or sys.fmtSize(e.size)
end

-- ------------------------------------------------------------
--  Список файлов
-- ------------------------------------------------------------
local function clampScroll()
  if #entries == 0 then sel, top = 1, 1 return end
  sel = math.max(1, math.min(sel, #entries))
  if sel < top then top = sel
  elseif sel > top + PER - 1 then top = sel - PER + 1 end
  if top < 1 then top = 1 end
end

local function load()
  entries = {}
  if path ~= "/" then entries[1] = { name = "..", dir = true, up = true } end
  local ds, fl = {}, {}
  for _, n in ipairs(vfs.list(path) or {}) do
    local isdir = n:sub(-1) == "/"
    local name = isdir and n:sub(1, -2) or n
    if cfg.hidden or name:sub(1, 1) ~= "." then
      if isdir then ds[#ds + 1] = name else fl[#fl + 1] = name end
    end
  end
  lowerSort(ds)
  lowerSort(fl)
  for _, n in ipairs(ds) do entries[#entries + 1] = { name = n, dir = true } end
  for _, n in ipairs(fl) do entries[#entries + 1] = { name = n, dir = false } end
  for n in pairs(marked) do
    local found = false
    for _, e in ipairs(entries) do
      if e.name == n and not e.up then found = true break end
    end
    if not found then marked[n] = nil end
  end
  clampScroll()
end

-- ------------------------------------------------------------
--  Отрисовка
-- ------------------------------------------------------------
local function drawTabs(active)
  ui.fill(1, 1, W, 1, " ", ui.INK, ui.ACC)
  local x = 1
  ui.fill(1, 2, W, 1, "═", ui.FG, ui.BG)
  for i, t in ipairs(TABS) do
    local label = " " .. i .. " " .. t .. " "
    local len = ulen(label)
    tabX[i] = { x1 = x, x2 = x + len - 1 }
    if i == active then ui.set(x, 1, label, ui.ACC, ui.INK)
    else ui.set(x, 1, label, ui.INK, ui.ACC) end
    x = x + len
    ui.set(x, 1, "│", ui.INK, ui.ACC)
    ui.set(x, 2, "╧", ui.FG, ui.BG)
    x = x + 1
  end
  local title = "KPMN-OS " .. sys.version() .. " "
  if x + ulen(title) <= W then ui.set(W - ulen(title) + 1, 1, title, ui.INK, ui.ACC) end
end

local function drawRow(i, y)
  local e = entries[i]
  local f, b = ui.FG, ui.BG
  if i == sel then f, b = ui.BG, ui.FG
  elseif e and e.dir then f = ui.ACC end
  ui.fill(1, y, W, 1, " ", f, b)
  if not e then return end
  if marked[e.name] then ui.set(1, y, "*", i == sel and f or ui.ACC, b) end
  local name = e.name
  if e.dir and not e.up then name = name .. "/" end
  ui.set(2, y, usub(name, 1, nameW), f, b)
  if typeX then ui.set(typeX, y, usub(typeOf(e), 1, typeW), f, b) end
  local sz = sizeOf(e)
  ui.set(sizeX + sizeW - ulen(sz), y, usub(sz, 1, sizeW), f, b)
end

local function drawHeader()
  ui.fill(1, 3, W, 1, " ", ui.FG, ui.BG)
  local pages = math.max(1, math.ceil(#entries / PER))
  local page = floor((math.max(1, sel) - 1) / PER) + 1
  local right = string.format("стр %d/%d  эл. %d ", page, pages, #entries)
  ui.set(W - ulen(right) + 1, 3, right, ui.FG, ui.BG)
  ui.set(2, 3, "A:" .. ui.clipLeft(path, W - ulen(right) - 6), ui.ACC, ui.BG)
end

local function drawList()
  for r = 1, PER do
    drawRow(top + r - 1, 3 + r)
  end
end

local function drawInfo()
  ui.fill(1, H - 2, W, 1, "═", ui.FG, ui.BG)
  ui.fill(1, H - 1, W, 1, " ", ui.FG, ui.BG)
  local e = entries[sel]
  local left = ""
  if e then
    if e.up then left = " На уровень вверх"
    else left = " " .. e.name .. "  -  " .. typeOf(e) .. "  -  " .. sizeOf(e) end
  else
    left = " (пусто)"
  end
  local mc = 0
  for _ in pairs(marked) do mc = mc + 1 end
  if mc > 0 then left = " Отмечено: " .. mc .. "  (Ins/пробел - отметить, Ctrl+A - все, Ctrl+X/C/V)" end
  local total, used = vfs.space(path)
  local right = string.format("ОЗУ %dК  Диск %dК своб. ", floor(computer.freeMemory() / 1024), floor((total - used) / 1024))
  ui.set(1, H - 1, usub(left, 1, W - ulen(right) - 1), ui.FG, ui.BG)
  ui.set(W - ulen(right) + 1, H - 1, right, ui.DIM, ui.BG)
end

local function drawFkeys()
  local slotW = floor(W / 10)
  ui.fill(1, H, W, 1, " ", ui.FG, ui.INK)
  for i, label in ipairs(FKEYS) do
    local x = (i - 1) * slotW + 1
    local num = tostring(i)
    ui.set(x, H, num, ui.FG, ui.INK)
    ui.set(x + #num, H, ui.pad(label, slotW - #num), ui.INK, ui.ACC)
  end
end

local function redrawMain()
  clampScroll()
  drawHeader()
  drawList()
  drawInfo()
end

local function redraw(activeTab)
  ui.clear()
  drawTabs(activeTab)
  redrawMain()
  drawFkeys()
end

-- ------------------------------------------------------------
--  Навигация
-- ------------------------------------------------------------
local function setPath(p, selectName)
  path = p
  marked = {}
  sel, top = 1, 1
  load()
  if selectName then
    for i, e in ipairs(entries) do
      if e.name == selectName then sel = i break end
    end
  end
  clampScroll()
  if cfg.remember then
    cfg.lastdir = path
    pcall(sys.saveConfig)
  end
end

local function goUp()
  if path == "/" then return end
  setPath(vfs.dirname(path), vfs.basename(path))
end

local function move(d)
  sel = sel + d
  clampScroll()
end

-- ------------------------------------------------------------
--  Операции над файлами
-- ------------------------------------------------------------
local function protected(p)
  return vfs.isSystemDir(p)
end

local function criticalPath(p)
  return p == "/kpmn" or p == "/init.lua" or p == "/kpmn/boot.lua"
end

local function reportReadOnly()
  ui.message("Только чтение", "Этот диск защищён от записи.")
end

local function canWriteHere()
  if path == "/mnt" then
    ui.message("Нельзя", "Это каталог дисков: выберите конкретный диск.")
    return false
  end
  if vfs.readOnly(path) then reportReadOnly() return false end
  return true
end

local function openEntry(e)
  if not e then return end
  if e.up then goUp() return end
  local p = fullPath(e)
  if e.dir then setPath(p) return end
  if e.name:match("%.lua$") then
    shell.runProgram(p)
  else
    if vfs.size(p) > 60000 then
      if not ui.confirm("Большой файл", "Файл занимает больше 60 КБ, на малом ОЗУ редактор может не справиться. Открыть?", false) then return end
    end
    editor.open(p)
  end
  load()
end

local function editEntry(e, readonly)
  if not e or e.dir then return end
  editor.open(fullPath(e), { readonly = readonly })
  load()
end

local function renameEntry(e)
  if not e or e.up then return end
  local p = fullPath(e)
  if protected(p) then ui.message("Нельзя", "Системный каталог нельзя переименовать.") return end
  if not canWriteHere() then return end
  local new = ui.input("Переименовать", "Новое имя для «" .. e.name .. "»:", e.name, 40)
  if not new then return end
  new = new:gsub("[/\\]", "")
  if new == "" or new == e.name then return end
  local dst = vfs.join(path, new)
  if vfs.exists(dst) then ui.message("Ошибка", "«" .. new .. "» уже существует.") return end
  if criticalPath(p) and not ui.confirm("Системный файл", "«" .. e.name .. "» нужен для загрузки системы. Всё равно переименовать?", false) then return end
  if not vfs.rename(p, dst) then ui.message("Ошибка", "Не удалось переименовать.") return end
  load()
  for i, en in ipairs(entries) do if en.name == new then sel = i break end end
end

-- выбранные элементы: все отмеченные, иначе текущий
local function selectedEntries()
  local out = {}
  if next(marked) then
    for _, e in ipairs(entries) do
      if marked[e.name] and not e.up then out[#out + 1] = e end
    end
  elseif entries[sel] and not entries[sel].up then
    out[1] = entries[sel]
  end
  return out
end

local function deleteMarked()
  local list = selectedEntries()
  if #list == 0 then marked = {} return end
  for _, e in ipairs(list) do
    local p = fullPath(e)
    if protected(p) or criticalPath(p) then
      ui.message("Нельзя", "Среди отмеченных есть системный элемент «" .. e.name .. "». Снимите с него отметку.")
      return
    end
  end
  if not canWriteHere() then return end
  if not sure("Удалить отмеченное", "Удалить элементов: " .. #list .. " (папки - со всем содержимым)?") then return end
  local failed = 0
  for _, e in ipairs(list) do
    if not vfs.remove(fullPath(e)) then failed = failed + 1 end
  end
  marked = {}
  load()
  if failed > 0 then ui.message("Ошибка", "Не удалось удалить: " .. failed) end
end

local function deleteEntry(e)
  if next(marked) then return deleteMarked() end
  if not e or e.up then return end
  local p = fullPath(e)
  if protected(p) then ui.message("Нельзя", "Системный каталог нельзя удалить.") return end
  if not canWriteHere() then return end
  if criticalPath(p) then
    if not ui.confirm("ОПАСНО", "«" .. e.name .. "» нужен для загрузки KPMN-OS! Без него система не запустится. Удалить?", false) then return end
  elseif not sure(e.dir and "Удалить папку" or "Удалить файл",
      "Удалить «" .. e.name .. "»" .. (e.dir and " со всем содержимым?" or "?")) then
    return
  end
  if not vfs.remove(p) then ui.message("Ошибка", "Не удалось удалить.") end
  load()
end

local function newFile()
  if not canWriteHere() then return end
  local name = ui.input("Новый файл", "Введите имя файла:", "новый.txt", 40)
  if not name then return end
  name = name:gsub("[/\\]", "")
  if name == "" then ui.message("Ошибка", "Пустое имя.") return end
  local p = vfs.join(path, name)
  if vfs.exists(p) then ui.message("Ошибка", "«" .. name .. "» уже существует.") return end
  editor.open(p)
  load()
  for i, en in ipairs(entries) do if en.name == name then sel = i break end end
end

local function newFolder()
  if not canWriteHere() then return end
  local name = ui.input("Новая папка", "Введите имя папки:", "Новая_папка", 40)
  if not name then return end
  name = name:gsub("[/\\]", "")
  if name == "" then ui.message("Ошибка", "Пустое имя.") return end
  local p = vfs.join(path, name)
  if vfs.exists(p) then ui.message("Ошибка", "«" .. name .. "» уже существует.") return end
  if not vfs.mkdir(p) then ui.message("Ошибка", "Не удалось создать папку.") return end
  load()
  for i, en in ipairs(entries) do if en.name == name then sel = i break end end
end

local function gotoPath()
  local v = ui.input("Перейти к", "Путь или имя элемента:", "", 44)
  if not v or v == "" then return end
  local p = vfs.norm(v, path)
  if not vfs.exists(p) then ui.message("Не найдено", "«" .. v .. "» не существует.") return end
  if vfs.isDir(p) then setPath(p)
  else setPath(vfs.dirname(p), vfs.basename(p)) end
end

local function diskInfo(e)
  local p = fullPath(e)
  local total, used = vfs.space(p)
  local label = vfs.label(p) or "-"
  local pr = vfs.resolve(p)
  ui.message("Сведения о диске", "Адрес: " .. (pr and pr.address or "?") .. "\nМетка: " .. label ..
    "\nЗанято: " .. sys.fmtSize(used) .. " из " .. sys.fmtSize(total) ..
    (vfs.readOnly(p) and "\nТолько чтение" or ""))
end

-- ------------------------------------------------------------
--  Буфер обмена
-- ------------------------------------------------------------
local function toBuffer(cut)
  local list = selectedEntries()
  if #list == 0 then return end
  local items = {}
  for _, e in ipairs(list) do
    local p = fullPath(e)
    if protected(p) then ui.message("Нельзя", "Системный каталог нельзя " .. (cut and "вырезать." or "скопировать.")) return end
    if cut and criticalPath(p) and not ui.confirm("ОПАСНО", "«" .. e.name .. "» нужен для загрузки KPMN-OS! Вырезать?", false) then return end
    items[#items + 1] = { path = p, name = e.name, dir = e.dir }
  end
  if cut and vfs.readOnly(path) then reportReadOnly() return end
  clip = { items = items, cut = cut }
  marked = {}
  local what = #items == 1 and ("«" .. items[1].name .. "»") or ("элементов: " .. #items)
  ui.message("Буфер", what .. (cut and " вырезано: вставьте в нужной папке (F6)." or " скопировано в буфер."))
end

local function copyToBuffer() toBuffer(false) end
local function cutToBuffer() toBuffer(true) end

local function uniqueName(dst)
  local base, n = dst, 1
  repeat
    dst = base .. "_копия" .. (n > 1 and n or "")
    n = n + 1
  until not vfs.exists(dst)
  return dst
end

-- возвращает false, если пользователь отменил всю операцию
local function pasteTree(src, dst, st)
  if vfs.isDir(src) then
    if not vfs.exists(dst) then
      if not vfs.mkdir(dst) then st.err = "не создать папку " .. dst return true end
    elseif not vfs.isDir(dst) then
      st.err = "«" .. vfs.basename(dst) .. "» - файл, а не папка"
      return true
    end
    for _, n in ipairs(vfs.list(src) or {}) do
      n = n:gsub("/$", "")
      if pasteTree(vfs.join(src, n), vfs.join(dst, n), st) == false then return false end
    end
    return true
  end
  if vfs.exists(dst) then
    local policy = st.policy
    local asked = false
    if not policy then
      local idx, all = ui.choice("Уже существует", "«" .. vfs.basename(dst) .. "»",
        { "Переименовать", "Заменить", "Пропустить", "Отмена" }, st.multi and "Применить ко всем" or nil)
      if not idx or idx == 4 then return false end
      policy = ({ "rename", "replace", "skip" })[idx]
      asked = not all
      if all then st.policy = policy end
    end
    if policy == "skip" then st.skipped = st.skipped + 1 return true end
    if policy == "replace" then
      if dst == src then st.skipped = st.skipped + 1 return true end
      vfs.remove(dst)
    else
      local newDst = uniqueName(dst)
      if asked then
        local nn = ui.input("Новое имя", "Имя копии:", vfs.basename(newDst), 40)
        if not nn or nn == "" then st.skipped = st.skipped + 1 return true end
        nn = nn:gsub("[/\\]", "")
        newDst = vfs.join(vfs.dirname(dst), nn)
        if vfs.exists(newDst) then st.skipped = st.skipped + 1 st.err = "«" .. nn .. "» уже существует" return true end
      end
      dst = newDst
    end
  end
  local ok, err = vfs.copyFile(src, dst)
  if ok then st.count = st.count + 1 else st.err = err end
  return true
end

local function pasteBuffer()
  if not clip then ui.message("Буфер пуст", "Сначала скопируйте (F5, Ctrl+C) или вырежьте (Ctrl+X) файлы.") return end
  local items = {}
  for _, it in ipairs(clip.items) do
    if vfs.exists(it.path) then items[#items + 1] = it end
  end
  if #items == 0 then ui.message("Ошибка", "Источники больше не существуют.") clip = nil return end
  if not canWriteHere() then return end
  local st = { count = 0, skipped = 0, multi = #items > 1 }
  local moved, aborted, errs, lastName = 0, false, {}, nil
  for _, it in ipairs(items) do
    if it.dir and (path .. "/"):sub(1, #it.path + 1) == it.path .. "/" then
      errs[#errs + 1] = "папку «" .. it.name .. "» нельзя вставить саму в себя"
    elseif clip.cut and vfs.dirname(it.path) == path then
      -- вырезано и вставлено в ту же папку: ничего не меняется
    else
      if it.dir then st.multi = true end
      st.err = nil
      local s0 = st.skipped
      local res = pasteTree(it.path, vfs.join(path, it.name), st)
      if res == false then aborted = true break end
      lastName = it.name
      if st.err then errs[#errs + 1] = tostring(st.err)
      elseif clip.cut and st.skipped == s0 then
        if vfs.remove(it.path) then moved = moved + 1 else errs[#errs + 1] = "не удалось удалить источник «" .. it.name .. "»" end
      end
    end
  end
  local wasCut = clip.cut
  if wasCut and not aborted and #errs == 0 then clip = nil end
  marked = {}
  load()
  if lastName then
    for i, en in ipairs(entries) do if en.name == lastName then sel = i break end end
  end
  redraw()
  local head = "Скопировано файлов: " .. st.count .. (st.skipped > 0 and (", пропущено: " .. st.skipped) or "") ..
    (wasCut and (", перенесено элементов: " .. moved) or "")
  if aborted then ui.message("Вставка", "Прервано. " .. head)
  elseif #errs > 0 then ui.message("Вставка", head .. "\nОшибка: " .. errs[1] .. (#errs > 1 and (" (и ещё " .. (#errs - 1) .. ")") or ""))
  else ui.message("Вставка", "Готово. " .. head) end
end

local function viewBuffer()
  if not clip then ui.message("Буфер пуст", "В буфере ничего нет.") return end
  local names = {}
  for i, it in ipairs(clip.items) do
    if i > 6 then names[#names + 1] = "... и ещё " .. (#clip.items - 6) break end
    names[#names + 1] = (it.dir and "[папка] " or "") .. it.name
  end
  ui.message("Буфер" .. (clip.cut and " (вырезано)" or ""), table.concat(names, "\n") .. "\nИсточник: " .. vfs.dirname(clip.items[1].path))
end

local function clearBuffer()
  if not clip then ui.message("Буфер пуст", "В буфере ничего нет.") return end
  if sure("Очистить буфер", "Очистить буфер обмена?") then clip = nil end
end

-- ------------------------------------------------------------
--  Меню
-- ------------------------------------------------------------
local function powerAction(reboot)
  local q = reboot and "Перезагрузить компьютер?" or "Выключить компьютер?"
  if sure(reboot and "Перезагрузка" or "Выключение", q) then
    if cfg.remember then cfg.lastdir = path end
    sys.shutdown(reboot)
  end
end

local menus = {
  { -- 1 Редактор
    { "Новый файл", newFile },
    { "Новая папка", newFolder },
    { "Перейти к...", gotoPath },
    { "-" },
    { "Терминал", function() quitAction = "shell" end },
  },
  { -- 2 Буфер
    { "Вставить сюда", pasteBuffer },
    { "Что в буфере", viewBuffer },
    { "Очистить буфер", clearBuffer },
  },
  { -- 3 Настройки
    { "О системе", settings.about },
    { "Конфигурация", function()
        if settings.config(redraw) then
          layout()
          load()
        end
      end },
    { "Темы оформления", function()
        local id = settings.themes(sys.cfg.theme, redraw)
        if id and id ~= sys.cfg.theme then
          sys.cfg.theme = id
          sys.saveConfig()
        end
      end },
    { "Справка", settings.help },
    { "-" },
    { "Обновить с GitHub", settings.update },
    { "Что нового", settings.changelog },
    { "Откат на прошлую версию", settings.rollback },
    { "Пароль и блокировка", settings.password },
  },
  { -- 4 Система
    { "Выключить", function() powerAction(false) end },
    { "Перезагрузить", function() powerAction(true) end },
    { "Терминал", function() quitAction = "shell" end },
    { "-" },
    { "Установить на диск", function() installer.install(false) end },
    { "Создать носитель", function() installer.install(true) end },
    { "Обновить систему на диске", function() installer.upgrade() end },
    { "Менеджер пакетов", function() require("apps.pkgman").open() end },
    { "БИОС КПМН", settings.bios },
    { "Заблокировать", settings.lock },
  },
}

local function openMenu(i)
  while true do
    redraw(i)
    local items = {}
    for k, m in ipairs(menus[i]) do items[k] = m[1] end
    local idx, why, ev = ui.dropdown(tabX[i].x1, 3, items, 1)
    if idx then
      redraw()
      menus[i][idx][2]()
      redraw()
      return
    end
    if why == "left" then i = (i - 2) % #menus + 1
    elseif why == "right" then i = i % #menus + 1
    elseif why == "click" and ev and ev.y == 1 then
      local hit
      for k, t in ipairs(tabX) do
        if ev.x >= t.x1 and ev.x <= t.x2 then hit = k end
      end
      if hit then i = hit else redraw() return end
    else
      redraw()
      return
    end
  end
end

-- контекстное меню элемента (Enter/F9/правая кнопка)
local function contextMenu()
  local e = entries[sel]
  if not e then return end
  local items, acts = {}, {}
  local function add(label, fn) items[#items + 1] = label acts[#acts + 1] = fn end
  if e.up then
    add("Вверх", goUp)
  elseif path == "/mnt" then
    add("Открыть", function() openEntry(e) end)
    add("Сведения о диске", function() diskInfo(e) end)
  elseif e.dir then
    add("Открыть", function() openEntry(e) end)
    add("Копировать", function() copyToBuffer(e) end)
    add("Вырезать", function() cutToBuffer() end)
    add(marked[e.name] and "Снять отметку" or "Отметить", function() marked[e.name] = (not marked[e.name]) or nil end)
    add("Переименовать", function() renameEntry(e) end)
    add("Удалить", function() deleteEntry(e) end)
  else
    if e.name:match("%.lua$") then add("Запустить", function() shell.runProgram(fullPath(e)) load() end) end
    add("Править", function() editEntry(e) end)
    add("Просмотр", function() editEntry(e, true) end)
    add("Копировать", function() copyToBuffer(e) end)
    add("Вырезать", function() cutToBuffer() end)
    add(marked[e.name] and "Снять отметку" or "Отметить", function() marked[e.name] = (not marked[e.name]) or nil end)
    add("Переименовать", function() renameEntry(e) end)
    add("Удалить", function() deleteEntry(e) end)
  end
  add("-", function() end)
  add("Отмена", function() end)
  local rowY = 3 + (sel - top + 1)
  local y = math.max(3, math.min(rowY, H - #items - 3))
  local idx = ui.dropdown(floor(W / 2) - 6, y, items, 1)
  redraw()
  if idx and acts[idx] then acts[idx]() end
  redraw()
end

local function fkey(n)
  local e = entries[sel]
  if n == 1 then settings.help()
  elseif n == 2 then renameEntry(e)
  elseif n == 3 then editEntry(e, true)
  elseif n == 4 then editEntry(e, false)
  elseif n == 5 then copyToBuffer(e)
  elseif n == 6 then pasteBuffer()
  elseif n == 7 then newFolder()
  elseif n == 8 then deleteEntry(e)
  elseif n == 9 then contextMenu() return
  elseif n == 10 then openMenu(4) return end
  redraw()
end

-- ------------------------------------------------------------
--  События
-- ------------------------------------------------------------
local function onKey(ev)
  local code = ev.code
  if code == 200 then move(-1)
  elseif code == 208 then move(1)
  elseif code == 201 then move(-PER)
  elseif code == 209 then move(PER)
  elseif code == 199 then sel = 1 clampScroll()
  elseif code == 207 then sel = #entries clampScroll()
  elseif ui.isEnter(ev) then openEntry(entries[sel]) redraw()
  elseif code == 205 then
    local e = entries[sel]
    if e and e.dir then openEntry(e) end
  elseif code == 14 or code == 203 then goUp()
  elseif code >= 2 and code <= 5 then openMenu(code - 1) return
  elseif code >= 59 and code <= 68 then fkey(code - 58) return
  elseif code == 211 then deleteEntry(entries[sel]) redraw() return
  elseif code == 210 or ev.ch == 32 then
    local e = entries[sel]
    if e and not e.up then marked[e.name] = (not marked[e.name]) or nil end
    move(1)
  elseif ev.ch == 1 then
    local all, n = true, 0
    for _, e in ipairs(entries) do
      if not e.up then n = n + 1 if not marked[e.name] then all = false end end
    end
    marked = {}
    if not all then for _, e in ipairs(entries) do if not e.up then marked[e.name] = true end end end
  elseif ev.ch == 3 then copyToBuffer() redraw() return
  elseif ev.ch == 24 then cutToBuffer() redraw() return
  elseif ev.ch == 22 then pasteBuffer() return
  elseif code == 15 then contextMenu() return
  else return end
  redrawMain()
end

local function onTouch(ev)
  if ev.y == 1 then
    for i, t in ipairs(tabX) do
      if ev.x >= t.x1 and ev.x <= t.x2 then openMenu(i) return end
    end
  elseif ev.y >= 4 and ev.y <= 3 + PER then
    local idx = top + (ev.y - 4)
    if entries[idx] then
      if ev.btn == 1 then
        sel = idx
        redrawMain()
        contextMenu()
        return
      end
      if sel == idx then
        openEntry(entries[sel])
        redraw()
        return
      end
      sel = idx
      redrawMain()
    end
  elseif ev.y == H then
    local slotW = floor(W / 10)
    local n = floor((ev.x - 1) / slotW) + 1
    if n >= 1 and n <= 10 then fkey(n) end
  end
end

local function onComponent(ev)
  if ev.name == "component_added" and ev.b == "filesystem" then
    vfs.refresh()
    redraw()
    ui.message("Диск подключён", "Подключён диск " .. tostring(ev.a):sub(1, 8) .. ". Он доступен в /mnt.")
    if path == "/mnt" then load() end
    redraw()
  elseif ev.name == "component_removed" and ev.b == "filesystem" then
    vfs.refresh()
    if not vfs.exists(path) then
      local p = path
      while p ~= "/" and not vfs.exists(p) do p = vfs.dirname(p) end
      path = p
      sel, top = 1, 1
    end
    load()
    redraw()
    ui.message("Диск отключён", "Диск " .. tostring(ev.a):sub(1, 8) .. " отключён.")
    redraw()
  end
end

-- ------------------------------------------------------------
--  Главный цикл. Возвращает "shell", если запрошен терминал.
-- ------------------------------------------------------------
function desktop.run(startDir)
  cfg = sys.cfg
  layout()
  marked = {}
  quitAction = nil

  local p = startDir
  if not p and cfg.remember and cfg.lastdir and vfs.exists(cfg.lastdir) and vfs.isDir(cfg.lastdir) then
    p = cfg.lastdir
  end
  path = p or "/"
  sel, top = 1, 1
  load()
  redraw()

  while not quitAction do
    local ev = ui.pull()
    if ev then
      local ok, err = pcall(function()
        if ev.t == "key" then onKey(ev)
        elseif ev.t == "touch" then onTouch(ev)
        elseif ev.t == "scroll" then
          move((ev.dir or 0) > 0 and -3 or 3)
          redrawMain()
        elseif ev.t == "other" then onComponent(ev) end
      end)
      if not ok then
        ui.message("Ошибка", tostring(err))
        load()
        redraw()
      end
    end
  end
  return quitAction, path
end

return desktop
