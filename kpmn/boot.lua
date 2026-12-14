-- ============================================================
--  /kpmn/boot.lua  -  загрузка KPMN-OS: проверка "железа" как у
--  ПК 80-х, титульный экран с флагом КПМН, затем рабочий стол.
-- ============================================================
local component, computer, unicode = component, computer, unicode
local floor = math.floor

local boot = {}

function boot.run()
  local ui = require("ui")
  local sys = require("sys")
  local cfg = sys.cfg
  ui.init(cfg.theme, cfg.res)
  local gpu = ui.gpu
  local W, H = ui.W, ui.H
  local term = require("term")
  local logo = require("logo")
  local put, println, acc = term.put, term.println, term.acc
  local ram = floor(computer.totalMemory() / 1024)

  ui.clear()
  pcall(computer.beep, 1000, 0.15)

  if not cfg.fast then
    term.clear()
    acc("БИОС КПМН СИСТЕМС  V1.04\n")
    println("(C) 1984 КПМН СИСТЕМС")
    println("")
    local total = ram
    local step = math.max(1, floor(total / 20))
    for k = 0, total, step do
      term.setPos(1, select(2, term.pos()))
      put("ПРОВЕРКА ПАМЯТИ: " .. k .. "К")
      computer.pullSignal(0.04)
    end
    term.setPos(1, select(2, term.pos()))
    put("ПРОВЕРКА ПАМЯТИ: " .. total .. "К  ОК      \n")
    println("КЛАВИАТУРА ......... ОК")
    println("ДИСПЛЕЙ ............ " .. W .. "X" .. H .. " (" .. ui.depth .. " БИТ, ТИП " .. sys.tier(ui.depth) .. ")")
    println("")
    println("УСТРОЙСТВА:")
    local counts, order = {}, {}
    for _, t in component.list() do
      if not counts[t] then counts[t] = 0 order[#order + 1] = t end
      counts[t] = counts[t] + 1
    end
    table.sort(order)
    for _, t in ipairs(order) do
      println(string.format("  %-16s X%d", t:upper(), counts[t]))
    end
    println("")
    println("ЗАГРУЗОЧНЫЙ ДИСК: " .. sys.bootAddress:sub(1, 8))
    put("ЗАГРУЗКА KPMN-OS ")
    for _ = 1, 16 do
      acc("=")
      computer.pullSignal(0.05)
    end
    println(" ОК")
    computer.pullSignal(0.3)
  end

  -- титульный экран с флагом КПМН
  ui.clear()
  if W >= 60 and H >= 22 then
    local N = 27
    local rows = logo.draw(2, 2, N)
    local tx = 2 + N + 3
    local function at(row, s, color)
      ui.set(tx, row, s, color, ui.BG)
    end
    math.randomseed(floor(computer.uptime() * 1000) + os.time())
    local greetings = {
      "Добро пожаловать, товарищ!",
      "Партия ведёт. Сервер строится.",
      "Труд, порядок, атом.",
      "Мир, труд, Май Нюк!",
    }
    local lines = {
      "KPMN-OS " .. sys.version() .. " (" .. ram .. "К ОЗУ)",
      greetings[math.random(#greetings)],
    }
    local mw = 0
    for _, l in ipairs(lines) do mw = math.max(mw, unicode.len(l)) end
    ui.set(tx, 3, "╒" .. string.rep("═", mw + 2) .. "╕", ui.ACC, ui.BG)
    for i, l in ipairs(lines) do
      ui.set(tx, 3 + i, "│", ui.ACC, ui.BG)
      ui.set(tx + 2, 3 + i, l, ui.FG, ui.BG)
      ui.set(tx + mw + 3, 3 + i, "│", ui.ACC, ui.BG)
    end
    ui.set(tx, 3 + #lines + 1, "└" .. string.rep("─", mw + 2) .. "┘", ui.ACC, ui.BG)
    at(9, "КОММУНИСТИЧЕСКАЯ ПАРТИЯ", ui.FG)
    at(10, "МАЙ НЮК", ui.FG)
    at(12, "Интерфейс RedOS + оформление КПМН", ui.ACC)
    at(14, "(C) 1984 КПМН СИСТЕМС", ui.DIM)
    computer.pullSignal(cfg.fast and 0.8 or 1.6)
  else
    ui.set(1, 2, "KPMN-OS " .. sys.version(), ui.ACC, ui.BG)
    ui.set(1, 3, "КОММУНИСТИЧЕСКАЯ ПАРТИЯ МАЙ НЮК", ui.FG, ui.BG)
    ui.set(1, 4, ram .. "К ОЗУ", ui.FG, ui.BG)
    computer.pullSignal(1)
  end

  -- установочный носитель без метки /.installed предлагает установку
  local installer = require("apps.installer")
  if not installer.isInstalled() then
    ui.clear()
    installer.offer()
  end

  local shell = require("apps.shell")
  local desktop = require("apps.desktop")
  sys.bootOk() -- все модули загружены: загрузка удалась (см. восстановление в init.lua)

  -- пароль: вход до автозапуска и до рабочего стола
  local login = require("login")
  if login.enabled() then login.gate() end

  if sys.vfs.exists("/autoexec.lua") then
    term.clear()
    shell.runfile("/autoexec.lua", {})
  end

  local mode = (cfg.start == "shell") and "shell" or "desktop"
  local dir = nil
  while true do
    if mode == "shell" then
      shell.run(dir)
      dir = shell.cwd
      mode = "desktop"
    else
      local action, p = desktop.run(dir)
      dir = p
      if action == "shell" then mode = "shell" end
    end
  end
end

return boot
