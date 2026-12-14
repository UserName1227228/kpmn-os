-- ============================================================
--  /kpmn/lib/biosmgr.lua  -  прошивка EEPROM: БИОС КПМН
--  Исходник БИОС лежит в /kpmn/bios.lua (не больше размера EEPROM).
--  Прежнее содержимое EEPROM сохраняется в /kpmn/eeprom.bak.
-- ============================================================
local component = component
local sys = require("sys")
local vfs = sys.vfs

local biosmgr = { SRC = "/kpmn/bios.lua", BAK = "/kpmn/eeprom.bak", LBL = "/kpmn/eeprom.lbl", MARK = "--KPMN-BIOS" }

local function eeprom()
  local a = component.list("eeprom")()
  return a and component.proxy(a) or nil
end

-- таблица: present, size, label, kpmn (прошит ли БИОС КПМН), backup (есть ли копия прежнего)
function biosmgr.status()
  local e = eeprom()
  if not e then return { present = false } end
  local ok, code = pcall(e.get)
  code = ok and code or ""
  return {
    present = true,
    size = e.getSize(),
    used = #code,
    label = e.getLabel(),
    kpmn = code:sub(1, #biosmgr.MARK) == biosmgr.MARK,
    backup = vfs.exists(biosmgr.BAK),
    srcSize = vfs.exists(biosmgr.SRC) and vfs.size(biosmgr.SRC) or nil,
  }
end

local function write(e, code, label)
  local ok, err = pcall(e.set, code)
  if not ok then return nil, tostring(err) end
  pcall(e.setLabel, label)
  local ok2, back = pcall(e.get)
  if not ok2 or back ~= code then return nil, "проверка записи не удалась" end
  return true
end

function biosmgr.flash()
  local e = eeprom()
  if not e then return nil, "в компьютере нет EEPROM" end
  local src = vfs.read(biosmgr.SRC)
  if not src then return nil, "нет файла " .. biosmgr.SRC end
  if #src > e.getSize() then return nil, "БИОС (" .. #src .. " Б) больше EEPROM (" .. e.getSize() .. " Б)" end
  local f, le = load(src, "=bios", "t")
  if not f then return nil, "ошибка в БИОС: " .. tostring(le) end
  local cur = e.get() or ""
  local curLabel = e.getLabel() or ""
  if cur:sub(1, #biosmgr.MARK) ~= biosmgr.MARK then
    local ok, err = vfs.write(biosmgr.BAK, cur)
    if not ok then return nil, "не удалось сохранить прежний БИОС: " .. tostring(err) end
    vfs.write(biosmgr.LBL, curLabel)
  elseif not vfs.exists(biosmgr.BAK) then
    return nil, "в EEPROM уже БИОС КПМН, а копии прежнего нет: прошивка отменена"
  end
  local ok, err = write(e, src, "KPMN BIOS")
  if not ok then
    -- пытаемся вернуть то, что было
    pcall(e.set, cur)
    return nil, tostring(err) .. " (прежнее содержимое возвращено)"
  end
  return true
end

function biosmgr.restore()
  local e = eeprom()
  if not e then return nil, "в компьютере нет EEPROM" end
  local old = vfs.read(biosmgr.BAK)
  if not old then return nil, "нет копии прежнего БИОС (" .. biosmgr.BAK .. ")" end
  local ok, err = write(e, old, vfs.read(biosmgr.LBL) or "EEPROM (Lua BIOS)")
  if not ok then return nil, tostring(err) end
  return true
end

return biosmgr
