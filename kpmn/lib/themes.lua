-- ============================================================
--  /kpmn/lib/themes.lua  -  цветовые темы KPMN-OS.
--  Встроенные темы (red, green) + любые темы-файлы .txt из
--  папки /kpmn/themes. Файл темы - обычный текст "ключ = цвет".
-- ============================================================
local unicode = unicode
local ulower = unicode.lower
local sys = require("sys")
local vfs = sys.vfs

local themes = { DIR = "/kpmn/themes" }

-- роли цвета; порядок = номер в палитре видеокарты
themes.ROLES = { "bg", "fg", "acc", "ink", "dim", "shade", "laurel" }

themes.ROLE_INFO = {
  bg = "фон рабочего стола и терминала",
  fg = "основной текст",
  acc = "акцент: папки, заголовки, верхняя панель, подсказки",
  ink = "фон окон и текст на акценте (верхняя панель, F-клавиши)",
  dim = "приглушённый текст: справки, номера строк, комментарии",
  shade = "тень под окнами",
  laurel = "лавр на флаге КПМН",
}

-- встроенные темы (запасные: работают, даже если папки тем нет)
local BUILTIN = {
  red = {
    title = "Красная (КПМН)",
    bg = 0xC60C30, fg = 0xFFFFFF, acc = 0xFFE066, ink = 0x000000,
    dim = 0xFFC9D0, shade = 0x000000, laurel = 0x8BC040,
  },
  green = {
    title = "Зелёная (80-е)",
    bg = 0x000000, fg = 0x33FF33, acc = 0xAAFFAA, ink = 0x003300,
    dim = 0x1E9E1E, shade = 0x001A00, laurel = 0x33FF33,
  },
  contrast = {
    title = "Высокий контраст",
    bg = 0x000000, fg = 0xFFFFFF, acc = 0xFFFF00, ink = 0x000000,
    dim = 0xC8C8C8, shade = 0x303030, laurel = 0x00FF00,
  },
}
local BUILTIN_ORDER = { "red", "green", "contrast" }

-- допустимые имена ключей в файле (русские и английские)
local KEYS = {
  ["name"] = "title", ["title"] = "title", ["название"] = "title", ["имя"] = "title",
  ["base"] = "base", ["основа"] = "base", ["на_основе"] = "base", ["наоснове"] = "base",
  ["bg"] = "bg", ["background"] = "bg", ["фон"] = "bg",
  ["fg"] = "fg", ["text"] = "fg", ["foreground"] = "fg", ["текст"] = "fg",
  ["acc"] = "acc", ["accent"] = "acc", ["акцент"] = "acc",
  ["ink"] = "ink", ["window"] = "ink", ["окно"] = "ink", ["чернила"] = "ink",
  ["dim"] = "dim", ["muted"] = "dim", ["тусклый"] = "dim",
  ["приглушённый"] = "dim", ["приглушенный"] = "dim",
  ["shade"] = "shade", ["shadow"] = "shade", ["тень"] = "shade",
  ["laurel"] = "laurel", ["flag"] = "laurel", ["лавр"] = "laurel",
}

local cache = {}

-- ------------------------------------------------------------
--  Цвета
-- ------------------------------------------------------------
function themes.parseColor(s)
  s = tostring(s or ""):match("^%s*(.-)%s*$")
  local h = s:match("^#(%x%x%x%x%x%x)$") or s:match("^0[xX](%x%x%x%x%x%x)$")
    or s:match("^(%x%x%x%x%x%x)$")
  if h then return tonumber(h, 16) end
  local r, g, b = s:match("^#(%x)(%x)(%x)$")
  if r then return tonumber(r .. r .. g .. g .. b .. b, 16) end
  return nil
end

function themes.hex(c)
  return string.format("#%06X", c)
end

local function lin(v)
  v = v / 255
  if v <= 0.03928 then return v / 12.92 end
  return ((v + 0.055) / 1.055) ^ 2.4
end

local function lum(c)
  local r, g, b = (c >> 16) & 255, (c >> 8) & 255, c & 255
  return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
end

-- коэффициент контрастности (1..21), как в WCAG
function themes.contrast(a, b)
  local la, lb = lum(a), lum(b)
  if la < lb then la, lb = lb, la end
  return (la + 0.05) / (lb + 0.05)
end

-- проверка читаемости; возвращает список предупреждений
function themes.audit(t)
  local out = {}
  local function chk(a, b, min, text)
    local c = themes.contrast(t[a], t[b])
    if c < min then
      out[#out + 1] = string.format("низкая контрастность: %s (%s на %s) = %.1f:1, нужно от %.1f", text, a, b, c, min)
    end
  end
  chk("fg", "bg", 4.5, "текст на фоне")
  chk("acc", "bg", 3.0, "акцент на фоне")
  chk("dim", "bg", 2.5, "тусклый текст на фоне")
  chk("fg", "ink", 4.5, "текст в окнах")
  chk("acc", "ink", 3.0, "рамки окон")
  chk("ink", "acc", 3.0, "верхняя панель (окно на акценте)")
  chk("bg", "fg", 3.0, "выделенная строка (фон на тексте)")
  return out
end

-- ------------------------------------------------------------
--  Разбор файла темы
--  Возвращает таблицу темы и список предупреждений
-- ------------------------------------------------------------
local function copyTheme(t)
  local c = {}
  for k, v in pairs(t) do c[k] = v end
  return c
end

function themes.parse(text, id, depth)
  depth = depth or 0
  local warns = {}
  local given, base = {}, nil
  text = tostring(text or ""):gsub("^\239\187\191", "")
  local n = 0
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do
    n = n + 1
    local s = line:match("^%s*(.-)%s*$")
    if s ~= "" and s:sub(1, 1) ~= "#" and s:sub(1, 1) ~= ";" and s:sub(1, 2) ~= "//" then
      local k, v = s:match("^([^=:]+)[=:]%s*(.*)$")
      if not k then
        warns[#warns + 1] = string.format("строка %d: нет знака «=»: %s", n, s)
      else
        k = k:gsub("%s+", ""):gsub("%-", "_")
        k = ulower(k)
        v = v:gsub("%s+;.*$", ""):gsub("%s+#.*$", ""):gsub("%s+//.*$", "")
        v = v:match("^%s*(.-)%s*$")
        local key = KEYS[k]
        if not key then
          warns[#warns + 1] = string.format("строка %d: неизвестный ключ «%s»", n, k)
        elseif key == "title" then given.title = v
        elseif key == "base" then base = v
        else
          local c = themes.parseColor(v)
          if c then given[key] = c
          else warns[#warns + 1] = string.format("строка %d: «%s» - не цвет (нужно #RRGGBB)", n, v) end
        end
      end
    end
  end
  local t
  if base and base ~= "" and base ~= id and depth < 4 then
    local bt = themes.get(base, depth + 1, true)
    if bt then t = copyTheme(bt)
    else warns[#warns + 1] = "основа «" .. base .. "» не найдена, взята красная" end
  end
  if not t then t = copyTheme(BUILTIN.red) end
  t.base = nil
  local explicit = {}
  for _, r in ipairs(themes.ROLES) do
    if given[r] then t[r] = given[r] explicit[r] = true end
  end
  if not explicit.shade and (explicit.ink and not base) then t.shade = t.ink end
  if not explicit.laurel and (explicit.acc and not base) then t.laurel = t.acc end
  t.title = given.title or id or "Без названия"
  return t, warns
end

-- ------------------------------------------------------------
--  Список и загрузка
-- ------------------------------------------------------------
local function fileOf(id)
  return themes.DIR .. "/" .. id .. ".txt"
end

function themes.path(id) return fileOf(id) end

function themes.isFile(id)
  return vfs.exists(fileOf(id)) and not vfs.isDir(fileOf(id))
end

function themes.isBuiltin(id) return BUILTIN[id] ~= nil end

function themes.list()
  local out, seen = {}, {}
  for _, id in ipairs(BUILTIN_ORDER) do out[#out + 1] = id seen[id] = true end
  local files = {}
  for _, n in ipairs(vfs.list(themes.DIR) or {}) do
    local id = n:match("^(.+)%.[tT][xX][tT]$")
    if id and id:sub(1, 1) ~= "_" and not seen[id] then files[#files + 1] = id seen[id] = true end
  end
  table.sort(files, function(a, b) return ulower(a) < ulower(b) end)
  for _, id in ipairs(files) do out[#out + 1] = id end
  return out
end

-- get(id) -> тема, предупреждения, найден_ли. Никогда не падает:
-- при ошибке или отсутствии возвращает красную тему.
function themes.get(id, depth, strict)
  id = tostring(id or "red")
  local ck = cache[id]
  if ck then return ck.t, ck.w, true end
  local t, w
  if themes.isFile(id) then
    local data = vfs.read(fileOf(id))
    if data then
      local ok, rt, rw = pcall(themes.parse, data, id, depth)
      if ok then t, w = rt, rw end
    end
  end
  if not t and BUILTIN[id] then
    t, w = copyTheme(BUILTIN[id]), {}
  end
  if not t then
    if strict then return nil end
    t, w = copyTheme(BUILTIN.red), {}
    return t, w, false
  end
  cache[id] = { t = t, w = w }
  return t, w, true
end

function themes.reload() cache = {} end

function themes.title(id)
  local t = themes.get(id)
  return t.title or id
end

-- ------------------------------------------------------------
--  Создание файла темы (с пояснениями)
-- ------------------------------------------------------------
function themes.template(t, title)
  local L = {
    "# Тема оформления KPMN-OS.",
    "# Строки с # в начале - комментарии. Цвет пишется как #RRGGBB (можно 0xRRGGBB или #RGB).",
    "# Ключи можно писать по-русски или по-английски. Лишнее можно удалить:",
    "# недостающие цвета берутся из темы «основа» (по умолчанию - красной).",
    "",
    "название = " .. (title or t.title or "Моя тема"),
    "# основа = green",
    "",
  }
  for _, r in ipairs(themes.ROLES) do
    L[#L + 1] = "# " .. themes.ROLE_INFO[r]
    L[#L + 1] = string.format("%-7s = %s", r, themes.hex(t[r]))
  end
  L[#L + 1] = ""
  L[#L + 1] = "# русские ключи: фон, текст, акцент, окно, тусклый, тень, лавр"
  return table.concat(L, "\n") .. "\n"
end

local function safeName(name)
  name = tostring(name or ""):match("^%s*(.-)%s*$"):gsub("%.[tT][xX][tT]$", "")
  if name == "" or name:find("[/\\=:%*%?\"<>|]") or name:sub(1, 1) == "_" or name:sub(1, 1) == "." then
    return nil
  end
  return name
end
themes.safeName = safeName

-- создать файл темы name на основе темы baseId. Возвращает id или nil, ошибка
function themes.create(name, baseId)
  local id = safeName(name)
  if not id then return nil, "недопустимое имя (без / \\ = : * ? и без _ или . в начале)" end
  if BUILTIN[id] and not themes.isFile(id) then
    return nil, "имя занято встроенной темой, выберите другое"
  end
  if themes.isFile(id) then return nil, "тема с таким именем уже есть" end
  local base = themes.get(baseId)
  vfs.mkdirs(themes.DIR)
  local ok, e = vfs.write(fileOf(id), themes.template(base, id))
  if not ok then return nil, tostring(e) end
  themes.reload()
  return id
end

themes.EXISTS = "тема с таким именем уже есть"

-- ссылки на страницы GitHub/pastebin -> прямая ссылка на текст
local function rawUrl(url)
  url = url:gsub("^https://github%.com/([^/]+)/([^/]+)/blob/(.+)$", "https://raw.githubusercontent.com/%1/%2/%3")
  url = url:gsub("^https?://pastebin%.com/(%w+)$", "https://pastebin.com/raw/%1")
  return url
end

-- скачать тему по ссылке и сохранить как /kpmn/themes/<name>.txt
-- возвращает id и список замечаний, либо nil, ошибка
function themes.fetch(url, name, overwrite)
  if not sys.net.available() then return nil, "нет интернет-карты" end
  url = tostring(url or ""):match("^%s*(.-)%s*$")
  if not url:match("^https?://") then return nil, "нужна ссылка вида https://..." end
  local id = safeName(name)
  if not id then return nil, "недопустимое имя (без / \\ = : * ? и без _ или . в начале)" end
  if BUILTIN[id] and not themes.isFile(id) then return nil, "имя занято встроенной темой, выберите другое" end
  if themes.isFile(id) and not overwrite then return nil, themes.EXISTS end
  local data, err = sys.net.get(rawUrl(url))
  if not data then return nil, "не удалось скачать: " .. tostring(err) end
  if #data > 8192 then return nil, "файл слишком большой для темы (больше 8 КБ)" end
  if not data:find("=", 1, true) and not data:find(":", 1, true) then
    return nil, "это не похоже на файл темы (нет строк «ключ = цвет»)"
  end
  local t, warns = themes.parse(data, id)
  if not t then return nil, "файл темы не разобран" end
  vfs.mkdirs(themes.DIR)
  local ok, e = vfs.write(fileOf(id), data)
  if not ok then return nil, tostring(e) end
  themes.reload()
  return id, warns
end

function themes.delete(id)
  if not themes.isFile(id) then return false end
  local ok = vfs.remove(fileOf(id))
  themes.reload()
  return ok
end

return themes
