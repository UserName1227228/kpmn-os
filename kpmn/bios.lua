--KPMN-BIOS 2.4
local C, P = component, computer
local inv, list = C.invoke, C.list
local function call(a, m, ...)
  local r = table.pack(pcall(inv, a, m, ...))
  if r[1] then return table.unpack(r, 2, r.n) end
  return nil, r[2]
end
local ee = list("eeprom")()
P.getBootAddress = function() return call(ee, "getData") end
P.setBootAddress = function(a) return select(2, call(ee, "setData", a)) end
local g, s = list("gpu")(), list("screen")()
if g and s then call(g, "bind", s) end
local W, H = 50, 16
if g and s then W, H = call(g, "getResolution") end
local function put(y, t, hl)
  if not (g and s) then return end
  call(g, "setBackground", hl and 0xFFFFFF or 0)
  call(g, "setForeground", hl and 0 or 0xFFFFFF)
  call(g, "fill", 1, y, W, 1, " ")
  call(g, "set", 1, y, t)
end
local function try(a)
  local h = call(a, "open", "/init.lua")
  if not h then return end
  local b = {}
  while true do
    local d = call(a, "read", h, math.huge)
    if not d then break end
    b[#b + 1] = d
  end
  call(a, "close", h)
  return load(table.concat(b), "=init")
end
local function mark(a)
  local h = call(a, "open", "/kpmn/.booting", "w")
  if h then call(a, "write", h, "1") call(a, "close", h) end
end
local function disks()
  local t = {}
  for a in list("filesystem") do
    if call(a, "exists", "/init.lua") then t[#t + 1] = a end
  end
  return t
end
local function title(a)
  local v = ""
  local h = call(a, "open", "/kpmn/version.txt")
  if h then
    v = "  KPMN-OS " .. ((call(a, "read", h, 16) or ""):match("[%d%.]+") or "")
    call(a, "close", h)
  end
  return a:sub(1, 6) .. " " .. (call(a, "getLabel") or "-") .. v
end
local function menu(d)
  local cur, sel, n = P.getBootAddress(), 1, {}
  for i, a in ipairs(d) do
    n[i] = title(a)
    if a == cur then sel = i end
  end
  call(g, "setBackground", 0)
  call(g, "fill", 1, 1, W, H, " ")
  while true do
    put(1, "КПМН БИОС - выбор диска")
    put(2, "Enter/клик - загрузить")
    for i = 1, #d do put(3 + i, (i == sel and "> " or "  ") .. n[i], i == sel) end
    put(5 + #d, "[ Восстановление выбранного (R) ]")
    local e, _, ch, code = P.pullSignal()
    if e == "key_down" then
      if code == 200 then sel = (sel - 2) % #d + 1
      elseif code == 208 then sel = sel % #d + 1
      elseif code == 28 or code == 156 then return d[sel]
      elseif code == 1 then return
      elseif ch == 114 or ch == 1082 then mark(d[sel]) return d[sel] end
    elseif e == "touch" then
      if code > 3 and code <= 3 + #d then sel = code - 3 return d[sel]
      elseif code == 5 + #d then mark(d[sel]) return d[sel] end
    end
  end
end
local pick
pcall(function()
  local d = disks()
  if #d == 0 or not (g and s) then return end
  put(H, "КПМН БИОС: Del или клик - выбор диска, R - восстановление")
  local t = P.uptime() + 1.2
  while P.uptime() < t do
    local e, _, ch, code = P.pullSignal(0.2)
    if e == "touch" then
      pick = menu(d) break
    elseif e == "key_down" then
      if code == 211 then pick = menu(d) break
      elseif ch == 114 or ch == 1082 then
        pick = P.getBootAddress() or d[1]
        mark(pick)
        break
      end
    end
  end
  put(H, "")
end)
local init
if pick then
  init = try(pick)
  if init then P.setBootAddress(pick) end
end
local cur = P.getBootAddress()
if not init and cur then init = try(cur) end
if not init then
  P.setBootAddress()
  for a in list("filesystem") do
    init = try(a)
    if init then P.setBootAddress(a) break end
  end
end
if not init then
  put(1, "КПМН БИОС: нет загрузочного диска.")
  put(2, "Вставьте диск с /init.lua и нажмите клавишу.")
  repeat
    local e = P.pullSignal()
  until e == "component_added" or e == "key_down"
  P.shutdown(true)
end
return init()
