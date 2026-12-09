-- ============================================================
--  /kpmn/lib/logo.lua  -  флаг КПМН: белая 8-конечная звезда,
--  чёрный крест, зелёный лавр. Рисуется "пикселями" через
--  символ ▀ (два пикселя на ячейку).
-- ============================================================
local ui = require("ui")
local atan2 = math.atan2 or math.atan

local logo = {}

-- рисует квадрат N x N пикселей (N/2 строк) в точке x0,y0
function logo.draw(x0, y0, N)
  local gpu = ui.gpu
  local c = (N - 1) / 2
  local Rs = c * 0.62
  local Rw = c * 0.88
  local cmap = { R = ui.BG, W = ui.FG, G = ui.LAUREL, K = ui.INK }

  local function pix(px, py)
    if px < 0 or py < 0 or px >= N or py >= N then return "R" end
    local dx, dy = px - c, py - c
    local r = math.sqrt(dx * dx + dy * dy)
    local th = atan2(dy, dx)
    local f = 0.38 + 0.62 * math.abs(math.cos(4 * th)) ^ 1.6
    if r <= Rs * f then
      if (math.abs(dx) <= 1 and math.abs(dy) <= 4)
        or (math.abs(dy) <= 1 and math.abs(dx) <= 4) then
        return "K"
      end
      return "W"
    end
    if r >= Rw - 1.3 and r <= Rw + 1.3
      and math.abs(th + math.pi / 2) > 0.4
      and (px + 2 * py) % 5 ~= 0 then
      return "G"
    end
    return "R"
  end

  local rows = math.ceil(N / 2)
  for row = 0, rows - 1 do
    local t0, b0, s, sx = nil, nil, "", x0
    for px = 0, N - 1 do
      local t, b = pix(px, 2 * row), pix(px, 2 * row + 1)
      if t ~= t0 or b ~= b0 then
        if s ~= "" then
          ui.set(sx, y0 + row, s, cmap[t0], cmap[b0])
        end
        t0, b0, s, sx = t, b, "", x0 + px
      end
      s = s .. "▀"
    end
    if s ~= "" then
      ui.set(sx, y0 + row, s, cmap[t0], cmap[b0])
    end
  end
  ui.col(ui.FG, ui.BG)
  return rows
end

return logo
