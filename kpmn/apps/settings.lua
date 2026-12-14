-- ============================================================
--  /kpmn/apps/settings.lua  -  настройки, "О системе", справка,
--  проверка и установка обновлений с GitHub.
-- ============================================================
local computer, unicode = computer, unicode
local ui = require("ui")
local sys = require("sys")
local logo = require("logo")
local floor = math.floor
local ulen, usub = unicode.len, unicode.sub

local settings = {}

-- ------------------------------------------------------------
--  О системе: флаг КПМН и сведения о машине
-- ------------------------------------------------------------
function settings.about()
  local N = 15
  local w, h = 62, 15
  if ui.W < 66 then w = ui.W - 2 end
  local x, y = ui.place(w, h)
  ui.window(x, y, w, h, "О системе")
  local rows = logo.draw(x + 3, y + 2, N)
  local tx = x + 3 + N + 3
  local total, used = sys.vfs.space("/")
  local lines = {
    { "KPMN-OS " .. sys.version(), ui.ACC },
    { "Коммунистическая Партия", ui.FG },
    { "Май Нюк", ui.FG },
    { "", ui.FG },
    { "Интерфейс: RedOS + КПМН", ui.FG },
    { "Видеорежим: " .. ui.W .. "x" .. ui.H .. ", " .. sys.tier(ui.depth) .. " ур.", ui.FG },
    { "ОЗУ: " .. floor(computer.totalMemory() / 1024) .. "К, своб. " .. floor(computer.freeMemory() / 1024) .. "К", ui.FG },
    { "Диск: " .. floor(used / 1024) .. "К из " .. floor(total / 1024) .. "К", ui.FG },
    { "OpenOS: " .. (sys.cfg.compat == false and "выкл" or "совместимо"), ui.FG },
    { "Репо: " .. sys.cfg.repo, ui.DIM },
  }
  for i, l in ipairs(lines) do
    ui.set(tx, y + 1 + i, usub(l[1], 1, x + w - 2 - tx), l[2], ui.INK)
  end
  ui.set(x + 2, y + h - 2, ui.center("(C) 1984 КПМН СИСТЕМС   Нажмите любую клавишу", w - 4), ui.DIM, ui.INK)
  ui.waitAny()
end

-- ------------------------------------------------------------
--  Справка по клавишам
-- ------------------------------------------------------------
function settings.help()
  local lines = {
    "Стрелки / PgUp / PgDn   выбор в списке",
    "Enter / клик            открыть, запустить",
    "Backspace               на уровень вверх",
    "Правая кнопка мыши      меню элемента",
    "1-4                     верхние меню",
    "F2 переименовать  F3 просмотр  F4 правка",
    "F5 в буфер  F6 вставить  F7 новая папка",
    "F8 удалить  F9 меню элемента  F10 система",
    "Редактор: Ctrl+S сохранить, Ctrl+Q выход",
  }
  local w = 46
  for _, l in ipairs(lines) do w = math.max(w, ulen(l) + 4) end
  w = math.min(w, ui.W - 2)
  local h = #lines + 4
  local x, y = ui.place(w, h)
  ui.window(x, y, w, h, "Справка")
  for i, l in ipairs(lines) do
    ui.set(x + 2, y + 1 + i, usub(l, 1, w - 4), ui.FG, ui.INK)
  end
  ui.set(x + 2, y + h - 2, ui.center("Нажмите любую клавишу", w - 4), ui.DIM, ui.INK)
  ui.waitAny()
end

-- ------------------------------------------------------------
--  Темы оформления: выбор с предпросмотром, создание и правка
--  своих тем (файлы .txt в /kpmn/themes).
--  Возвращает имя выбранной темы или nil (отмена).
--  repaint - функция перерисовки того, что под окном.
-- ------------------------------------------------------------
function settings.themes(current, repaint)
  local T = require("themes")
  local orig = current or ui.theme
  local list = T.list()
  local sel, top = 1, 1
  for i, id in ipairs(list) do if id == orig then sel = i end end

  local vis = math.min(math.max(#list, 4), math.max(4, ui.H - 12))
  local w = math.min(66, ui.W - 2)
  local h = vis + 7
  local x, y = ui.place(w, h)

  local function bg()
    if repaint then repaint()
    else ui.fill(1, 1, ui.W, ui.H, " ", ui.FG, ui.BG) end
  end

  local function status()
    local id = list[sel]
    local t, warns = T.get(id)
    local where = T.isFile(id) and T.path(id) or "встроенная тема"
    local note
    if #warns > 0 then note = "Ошибка в файле: " .. warns[1]
    else
      local au = T.audit(t)
      note = (#au > 0) and au[1] or "Читаемость: хорошая"
    end
    return where, note
  end

  local function drawAll()
    ui.window(x, y, w, h, "Темы оформления")
    if sel < top then top = sel end
    if sel > top + vis - 1 then top = sel - vis + 1 end
    for r = 1, vis do
      local i = top + r - 1
      local row = y + 1 + r
      local id = list[i]
      if id then
        local t, warns = T.get(id)
        local mark = (id == orig) and "●" or " "
        local kind = T.isFile(id) and "файл" or "встр."
        local flag = (#warns > 0) and "!" or " "
        local name = ui.pad(" " .. mark .. " " .. tostring(t.title or id), w - 4 - 8)
        local line = name .. ui.pad(kind, 5) .. flag .. "  "
        if i == sel then ui.set(x + 2, row, usub(line, 1, w - 4), ui.INK, ui.FG)
        else ui.set(x + 2, row, usub(line, 1, w - 4), ui.FG, ui.INK) end
      else
        ui.set(x + 2, row, string.rep(" ", w - 4), ui.FG, ui.INK)
      end
    end
    local where, note = status()
    ui.set(x + 2, y + vis + 2, usub(ui.pad(where, w - 4), 1, w - 4), ui.DIM, ui.INK)
    ui.set(x + 2, y + vis + 3, usub(ui.pad(note, w - 4), 1, w - 4), ui.ACC, ui.INK)
    ui.set(x + 2, y + vis + 4, usub(ui.pad("Enter выбрать  Esc отмена  N новая  E прав.  Del удал.  U ссылка", w - 4), 1, w - 4), ui.DIM, ui.INK)
  end

  local function preview()
    ui.setTheme(list[sel])
    if not ui.pal then bg() end
  end

  local function reselect(id)
    list = T.list()
    for i, n in ipairs(list) do if n == id then sel = i end end
    if sel > #list then sel = #list end
  end

  local function edit(id)
    require("apps.editor").open(T.path(id))
    T.reload()
    reselect(id)
    ui.setTheme(id)
    bg()
    local _, warns = T.get(id)
    if #warns > 0 then
      local n = math.min(#warns, 4)
      local msg = {}
      for i = 1, n do msg[i] = warns[i] end
      ui.message("Замечания к теме «" .. id .. "»", table.concat(msg, "\n"))
    end
  end

  preview()
  drawAll()
  while true do
    local ev = ui.pull()
    if ev then
      local moved, done, cancel = false, false, false
      if ev.t == "key" then
        local ch = ui.keychar(ev)
        if ev.code == 200 then sel = (sel - 2) % #list + 1 moved = true
        elseif ev.code == 208 then sel = sel % #list + 1 moved = true
        elseif ev.code == 201 then sel = math.max(1, sel - vis) moved = true
        elseif ev.code == 209 then sel = math.min(#list, sel + vis) moved = true
        elseif ev.code == 199 then sel = 1 moved = true
        elseif ev.code == 207 then sel = #list moved = true
        elseif ev.code == 1 then cancel = true
        elseif ui.isEnter(ev) then done = true
        elseif ch == "n" or ch == "т" then
          local name = ui.input("Новая тема", "Имя файла темы (без .txt)", "", 30)
          if name then
            local id, err = T.create(name, list[sel])
            if id then edit(id) else ui.message("Ошибка", tostring(err)) end
          end
          bg() drawAll()
        elseif ch == "u" or ch == "г" then
          local url = ui.input("Тема по ссылке", "Адрес файла темы (.txt; GitHub, pastebin):", "", 58)
          if url and url:match("%S") then
            url = url:match("^%s*(.-)%s*$")
            local guess = url:match("([^/?#]+)%.[tT][xX][tT]") or ""
            local name = ui.input("Имя темы", "Под каким именем сохранить (без .txt):", guess, 30)
            if name and name ~= "" then
              ui.progress("Тема", "Загрузка...", 0.5)
              local id, w = T.fetch(url, name, false)
              if not id and w == T.EXISTS and ui.confirm("Тема уже есть", "Заменить файл темы «" .. name .. "»?", false) then
                id, w = T.fetch(url, name, true)
              end
              if id then
                reselect(id)
                ui.message("Тема загружена", "Тема «" .. id .. "» сохранена" ..
                  ((type(w) == "table" and #w > 0) and (". Замечаний в файле: " .. #w .. " (откройте её через E).") or "."))
              else
                ui.message("Не удалось", tostring(w))
              end
            end
          end
          bg() drawAll()
        elseif ch == "e" or ch == "у" or ev.code == 62 then
          local id = list[sel]
          if T.isFile(id) then edit(id)
          else ui.message("Встроенная тема", "Её нельзя править. Нажмите N: будет создана копия, которую можно изменить.") end
          bg() drawAll()
        elseif ev.code == 211 then
          local id = list[sel]
          if not T.isFile(id) then
            ui.message("Удаление", "Встроенную тему удалить нельзя.")
          elseif id == orig then
            ui.message("Удаление", "Эта тема сейчас применена. Сначала выберите другую.")
          elseif ui.confirm("Удаление темы", "Удалить файл темы «" .. id .. "»?", false) then
            T.delete(id)
            reselect(orig)
          end
          bg() drawAll()
        end
      elseif ev.t == "touch" then
        if ev.x >= x + 2 and ev.x < x + w - 2 then
          local i = top + (ev.y - (y + 2))
          if ev.y >= y + 2 and ev.y <= y + 1 + vis and list[i] then
            if i == sel then done = true else sel = i moved = true end
          end
        end
      elseif ev.t == "scroll" then
        sel = math.max(1, math.min(#list, sel - (ev.dir or 0)))
        moved = true
      end
      if done then return list[sel] end
      if cancel then
        ui.setTheme(orig)
        bg()
        return nil
      end
      if moved then preview() end
      drawAll()
    end
  end
end

-- ------------------------------------------------------------
--  Конфигурация (как "Configuration" в RedOS)
--  Возвращает true, если настройки сохранены
-- ------------------------------------------------------------
-- доступные разрешения: не больше возможностей видеокарты и экрана
local function resOptions()
  local mw, mh = ui.gpu.maxResolution()
  local out = {}
  for _, r in ipairs({ { 50, 16 }, { 80, 25 }, { 100, 30 }, { 120, 40 }, { 160, 50 } }) do
    if r[1] <= mw and r[2] <= mh then out[#out + 1] = r[1] .. "x" .. r[2] end
  end
  if #out == 0 then out[1] = mw .. "x" .. mh end
  return out
end

function settings.config(repaint)
  local c = {}
  for k, v in pairs(sys.cfg) do c[k] = v end

  local x, y, w, h
  local function yn(b) return b and "Вкл" or "Выкл" end
  local rows = {
    { "Запоминать последнюю папку", function() return yn(c.remember) end, function() c.remember = not c.remember end },
    { "Показывать скрытые файлы", function() return yn(c.hidden) end, function() c.hidden = not c.hidden end },
    { "Режим «всегда уверен»", function() return yn(c.sure) end, function() c.sure = not c.sure end },
    { "Быстрая загрузка", function() return yn(c.fast) end, function() c.fast = not c.fast end },
    { "Тема оформления", function() return ui.themeTitle(c.theme) end, function()
        local id = settings.themes(c.theme, repaint)
        if id then c.theme = id end
        if repaint then repaint() end
        ui.shadow(x, y, w, h)
      end },
    { "Разрешение экрана", function() return tostring(c.res) end, function()
        local opts = resOptions()
        local nxt = 1
        for i, o in ipairs(opts) do if o == c.res then nxt = i % #opts + 1 end end
        c.res = opts[nxt]
      end },
    { "Репозиторий пакетов", function() return (c.pkgrepo ~= "" and c.pkgrepo) or "как у системы" end, function()
        local v = ui.input("Репозиторий пакетов", "пользователь/репозиторий (пусто - как у системы)", c.pkgrepo, 40)
        if v == "" then c.pkgrepo = ""
        elseif v and v:match("^[%w%-_%.]+/[%w%-_%.]+$") then c.pkgrepo = v
        elseif v then ui.message("Ошибка", "Нужен формат: пользователь/репозиторий") end
      end },
    { "Совместимость с OpenOS", function() return yn(c.compat ~= false) end, function() c.compat = not (c.compat ~= false) end },
    { "Запуск системы", function() return c.start == "shell" and "Терминал" or "Рабочий стол" end, function()
        c.start = (c.start == "shell") and "desktop" or "shell"
      end },
    { "Репозиторий GitHub", function() return c.repo end, function()
        local v = ui.input("Репозиторий GitHub", "Формат: пользователь/репозиторий", c.repo, 40)
        if v and v:match("^[%w%-_%.]+/[%w%-_%.]+$") then c.repo = v
        elseif v then ui.message("Ошибка", "Нужен формат: пользователь/репозиторий") end
      end },
    { "Ветка", function() return c.branch end, function()
        local v = ui.input("Ветка GitHub", "Например: main", c.branch, 30)
        if v and v:match("^[%w%-_%./]+$") then c.branch = v end
      end },
  }
  local nrows = #rows
  local total = nrows + 2 -- + "сохранить" + "выйти"
  w = math.min(64, ui.W - 2)
  h = nrows + 6
  x, y = ui.place(w, h)
  local sel = 1
  local function drawAll()
    ui.window(x, y, w, h, "Конфигурация", false)
    for i, r in ipairs(rows) do
      local row = y + 1 + i
      local label = r[1]
      local val = "[" .. r[2]() .. "]"
      local line = ui.pad(" " .. label, w - 4 - ulen(val)) .. val .. " "
      if i == sel then ui.set(x + 2, row, usub(line, 1, w - 4), ui.INK, ui.FG)
      else ui.set(x + 2, row, usub(line, 1, w - 4), ui.FG, ui.INK) end
    end
    local r1, r2 = y + nrows + 3, y + nrows + 4
    ui.set(x + 2, r1, ui.center("Сохранить и выйти", w - 4), sel == nrows + 1 and ui.INK or ui.FG, sel == nrows + 1 and ui.FG or ui.INK)
    ui.set(x + 2, r2, ui.center("Выйти без сохранения", w - 4), sel == nrows + 2 and ui.INK or ui.FG, sel == nrows + 2 and ui.FG or ui.INK)
  end
  ui.shadow(x, y, w, h)
  drawAll()
  while true do
    local ev = ui.pull()
    if ev then
      local act = nil
      if ev.t == "key" then
        if ev.code == 200 then sel = (sel - 2) % total + 1
        elseif ev.code == 208 or ev.code == 15 then sel = sel % total + 1
        elseif ev.code == 1 then
          if ui.theme ~= sys.cfg.theme then ui.setTheme(sys.cfg.theme) end
          return false
        elseif ui.isEnter(ev) or ev.ch == 32 then act = sel end
      elseif ev.t == "touch" then
        if ev.x >= x + 2 and ev.x < x + w - 2 then
          local i = ev.y - (y + 1)
          if i >= 1 and i <= nrows then sel = i act = i
          elseif ev.y == y + nrows + 3 then sel = nrows + 1 act = sel
          elseif ev.y == y + nrows + 4 then sel = nrows + 2 act = sel end
        end
      end
      if act then
        if act <= nrows then
          rows[act][3]()
          drawAll()
        elseif act == nrows + 1 then
          local themeChanged = (c.theme ~= sys.cfg.theme)
          local resChanged = (c.res ~= sys.cfg.res)
          for k, v in pairs(c) do sys.cfg[k] = v end
          local ok, err = sys.saveConfig()
          if resChanged then ui.setRes(sys.cfg.res) end
          if themeChanged then ui.setTheme(sys.cfg.theme) end
          if not ok then ui.message("Ошибка", "Не удалось сохранить настройки: " .. tostring(err)) end
          return true
        else
          if ui.theme ~= sys.cfg.theme then ui.setTheme(sys.cfg.theme) end
          return false
        end
      else
        drawAll()
      end
    end
  end
end

-- ------------------------------------------------------------
--  Что нового, откат, обновление с GitHub
-- ------------------------------------------------------------
-- ------------------------------------------------------------
--  Пароль и БИОС
-- ------------------------------------------------------------
local function setPassword(change)
  local login = require("login")
  if change then
    local cur = login.ask("Смена пароля", { "Введите текущий пароль:" }, "", true)
    if cur == nil then return false end
    if not login.verify(cur) then ui.message("Пароль", "Неверный пароль.") return false end
  end
  local user = ui.input("Пользователь", "Имя пользователя для экрана входа:", change and login.user() or "оператор", 24)
  if not user or user == "" then return false end
  local p1 = login.ask("Новый пароль", { "Пользователь: " .. user, "Введите новый пароль:" }, "", true)
  if p1 == nil then return false end
  local p2 = login.ask("Новый пароль", { "Пользователь: " .. user, "Повторите пароль:" }, "", true)
  if p2 ~= p1 then ui.message("Пароль", "Пароли не совпали. Ничего не изменено.") return false end
  local ok, err = login.setPassword(user, p1)
  if not ok then ui.message("Ошибка", tostring(err)) return false end
  ui.message("Пароль установлен", "При следующей загрузке потребуется вход. Забыли пароль? Загрузитесь с другого диска и удалите файл /kpmn/login.cfg. Это защита от случайных людей, а не от того, кто может вынуть диск.")
  return true
end

function settings.password()
  local login = require("login")
  if not login.enabled() then
    if not ui.confirm("Пароль", "Пароль не установлен. Установить? При каждой загрузке будет запрашиваться вход.", true) then return false end
    return setPassword(false)
  end
  local idx = ui.choice("Пароль и блокировка", "Пользователь: " .. login.user(),
    { "Сменить пароль", "Убрать пароль", "Заблокировать сейчас", "Отмена" })
  if idx == 1 then return setPassword(true)
  elseif idx == 2 then
    local cur = login.ask("Убрать пароль", { "Введите текущий пароль:" }, "", true)
    if cur == nil then return false end
    if not login.verify(cur) then ui.message("Пароль", "Неверный пароль.") return false end
    login.remove()
    ui.message("Пароль", "Пароль убран. Вход при загрузке больше не требуется.")
    return true
  elseif idx == 3 then login.lock() return true end
  return false
end

function settings.lock()
  local login = require("login")
  if not login.enabled() then
    ui.message("Блокировка", "Пароль не установлен. Задайте его: «Настройки - Пароль и блокировка».")
    return false
  end
  login.lock()
  return true
end

function settings.bios()
  local bm = require("biosmgr")
  local st = bm.status()
  if not st.present then ui.message("БИОС", "В компьютере нет EEPROM.") return false end
  local info = string.format("EEPROM: %s, занято %d из %d Б. Сейчас: %s.%s", tostring(st.label or "-"), st.used, st.size,
    st.kpmn and "БИОС КПМН" or "другой БИОС", st.backup and " Копия прежнего БИОС есть." or "")
  local idx = ui.choice("БИОС КПМН", info, { "Прошить БИОС КПМН", "Вернуть прежний БИОС", "Отмена" })
  if idx == 1 then
    if not ui.confirm("Прошивка EEPROM", "Будет записан БИОС КПМН (выбор диска по Del при старте, режим восстановления). Прежний БИОС сохранится в /kpmn/eeprom.bak. Продолжить?", false) then return false end
    local ok, err = bm.flash()
    ui.message(ok and "Готово" or "Ошибка", ok and "БИОС КПМН записан. При следующем старте внизу экрана появится подсказка: Del - выбор диска, R - восстановление." or tostring(err))
    return ok
  elseif idx == 2 then
    if not ui.confirm("Возврат БИОС", "Вернуть прежнее содержимое EEPROM из /kpmn/eeprom.bak?", false) then return false end
    local ok, err = bm.restore()
    ui.message(ok and "Готово" or "Ошибка", ok and "Прежний БИОС возвращён." or tostring(err))
    return ok
  end
  return false
end

function settings.changelog()
  if not sys.vfs.exists("/kpmn/changelog.txt") then
    ui.message("Что нового", "Файл списка изменений не найден.")
    return false
  end
  require("apps.editor").open("/kpmn/changelog.txt", { readonly = true })
  return true
end

function settings.rollback()
  if not sys.hasBackup() then
    ui.message("Откат", "Резервной копии нет. Она создаётся при каждом обновлении с GitHub.")
    return false
  end
  local v = sys.backupVersion() or "?"
  if not ui.confirm("Откат", "Вернуть версию " .. v .. "? Файлы системы будут заменены прежними. Настройки и ваши файлы не затрагиваются.", false) then
    return false
  end
  local ok, err = sys.rollback()
  if not ok then
    ui.message("Ошибка отката", tostring(err))
    return false
  end
  if ui.confirm("Откат выполнен", "Перезагрузить компьютер сейчас?", true) then
    sys.shutdown(true)
  end
  return true
end

function settings.update()
  if not sys.net.available() then
    ui.message("Обновление", "Нет интернет-карты. Установите её в компьютер и включите HTTP в конфиге OpenComputers.")
    return false
  end
  if sys.cfg.repo:match("^ВАШ_ЛОГИН") then
    ui.message("Обновление", "Репозиторий не настроен. Откройте «Настройки - Конфигурация» и укажите пользователь/репозиторий GitHub.")
    return false
  end
  ui.progress("Обновление", "Проверяю версию...", 0)
  local remote, err = sys.remoteVersion()
  if not remote then
    ui.message("Обновление", "Не удалось связаться с GitHub: " .. tostring(err))
    return false
  end
  local mine = sys.version()
  local cmp = sys.cmpVersion(remote, mine)
  local q
  if cmp > 0 then
    q = "Доступна версия " .. remote .. " (у вас " .. mine .. "). Перед заменой файлов будет создана резервная копия. Обновить?"
  elseif cmp == 0 then
    q = "Версия " .. mine .. " уже установлена. Проверить файлы и заменить изменившиеся?"
  else
    q = "На GitHub версия " .. remote .. " старше вашей (" .. mine .. "). Всё равно установить?"
  end
  if not ui.confirm("Обновление", q, cmp > 0) then return false end
  local info, e2 = sys.update(function(frac, label)
    ui.progress("Обновление с GitHub", label, frac)
  end)
  if not info then
    ui.message("Ошибка обновления", tostring(e2))
    return false
  end
  if info.changed == 0 and info.removed == 0 then
    ui.message("Обновление", "Все файлы уже актуальны. Ничего не изменено.")
    return true
  end
  ui.message("Обновление завершено", "Заменено файлов: " .. info.changed .. ", удалено: " .. info.removed ..
    ".\nВерсия " .. tostring(info.from) .. " -> " .. tostring(info.to) ..
    ".\nПрежняя версия сохранена: «Настройки - Откат на прошлую версию».")
  if ui.confirm("Что нового", "Показать список изменений?", true) then
    settings.changelog()
  end
  if ui.confirm("Обновление завершено", "Перезагрузить компьютер сейчас?", true) then
    sys.shutdown(true)
  end
  return true
end

return settings
