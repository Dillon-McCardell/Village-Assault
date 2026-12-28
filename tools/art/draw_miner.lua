-- Draws miner_lvl1.aseprite, and miner_loaded_lvl1.aseprite with a sack of gold on his
-- back when run with --script-param loaded=1. He is a jointed figure like the Brute: each
-- frame says where his body, boots, hands and pickaxe are, and this puts them together on
-- one layer. The file is then the source of truth, so this refuses to replace it unless
-- run with --script-param force=1.
-- Run: aseprite -b --script-param out=FILE.aseprite --script tools/art/draw_miner.lua
local out = app.params.out
local LOADED = app.params.loaded == "1"
if app.fs.isFile(out) and app.params.force ~= "1" then
  error(out .. " exists. Pass --script-param force=1 to redraw it and lose hand edits.")
end

-- Shared with the Grunt, plus wood, burlap and a second skin tone. T, M and t are the team
-- colors that export_troop.lua swaps for the red team.
local COLORS = {
  { "K", "241f31" }, { "W", "f8fbff" }, { "L", "c9d2de" }, { "S", "929db0" }, { "D", "5b6478" }, { "x", "463f55" },
  { "F", "f7cfa3" }, { "f", "dfa277" }, { "a", "c9855c" }, { "P", "ef8f7c" }, { "B", "62382c" }, { "b", "a5663e" }, { "h", "c98e54" },
  { "G", "ffba49" }, { "g", "b8752a" }, { "Y", "ffe9b0" },
  { "8", "e0c493" }, { "9", "bf9c68" }, { "0", "94714a" }, { "_", "5f4630" }, -- burlap
  { "1", "24150f" }, { "2", "5b3520" }, { "3", "8d5a2f" }, { "4", "b9803f" }, { "5", "dcab5e" }, { "6", "b9a67c" }, { "7", "7c6c4d" }, -- ladder
  { "T", "57caff" }, { "M", "3b8fd6" }, { "t", "28569b" },
}
local INDEX = {}
for i, c in ipairs(COLORS) do INDEX[c[1]] = i end
-- From light to dark.
local SKIN, TEAM, LEATHER, BURLAP, SHINE = "FFfa", "TTMt", "bbBB", "8990", "WWLL"

-- Poses use his tile: x 8 to 23 and y 16 to 31, with the ground under y = 31. The frame is
-- centered on x = 16 so that it can be mirrored.
local HALF, ABOVE, BELOW = 34, 20, 16
local WIDTH, HEIGHT = HALF * 2, ABOVE + 32 + BELOW
local GROUND, NO_GROUND = 31, 60

local function round(v) return math.floor(v + 0.5) end
local function lerp(a, b, k) return a + (b - a) * k end

-- Parts ----------------------------------------------------------------------

local Part = {}
Part.__index = Part
local function part() return setmetatable({ rows = {} }, Part) end
function Part:set(x, y, ch)
  self.rows[y] = self.rows[y] or {}
  self.rows[y][x] = ch
end
function Part:get(x, y) return self.rows[y] and self.rows[y][x] end
function Part:each(f)
  for y, row in pairs(self.rows) do for x, ch in pairs(row) do f(x, y, ch) end end
end
function Part:join(other)
  other:each(function(x, y, ch) self:set(x, y, ch) end)
  return self
end

local function grid(x, y, rows)
  local p = part()
  for j, row in ipairs(rows) do
    for i = 1, #row do
      local ch = row:sub(i, i)
      if ch ~= "." then p:set(x + i - 1, y + j - 1, ch) end
    end
  end
  return p
end

local function tone(ramp, v)
  local i = v > 0.62 and 1 or (v > -0.12 and 2 or (v > -0.62 and 3 or 4))
  return ramp:sub(i, i)
end

local function blob(cx, cy, rx, ry, ramp, power)
  local p = part()
  for y = math.floor(cy - ry), math.ceil(cy + ry) do
    for x = math.floor(cx - rx), math.ceil(cx + rx) do
      local u, v = (x - cx) / rx, (y - cy) / ry
      if math.abs(u) ^ power + math.abs(v) ^ power <= 1 then
        p:set(x, y, tone(ramp, 1.02 - math.sqrt((u + 0.34) ^ 2 + (v + 0.46) ^ 2) * 1.18))
      end
    end
  end
  return p
end

local function limb(x0, y0, x1, y1, r0, r1, ramp)
  local p = part()
  local dx, dy = x1 - x0, y1 - y0
  local length, reach = dx * dx + dy * dy, math.max(r0, r1) + 1
  for y = math.floor(math.min(y0, y1) - reach), math.ceil(math.max(y0, y1) + reach) do
    for x = math.floor(math.min(x0, x1) - reach), math.ceil(math.max(x0, x1) + reach) do
      local k = length == 0 and 0 or math.max(0, math.min(1, ((x - x0) * dx + (y - y0) * dy) / length))
      local w, ux, uy = lerp(r0, r1, k), x - x0 - dx * k, y - y0 - dy * k
      if ux * ux + uy * uy <= w * w + 0.3 then p:set(x, y, tone(ramp, -(ux * 0.6 + uy * 0.8) / math.max(w, 1))) end
    end
  end
  return p
end

-- A canvas stacks parts and outlines each one. Nothing is drawn below `floor`.
local Canvas = {}
Canvas.__index = Canvas
local function canvas(floor) return setmetatable({ rows = {}, floor = floor }, Canvas) end
function Canvas:put(x, y, ch)
  if y > self.floor then return end
  self.rows[y] = self.rows[y] or {}
  self.rows[y][x] = ch
end
-- `o` moves the part by x, y. `bare` leaves the outline out, `open` only the line below.
function Canvas:add(p, o)
  o = o or {}
  local dx, dy = round(o.x or 0), round(o.y or 0)
  if not o.bare then
    p:each(function(x, y)
      for _, d in ipairs{ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
        if not p:get(x + d[1], y + d[2]) and not (o.open and d[2] == 1) then self:put(x + d[1] + dx, y + d[2] + dy, "K") end
      end
    end)
  end
  p:each(function(x, y, ch) self:put(x + dx, y + dy, ch) end)
end
-- Closes gaps of one or two pixels in the outline and drops specks.
function Canvas:tidy()
  local function solid(x, y) return self.rows[y] ~= nil and self.rows[y][x] ~= nil end
  local left, top, right, bottom = 16 - HALF, -ABOVE, 15 + HALF, 31 + BELOW
  local seen = {}
  local function key(x, y) return (y - top) * WIDTH + x - left end
  for y = top, bottom do
    for x = left, right do
      if not seen[key(x, y)] then
        local filled, stack, found, open = solid(x, y), { { x, y } }, {}, false
        seen[key(x, y)] = true
        while #stack > 0 do
          local q = table.remove(stack)
          if #found < 4 then found[#found + 1] = q end
          for _, d in ipairs{ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
            local nx, ny = q[1] + d[1], q[2] + d[2]
            if nx < left or nx > right or ny < top or ny > bottom then
              open = true
            elseif not seen[key(nx, ny)] and solid(nx, ny) == filled then
              seen[key(nx, ny)] = true
              stack[#stack + 1] = { nx, ny }
            end
          end
        end
        if #found <= 2 and not open then
          for _, q in ipairs(found) do
            self.rows[q[2]] = self.rows[q[2]] or {}
            self.rows[q[2]][q[1]] = not filled and "K" or nil
          end
        end
      end
    end
  end
end

-- The Miner ------------------------------------------------------------------

local TUNIC = { "..TTTTTTTMM..", ".TTTTTTTTMMt.", "TTTTTTTTTMMtt", "bbbbbGGbbbBBB", "TTMTTTMTTMMtt" }
local TUNIC_BACK = { "..TTTTTTTMM..", ".TTTTTTTTMMt.", "TTTTTTTTTMMtt", "bbbbbbbbbbBBB", "TTMTTTMTTMMtt" }
local HAT = { "...hbbbbbB....", "...TTTTMMt....", "...TTTTMMt....", "hhbbbbbbbbbBBB", ".BB........BBB" }
local HAT_BACK = { "....hbbbbbB...", "....TTTTMMt...", "....TTTTMMt...", "hhbbbbbbbbbBBB", ".BBB......BBB." }
local HAT_OFF = { "...hbbbbbB....", "...TTTTMMt....", "...TTTTMMt....", "hhbbbbbbbbbBBB" }
local HAT_UPSIDE_DOWN = { "BBBbbbbbbbbbhh", "....tMMTTTT...", "....tMMTTTT...", "....Bbbbbbh..." }
local FACE = { ".fFFFFFFFFf.", ".FFFFFFFFFf.", "WWFFFPPPFFWL", "WWWWWPPaWWLL", "LWWWWWWWWWLS", ".LWWWWWWWLS.", "..LWWLWWLS..", "....LWLS...." }
local ABOVE_BEARD = { ".fFFFFFFFFf.", ".FFFFFFFFFf.", "..FFFPPPFF..", "......PPa..." }
local EYE = {
  big = { "WWW", "WKW", "WWW" }, wide = { "WW", "WK", "WW" }, up = { "WK", "WW", "WW" }, down = { "WW", "WW", "WK" },
  back = { "WW", "KW", "WW" }, shut = { "ff", "KK" }, squint = { "KK" }, dot = { "WK", "WK" },
}
local MOUTH = { grin = { "KKWKK", ".KKK." }, grit = { ".....", "KWKWK" }, open = { "KKWKK", "KKKKK", ".KKK." }, shut = { ".....", ".KKK." } }
local FIST = { "FFf", "Fff", "ffa" }
local BOOT = { "bbB.", "BBBB" }
local STAR = { ".G.", "GWG", ".G." }
local LADDER = {
  "14321......14321", "1432111111114321", "1667155554416671", "1766143333317661", "1667122222216671", "1432111111114321",
  "14321......14321", "14321......14321", "14321......14321", "1432111111114321", "1667155554416671", "1766143333317661",
  "1667122222216671", "1432111111114321", "14321......14321", "14321......14321",
}

-- What a frame can say. Positions are in his tile unless noted.
--   ms            how long it lasts
--   ox, oy        where he is drawn, from the tile he stands in
--   x, b          his body, from standing still; b > 0 is lower
--   hx, h         his head, from his body
--   tx, ty        his hat, from his head. nohat takes it off
--   e, e2, m      his near eye, far eye and mouth
--   nf, ff        near and far boot: forward and up. Seen from behind, where they are
--   pk            the pickaxe: x, y of its head and the angle of its handle, with L its
--                 length and S half its head's width. pl puts it behind his "back", behind
--                 his head but before his "torso", or in "front"
--   nh, fh        near and far hand, at x, y or u pixels up the handle. front says whether
--                 the arm is in front of his face; otherwise it depends on where it reaches
--   back, sling   seen from behind, with the pickaxe hanging on his back
--   low           his boots may hang below the ground
--   lie, turn     lying on his back; turned head over heels by quarters
--   arc, sweep    the streak a swing leaves: around x, y at a radius, from angle to angle
--   rays          short straight streaks
--   hat           his hat by itself, at x, y, and whether it is upside down
--   dropped, dust, stars, piece   a pickaxe on the ground, dust, stars, a piece of ladder

local function butt(k)
  local a, length = math.rad(k[3]), k.L or 14
  return k[1] - length * math.cos(a), k[2] - length * math.sin(a), math.cos(a), math.sin(a)
end

-- The pickaxe from the end of its handle, pointing along (dx, dy).
local function add_pickaxe(c, x, y, dx, dy, length, span, bright)
  local lit_end = (-dx * 0.5 - dy * 0.85) >= 0 and 1 or -1
  local lit_side = (dy * 0.5 - dx * 0.85) >= 0 and 1 or -1
  local handle, head, reach = part(), part(), length + span + 4
  local curve = bright and 0.07 or 0.065
  for py = math.floor(y - reach), math.ceil(y + reach) do
    for px = math.floor(x - reach), math.ceil(x + reach) do
      local u, v = (px - x) * dx + (py - y) * dy, -(px - x) * dy + (py - y) * dx
      if u >= -0.5 and u <= length + 2.2 and v > -1.01 and v <= 0.99 then handle:set(px, py, v * lit_side >= 0 and "b" or "B") end
      local out = math.abs(v)
      local middle, thick = length - v * v * curve, 1.55 * (1 - (out / (span + 0.6)) ^ 1.6 * 0.62)
      if out <= span + 0.3 and math.abs(u - middle) <= thick then
        local q = (u - middle) / thick * lit_end
        local ch = q > 0.25 and "L" or (q > -0.45 and "S" or "D")
        if out > span - 1.4 then ch = q > -0.2 and "W" or "L" end
        head:set(px, py, bright and ({ S = "L", D = "S" })[ch] or ch)
      end
      if out <= 1.6 and u >= length - 1.7 and u <= length + 1.8 then head:set(px, py, (bright or v * lit_side > 0) and "D" or "x") end
    end
  end
  c:add(handle)
  c:add(head)
end

local function add_tool(c, f)
  if not f.pk then return end
  local x, y, dx, dy = butt(f.pk)
  add_pickaxe(c, x, y, dx, dy, f.pk.L or 14, f.pk.S or 6.5)
end

local function hand_at(f, h)
  if not h.u then return h[1], h[2] end
  local x, y, dx, dy = butt(f.pk)
  return x + dx * h.u, y + dy * h.u
end

local function add_fist(c, x, y) c:add(grid(round(x) - 1, round(y) - 1, FIST)) end

local function add_arm(c, sx, sy, hx, hy)
  local mx, my = lerp(sx, hx, 0.55), lerp(sy, hy, 0.55)
  c:add(limb(mx, my, hx, hy, 1.3, 1.2, SKIN):join(limb(sx, sy, mx, my, 1.8, 1.5, TEAM)):join(grid(round(hx) - 1, round(hy) - 1, FIST)))
end

-- Streaks, dust and loose things. Most belong behind him.
local function add_streak(c, cx, cy, rx, ry, from, to)
  local p = part()
  for i = 0, 70 do
    local k = i / 70
    local a = math.rad(lerp(from, to, k))
    for w = 0, 0.3 + 2.5 * k, 0.5 do
      p:set(round(cx + (rx - (ry == rx and w or 0)) * math.cos(a)), round(cy + (ry - w) * math.sin(a)), w < 1.25 * k and "W" or "L")
    end
  end
  c:add(p, { bare = true })
end
local function add_behind(c, f)
  if f.arc then add_streak(c, f.arc[1], f.arc[2], f.arc[3], f.arc[3], f.arc[4], f.arc[5]) end
  for _, q in ipairs(f.rays or {}) do c:add(limb(q[1], q[2], q[3], q[4], 0.2, 0.2, SHINE), { bare = true }) end
  if f.piece then c:add(grid(8, 16, LADDER), { x = f.piece[1], y = f.piece[2], bare = true }) end
  if f.dropped then
    local x, y, a = f.dropped[1], f.dropped[2], math.rad(f.dropped[3])
    add_pickaxe(c, x, y, math.cos(a), math.sin(a), 14, 6)
  end
  local puffs = ({ { { 2, 29, 1.6 }, { 25, 29, 1.4 } }, { { 0, 28, 2 }, { 27, 28, 1.8 } }, { { -2, 27, 1.4 }, { 29, 27, 1.2 } } })[f.dust]
  for _, q in ipairs(puffs or {}) do c:add(blob(q[1], q[2], q[3], q[3], BURLAP, 2), { bare = true }) end
end
local function add_in_front(c, f)
  if f.sweep then add_streak(c, f.sweep[1], 22, f.sweep[2], 7, f.sweep[3], f.sweep[4]) end
  if f.hat then c:add(grid(f.hat[1], f.hat[2], f.hat[3] and HAT_UPSIDE_DOWN or HAT_OFF)) end
  for _, q in ipairs(f.stars or {}) do c:add(grid(q[1], q[2], STAR)) end
end

-- The sack is one piece of cloth. The bag hangs down his back, and its neck runs over his
-- shoulder to the fist on his chest. With both hands busy, only the bag shows behind him.
local function add_sack(c, bx, by, sway, over_shoulder)
  local drop = sway * 0.6
  local p = blob(3.4 + bx, 26 + by + drop, 5, 4.6, BURLAP, 2.4):join(limb(4.6 + bx, 23 + by + drop, 8.4 + bx, 21.8 + by, 3, 1.9, BURLAP))
  if over_shoulder then p:join(limb(8.4 + bx, 21.8 + by, 12.4 + bx, 25.4 + by, 1.7, 1.2, BURLAP)) end
  local down = by + round(drop)
  for _, q in ipairs{ { 8, 23 }, { 7, 24 }, { 7, 25 }, { 6, 26 }, { 6, 27 }, { 6, 22 }, { 5, 23 }, { 4, 24 }, { 4, 25 }, { 3, 26 }, { 3, 22 }, { 2, 23 }, { 1, 24 }, { 1, 25 } } do
    if p:get(q[1] + bx, q[2] + down) then p:set(q[1] + bx, q[2] + down, "0") end
  end
  for _, q in ipairs{ { 1, 28, "g" }, { 2, 28, "G" }, { 3, 28, "Y" }, { 3, 29, "g" }, { 4, 28, "G" } } do p:set(q[1] + bx, q[2] + down, q[3]) end
  c:add(p)
  if over_shoulder then
    c:add(grid(13 + bx, 27 + by, { "89.", "990", ".0_" }))
    add_fist(c, 12 + bx, 25 + by)
  end
end
local function add_sack_from_behind(c, bx, by)
  local p = blob(12.5 + bx, 26 + by, 4.6, 4.4, BURLAP, 2.3):join(limb(12 + bx, 23 + by, 10 + bx, 20 + by, 2.2, 1.3, BURLAP))
  for _, q in ipairs{ { 11, 23 }, { 11, 24 }, { 10, 25 }, { 10, 26 }, { 13, 24 }, { 14, 25 }, { 14, 26 } } do p:set(q[1] + bx, q[2] + by, "0") end
  p:set(12 + bx, 28 + by, "G")
  p:set(13 + bx, 28 + by, "g")
  c:add(p)
end

local function make_face(f, rows)
  local p = grid(10, 21, rows)
  local e, e2 = f.e or "wide", f.e2 or "squint"
  if rows == FACE then p:join(grid(13, 25, MOUTH[f.m or "grin"])) end
  local small = { shut = true, squint = true, dot = true }
  p:join(grid(e == "big" and 12 or 13, small[e] and 22 or 21, EYE[e]))
  p:join(grid(18, small[e2] and 22 or 21, EYE[e2]))
  return p
end

local function draw_front(f, floor)
  local c = canvas(floor)
  local bx, by = f.x or 0, f.b or 0
  local head = { x = bx + (f.hx or 0), y = 1 + by + (f.h or 0) }
  local hat = { x = head.x + (f.tx or 0), y = head.y + (f.ty or 0), open = true }
  local nf, ff, layer = f.nf or { 0, 0 }, f.ff or { 0, 0 }, f.pl or "back"
  local function add_arms(behind_head)
    for _, q in ipairs{ { f.fh, 20.5 }, { f.nh, 10.5 } } do
      if q[1] then
        local hx, hy = hand_at(f, q[1])
        local crosses = q[2] < 15 and hx > 12 + bx or q[2] > 15 and hx < 19 + bx
        local behind = q[1].front == false or q[1].front == nil and (hy < 24.5 + by or crosses)
        if behind == behind_head then add_arm(c, q[2] + bx, 26.3 + by, hx, hy) end
      end
    end
  end
  if layer == "back" then add_tool(c, f) end
  add_behind(c, f)
  if f.sack == "behind" then add_sack(c, bx, by, 0, false) end
  c:add(grid(round(17 + ff[1]), 29 - round(ff[2]), BOOT))
  c:add(grid(round(10 + nf[1]), 29 - round(nf[2]), BOOT))
  local tunic = part()
  grid(9 + bx, 24 + by, TUNIC):each(function(x, y, ch) if y <= 29 then tunic:set(x, y, ch) end end)
  c:add(tunic, { open = true })
  if layer == "torso" then add_tool(c, f) end
  add_arms(true)
  if not f.nh and f.sack ~= "over shoulder" then
    c:add(grid(7, 24, { ".TTM.", "TTTMt", "TTMMt", "MMtt.", ".FFf.", ".Ffa." }), { x = bx, y = by })
  end
  if f.nohat or (f.ty or 0) < -1 then c:add(grid(11, 18, { "..WWWWWL..", ".WWWWWWWL.", "WWFFFFFFWL" }), { x = head.x, y = head.y, open = true }) end
  c:add(make_face(f, FACE), head)
  if not f.nohat then c:add(grid(9, 17, HAT), hat) end
  if layer == "front" then
    -- Never across his face.
    add_tool(c, f)
    c:add(make_face(f, ABOVE_BEARD), { x = head.x, y = head.y, bare = true })
    if not f.nohat then c:add(grid(9, 17, HAT), hat) end
  end
  if f.nh and f.nh.front == nil and f.nh.u then
    -- That arm is behind his beard. Its shoulder still shows.
    if f.low then
      c:add(grid(9, 25, { ".TM", "TTM", "TMt", ".tt" }), { y = by })
    else
      c:add(grid(8, 25, { ".TM.", "TTMt", "TMMt", ".tt." }), { x = bx, y = by })
    end
  end
  add_arms(false)
  if layer == "front" then
    for _, h in ipairs{ f.fh, f.nh } do if h.u then add_fist(c, hand_at(f, h)) end end
  end
  if f.sack == "over shoulder" then add_sack(c, bx, by, f.sway or 0, true) end
  add_in_front(c, f)
  return c
end

local function draw_back(f, floor)
  local c = canvas(floor)
  local bx, by = f.x or 0, f.b or 0
  local head = { x = bx + (f.hx or 0), y = 1 + by + (f.h or 0) }
  add_behind(c, f)
  for _, q in ipairs{ { f.nf, 12 }, { f.ff, 18 } } do
    c:add(limb(q[2] + bx + 0.5, 28 + by, q[1][1] + 1, q[1][2], 1.2, 1.2, LEATHER))
    c:add(grid(round(q[1][1]), round(q[1][2]), { "bbB", "BBB" }))
  end
  local function add_arms(behind_head)
    for _, q in ipairs{ { f.nh, 10.5 }, { f.fh, 20.5 } } do
      local hx, hy = hand_at(f, q[1])
      if (hy < 25 + by and not (q[1].front or hx > 21 + bx)) == behind_head then add_arm(c, q[2] + bx, 26 + by, hx, hy) end
    end
  end
  add_arms(true)
  c:add(grid(9, 24, TUNIC_BACK), { x = bx, y = by })
  c:add(grid(10, 21, { ".WWWWWWWWLL.", ".WWWWWWWWLL.", ".LWLWWLWLLS.", "..FFfffffa.." }), head)
  if f.sack then add_sack_from_behind(c, bx, by) end
  if f.sling then
    local a = math.rad(97)
    add_pickaxe(c, 17.5 + bx, 15 + by + (f.h or 0), math.cos(a), math.sin(a), 13.2, 6, true)
  end
  c:add(grid(9, 17, HAT_BACK), { x = head.x + (f.tx or 0), y = head.y + (f.ty or 0), open = true })
  if not f.sling then add_tool(c, f) end
  add_arms(false)
  add_in_front(c, f)
  return c
end

local function draw_lying(f, floor)
  local c = canvas(floor)
  local at = { x = f.x or 0, y = f.y or 0 }
  add_behind(c, f)
  c:add(grid(20, 27, f.toe and { "...BB", "bbBBB", "bbbBB", "bbBB." } or { "..BB.", "bbBBb", "bbbBB", "bbbBB" }), at)
  c:add(grid(10, 25, { ".TTTTTT...", "TTTTTTTTM..", "TTTGTTTTTM.", "TTTGTTTTTM.", "MMMbMMMMtt.", "MMtbMtttt.." }), at)
  c:add(grid(3, 23, { "...PPWWW...", "..FPPWWWWW.", ".FFFWWWWWWL", "WFFFWWWWWLL", "WFFFWWWWLL.", "WWFFWWWLL..", ".WWWWWLL..." }), at)
  c:add(grid(5, 25, { "K", ".", "K" }), { x = at.x, y = at.y, bare = true })
  if f.arm ~= false then c:add(grid(13, 28, { "TTFFf", "TMFfa" }), at) end
  add_in_front(c, f)
  return c
end

-- Head over heels: a whole pose turned a quarter around the middle of his body.
local function draw_turned(f, floor)
  local pose = {}
  for k, v in pairs(f) do pose[k] = v end
  pose.hat = nil
  local c = canvas(NO_GROUND)
  for y, row in pairs(draw_front(pose, floor).rows) do
    for x, ch in pairs(row) do c:put(y - 8, 39 - x, ch) end
  end
  add_in_front(c, f)
  return c
end

-- Poses -----------------------------------------------------------------------

-- Climbing takes one frame per pixel. A planted hand or boot drops 1 px in each, so it
-- stays where it is on the ladder.
local function climbing(on_top)
  local frames = {}
  for i = 0, 15 do
    local function reach(k)
      k = k % 16
      return k < 9 and k or (16 - k) * 8 / 7
    end
    local f = {
      ms = 31.25, back = true, low = true, sling = true,
      nh = { 8, 14 + reach(i) }, fh = { 22, 14 + reach(i + 8) }, nf = { 11, 24 + reach(i + 8) }, ff = { 17, 24 + reach(i) },
      hx = (i > 2 and i < 8) and -1 or ((i > 9 and i < 15) and 1 or 0), ty = i % 8 == 7 and -1 or 0,
    }
    if on_top then
      -- There is nothing above to hold, so he pushes down on the last of it.
      for _, h in ipairs{ f.nh, f.fh } do h[2] = math.min(29, math.max(h[2], 17 + i)) end
    end
    frames[#frames + 1] = f
  end
  return frames
end

local ANIMATIONS = {
  { "idle", {
    { ms=620, pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=280, b=1, pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=520, b=1, e="big", pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=240, b=1, pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=260, pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=120, e="shut", pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=500, pk={2,23,187,L=25}, fh={22,27,front=true} },
  } },
  { "walk", {
    { ms=62.5, pk={2,23,187,L=25}, fh={22,27,front=true}, nf={4,0}, ff={-4,1} },
    { ms=62.5, b=-1, pk={2,22,187,L=25}, fh={22,26,front=true}, nf={2,0}, ff={-2,2} },
    { ms=62.5, b=-1, pk={2,23,187,L=25}, fh={22,26,front=true}, nf={0,0}, ff={0,2} },
    { ms=62.5, ty=-1, pk={2,24,187,L=25}, fh={22,27,front=true}, nf={-2,0}, ff={2,1} },
    { ms=62.5, pk={2,23,187,L=25}, fh={22,27,front=true}, nf={-2,1}, ff={2,0} },
    { ms=62.5, b=-1, pk={2,22,187,L=25}, fh={22,26,front=true}, nf={0,2}, ff={0,0} },
    { ms=62.5, b=-1, pk={2,23,187,L=25}, fh={22,26,front=true}, nf={2,2}, ff={-2,0} },
    { ms=62.5, ty=-1, pk={2,24,187,L=25}, fh={22,27,front=true}, nf={4,1}, ff={-4,0} },
    { ms=62.5, pk={2,23,187,L=25}, fh={22,27,front=true}, nf={4,0}, ff={-4,1} },
    { ms=62.5, b=-1, e="big", pk={2,22,187,L=25}, fh={22,26,front=true}, nf={2,0}, ff={-2,2} },
    { ms=62.5, b=-1, e="big", pk={2,23,187,L=25}, fh={22,26,front=true}, nf={0,0}, ff={0,2} },
    { ms=62.5, ty=-1, e="big", pk={2,24,187,L=25}, fh={22,27,front=true}, nf={-2,0}, ff={2,1} },
    { ms=62.5, pk={2,23,187,L=25}, fh={22,27,front=true}, nf={-2,1}, ff={2,0} },
    { ms=62.5, b=-1, pk={2,22,187,L=25}, fh={22,26,front=true}, nf={0,2}, ff={0,0} },
    { ms=62.5, b=-1, pk={2,23,187,L=25}, fh={22,26,front=true}, nf={2,2}, ff={-2,0} },
    { ms=62.5, ty=-1, pk={2,24,187,L=25}, fh={22,27,front=true}, nf={4,1}, ff={-4,0} },
  } },
  { "attack", {
    { ms=90, x=2, b=1, hx=1, e="shut", m="grit", pl="torso", pk={32,21,-22,L=13}, nh={u=1.5}, fh={u=6}, ff={3,0}, sweep={15,17,120,10} },
    { ms=110, x=2, b=1, hx=1, m="grit", pl="torso", pk={32,22,-15,L=13}, nh={u=1.5}, fh={u=6}, ff={3,0} },
    { ms=100, x=1, b=1, m="shut", pl="torso", pk={27,23,-30,L=11}, nh={u=1.5}, fh={u=6} },
    { ms=100, b=1, m="shut", pl="front", pk={15,26,-90,L=3,S=5.5}, nh={12,28,front=true}, fh={17,28,front=true} },
    { ms=120, b=1, hx=-1, e="squint", m="grit", pl="torso", pk={-1,23.5,-176,L=13}, nh={u=5}, fh={u=0,front=true} },
    { ms=340, x=-1, b=1, hx=-1, e="squint", m="grit", pl="torso", pk={-2,23.5,-177,L=13}, nh={u=5}, fh={u=0,front=true} },
    { ms=60, b=1, e="big", m="open", pl="front", pk={14,26,-90,L=3,S=5.5}, nh={12,28,front=true}, fh={17,28,front=true}, sweep={15,17,185,95} },
    { ms=80, x=1, b=1, e="big", m="open", pl="torso", pk={28,22,-28,L=12}, nh={u=1.5}, fh={u=6}, ff={2,0}, sweep={15,17,160,30} },
  } },
  { "attack_up", {
    { ms=90, x=2, b=-1, hx=1, e="up", e2="up", m="open", pl="torso", pk={31,8,-50,L=17}, nh={u=1}, fh={u=6}, nf={0,1}, ff={2,0} },
    { ms=100, x=2, hx=1, e="up", e2="up", m="grit", pl="torso", pk={30,9,-50,L=17}, nh={u=1}, fh={u=6}, ff={2,0} },
    { ms=120, b=1, e="up", m="shut", pl="torso", pk={26,13,-48,L=16}, nh={u=1}, fh={u=6} },
    { ms=440, x=-2, b=3, hx=-1, e="up", e2="squint", m="grit", pl="torso", pk={22,18,-44,L=15}, nh={u=1}, fh={u=6}, nf={-3,0} },
    { ms=80, x=-2, b=3, hx=-1, e="up", e2="squint", m="grit", pl="torso", pk={21,19,-44,L=15}, nh={u=1}, fh={u=6}, nf={-3,0} },
    { ms=170, x=1, e="big", m="open", pl="torso", pk={28,11,-49,L=17}, nh={u=1}, fh={u=6}, ff={2,0}, rays={{8,22,16,13},{12,26,20,17},{16,30,24,21}} },
  } },
  { "attack_down", {
    { ms=90, x=2, b=2, hx=2, e="shut", m="grit", low=true, pl="torso", pk={32,30,14,L=16}, nh={u=2}, fh={u=7}, ff={3,0}, arc={17,26,19,-45,10} },
    { ms=120, x=2, b=2, hx=2, e="down", m="grit", low=true, pl="torso", pk={32,31,16,L=16}, nh={u=2}, fh={u=7}, ff={3,0} },
    { ms=100, x=1, b=1, hx=1, e="down", m="shut", low=true, pl="torso", pk={29,20,-30}, nh={u=1.5}, fh={u=6}, ff={3,0} },
    { ms=100, e="down", m="shut", low=true, pl="torso", pk={17,8,-88}, nh={u=1.5}, fh={u=6}, ff={2,0} },
    { ms=430, x=-1, e="down", m="open", low=true, pl="torso", pk={6,12,-130}, nh={u=1.5}, fh={u=6}, nf={-2,0}, ff={3,1} },
    { ms=70, e="big", m="open", low=true, pl="torso", pk={16,7,-94}, nh={u=1.5}, fh={u=6}, ff={3,1}, arc={13,22,15,-140,-94} },
    { ms=90, x=2, b=1, hx=1, e="big", m="open", low=true, pl="torso", pk={30,17,-40}, nh={u=1.5}, fh={u=6}, ff={3,0}, arc={16,24,18,-120,-38} },
  } },
  { "ladder_up", {
    { ms=90, back=true, low=true, pk={21,4,-86,L=16}, nh={8,16}, fh={u=1.5,front=true}, nf={11,29}, ff={17,29} },
    { ms=110, back=true, low=true, pk={21,5,-86,L=16}, nh={8,16}, fh={u=1.5,front=true}, nf={11,29}, ff={17,29} },
    { ms=120, b=1, back=true, low=true, pk={22,9,-84,L=15}, nh={8,17}, fh={u=1.5,front=true}, nf={11,29}, ff={17,29} },
    { ms=440, b=3, back=true, low=true, pk={22,13,-84,L=14}, nh={8,18}, fh={u=1.5,front=true}, nf={11,29}, ff={17,29} },
    { ms=80, b=3, back=true, low=true, pk={22,14,-84,L=14}, nh={8,18}, fh={u=1.5,front=true}, nf={11,29}, ff={17,29} },
    { ms=160, b=1, back=true, low=true, pk={21,8,-86,L=15}, nh={8,17}, fh={u=1.5,front=true}, nf={11,29}, ff={17,29}, rays={{16,15,16,23},{26,16,26,24}} },
  } },
  { "ladder_down", {
    { ms=90, b=1, back=true, low=true, pk={20,37,96,L=13}, nh={8,16}, fh={u=1,front=true}, nf={11,29}, ff={17,29}, arc={22,26,12,-10,95} },
    { ms=120, b=1, back=true, low=true, pk={20,36,96,L=13}, nh={8,16}, fh={u=1,front=true}, nf={11,29}, ff={17,29} },
    { ms=120, back=true, low=true, pk={26,30,60,L=11}, nh={8,15}, fh={u=1,front=true}, nf={11,29}, ff={17,29} },
    { ms=440, b=-1, back=true, low=true, pk={24,10,-80,L=13}, nh={8,15}, fh={u=1,front=true}, nf={11,29}, ff={17,29} },
    { ms=80, b=-1, back=true, low=true, pk={24,10,-80,L=13}, nh={8,15}, fh={u=1,front=true}, nf={11,29}, ff={17,29} },
    { ms=150, back=true, low=true, pk={29,25,10,L=11}, nh={8,15}, fh={u=1,front=true}, nf={11,29}, ff={17,29}, arc={20,24,13,-80,20} },
  } },
  { "hurt", {
    { ms=80, x=-2, hx=-2, ty=-3, e="shut", e2="shut", m="open", pl="back", pk={5,19,-135,L=15}, nh={5,24,front=true}, fh={24,23,front=true}, nf={-1,0}, ff={1,1} },
    { ms=90, x=-1, hx=-1, ty=-4, e="shut", e2="shut", m="grit", pl="back", pk={5,19,-135,L=15}, nh={6,26,front=true}, fh={23,26,front=true} },
    { ms=90, ty=-1, e="squint", e2="squint", m="grit", pl="back", pk={5,19,-135,L=15} },
  } },
  { "death", {
    { ms=110, x=-1, hx=-1, ty=-1, e="shut", e2="shut", m="open", pk={1,23,187,L=25}, fh={21,27,front=true} },
    { ms=90, x=-3, hx=-2, b=1, ty=-2, e="shut", e2="shut", m="open", pk={0,24,187,L=25}, fh={20,28,front=true}, ff={2,2} },
    { ms=60, x=-3, y=-4, lie=true, hat={3,12}, dropped={9,27,187} },
    { ms=70, x=-3, lie=true, hat={3,10}, dropped={9,29.5,187}, dust=1 },
    { ms=70, x=-3, lie=true, hat={3,9}, dropped={9,29.5,187}, dust=2 },
    { ms=70, x=-3, lie=true, hat={2,9}, dropped={9,29.5,187}, dust=3 },
    { ms=90, x=-3, lie=true, hat={1,10}, dropped={9,29.5,187} },
    { ms=90, x=-3, lie=true, hat={-1,12}, dropped={9,29.5,187} },
    { ms=90, x=-3, lie=true, hat={-3,14}, dropped={9,29.5,187} },
    { ms=90, x=-3, lie=true, hat={-4,16}, dropped={9,29.5,187} },
    { ms=90, x=-3, lie=true, hat={-4,18}, dropped={9,29.5,187} },
    { ms=450, x=-3, lie=true, hat={-2,20}, dropped={9,29.5,187} },
  } },
  { "climb", {
    { ms=130, x=-2, b=1, e="up", e2="up", m="grit", pl="torso", pk={9,9,-118}, nh={u=1.5}, fh={u=6} },
    { ms=60, x=-1, m="open", pl="torso", pk={18,3,-80}, nh={u=1.5}, fh={u=6} },
    { ms=110, b=1, e="shut", m="grit", pl="torso", pk={24,9.5,-50,L=14}, nh={u=1.5}, fh={u=6} },
    { ms=70, oy=-3, m="grit", pl="torso", pk={24,12.5,-46,L=14}, nh={u=1.5}, fh={u=6}, nf={0,-2}, ff={1,1} },
    { ms=70, oy=-6, m="grit", pl="torso", pk={24,15.5,-40,L=14}, nh={u=1.5}, fh={u=6}, nf={-1,0}, ff={3,3} },
    { ms=70, oy=-9, e="shut", m="grit", pl="torso", pk={24,19,-34,L=13}, nh={u=1.5}, fh={u=6}, nf={2,3}, ff={0,-1} },
    { ms=70, oy=-12, m="grit", pl="torso", pk={25,22,-28,L=12}, nh={u=1.5}, fh={u=6}, nf={-1,-1}, ff={3,2} },
    { ms=80, ox=2, oy=-15, m="grit", pl="torso", pk={24,25,-24,L=12}, nh={u=1.5}, fh={u=6}, nf={0,0}, ff={4,1} },
    { ms=90, ox=8, oy=-16, b=2, m="grit", pl="torso", pk={20,25,-35,L=13}, nh={u=1.5}, fh={u=6} },
    { ms=70, ox=12, oy=-16, m="open", pl="torso", pk={14,5,-95}, nh={u=1.5}, fh={u=6} },
    { ms=80, ox=15, oy=-16, m="grin", pl="torso", pk={5,14,-145,L=16}, nh={u=1.5}, fh={u=6} },
    { ms=100, ox=16, oy=-16, pk={2,23,187,L=25}, fh={22,27,front=true} },
  } },
  { "roll", {
    { ms=120, ox=4, b=1, e="down", pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=110, ox=8, b=2, e="down", m="grit", pk={2,25,187,L=25}, fh={22,28,front=true} },
    { ms=70, ox=13, oy=-3, e="big", m="open", pk={2,23,187,L=25}, fh={22,27,front=true}, nf={0,1}, ff={3,3} },
    { ms=70, ox=16, oy=-1, ty=-1, e="big", m="open", pk={2,23,187,L=25}, fh={22,27,front=true}, nf={-1,2}, ff={2,2} },
    { ms=60, ox=16, oy=6, ty=-3, e="big", m="open", pk={2,23,187,L=25}, fh={22,27,front=true}, nf={-1,0}, ff={1,0} },
    { ms=50, ox=16, oy=12, ty=-4, e="big", m="open", pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=100, ox=16, oy=16, b=3, ty=-4, e="shut", m="grit", pk={2,25,182,L=25}, fh={22,29,front=true} },
    { ms=90, ox=16, oy=16, b=2, e="shut", m="grit", pk={2,25,185,L=25}, fh={22,28,front=true} },
    { ms=120, ox=16, oy=16, b=1, pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=210, ox=16, oy=16, pk={2,23,187,L=25}, fh={22,27,front=true} },
  } },
  { "fall", {
    { ms=60, ty=-5, e="big", e2="wide", m="open", pl="back", pk={5,19,-135,L=15}, nh={9,11,front=false}, fh={22,17,front=false}, nf={-1,2}, ff={1,0} },
    { ms=60, ty=-6, e="big", e2="wide", m="open", pl="back", pk={5,19,-135,L=15}, nh={9,14,front=false}, fh={22,13,front=false}, nf={-1,0}, ff={1,3} },
    { ms=60, ty=-6, e="big", e2="wide", m="open", low=true, pl="back", pk={5,19,-135,L=15}, nh={9,17,front=false}, fh={22,11,front=false}, nf={0,-1}, ff={1,2} },
    { ms=60, ty=-5, e="big", e2="wide", m="open", low=true, pl="back", pk={5,19,-135,L=15}, nh={9,14,front=false}, fh={22,14,front=false}, nf={-2,1}, ff={1,-1} },
  } },
  { "land", {
    { ms=80, b=4, ty=-9, e="shut", e2="shut", m="grit", pl="back", pk={5,19,-135,L=15}, nh={9,29,front=true}, fh={22,29,front=true}, nf={-1,0}, ff={1,0} },
    { ms=80, b=4, ty=-5, e="shut", e2="shut", m="grit", pl="back", pk={5,19,-135,L=15}, nh={9,29,front=true}, fh={22,29,front=true}, nf={-1,0}, ff={1,0} },
    { ms=80, b=3, ty=1, e="dot", e2="shut", m="shut", pl="back", pk={5,19,-135,L=15}, nh={9,29,front=true}, fh={22,29,front=true}, nf={-1,0}, ff={1,0} },
    { ms=100, b=1, e="big", m="shut", pl="back", pk={5,19,-135,L=15} },
    { ms=100, pl="back", pk={5,19,-135,L=15} },
  } },
  { "arrive", {
    { ms=60, oy=-9, e="big", m="open", nohat=true, pk={2,23,187,L=25}, fh={22,27,front=true}, nf={0,2}, ff={0,2} },
    { ms=60, oy=-4, e="big", m="open", nohat=true, pk={2,23,187,L=25}, fh={22,27,front=true}, nf={0,1}, ff={0,1} },
    { ms=100, b=3, e="shut", e2="shut", m="grit", nohat=true, pk={2,25,183,L=25}, fh={22,29,front=true} },
    { ms=70, b=1, e="up", e2="up", m="shut", nohat=true, pk={2,23,187,L=25}, fh={22,27,front=true}, hat={9,-2} },
    { ms=70, e="up", e2="up", m="shut", nohat=true, pk={2,23,187,L=25}, fh={22,27,front=true}, hat={9,6} },
    { ms=60, ty=-3, e="up", e2="up", m="shut", pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=80, b=1, ty=1, e="shut", e2="shut", m="shut", pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=180, pk={2,23,187,L=25}, fh={22,27,front=true} },
  } },
  { "cheer", {
    { ms=120, b=2, e="up", e2="up", m="open", pl="back", pk={5,19,-135,L=15}, nh={9,18,front=false}, fh={22,18,front=false} },
    { ms=80, b=-1, e="up", e2="up", m="open", nohat=true, pl="back", pk={5,19,-135,L=15}, nh={9,14,front=false}, fh={22,14,front=false}, hat={9,7} },
    { ms=80, b=-1, e="up", e2="up", m="open", nohat=true, pl="back", pk={5,19,-135,L=15}, nh={9,14,front=false}, fh={22,14,front=false}, hat={9,0} },
    { ms=80, oy=-3, e="up", e2="up", m="open", nohat=true, pl="back", pk={5,19,-135,L=15}, nh={9,14,front=false}, fh={22,14,front=false}, nf={0,2}, ff={0,2}, hat={9,-2,true} },
    { ms=80, oy=-3, e="up", e2="up", m="open", nohat=true, pl="back", pk={5,19,-135,L=15}, nh={9,14,front=false}, fh={22,14,front=false}, nf={0,2}, ff={0,2}, hat={9,-4} },
    { ms=80, oy=-3, e="up", e2="up", m="open", nohat=true, pl="back", pk={5,19,-135,L=15}, nh={9,14,front=false}, fh={22,14,front=false}, nf={0,2}, ff={0,2}, hat={9,-4} },
    { ms=80, oy=-3, e="up", e2="up", m="open", nohat=true, pl="back", pk={5,19,-135,L=15}, nh={9,14,front=false}, fh={22,14,front=false}, nf={0,2}, ff={0,2}, hat={9,-2,true} },
    { ms=80, b=-1, e="up", e2="up", m="open", nohat=true, pl="back", pk={5,19,-135,L=15}, nh={9,14,front=false}, fh={22,14,front=false}, hat={9,0} },
    { ms=80, e="up", e2="up", m="open", nohat=true, pl="back", pk={5,19,-135,L=15}, nh={9,14,front=false}, fh={22,14,front=false}, hat={9,8} },
    { ms=140, b=1, e="shut", e2="shut", m="open", pl="back", pk={5,19,-135,L=15}, nh={9,18,front=false}, fh={22,18,front=false} },
    { ms=300, m="open", pl="back", pk={5,19,-135,L=15} },
  } },
  { "sulk", {
    { ms=500, b=4, h=-2, e="squint", e2="squint", m="shut", pl="back", pk={29,18,-93,L=12}, nh={13,29,front=true}, fh={21,29,front=true}, nf={3,0}, ff={6,0} },
    { ms=130, b=4, h=-2, e="shut", e2="shut", m="shut", pl="back", pk={29,18,-93,L=12}, nh={13,29,front=true}, fh={21,29,front=true}, nf={3,0}, ff={6,0} },
    { ms=400, b=4, h=-2, e="squint", e2="squint", m="shut", pl="back", pk={29,18,-93,L=12}, nh={13,29,front=true}, fh={21,29,front=true}, nf={3,0}, ff={6,0} },
    { ms=250, b=4, h=-3, e="up", e2="up", m="shut", pl="back", pk={29,18,-93,L=12}, nh={13,29,front=true}, fh={21,29,front=true}, nf={3,0}, ff={6,0} },
    { ms=250, b=4, h=-1, e="shut", e2="shut", m="open", pl="back", pk={29,18,-93,L=12}, nh={13,29,front=true}, fh={21,29,front=true}, nf={3,0}, ff={6,0} },
  } },
  { "knocked", {
    { ms=110, x=-1, b=1, hx=-1, ty=-3, e="big", e2="wide", m="open", pl="back", pk={5,19,-135,L=15}, nh={5,21,front=false}, fh={25,21,front=false}, nf={4,3}, ff={7,4} },
    { ms=110, b=2, ty=-4, e="big", e2="wide", m="open", pl="back", pk={5,19,-135,L=15}, nh={5,19,front=false}, fh={25,19,front=false}, nf={4,3}, ff={7,4} },
    { ms=120, b=3, ty=-4, e="big", e2="wide", m="open", pl="back", pk={5,19,-135,L=15}, nh={5,22,front=false}, fh={25,22,front=false}, nf={4,2}, ff={7,3} },
  } },
  { "slam", {
    { ms=80, b=4, ty=-3, e="shut", e2="shut", m="grit", pl="back", pk={5,19,-135,L=15}, nh={6,29,front=true}, fh={22,29,front=true}, nf={3,1}, ff={7,1} },
    { ms=70, b=3, ty=-2, e="shut", e2="shut", m="grit", pl="back", pk={5,19,-135,L=15}, nh={6,29,front=true}, fh={22,29,front=true}, nf={3,1}, ff={7,1} },
    { ms=70, b=4, e="shut", e2="shut", m="shut", pl="back", pk={5,19,-135,L=15}, nh={6,29,front=true}, fh={22,29,front=true}, nf={3,1}, ff={7,1} },
  } },
  { "lie", {
    { ms=180, b=4, hx=-1, tx=-1, e="squint", e2="wide", m="shut", pl="back", pk={5,19,-135,L=15}, nh={6,29,front=true}, fh={22,29,front=true}, nf={3,1}, ff={7,1}, stars={{21,17},{9,17}} },
    { ms=180, b=4, e2="squint", m="shut", pl="back", pk={5,19,-135,L=15}, nh={6,29,front=true}, fh={22,29,front=true}, nf={3,1}, ff={7,1}, stars={{15,19},{15,15}} },
    { ms=180, b=4, hx=1, tx=1, e="squint", e2="wide", m="shut", pl="back", pk={5,19,-135,L=15}, nh={6,29,front=true}, fh={22,29,front=true}, nf={3,1}, ff={7,1}, stars={{21,17},{9,17}} },
    { ms=180, b=4, e2="squint", m="shut", pl="back", pk={5,19,-135,L=15}, nh={6,29,front=true}, fh={22,29,front=true}, nf={3,1}, ff={7,1}, stars={{15,19},{15,15}} },
  } },
  { "get_up", {
    { ms=90, b=4, hx=-2, tx=-1, e="shut", e2="shut", m="shut", pl="back", pk={5,19,-135,L=15}, nh={6,29,front=true}, fh={22,29,front=true}, nf={3,1}, ff={7,1} },
    { ms=80, b=4, hx=2, tx=1, e="shut", e2="shut", m="shut", pl="back", pk={5,19,-135,L=15}, nh={6,29,front=true}, fh={22,29,front=true}, nf={3,1}, ff={7,1} },
    { ms=80, b=4, hx=-2, tx=-1, e="shut", e2="shut", m="shut", pl="back", pk={5,19,-135,L=15}, nh={6,29,front=true}, fh={22,29,front=true}, nf={3,1}, ff={7,1} },
    { ms=130, b=4, hx=1, e="shut", e2="shut", m="grit", pl="back", pk={5,19,-135,L=15}, nh={6,29,front=true}, fh={22,29,front=true}, nf={-2,0}, ff={2,0} },
    { ms=130, b=2, e="squint", m="grit", pl="back", pk={5,19,-135,L=15}, nh={9,29,front=true}, fh={22,29,front=true} },
    { ms=80, m="shut", pl="back", pk={5,19,-135,L=15} },
    { ms=60, pk={2,23,187,L=25}, fh={22,27,front=true} },
  } },
  { "dig", {
    { ms=90, x=-3, b=1, hx=1, e="shut", m="grit", pl="torso", pk={25,19,-40}, nh={u=1.5}, fh={u=6.5}, nf={-3,0}, ff={1,0} },
    { ms=130, x=-3, b=1, hx=1, m="grit", pl="torso", pk={25,19,-40}, nh={u=1.5}, fh={u=6.5}, nf={-3,0}, ff={1,0} },
    { ms=70, x=-2, b=1, hx=1, pl="torso", pk={23.5,20,-45,L=11}, nh={u=1.5}, fh={u=6.25}, nf={-2.5,0}, ff={0.5,0} },
    { ms=70, x=-2, b=1, pl="torso", pk={22,21,-50,L=11}, nh={u=1.5}, fh={u=6}, nf={-2,0}, ff={0,0} },
    { ms=100, x=-1, b=1, m="shut", pl="front", pk={15,26,-90,L=3,S=5.5}, nh={12,28,front=true}, fh={17,28,front=true} },
    { ms=60, b=1, e="squint", m="shut", pl="torso", pk={7,24.75,-133,L=8}, nh={u=5}, fh={u=0,front=true} },
    { ms=60, b=1, hx=-1, e="squint", m="shut", pl="torso", pk={-1,23.5,-176,L=13}, nh={u=5}, fh={u=0,front=true} },
    { ms=300, b=1, hx=-1, e="squint", m="grit", pl="torso", pk={-2,23.5,-177,L=13}, nh={u=5}, fh={u=0,front=true} },
    { ms=60, x=-1, b=1, e="big", m="open", pl="front", pk={15,26,-90,L=3,S=5.5}, nh={12,28,front=true}, fh={17,28,front=true}, sweep={12,13,185,95} },
    { ms=60, x=-2, b=1, hx=1, e="big", m="open", pl="torso", pk={23,22,-35,L=11}, nh={u=1.5}, fh={u=6}, nf={-3,0}, ff={1,0}, sweep={12,13,150,20} },
  } },
  { "dig_up", {
    { ms=90, x=-5, hx=-1, tx=-1, e="shut", e2="shut", m="grit", pl="torso", pk={19,15.5,-88,L=14}, nh={u=2}, fh={u=7}, nf={-3,0}, ff={-3,0}, rays={{14,21.5,14,28.5},{24,22.5,24,30.5},{17,23.5,17,32.5},{22,24.5,22,34.5}} },
    { ms=110, x=-5, hx=-1, tx=-1, e="up", e2="up", m="grit", pl="torso", pk={19,15.5,-88,L=14}, nh={u=2}, fh={u=7}, nf={-3,0}, ff={-3,0} },
    { ms=53, x=-5, b=1, hx=-1, tx=-1, e="up", e2="up", pl="torso", pk={19,17,-88,L=13}, nh={u=2}, fh={u=7}, nf={-3,0}, ff={-3,0} },
    { ms=53, x=-5, b=1, hx=-1, tx=-1, e="up", e2="up", pl="torso", pk={19,18.5,-88,L=12}, nh={u=2}, fh={u=7}, nf={-3,0}, ff={-3,0} },
    { ms=53, x=-5, b=2, hx=-1, tx=-1, e="up", e2="up", pl="torso", pk={19,20,-88,L=11}, nh={u=2}, fh={u=7}, nf={-3,0}, ff={-3,0} },
    { ms=420, x=-5, b=3, hx=-1, tx=-1, e="up", e2="up", m="grit", pl="torso", pk={19,21,-88,L=10}, nh={u=2}, fh={u=7}, nf={-3,0}, ff={-3,0} },
    { ms=80, x=-5, b=3, hx=-1, tx=-1, e="up", e2="up", m="grit", pl="torso", pk={19,22,-88,L=9}, nh={u=2}, fh={u=7}, nf={-3,0}, ff={-3,0} },
    { ms=70, x=-5, b=2, hx=-1, tx=-1, e="up", e2="up", m="open", pl="torso", pk={19,20,-88,L=11}, nh={u=2}, fh={u=7}, nf={-3,0}, ff={-3,0} },
    { ms=70, x=-5, b=1, hx=-1, tx=-1, e="up", e2="up", m="open", pl="torso", pk={19,17.5,-88,L=13}, nh={u=2}, fh={u=7}, nf={-3,0}, ff={-3,0}, rays={{14,23.5,14,30.5},{24,24.5,24,32.5},{17,25.5,17,34.5},{22,26.5,22,36.5}} },
  } },
  { "dig_up_shaft", {
    { ms=90, b=0, e="shut", e2="shut", m="grit", pl="back", pk={16,7.5,-90,L=14}, nh={u=8}, fh={u=10.5}, nf={0,1}, ff={0,1}, rays={{9,17,9,24},{22,16,22,24}} },
    { ms=110, b=0, e="up", e2="up", m="grit", pl="back", pk={16,7.5,-90,L=14}, nh={u=8}, fh={u=10.5}, nf={0,1}, ff={0,1} },
    { ms=53, b=1, e="up", e2="up", m="open", pl="back", pk={16,9.0,-90,L=14}, nh={u=8}, fh={u=10.5}, nf={0,0}, ff={0,0} },
    { ms=53, b=2, e="up", e2="up", m="open", pl="back", pk={16,10.5,-90,L=14}, nh={u=8}, fh={u=10.5}, nf={0,0}, ff={0,0} },
    { ms=53, b=3, e="up", e2="up", m="open", pl="back", pk={16,12.0,-90,L=14}, nh={u=8}, fh={u=10.5}, nf={0,0}, ff={0,0} },
    { ms=420, b=4, e="up", e2="up", m="grit", pl="back", pk={16,13.5,-90,L=14}, nh={u=8}, fh={u=10.5}, nf={0,0}, ff={0,0} },
    { ms=80, b=5, e="up", e2="up", m="grit", pl="back", pk={16,15.0,-90,L=14}, nh={u=8}, fh={u=10.5}, nf={0,0}, ff={0,0} },
    { ms=70, b=3, e="up", e2="up", m="open", pl="back", pk={16,12.0,-90,L=14}, nh={u=8}, fh={u=10.5}, nf={0,0}, ff={0,0} },
    { ms=70, b=1, e="up", e2="up", m="open", pl="back", pk={16,9.0,-90,L=14}, nh={u=8}, fh={u=10.5}, nf={0,1}, ff={0,1}, rays={{9,20,9,28},{22,19,22,28}} },
  } },
  { "dig_down", {
    { ms=90, x=-5, b=2, hx=1, e="shut", e2="shut", m="grit", pl="front", pk={22.5,28,2,L=12}, nh={u=2}, fh={u=6}, nf={-5,0}, ff={1,0}, arc={11,26,17,-50,2} },
    { ms=130, x=-5, b=2, hx=1, e="big", e2="squint", m="grin", pl="front", pk={22.5,28,2,L=12}, nh={u=2}, fh={u=6}, nf={-5,0}, ff={1,0} },
    { ms=65, x=-4, b=1, hx=1, pl="torso", pk={22.25,23,-21.5}, nh={u=1.75}, fh={u=6}, nf={-4.5,0}, ff={0.5,0} },
    { ms=65, x=-4, hx=1, pl="torso", pk={22,18,-45}, nh={u=1.5}, fh={u=6}, nf={-4,0}, ff={0,0} },
    { ms=60, x=-4, hx=1, e="down", m="grit", pl="torso", pk={17,16,-69.33,L=13}, nh={u=1.5}, fh={u=5.833}, nf={-4,0}, ff={0,0} },
    { ms=60, x=-4, b=1, e="down", m="grit", pl="torso", pk={12,14,-93.67,L=13}, nh={u=1.5}, fh={u=5.667}, nf={-4,0}, ff={0,0} },
    { ms=60, x=-4, b=1, e="down", m="grit", pl="torso", pk={7,12,-118,L=13}, nh={u=1.5}, fh={u=5.5}, nf={-4,0}, ff={0,0} },
    { ms=250, x=-4, b=2, e="down", m="grit", pl="torso", pk={6,13,-122,L=13}, nh={u=1.5}, fh={u=5.5}, nf={-4,0}, ff={0,0} },
    { ms=60, x=-4, e="big", m="open", pl="torso", pk={7,9,-112,L=13}, nh={u=1.5}, fh={u=5.5}, nf={-3,2}, ff={-1,2} },
    { ms=80, x=-4, b=-1, ty=-1, e="big", m="open", pl="torso", pk={12,7,-95,L=13}, nh={u=1.5}, fh={u=5.5}, nf={-2,4}, ff={-2,4}, arc={12,20,15,-135,-92} },
    { ms=80, x=-5, hx=1, e="big", m="open", pl="torso", pk={24,17,-32}, nh={u=1.5}, fh={u=6}, nf={-4,2}, ff={0,2}, arc={13,23,18,-115,-35} },
  } },
  { "dig_up_side", {
    { ms=90, b=-3, tx=-1, e="shut", e2="up", m="grit", pl="torso", pk={21,7,-68,L=14}, nh={u=1}, fh={u=6}, nf={-2,3}, ff={3,5} },
    { ms=120, b=-3, tx=-1, e="up", e2="up", m="grit", pl="torso", pk={21,7,-68,L=14}, nh={u=1}, fh={u=6}, nf={-2,3}, ff={3,5} },
    { ms=72, x=-1, b=-2, tx=-1, e="up", e2="up", m="open", pl="torso", pk={17.4,8.8,-83.4,L=13.8}, nh={u=1}, fh={u=6}, nf={-2.2,2.4}, ff={2.6,4} },
    { ms=72, x=-1, b=-1, tx=-1, e="up", e2="up", m="open", pl="torso", pk={13.8,10.6,-98.8,L=13.6}, nh={u=1}, fh={u=6}, nf={-2.4,1.8}, ff={2.2,3} },
    { ms=72, x=-2, b=1, tx=-1, e="up", e2="up", m="open", pl="torso", pk={10.2,12.4,-114.2,L=13.4}, nh={u=1}, fh={u=6}, nf={-2.6,1.2}, ff={1.8,2} },
    { ms=72, x=-2, b=2, tx=-1, e="up", e2="up", m="open", pl="torso", pk={6.6,14.2,-129.6,L=13.2}, nh={u=1}, fh={u=6}, nf={-2.8,0.6}, ff={1.4,1} },
    { ms=72, x=-3, b=3, tx=-1, e="up", e2="up", m="open", pl="torso", pk={3,16,-145,L=13}, nh={u=1}, fh={u=6}, nf={-3,0}, ff={1,0} },
    { ms=310, x=-3, b=3, tx=-1, e="up", e2="up", m="open", pl="torso", pk={3,16,-145,L=13}, nh={u=1}, fh={u=6}, nf={-3,0}, ff={1,0} },
    { ms=60, x=-2, tx=-1, e="up", e2="up", m="open", pl="torso", pk={9,10.5,-120,L=13.5}, nh={u=1}, fh={u=6}, nf={-1.5,2}, ff={1.5,2.5}, arc={16,18,15,-150,-98} },
    { ms=60, x=-1, b=-3, tx=-1, e="up", e2="up", m="open", pl="torso", pk={15,5,-95,L=14}, nh={u=1}, fh={u=6}, nf={0,4}, ff={2,5}, arc={16,20,16,-135,-78} },
  } },
  { "dig_down_side", {
    { ms=90, x=3, b=2, hx=1, e="shut", m="grit", pl="front", pk={33,28,0,L=13}, nh={u=2}, fh={u=7}, nf={-1,0}, ff={5,0}, arc={16,26,20,-50,0} },
    { ms=120, x=3, b=2, hx=1, e="down", m="grit", pl="front", pk={33,28,0,L=13}, nh={u=2}, fh={u=7}, nf={-1,0}, ff={5,0} },
    { ms=72, x=2, b=2, hx=1, m="open", pl="torso", pk={27,25.4,-28,L=13}, nh={u=1.9}, fh={u=6.7}, nf={-1.4,0}, ff={4,0} },
    { ms=72, x=1, b=2, m="open", pl="torso", pk={21,22.8,-56,L=13}, nh={u=1.8}, fh={u=6.4}, nf={-1.8,0}, ff={3,0} },
    { ms=72, x=-1, b=2, m="open", pl="torso", pk={15,20.2,-84,L=13}, nh={u=1.7}, fh={u=6.1}, nf={-2.2,0}, ff={2,0} },
    { ms=72, x=-2, b=2, hx=-1, m="open", pl="torso", pk={9,17.6,-112,L=13}, nh={u=1.6}, fh={u=5.8}, nf={-2.6,0}, ff={1,0} },
    { ms=72, x=-3, b=2, hx=-1, m="open", pl="torso", pk={3,15,-140,L=13}, nh={u=1.5}, fh={u=5.5}, nf={-3,0}, ff={0,0} },
    { ms=310, x=-3, b=2, hx=-1, m="open", pl="torso", pk={3,15,-140,L=13}, nh={u=1.5}, fh={u=5.5}, nf={-3,0}, ff={0,0} },
    { ms=60, x=-1, e="big", m="open", pl="torso", pk={15,13,-95,L=13.5}, nh={u=1.75}, fh={u=6.25}, nf={-1.5,1.5}, ff={2.5,2}, arc={16,22,17,-135,-85} },
    { ms=60, x=1, b=-2, hx=1, e="big", m="open", pl="torso", pk={27,11,-50,L=14}, nh={u=2}, fh={u=7}, nf={0,3}, ff={5,4}, arc={17,24,17,-115,-45} },
  } },
  { "dig_ladder", {
    { ms=60, oy=3, b=2, hx=1, e="shut", m="grit", low=true, pl="torso", pk={24,15.5,-50,L=13}, nh={u=1.5}, fh={u=6}, nf={-1,0}, ff={1,0} },
    { ms=70, oy=3, b=2, hx=1, e="shut", m="grit", low=true, pl="torso", pk={24,15.5,-50,L=13}, nh={u=1.5}, fh={u=6}, nf={-1,0}, ff={1,0} },
    { ms=100, oy=3, b=2, hx=1, e="squint", m="grit", low=true, pl="torso", pk={24,15.5,-50,L=13}, nh={u=1.5}, fh={u=6}, nf={-1,0}, ff={1,0} },
    { ms=80, oy=3, b=1, hx=1, m="grit", low=true, pl="torso", pk={23,14,-58,L=13}, nh={u=1.5}, fh={u=6}, nf={-1,0}, ff={1,0} },
    { ms=80, oy=3, m="grit", low=true, pl="torso", pk={21,8,-78,L=14}, nh={u=1.5}, fh={u=6}, nf={-1,0}, ff={1,0} },
    { ms=80, oy=3, m="shut", low=true, pl="torso", pk={16,5,-96,L=14}, nh={u=1}, fh={u=5}, nf={-1,0}, ff={1,0} },
    { ms=110, oy=3, b=2, hx=-1, e="up", e2="up", m="grit", low=true, pl="torso", pk={10,8,-120,L=14}, nh={u=1}, fh={u=5}, nf={-1,0}, ff={1,0} },
    { ms=130, oy=3, b=3, hx=-1, e="up", e2="up", m="grit", low=true, pl="torso", pk={9,9,-124,L=14}, nh={u=1}, fh={u=5}, nf={-1,0}, ff={1,0} },
    { ms=60, oy=-3, e="big", m="open", low=true, pl="torso", pk={11,4,-112,L=14}, nh={u=1}, fh={u=5}, nf={0,0}, ff={0,0} },
    { ms=90, oy=-8, ty=-1, e="big", m="open", low=true, pl="torso", pk={13,3,-104,L=14}, nh={u=1}, fh={u=5}, nf={0,1}, ff={0,3} },
    { ms=70, oy=-7, ty=-2, e="big", m="open", low=true, pl="torso", pk={17,3,-90,L=14}, nh={u=1}, fh={u=5}, nf={0,3}, ff={0,3}, arc={17,18,16,-125,-90} },
    { ms=70, oy=-2, hx=1, ty=-1, e="big", m="open", low=true, pl="torso", pk={23.5,10,-64,L=13}, nh={u=1.5}, fh={u=5.5}, nf={0,2}, ff={0,1}, arc={17,21,17,-125,-58} },
  } },
  { "place", {
    { ms=60, b=2, h=1, back=true, nh={7,23,front=true}, fh={23,23,front=true}, nf={11,29}, ff={17,29}, sling=true },
    { ms=70, b=1, back=true, nh={7,22,front=true}, fh={23,22,front=true}, nf={11,29}, ff={17,29}, sling=true },
  } },
  { "place_ready", {
    { ms=100, b=2, back=true, nh={6,28}, fh={24,28}, nf={11,29}, ff={17,29}, sling=true },
    { ms=80, b=1, back=true, nh={6,22}, fh={24,22}, nf={11,29}, ff={17,29}, sling=true, piece={0,2} },
    { ms=80, back=true, nh={7,16}, fh={23,16}, nf={11,29}, ff={17,29}, sling=true, piece={0,-6} },
    { ms=190, b=-1, ty=-1, back=true, nh={7,13}, fh={23,13}, nf={11,29}, ff={17,29}, sling=true, piece={0,-11} },
    { ms=50, back=true, nh={7,18}, fh={23,18}, nf={11,29}, ff={17,29}, sling=true, piece={0,-5} },
  } },
  { "call", {
    { ms=90, b=3, e="big", e2="wide", m="open", pl="torso", pk={22,10,-70,L=13}, nh={9,29,front=true}, fh={u=1.5} },
    { ms=60, oy=-5, e="big", e2="wide", m="open", low=true, pl="torso", pk={26,7,-55,L=13}, nh={9,18,front=false}, fh={u=1.5}, nf={-1,-1}, ff={1,-1} },
    { ms=70, oy=-9, ty=-1, e="big", e2="wide", m="open", pl="torso", pk={18,4,-90,L=13}, nh={9,13,front=false}, fh={u=1.5}, nf={-2,2}, ff={2,2} },
    { ms=70, oy=-10, ty=-2, e="big", e2="wide", m="open", pl="torso", pk={9,6,-120,L=13}, nh={9,18,front=false}, fh={u=1.5}, nf={-1,3}, ff={1,3} },
    { ms=70, oy=-7, ty=-2, e="big", e2="wide", m="open", pl="torso", pk={18,4,-90,L=13}, nh={9,13,front=false}, fh={u=1.5}, nf={-2,1}, ff={2,1} },
    { ms=60, oy=-2, ty=-1, e="big", e2="wide", m="open", pl="torso", pk={26,7,-55,L=13}, nh={9,18,front=false}, fh={u=1.5} },
    { ms=90, b=3, e="big", e2="wide", m="open", pl="torso", pk={22,10,-70,L=13}, nh={9,29,front=true}, fh={u=1.5} },
    { ms=60, oy=-5, e="big", e2="wide", m="open", low=true, pl="torso", pk={26,7,-55,L=13}, nh={9,18,front=false}, fh={u=1.5}, nf={-1,-1}, ff={1,-1} },
    { ms=70, oy=-9, ty=-1, e="big", e2="wide", m="open", pl="torso", pk={18,4,-90,L=13}, nh={9,13,front=false}, fh={u=1.5}, nf={-2,2}, ff={2,2} },
    { ms=70, oy=-10, ty=-2, e="big", e2="wide", m="open", pl="torso", pk={9,6,-120,L=13}, nh={9,18,front=false}, fh={u=1.5}, nf={-1,3}, ff={1,3} },
    { ms=70, oy=-7, ty=-2, e="big", e2="wide", m="open", pl="torso", pk={18,4,-90,L=13}, nh={9,13,front=false}, fh={u=1.5} },
    { ms=60, oy=-2, ty=-1, e="big", e2="wide", m="open", pl="torso", pk={26,7,-55,L=13}, nh={9,18,front=false}, fh={u=1.5} },
    { ms=120, b=2, e="big", e2="wide", m="shut", pl="torso", pk={26,12,-55,L=13}, fh={u=1.5} },
    { ms=700, m="shut", pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=120, b=1, e="shut", m="shut", pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=700, b=1, m="shut", pk={2,23,187,L=25}, fh={22,27,front=true} },
  } },
  { "call_low", {
    { ms=80, b=2, e="big", e2="wide", m="open", pl="torso", pk={29,20,-25,L=11}, nh={5,28,front=true}, fh={u=1} },
    { ms=70, e="big", e2="wide", m="open", pl="torso", pk={27,19,-38,L=11}, nh={4,21,front=true}, fh={u=1}, nf={0,2}, ff={0,2} },
    { ms=80, e="big", e2="wide", m="open", pl="torso", pk={29,22.5,-5,L=11}, nh={4,20,front=true}, fh={u=1}, nf={-1,3}, ff={1,3} },
    { ms=70, b=1, e="big", e2="wide", m="open", pl="torso", pk={29,24,8,L=11}, nh={5,24,front=true}, fh={u=1} },
    { ms=80, b=2, e="big", e2="wide", m="open", pl="torso", pk={29,20,-25,L=11}, nh={5,28,front=true}, fh={u=1} },
    { ms=70, e="big", e2="wide", m="open", pl="torso", pk={27,19,-38,L=11}, nh={4,21,front=true}, fh={u=1}, nf={0,2}, ff={0,2} },
    { ms=80, e="big", e2="wide", m="open", pl="torso", pk={29,22.5,-5,L=11}, nh={4,20,front=true}, fh={u=1}, nf={-1,3}, ff={1,3} },
    { ms=70, b=1, e="big", e2="wide", m="open", pl="torso", pk={29,24,8,L=11}, nh={5,24,front=true}, fh={u=1} },
    { ms=80, b=2, e="big", e2="wide", m="open", pl="torso", pk={29,20,-25,L=11}, nh={5,28,front=true}, fh={u=1} },
    { ms=70, e="big", e2="wide", m="open", pl="torso", pk={27,19,-38,L=11}, nh={4,21,front=true}, fh={u=1}, nf={0,2}, ff={0,2} },
    { ms=80, e="big", e2="wide", m="open", pl="torso", pk={29,22.5,-5,L=11}, nh={4,20,front=true}, fh={u=1}, nf={-1,3}, ff={1,3} },
    { ms=70, b=1, e="big", e2="wide", m="open", pl="torso", pk={29,24,8,L=11}, nh={5,24,front=true}, fh={u=1} },
    { ms=700, m="shut", pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=120, b=1, e="shut", m="shut", pk={2,23,187,L=25}, fh={22,27,front=true} },
    { ms=780, b=1, m="shut", pk={2,23,187,L=25}, fh={22,27,front=true} },
  } },
  { "blocked", {
    { ms=400, e="up", e2="up", m="shut", pl="back", pk={29,17.5,-90,L=12}, fh={u=6,front=true} },
    { ms=100, ty=-2, e="up", e2="up", m="shut", pl="back", pk={29,17.5,-90,L=12}, nh={6,19,front=true}, fh={u=6,front=true} },
    { ms=110, tx=2, ty=-4, e="up", e2="up", m="shut", pl="back", pk={29,17.5,-90,L=12}, nh={8,17,front=false}, fh={u=6,front=true} },
    { ms=110, tx=2, ty=-4, e="squint", e2="up", m="shut", pl="back", pk={29,17.5,-90,L=12}, nh={9,18,front=false}, fh={u=6,front=true} },
    { ms=110, tx=2, ty=-4, e="up", e2="up", m="shut", pl="back", pk={29,17.5,-90,L=12}, nh={8,17,front=false}, fh={u=6,front=true} },
    { ms=110, tx=2, ty=-4, e="squint", e2="up", m="shut", pl="back", pk={29,17.5,-90,L=12}, nh={9,18,front=false}, fh={u=6,front=true} },
    { ms=110, tx=2, ty=-4, e="up", e2="up", m="shut", pl="back", pk={29,17.5,-90,L=12}, nh={8,17,front=false}, fh={u=6,front=true} },
    { ms=110, tx=2, ty=-4, e="squint", e2="up", m="shut", pl="back", pk={29,17.5,-90,L=12}, nh={9,18,front=false}, fh={u=6,front=true} },
    { ms=110, tx=2, ty=-4, e="up", e2="up", m="shut", pl="back", pk={29,17.5,-90,L=12}, nh={8,17,front=false}, fh={u=6,front=true} },
    { ms=110, tx=2, ty=-4, e="squint", e2="up", m="shut", pl="back", pk={29,17.5,-90,L=12}, nh={9,18,front=false}, fh={u=6,front=true} },
    { ms=100, ty=-1, m="shut", pl="back", pk={29,17.5,-90,L=12}, nh={6,19,front=true}, fh={u=6,front=true} },
    { ms=520, m="shut", pl="back", pk={29,17.5,-90,L=12}, fh={u=6,front=true} },
    { ms=400, e="back", m="shut", pl="back", pk={29,17.5,-90,L=12}, fh={u=6,front=true} },
  } },
  { "ladder_hurt", {
    { ms=80, hx=-2, ty=-3, back=true, nh={8,16}, fh={24,20}, nf={11,29}, ff={18,27}, sling=true },
    { ms=90, hx=-1, ty=-4, back=true, nh={8,16}, fh={23,19}, nf={11,29}, ff={17,28}, sling=true },
    { ms=90, ty=-1, back=true, nh={8,16}, fh={22,18}, nf={11,29}, ff={17,29}, sling=true },
  } },
  { "ladder", climbing(false) },
  { "ladder_top", climbing(true) },
}
-- These list where he is drawn in each frame, because the game moves him meanwhile.
local PLACED = { climb = true, roll = true, ladder = true, ladder_top = true }

-- With a sack, one hand holds it unless he needs both. A pickaxe on his shoulder moves
-- down in front, out of its way.
local FREE_HAND = { idle = true, walk = true, climb = true, roll = true, fall = true, land = true, hurt = true, arrive = true }
local function load_up(name, frame, i)
  if frame.lie or frame.turn then return end
  if frame.back then frame.sack = "behind" return end
  local carries = frame.pk and frame.pk.L == 25
  if carries then
    frame.pk = { 30, 25 + (frame.b or 0), -10, L = 13 }
    frame.fh = { u = 3, front = true }
  end
  if FREE_HAND[name] then
    frame.nh, frame.sack = nil, "over shoulder"
    if frame.pl == "torso" and frame.fh and frame.fh.u then frame.fh = { u = 3 } end
    if name == "walk" then
      -- Bent under the weight.
      frame.b, frame.hx, frame.m = (frame.b or 0) + 1, 2, "grit"
      frame.pk[2] = 25 + frame.b
      frame.sway = (i - 1) % 4 >= 2 and 1 or 0
    end
  else
    frame.sack = "behind"
  end
end

-- Output ---------------------------------------------------------------------

local spr = Sprite(WIDTH, HEIGHT, ColorMode.INDEXED)
local pal = Palette(#COLORS + 1)
pal:setColor(0, Color{ r = 0, g = 0, b = 0, a = 0 })
for i, c in ipairs(COLORS) do
  local h = c[2]
  pal:setColor(i, Color{ r = tonumber(h:sub(1, 2), 16), g = tonumber(h:sub(3, 4), 16), b = tonumber(h:sub(5, 6), 16) })
end
spr:setPalette(pal)
spr.layers[1].name = "miner"

local function draw(name, frame)
  local floor = (frame.low or name:match("^ladder")) and NO_GROUND or GROUND
  local c = (frame.lie and draw_lying or frame.turn and draw_turned or frame.back and draw_back or draw_front)(frame, floor)
  c:tidy()
  local image = Image(spr.spec)
  local dx, dy = PLACED[name] and 0 or (frame.ox or 0), PLACED[name] and 0 or (frame.oy or 0)
  for y, row in pairs(c.rows) do
    for x, ch in pairs(row) do
      local px, py = x + dx - 16 + HALF, y + dy + ABOVE
      assert(px >= 0 and py >= 0 and px < WIDTH and py < HEIGHT, name .. " is outside the frame at " .. px .. "," .. py)
      image:drawPixel(px, py, assert(INDEX[ch], ch))
    end
  end
  return image
end

local n, ranges = 0, {}
for _, animation in ipairs(ANIMATIONS) do
  local name, first, places = animation[1], n + 1, {}
  for i, frame in ipairs(animation[2]) do
    if LOADED then load_up(name, frame, i) end
    n = n + 1
    if n > 1 then spr:newEmptyFrame(n) end
    spr.frames[n].duration = frame.ms / 1000
    spr:newCel(spr.layers[1], n, draw(name, frame), Point(0, 0))
    places[i] = name:match("^ladder") and "0," .. 1 - i or (frame.ox or 0) .. "," .. (frame.oy or 0)
  end
  ranges[#ranges + 1] = { name, first, n, PLACED[name] and table.concat(places, " ") or "" }
end
-- Tags come last: one that ends on the final frame grows as frames are added.
for _, range in ipairs(ranges) do
  local tag = spr:newTag(range[2], range[3])
  tag.name, tag.data = range[1], range[4]
end
local slice = spr:newSlice(Rectangle(HALF - 8, ABOVE + 16, 16, 16))
slice.name = "body"
slice.pivot = Point(8, 16)
spr:saveAs(out)
print("drew " .. n .. " frames of " .. WIDTH .. "x" .. HEIGHT)
