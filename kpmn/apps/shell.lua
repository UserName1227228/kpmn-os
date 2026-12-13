-- ============================================================
--  /kpmn/apps/shell.lua  -  терминал в стиле DOS 80-х.
--  Команды по-русски (и английские псевдонимы). Запускает
--  Lua-программы. "ВЫХОД" возвращает на рабочий стол.
-- ============================================================
local component, computer, unicode = component, computer, unicode
local ui = require("ui")
local sys = require("sys")
local term = require("term")
local vfs = sys.vfs
local floor = math.floor
local ulen, usub = unicode.len, unicode.sub

local shell = { cwd = "/" }
local put, println, acc = term.put, term.println, term.acc
local W, H = ui.W, ui.H

-- ------------------------------------------------------------
--  Запуск Lua-программ
-- ------------------------------------------------------------
-- слой совместимости с OpenOS (отключается в Настройках)
function shell.compat()
  if sys.cfg.compat == false then return nil end
  local ok, o = pcall(require, "openos")
  if not ok then return nil end
  o.bind(shell)
  return o
end

local function makeenv(args)
  local env = setmetatable({}, { __index = _G })
  local function join(...)
    local t = {}
    for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end
    return table.concat(t, "\t")
  end
  env.print = function(...) println(join(...)) end
  env.write = function(...)
    for i = 1, select("#", ...) do put(tostring((select(i, ...)))) end
  end
  env.read = function(p) return term.readline(p or "") end
  env.cls = term.clear
  env.sleep = function(t) computer.pullSignal(t or 0) end
  env.args = args or {}
  env.io = { write = env.write, read = function() return term.readline("") end }
  env.os = setmetatable({ sleep = env.sleep }, { __index = os })
  env.sys = {
    put = put, println = println, readline = term.readline, clear = term.clear,
    waitkey = term.waitkey, ui = ui, vfs = vfs, core = sys,
    resolve = function(p) return vfs.norm(p, shell.cwd) end,
    readfile = vfs.read, writefile = vfs.write,
    W = W, H = H,
  }
  env.component, env.computer, env.unicode = component, computer, unicode
  env._G = env
  local o = shell.compat()
  if o then o.extend(env) end
  return env
end

function shell.runfile(path, args)
  args = args or {}
  local code, e = vfs.read(path)
  if not code then println("?" .. tostring(e)) return end
  code = (code:gsub("^#![^\n]*", ""))
  local f, err = load(code, "=" .. path, "bt", makeenv(args))
  if not f then println("?" .. tostring(err)) return end
  local o = shell.compat()
  if o then o.setCurrent(path) end
  local ok, e2 = xpcall(f, function(m)
    if type(m) == "table" then return m end
    return tostring(m)
  end, table.unpack(args))
  if o then o.dispose() o.setCurrent(nil) end
  ui.restore()
  term.sync()
  ui.col(ui.FG, ui.BG)
  local cx = term.pos()
  if cx > 1 then term.newline() end
  if not ok then
    if o and o.isExit(e2) then return end
    if e2 == "interrupted" then println("ПРЕРВАНО (CTRL+ALT+C)") return end
    println("?ОШИБКА ВЫПОЛНЕНИЯ: " .. tostring(e2))
  end
end

-- запуск программы из рабочего стола: чистый экран, затем ожидание клавиши
function shell.runProgram(path, args)
  term.clear()
  shell.runfile(path, args or {})
  put("\nНАЖМИТЕ ЛЮБУЮ КЛАВИШУ")
  term.waitkey()
end

-- ------------------------------------------------------------
--  Команды
-- ------------------------------------------------------------
local cmds = {}
local state = { quit = false }

local helpList = {
  { "ПОМОЩЬ", "ЭТОТ СПИСОК (HELP)" },
  { "ДИР [ПУТЬ]", "СОДЕРЖИМОЕ ПАПКИ (DIR, LS)" },
  { "КД ПУТЬ", "СМЕНИТЬ ПАПКУ (CD)" },
  { "ТИП ФАЙЛ", "ПОКАЗАТЬ ФАЙЛ (TYPE, CAT)" },
  { "РЕД ФАЙЛ", "РЕДАКТОР (EDIT)  ^S ^Q" },
  { "МКДИР ПУТЬ", "СОЗДАТЬ ПАПКУ (MKDIR)" },
  { "УДАЛ ПУТЬ", "УДАЛИТЬ (DEL, RM)" },
  { "КОПИР ОТКУДА КУДА", "КОПИРОВАТЬ (COPY, CP)" },
  { "ИМЯ ОТКУДА КУДА", "ПЕРЕИМЕНОВАТЬ (REN, MV)" },
  { "ЗАПУСК ФАЙЛ", "ЗАПУСТИТЬ LUA (RUN)" },
  { "ЛУА", "ИНТЕРПРЕТАТОР LUA (LUA)" },
  { "ОЧИСТ", "ОЧИСТИТЬ ЭКРАН (CLS)" },
  { "ЭХО ТЕКСТ", "ВЫВЕСТИ ТЕКСТ (ECHO)" },
  { "ПАМ", "ПАМЯТЬ (MEM)" },
  { "ЭНЕРГИЯ", "ЭНЕРГИЯ (ENERGY)" },
  { "ДИСКИ", "ДИСКИ (DISKS)" },
  { "УСТР", "УСТРОЙСТВА (DEVICES)" },
  { "УСТАНОВИТЬ", "УСТАНОВИТЬ KPMN-OS НА ДИСК (INSTALL)" },
  { "НОСИТЕЛЬ", "СОЗДАТЬ УСТАНОВОЧНЫЙ ДИСК (MKMEDIA)" },
  { "ОБНОВИТЬ", "ОБНОВИТЬ С GITHUB (UPDATE)" },
  { "НОВОЕ", "СПИСОК ИЗМЕНЕНИЙ (CHANGELOG)" },
  { "ОТКАТ", "ВЕРНУТЬ ПРОШЛУЮ ВЕРСИЮ (ROLLBACK)" },
  { "ОБНОВДИСК", "ОБНОВИТЬ KPMN-OS НА ДРУГОМ ДИСКЕ БЕЗ СТИРАНИЯ (UPGRADE)" },
  { "ТЕМА [ИМЯ]", "ТЕМЫ ОФОРМЛЕНИЯ, СВОИ ТЕМЫ .TXT (THEME)" },
  { "WGET URL [ФАЙЛ]", "СКАЧАТЬ ФАЙЛ ИЗ ИНТЕРНЕТА" },
  { "PASTEBIN GET КОД", "СКАЧАТЬ/ЗАПУСТИТЬ ПРОГРАММУ С PASTEBIN" },
  { "ВРЕМЯ", "ВРЕМЯ (TIME)" },
  { "РАБОТА", "ВРЕМЯ С ЗАПУСКА (UPTIME)" },
  { "ГУДОК [ГЦ] [СЕК]", "ЗВУК (BEEP)" },
  { "ВЕРС", "ВЕРСИЯ (VER)" },
  { "ВЫХОД", "НА РАБОЧИЙ СТОЛ (EXIT, FM)" },
  { "ПЕРЕЗАГРУЗКА", "ПЕРЕЗАГРУЗИТЬ (REBOOT)" },
  { "ВЫКЛ", "ВЫКЛЮЧИТЬ (SHUTDOWN, OFF)" },
}

cmds["помощь"] = function()
  local out = { "КОМАНДЫ KPMN-OS:", "" }
  for _, h in ipairs(helpList) do
    out[#out + 1] = string.format("%s%s%s", h[1], string.rep(" ", math.max(1, 22 - ulen(h[1]))), h[2])
  end
  out[#out + 1] = ""
  out[#out + 1] = "ПРОГРАММЫ ИЗ /BIN, /USR/BIN, /HOME/BIN ЗАПУСКАЮТСЯ ПО ИМЕНИ (ПРОГРАММЫ OPENOS - ТОЖЕ)."
  term.paged(out)
end

cmds["дир"] = function(a)
  local p = vfs.norm(a[1], shell.cwd)
  if not vfs.exists(p) then println("?ПУТЬ НЕ НАЙДЕН") return end
  if not vfs.isDir(p) then
    println(string.format("%s  %d", vfs.basename(p), vfs.size(p)))
    return
  end
  local names = {}
  for _, n in ipairs(vfs.list(p) or {}) do names[#names + 1] = n end
  table.sort(names)
  local out = { " СОДЕРЖИМОЕ A:" .. p, "" }
  local nf, nd = 0, 0
  for _, n in ipairs(names) do
    if n:sub(-1) == "/" then
      nd = nd + 1
      out[#out + 1] = ui.pad(n:sub(1, -2), 26) .. " <ПАПКА>"
    else
      nf = nf + 1
      out[#out + 1] = ui.pad(n, 26) .. string.format(" %8d", vfs.size(vfs.join(p, n)))
    end
  end
  local total, used = vfs.space(p)
  out[#out + 1] = ""
  out[#out + 1] = string.format("ФАЙЛОВ: %d   ПАПОК: %d   СВОБОДНО: %dК", nf, nd, floor((total - used) / 1024))
  term.paged(out)
end

cmds["кд"] = function(a)
  local p = vfs.norm(a[1], shell.cwd)
  if vfs.exists(p) and vfs.isDir(p) then shell.cwd = p
  else println("?ПАПКА НЕ НАЙДЕНА") end
end

cmds["тип"] = function(a)
  if not a[1] then println("ФОРМАТ: ТИП ФАЙЛ") return end
  local p = vfs.norm(a[1], shell.cwd)
  if not vfs.exists(p) or vfs.isDir(p) then println("?ФАЙЛ НЕ НАЙДЕН") return end
  local d = (vfs.read(p) or ""):gsub("\r", "")
  local out = {}
  for l in (d .. "\n"):gmatch("(.-)\n") do out[#out + 1] = l end
  term.paged(out)
end

cmds["ред"] = function(a)
  if not a[1] then println("ФОРМАТ: РЕД ФАЙЛ") return end
  require("apps.editor").open(vfs.norm(a[1], shell.cwd))
  term.clear()
end

cmds["мкдир"] = function(a)
  if not a[1] then println("ФОРМАТ: МКДИР ПУТЬ") return end
  if not vfs.mkdir(vfs.norm(a[1], shell.cwd)) then println("?НЕ УДАЛОСЬ СОЗДАТЬ ПАПКУ") end
end

cmds["удал"] = function(a)
  if not a[1] then println("ФОРМАТ: УДАЛ ПУТЬ") return end
  local p = vfs.norm(a[1], shell.cwd)
  if vfs.isSystemDir(p) then println("?ОТКАЗАНО") return end
  if not vfs.exists(p) then println("?НЕ НАЙДЕНО") return end
  if vfs.isDir(p) and not term.confirm("УДАЛИТЬ ПАПКУ " .. p .. " СО ВСЕМ СОДЕРЖИМЫМ") then return end
  if not vfs.remove(p) then println("?НЕ УДАЛОСЬ УДАЛИТЬ") end
end

cmds["копир"] = function(a)
  if not (a[1] and a[2]) then println("ФОРМАТ: КОПИР ОТКУДА КУДА") return end
  local src, dst = vfs.norm(a[1], shell.cwd), vfs.norm(a[2], shell.cwd)
  if not vfs.exists(src) then println("?ИСТОЧНИК НЕ НАЙДЕН") return end
  if vfs.exists(dst) and vfs.isDir(dst) then dst = vfs.join(dst, vfs.basename(src)) end
  local ok, err = vfs.copyTree(src, dst)
  if ok then println("СКОПИРОВАНО") else println("?" .. tostring(err)) end
end

cmds["имя"] = function(a)
  if not (a[1] and a[2]) then println("ФОРМАТ: ИМЯ ОТКУДА КУДА") return end
  local src, dst = vfs.norm(a[1], shell.cwd), vfs.norm(a[2], shell.cwd)
  if vfs.isSystemDir(src) then println("?ОТКАЗАНО") return end
  if not vfs.rename(src, dst) then println("?НЕ УДАЛОСЬ ПЕРЕИМЕНОВАТЬ") end
end

cmds["запуск"] = function(a)
  if not a[1] then println("ФОРМАТ: ЗАПУСК ФАЙЛ [АРГУМЕНТЫ]") return end
  local p = vfs.norm(a[1], shell.cwd)
  if not vfs.exists(p) and vfs.exists(p .. ".lua") then p = p .. ".lua" end
  if not vfs.exists(p) or vfs.isDir(p) then println("?ФАЙЛ НЕ НАЙДЕН") return end
  table.remove(a, 1)
  shell.runfile(p, a)
end

cmds["очист"] = function() term.clear() end
cmds["эхо"] = function(a) println(table.concat(a, " ")) end

cmds["луа"] = function()
  println("LUA KPMN-OS. ПУСТАЯ СТРОКА ИЛИ EXIT - ВЫХОД.")
  local env = makeenv({})
  while true do
    if term.pos() > 1 then term.newline() end
    local l = term.readline("LUA> ")
    if l == "" or l == "exit" then break end
    local f, e = load("return " .. l, "=repl", "t", env)
    if not f then f, e = load(l, "=repl", "t", env) end
    if f then
      local r = table.pack(pcall(f))
      if r[1] then
        for i = 2, r.n do println(tostring(r[i])) end
      else
        println("?" .. tostring(r[2]))
      end
    else
      println("?" .. tostring(e))
    end
  end
end

local function meter(frac)
  local n = floor(frac * 30)
  put("[") acc(string.rep("#", n)) println(string.rep(".", 30 - n) .. "]")
end

cmds["пам"] = function()
  local t, f = computer.totalMemory(), computer.freeMemory()
  println(string.format("ВСЕГО %dК   ЗАНЯТО %dК   СВОБОДНО %dК",
    floor(t / 1024), floor((t - f) / 1024), floor(f / 1024)))
  meter((t - f) / t)
end

cmds["энергия"] = function()
  local e, m = computer.energy(), computer.maxEnergy()
  println(string.format("ЭНЕРГИЯ %d / %d", floor(e), floor(m)))
  meter(e / m)
end

cmds["диски"] = function()
  local out = { "  АДРЕС    ПУТЬ         МЕТКА      ЗАНЯТО/ВСЕГО" }
  for _, m in ipairs(vfs.mountInfo()) do
    local mark = m.boot and "*" or " "
    out[#out + 1] = string.format("%s %s %s %s %dК/%dК", mark, m.proxy.address:sub(1, 8),
      ui.pad(m.path, 12), ui.pad(m.label or "-", 10), floor(m.used / 1024), floor(m.total / 1024))
  end
  out[#out + 1] = "* = ЗАГРУЗОЧНЫЙ ДИСК"
  term.paged(out)
end

cmds["устр"] = function()
  local out = {}
  for addr, t in component.list() do
    out[#out + 1] = string.format("%s %s", ui.pad(t:upper(), 16), addr:sub(1, 8))
  end
  table.sort(out)
  term.paged(out)
end

cmds["установить"] = function()
  require("apps.installer").install(false)
  term.clear()
end
cmds["носитель"] = function()
  require("apps.installer").install(true)
  term.clear()
end

cmds["обновить"] = function()
  if not sys.net.available() then println("?НЕТ ИНТЕРНЕТ-КАРТЫ") return end
  println("РЕПОЗИТОРИЙ: " .. sys.cfg.repo .. " (" .. sys.cfg.branch .. ")")
  local last = ""
  local info, err = sys.update(function(frac, label)
    if label ~= last then println(string.format("%3d%%  %s", floor(frac * 100), label)) last = label end
  end)
  if not info then
    println("?" .. tostring(err))
    println("СИСТЕМА НЕ ИЗМЕНЕНА.")
  elseif info.changed + info.removed == 0 then
    println("ВСЕ ФАЙЛЫ АКТУАЛЬНЫ.")
  else
    println(string.format("ЗАМЕНЕНО ФАЙЛОВ: %d, УДАЛЕНО: %d. ВЕРСИЯ %s -> %s",
      info.changed, info.removed, tostring(info.from), tostring(info.to)))
    println("СПИСОК ИЗМЕНЕНИЙ: НОВОЕ.  ВЕРНУТЬ ПРОШЛУЮ ВЕРСИЮ: ОТКАТ.")
    println("ПЕРЕЗАГРУЗИТЕ СИСТЕМУ (ПЕРЕЗАГРУЗКА).")
  end
end

cmds["новое"] = function()
  local d = vfs.read("/kpmn/changelog.txt")
  if not d then println("?ФАЙЛА СПИСКА ИЗМЕНЕНИЙ НЕТ") return end
  local out = {}
  for l in (d:gsub("\r", "") .. "\n"):gmatch("(.-)\n") do out[#out + 1] = l end
  term.paged(out)
end

cmds["откат"] = function()
  if not sys.hasBackup() then println("?РЕЗЕРВНОЙ КОПИИ НЕТ (СОЗДАЁТСЯ ПРИ ОБНОВЛЕНИИ)") return end
  if not term.confirm("ВЕРНУТЬ ВЕРСИЮ " .. (sys.backupVersion() or "?")) then return end
  local ok, err = sys.rollback()
  if ok then println("ГОТОВО. ПЕРЕЗАГРУЗИТЕ СИСТЕМУ (ПЕРЕЗАГРУЗКА).")
  else println("?" .. tostring(err)) end
end

cmds["обновдиск"] = function()
  require("apps.installer").upgrade()
  term.clear()
end

cmds["время"] = function() println(os.date("%H:%M:%S")) end

cmds["работа"] = function()
  local s = floor(computer.uptime())
  println(string.format("РАБОТАЕТ %02d:%02d:%02d", floor(s / 3600), floor(s / 60) % 60, s % 60))
end

cmds["гудок"] = function(a)
  computer.beep(tonumber(a[1]) or 1000, tonumber(a[2]) or 0.2)
end

cmds["верс"] = function()
  println("KPMN-OS " .. sys.version() .. " ДЛЯ OPENCOMPUTERS")
  println("(C) 1984 КПМН СИСТЕМС")
end

cmds["выход"] = function() state.quit = true end
cmds["перезагрузка"] = function() sys.shutdown(true) end
cmds["выкл"] = function() sys.shutdown(false) end

-- ------------------------------------------------------------
--  Темы оформления
-- ------------------------------------------------------------
cmds["тема"] = function(a)
  local themes = require("themes")
  local sub = a[1] and unicode.lower(a[1])
  if not sub then
    println("ТЕМЫ (ТЕКУЩАЯ ОТМЕЧЕНА *):")
    for _, id in ipairs(themes.list()) do
      local t, w = themes.get(id)
      println(string.format("%s %-16s %s%s", id == ui.theme and "*" or " ", id, t.title or "",
        #w > 0 and ("  [ЗАМЕЧАНИЙ: " .. #w .. "]") or ""))
    end
    println("")
    println("ТЕМА ИМЯ         - ПРИМЕНИТЬ")
    println("ТЕМА НОВАЯ ИМЯ [ОСНОВА] - СОЗДАТЬ СВОЮ (ФАЙЛ .TXT)")
    println("ТЕМА ПРОВЕРИТЬ ИМЯ - ПРОВЕРИТЬ ФАЙЛ ТЕМЫ")
    println("ТЕМА ПАПКА       - ГДЕ ЛЕЖАТ ТЕМЫ: " .. themes.DIR)
    return
  end
  if sub == "папка" or sub == "dir" then println(themes.DIR) return end
  if sub == "новая" or sub == "new" then
    if not a[2] then println("ФОРМАТ: ТЕМА НОВАЯ ИМЯ [ОСНОВА]") return end
    local id, e = themes.create(a[2], a[3] or ui.theme)
    if not id then println("?" .. tostring(e)) return end
    println("СОЗДАНО: " .. themes.path(id))
    println("ПРАВКА: РЕД " .. themes.path(id))
    println("ПРИМЕНИТЬ: ТЕМА " .. id)
    return
  end
  if sub == "проверить" or sub == "check" then
    local id = a[2] or ui.theme
    if not themes.isFile(id) and not themes.isBuiltin(id) then println("?ТЕМА НЕ НАЙДЕНА") return end
    themes.reload()
    local t, w = themes.get(id)
    println("ТЕМА: " .. id .. " (" .. tostring(t.title) .. ")")
    for _, r in ipairs(themes.ROLES) do
      println(string.format("  %-7s %s", r, themes.hex(t[r])))
    end
    local au = themes.audit(t)
    for _, x in ipairs(w) do println("? " .. x) end
    for _, x in ipairs(au) do println("! " .. x) end
    if #w == 0 and #au == 0 then println("ОШИБОК НЕТ. ТЕМА ЧИТАЕМА.") end
    return
  end
  local themes_ = themes.list()
  local id
  for _, n in ipairs(themes_) do
    if n == a[1] or unicode.lower(n) == sub then id = n break end
  end
  if not id then println("?ТЕМА НЕ НАЙДЕНА. СПИСОК: ТЕМА") return end
  themes.reload()
  ui.setTheme(id)
  sys.cfg.theme = id
  sys.saveConfig()
  if not ui.pal then term.clear() end
  println("ТЕМА ПРИМЕНЕНА: " .. id)
end

-- ------------------------------------------------------------
--  Загрузка программ: wget и pastebin (как в OpenOS)
-- ------------------------------------------------------------
local function download(url, name, force)
  if not sys.net.available() then println("?НЕТ ИНТЕРНЕТ-КАРТЫ") return end
  local p = vfs.norm(name, shell.cwd)
  if vfs.exists(p) and not force then println("?ФАЙЛ УЖЕ ЕСТЬ: " .. p .. " (КЛЮЧ -F ПЕРЕЗАПИШЕТ)") return end
  println("ЗАГРУЗКА " .. url)
  local data, err = sys.net.get(url)
  if not data then println("?" .. tostring(err)) return end
  local ok, e = vfs.write(p, data)
  if ok then println(string.format("СОХРАНЕНО: %s (%d БАЙТ)", p, #data))
  else println("?" .. tostring(e)) end
end

cmds["wget"] = function(a)
  local args, opts = require("openos").parse(table.unpack(a))
  if not args[1] then println("ФОРМАТ: WGET [-F] URL [ФАЙЛ]") return end
  local name = args[2] or args[1]:match("([^/?]+)[^/]*$") or "index.html"
  download(args[1], name, opts.f)
end

cmds["pastebin"] = function(a)
  local args, opts = require("openos").parse(table.unpack(a))
  local sub = args[1]
  if sub == "get" and args[2] then
    download("https://pastebin.com/raw/" .. args[2], args[3] or args[2], opts.f)
  elseif sub == "run" and args[2] then
    local tmp = "/tmp/pastebin_" .. args[2]
    local data, err = sys.net.get("https://pastebin.com/raw/" .. args[2])
    if not data then println("?" .. tostring(err)) return end
    vfs.write(tmp, data)
    local rest = {}
    for i = 3, #args do rest[#rest + 1] = args[i] end
    shell.runfile(tmp, rest)
  else
    println("ФОРМАТ: PASTEBIN GET КОД [ФАЙЛ]  ИЛИ  PASTEBIN RUN КОД [АРГУМЕНТЫ]")
  end
end

-- английские псевдонимы
local alias = {
  help = "помощь", ["?"] = "помощь", dir = "дир", ls = "дир", cd = "кд",
  type = "тип", cat = "тип", edit = "ред", mkdir = "мкдир", del = "удал", rm = "удал",
  copy = "копир", cp = "копир", ren = "имя", mv = "имя", run = "запуск", lua = "луа",
  cls = "очист", clear = "очист", echo = "эхо", mem = "пам", energy = "энергия",
  disks = "диски", devices = "устр", install = "установить", mkmedia = "носитель",
  update = "обновить", time = "время", uptime = "работа", beep = "гудок", ver = "верс",
  exit = "выход", fm = "выход", files = "выход", reboot = "перезагрузка",
  shutdown = "выкл", off = "выкл", theme = "тема", themes = "тема",
  changelog = "новое", rollback = "откат", upgrade = "обновдиск",
}
for k, v in pairs(alias) do cmds[k] = cmds[v] end

local function parse(line)
  local args, i = {}, 1
  while i <= #line do
    local c = line:sub(i, i)
    if c:match("%s") then
      i = i + 1
    elseif c == '"' then
      local j = line:find('"', i + 1, true) or (#line + 1)
      args[#args + 1] = line:sub(i + 1, j - 1)
      i = j + 1
    else
      local j = line:find("%s", i) or (#line + 1)
      args[#args + 1] = line:sub(i, j - 1)
      i = j
    end
  end
  return args
end

local function exec(line)
  local args = parse(line)
  if #args == 0 then return end
  local rawname = table.remove(args, 1)
  local name = unicode.lower(rawname)
  local f = cmds[name]
  if f then
    local ok, e = pcall(f, args)
    ui.col(ui.FG, ui.BG)
    if not ok then println("?" .. tostring(e)) end
    return
  end
  for _, p in ipairs({ vfs.norm(name, shell.cwd), vfs.norm(name .. ".lua", shell.cwd), "/bin/" .. name .. ".lua" }) do
    if vfs.exists(p) and not vfs.isDir(p) then shell.runfile(p, args) return end
  end
  -- программы OpenOS: поиск по PATH (/bin:/usr/bin:/home/bin:.) и на подключённых дисках
  local o = shell.compat()
  local p = o and o.findProgram(rawname)
  if p then shell.runfile(p, args) return end
  println("?НЕИЗВЕСТНАЯ КОМАНДА ИЛИ ФАЙЛ")
end
shell.execLine = exec

-- ------------------------------------------------------------
--  Главный цикл терминала
-- ------------------------------------------------------------
function shell.run(startdir)
  state.quit = false
  if startdir and vfs.isDir(startdir) then shell.cwd = startdir end
  term.clear()
  acc("KPMN-OS " .. sys.version() .. "  ТЕРМИНАЛ\n")
  println("ВВЕДИТЕ ПОМОЩЬ ДЛЯ СПИСКА КОМАНД. ВЫХОД - НА РАБОЧИЙ СТОЛ.")
  println("")
  while not state.quit do
    if term.pos() > 1 then term.newline() end
    local line = term.readline("A:" .. shell.cwd .. ">")
    if line:match("%S") then exec(line) end
  end
end

return shell
