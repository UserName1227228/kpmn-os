-- KPMN-OS: разбор командной строки (аргументы, конвейеры, перенаправление, маски)
local unicode = unicode
local ulower = unicode.lower

local M = {}

-- аргументы с учётом "кавычек"
function M.parse(line)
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

-- делит строку на этапы конвейера: a | b > файл
-- возвращает список { text, redir (">" или ">>" или nil), file } либо nil, ошибка
function M.split(line)
  local stages, text, redir, file = {}, {}, nil, nil
  local q, i, n = false, 1, #line
  local function finish()
    local t = table.concat(text):match("^%s*(.-)%s*$")
    if t == "" then return false end
    stages[#stages + 1] = { text = t, redir = redir, file = file }
    text, redir, file = {}, nil, nil
    return true
  end
  while i <= n do
    local c = line:sub(i, i)
    if c == '"' then
      q = not q
      text[#text + 1] = c
      i = i + 1
    elseif not q and c == "|" then
      if not finish() then return nil, "ПУСТАЯ КОМАНДА РЯДОМ С |" end
      i = i + 1
    elseif not q and c == ">" then
      if redir then return nil, "ЛИШНИЙ ЗНАК >" end
      if line:sub(i + 1, i + 1) == ">" then redir, i = ">>", i + 2 else redir, i = ">", i + 1 end
      while line:sub(i, i):match("%s") do i = i + 1 end
      local f, fq = {}, false
      while i <= n do
        local d = line:sub(i, i)
        if d == '"' then fq = not fq
        elseif not fq and (d:match("%s") or d == "|" or d == ">") then break
        else f[#f + 1] = d end
        i = i + 1
      end
      file = table.concat(f)
      if file == "" then return nil, "НЕ УКАЗАН ФАЙЛ ПОСЛЕ >" end
    else
      text[#text + 1] = c
      i = i + 1
    end
  end
  if not finish() then
    if #stages == 0 and not redir then return {} end
    return nil, "ПУСТАЯ КОМАНДА"
  end
  return stages
end

-- маски * и ?
function M.hasGlob(s) return s:find("[%*%?]") ~= nil end

local CHAR = "[\0-\127\194-\244][\128-\191]*"

local function toPattern(glob)
  local out = { "^" }
  for ch in glob:gmatch(CHAR) do
    if ch == "*" then out[#out + 1] = ".*"
    elseif ch == "?" then out[#out + 1] = CHAR
    elseif #ch == 1 and ch:match("%p") then out[#out + 1] = "%" .. ch
    else out[#out + 1] = ch end
  end
  out[#out + 1] = "$"
  return table.concat(out)
end

function M.globMatch(glob, name)
  return ulower(name):find(toPattern(ulower(glob))) ~= nil
end

-- текст -> список строк (без хвостового пустого элемента)
function M.lines(text)
  local out = {}
  text = tostring(text or ""):gsub("\r", "")
  for l in (text .. "\n"):gmatch("(.-)\n") do out[#out + 1] = l end
  if #out > 0 and out[#out] == "" then out[#out] = nil end
  return out
end

return M
