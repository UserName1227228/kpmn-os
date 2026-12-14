-- ============================================================
--  /kpmn/apps/installer.lua  -  установка KPMN-OS на диск
--  и создание установочного носителя. Носитель без метки
--  /.installed при загрузке предлагает установку.
-- ============================================================
local component, computer, unicode = component, computer, unicode
local ui = require("ui")
local sys = require("sys")
local floor = math.floor

local installer = {}
local MARK = "/.installed"
local SKIP = { [MARK] = true, ["/kpmn/config.cfg"] = true, ["/kpmn/.booting"] = true, ["/kpmn/history.txt"] = true, ["/kpmn/login.cfg"] = true, ["/kpmn/eeprom.bak"] = true, ["/kpmn/eeprom.lbl"] = true, ["/kpmn.bak/"] = true }

local bootAddr = sys.bootAddress
local bootFs = sys.bootProxy

-- подходящие диски: не загрузочный, не tmpfs, не только для чтения
local function targets()
  local list = {}
  for addr in component.list("filesystem") do
    if addr ~= bootAddr and addr ~= computer.tmpAddress() then
      local p = component.proxy(addr)
      local okro, ro = pcall(p.isReadOnly)
      if not (okro and ro) then list[#list + 1] = p end
    end
  end
  table.sort(list, function(a, b) return a.address < b.address end)
  return list
end

local function treesize(p, path)
  local total = 0
  for _, n in ipairs(p.list(path) or {}) do
    local full = path .. n
    if n:sub(-1) == "/" then
      if not SKIP[full] then total = total + treesize(p, full) end
    elseif not SKIP[full] then
      total = total + p.size(full)
    end
  end
  return total
end

local function wipe(p)
  for _, n in ipairs(p.list("/") or {}) do
    p.remove("/" .. n:gsub("/$", ""))
  end
end

local function copytree(src, dst, path, cb)
  for _, n in ipairs(src.list(path) or {}) do
    local full = path .. n
    if SKIP[full] then
      -- пропускаем (резервная копия обновления)
    elseif n:sub(-1) == "/" then
      dst.makeDirectory(full)
      copytree(src, dst, full, cb)
    elseif not SKIP[full] then
      local hs = src.open(full, "r")
      local hd = dst.open(full, "w")
      if not hs or not hd then error("не удалось скопировать " .. full, 0) end
      local bytes = 0
      while true do
        local d = src.read(hs, 2048)
        if not d then break end
        if not dst.write(hd, d) then error("ошибка записи (нет места?)", 0) end
        bytes = bytes + #d
      end
      src.close(hs)
      dst.close(hd)
      cb(full, bytes)
    end
  end
end

-- media=true: создать установочный носитель (без метки), иначе - установка
function installer.install(media)
  local tg = targets()
  if #tg == 0 then
    ui.message("Установка", "Не найден подходящий диск для установки. Подключите жёсткий диск или дискету.")
    return false
  end
  local chosen = tg[1]
  if #tg > 1 then
    local opts = {}
    for i, p in ipairs(tg) do
      local ok, lbl = pcall(p.getLabel)
      opts[i] = string.format("%s  %s  %dК", p.address:sub(1, 8), ui.pad((ok and lbl) or "-", 10),
        floor(p.spaceTotal() / 1024))
    end
    local idx = ui.choice(media and "Куда записать носитель?" or "Куда установить?", "Выберите диск:", opts)
    if not idx then return false end
    chosen = tg[idx]
  end
  if not ui.confirm("Внимание!", "ВСЕ ДАННЫЕ НА ДИСКЕ " .. chosen.address:sub(1, 8) .. " БУДУТ СТЁРТЫ. Продолжить?", false) then
    return false
  end
  local total = math.max(1, treesize(bootFs, "/"))
  if total > chosen.spaceTotal() then
    ui.message("Ошибка", "На выбранном диске недостаточно места.")
    return false
  end
  ui.progress("Установка", "Очищаю диск...", 0)
  wipe(chosen)
  local done = 0
  local ok, err = pcall(copytree, bootFs, chosen, "/", function(full, size)
    done = done + size
    ui.progress("Установка KPMN-OS", full, math.min(1, done / total))
  end)
  if not ok then
    ui.message("Ошибка установки", tostring(err))
    return false
  end
  -- сохраняем репозиторий GitHub в настройки новой системы
  do
    local hc = chosen.open("/kpmn/config.cfg", "w")
    if hc then
      chosen.write(hc, "repo=" .. tostring(sys.cfg.repo) .. "\nbranch=" .. tostring(sys.cfg.branch) .. "\n")
      chosen.close(hc)
    end
  end
  if media then
    pcall(chosen.setLabel, "KPMN-MEDIA")
    ui.message("Готово", "Установочный носитель создан. Вставьте его в нужный компьютер и загрузитесь с него.")
    return true
  end
  local h = chosen.open(MARK, "w")
  if h then chosen.write(h, "KPMN-OS\n") chosen.close(h) end
  pcall(chosen.setLabel, "KPMN-OS")
  pcall(computer.setBootAddress, chosen.address)
  ui.message("Готово", "Установка завершена. Извлеките установочный носитель. Нажмите OK для перезагрузки.")
  computer.shutdown(true)
  return true
end

-- обновить KPMN-OS на другом диске, не стирая его: заменяются только
-- системные файлы (init.lua, /kpmn), настройки и файлы пользователя целы
function installer.upgrade()
  local list = {}
  for _, p in ipairs(targets()) do
    if p.exists(MARK) then list[#list + 1] = p end
  end
  if #list == 0 then
    ui.message("Обновление диска", "Не найден диск с установленной KPMN-OS. Для чистой установки выберите «Установить на диск».")
    return false
  end
  local chosen = list[1]
  if #list > 1 then
    local opts = {}
    for i, p in ipairs(list) do
      local ok, lbl = pcall(p.getLabel)
      opts[i] = string.format("%s  %s  %dК", p.address:sub(1, 8), ui.pad((ok and lbl) or "-", 10),
        floor(p.spaceTotal() / 1024))
    end
    local idx = ui.choice("Обновление диска", "Выберите диск:", opts)
    if not idx then return false end
    chosen = list[idx]
  end
  local tv = ""
  local hv = chosen.open("/kpmn/version.txt", "r")
  if hv then
    tv = ((chosen.read(hv, 64) or ""):match("^%s*(.-)%s*$")) or ""
    chosen.close(hv)
  end
  local text = "Системные файлы на диске " .. chosen.address:sub(1, 8) .. " (версия " .. (tv ~= "" and tv or "?") ..
    ") будут заменены файлами этого диска (версия " .. sys.version() .. "). Ваши файлы и настройки останутся. Продолжить?"
  if tv ~= "" and sys.cmpVersion(sys.version(), tv) < 0 then
    text = "ВНИМАНИЕ: на том диске версия НОВЕЕ! " .. text
  end
  if not ui.confirm("Обновление диска", text, false) then return false end

  local total = math.max(1, treesize(bootFs, "/kpmn/") + bootFs.size("/init.lua"))
  local free = chosen.spaceTotal() - chosen.spaceUsed() + treesize(chosen, "/kpmn/")
  if total > free then
    ui.message("Ошибка", "На выбранном диске недостаточно места.")
    return false
  end
  ui.progress("Обновление диска", "Подготовка...", 0)
  -- убираем только системные папки, чтобы не оставалось устаревших файлов
  for _, n in ipairs({ "/kpmn/lib", "/kpmn/apps", "/kpmn/boot.lua", "/kpmn/version.txt", "/kpmn/changelog.txt" }) do
    chosen.remove(n)
  end
  chosen.makeDirectory("/kpmn")
  local done = 0
  local ok, err = pcall(function()
    copytree(bootFs, chosen, "/kpmn/", function(full, size)
      done = done + size
      ui.progress("Обновление диска", full, math.min(0.95, done / total))
    end)
    -- init.lua последним
    local hs = bootFs.open("/init.lua", "r")
    local hd = chosen.open("/init.lua", "w")
    if not hs or not hd then error("не удалось скопировать /init.lua", 0) end
    while true do
      local d = bootFs.read(hs, 2048)
      if not d then break end
      if not chosen.write(hd, d) then error("ошибка записи (нет места?)", 0) end
    end
    bootFs.close(hs)
    chosen.close(hd)
  end)
  if not ok then
    ui.message("Ошибка обновления", tostring(err) .. "\nДиск мог остаться в неполном состоянии: выполните «Установить на диск».")
    return false
  end
  ui.message("Готово", "Диск " .. chosen.address:sub(1, 8) .. " обновлён до версии " .. sys.version() .. ".")
  return true
end

-- предложение установки при загрузке с носителя
function installer.offer()
  if #targets() == 0 then return end
  local idx = ui.choice("KPMN-OS: установочный носитель",
    "Обнаружен установочный носитель. KPMN-OS можно установить на этот компьютер.",
    { "Установить на жёсткий диск", "Запустить с носителя без установки" })
  if idx == 1 then installer.install(false) end
end

function installer.isInstalled()
  return bootFs.exists(MARK)
end

return installer
