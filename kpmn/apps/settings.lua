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
  local w, h = 62, 14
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
--  Конфигурация (как "Configuration" в RedOS)
--  Возвращает true, если настройки сохранены
-- ------------------------------------------------------------
function settings.config()
  local c = {}
  for k, v in pairs(sys.cfg) do c[k] = v end

  local function yn(b) return b and "Вкл" or "Выкл" end
  local rows = {
    { "Запоминать последнюю папку", function() return yn(c.remember) end, function() c.remember = not c.remember end },
    { "Показывать скрытые файлы", function() return yn(c.hidden) end, function() c.hidden = not c.hidden end },
    { "Режим «всегда уверен»", function() return yn(c.sure) end, function() c.sure = not c.sure end },
    { "Быстрая загрузка", function() return yn(c.fast) end, function() c.fast = not c.fast end },
    { "Тема оформления", function() return ui.themeTitle(c.theme) end, function()
        local idx = 1
        for i, n in ipairs(ui.themeList) do if n == c.theme then idx = i end end
        c.theme = ui.themeList[idx % #ui.themeList + 1]
      end },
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
  local w = math.min(64, ui.W - 2)
  local h = nrows + 6
  local x, y = ui.place(w, h)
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
        elseif ev.code == 1 then return false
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
          for k, v in pairs(c) do sys.cfg[k] = v end
          local ok, err = sys.saveConfig()
          if themeChanged then ui.setTheme(sys.cfg.theme) end
          if not ok then ui.message("Ошибка", "Не удалось сохранить настройки: " .. tostring(err)) end
          return true
        else
          return false
        end
      else
        drawAll()
      end
    end
  end
end

-- ------------------------------------------------------------
--  Обновление с GitHub
-- ------------------------------------------------------------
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
  local local_ = sys.version()
  local q = (remote == local_) and ("Версия " .. local_ .. " уже установлена. Всё равно переустановить файлы?")
    or ("Доступна версия " .. remote .. " (у вас " .. local_ .. "). Обновить?")
  if not ui.confirm("Обновление", q, remote ~= local_) then return false end
  local ok, e2 = sys.update(function(frac, label)
    ui.progress("Обновление с GitHub", label, frac)
  end)
  if not ok then
    ui.message("Ошибка обновления", tostring(e2))
    return false
  end
  if ui.confirm("Обновление завершено", "Перезагрузить компьютер сейчас?", true) then
    sys.shutdown(true)
  end
  return true
end

return settings
