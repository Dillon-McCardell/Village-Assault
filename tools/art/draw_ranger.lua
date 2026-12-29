-- Draws ranger_lvl1.aseprite. She is a jointed figure like the Brute and the Miner: each
-- frame says where her body, boots, hands and bow are, and this puts them together on one
-- layer. The file is then the source of truth, so this refuses to replace it unless run
-- with --script-param force=1.
-- Run: aseprite -b --script-param out=FILE.aseprite --script tools/art/draw_ranger.lua
local out = app.params.out
if app.fs.isFile(out) and app.params.force ~= "1" then
  error(out .. " exists. Pass --script-param force=1 to redraw it and lose hand edits.")
end

-- T, M and t are the team colors that export_troop.lua swaps for the red team.
local COLORS = {
  { "K", "241f31" }, { "W", "f8fbff" }, { "L", "c9d2de" }, { "S", "929db0" },
  { "F", "f7cfa3" }, { "f", "dfa277" }, { "a", "c9855c" }, { "P", "ef8f7c" },
  { "O", "c4682f" }, { "u", "8d4f35" }, -- hair
  { "B", "62382c" }, { "b", "a5663e" }, { "h", "c98e54" }, { "8", "e0c493" }, -- wood, leather and fur
  { "j", "5e5650" }, { "J", "3d3837" }, -- boots
  { "Q", "cfc9c2" }, -- bowstring
  { "G", "ffba49" }, { "Y", "ffe9b0" },
  { "T", "57caff" }, { "M", "3b8fd6" }, { "t", "28569b" },
}
local INDEX = {}
for i, c in ipairs(COLORS) do INDEX[c[1]] = i end
-- From light to dark.
local SLEEVE, HAIR, HAIR_DARK, LEATHER, WOOD = "TTMt", "OOOu", "OuuB", "hbBB", "hbB"

-- Poses use her tile: x 8 to 23, with the ground under y = 31. She stands 24 px tall, one
-- and a half blocks, although she counts as two. The frame is centered on x = 16 so that
-- it can be mirrored.
local HALF, ABOVE, BELOW = 40, 22, 6
local WIDTH, HEIGHT = HALF * 2, ABOVE + 32 + BELOW
local GROUND, NO_GROUND = 31, 60

local function round(v) return math.floor(v + 0.5) end
local function lerp(a, b, k) return a + (b - a) * k end
local function direction(degrees)
  local a = math.rad(degrees)
  return math.cos(a), math.sin(a)
end
local function with(base, changes)
  local t = {}
  for k, v in pairs(base) do t[k] = v end
  for k, v in pairs(changes or {}) do t[k] = v end
  return t
end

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

local function ball(cx, cy, r, ramp)
  local p = part()
  for y = math.floor(cy - r), math.ceil(cy + r) do
    for x = math.floor(cx - r), math.ceil(cx + r) do
      local u, v = (x - cx) / r, (y - cy) / r
      if u * u + v * v <= 1 then p:set(x, y, tone(ramp, 1.02 - math.sqrt((u + 0.34) ^ 2 + (v + 0.46) ^ 2) * 1.18)) end
    end
  end
  return p
end

-- A rounded bar from one joint to the next.
local function limb(x0, y0, x1, y1, r0, r1, ramp)
  local p = part()
  local dx, dy = x1 - x0, y1 - y0
  local length = dx * dx + dy * dy
  local reach = math.max(r0, r1) + 1
  for y = math.floor(math.min(y0, y1) - reach), math.ceil(math.max(y0, y1) + reach) do
    for x = math.floor(math.min(x0, x1) - reach), math.ceil(math.max(x0, x1) + reach) do
      local k = length == 0 and 0 or math.max(0, math.min(1, ((x - x0) * dx + (y - y0) * dy) / length))
      local w = r0 + (r1 - r0) * k
      local ux, uy = x - x0 - dx * k, y - y0 - dy * k
      if ux * ux + uy * uy <= w * w + 0.3 then p:set(x, y, tone(ramp, -(ux * 0.6 + uy * 0.8) / math.max(w, 1))) end
    end
  end
  return p
end

local function line(x0, y0, x1, y1, ch)
  local p = part()
  local n = math.ceil(math.max(math.abs(x1 - x0), math.abs(y1 - y0), 1))
  for i = 0, n do p:set(round(x0 + (x1 - x0) * i / n), round(y0 + (y1 - y0) * i / n), ch) end
  return p
end

-- Canvas ---------------------------------------------------------------------

local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local AROUND = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }

local Canvas = {}
Canvas.__index = Canvas
local function canvas(floor) return setmetatable({ rows = {}, floor = floor }, Canvas) end
function Canvas:put(x, y, ch)
  if y > self.floor then return end
  self.rows[y] = self.rows[y] or {}
  self.rows[y][x] = ch
end
-- Adds a part with an outline, moved by o.x and o.y. `bare` leaves the outline out, and
-- `open` leaves it out below.
function Canvas:add(p, o)
  o = o or {}
  local dx, dy = round(o.x or 0), round(o.y or 0)
  if not o.bare then
    p:each(function(x, y)
      for _, d in ipairs(SIDES) do
        if not p:get(x + d[1], y + d[2]) and not (o.open and d[2] == 1) then self:put(x + d[1] + dx, y + d[2] + dy, "K") end
      end
    end)
  end
  p:each(function(x, y, ch) self:put(x + dx, y + dy, ch) end)
end
-- Closes one or two pixel gaps in outlines and drops specks. A bowstring is a diagonal
-- line, so what is drawn counts as joined at its corners.
function Canvas:tidy()
  local rows, seen = self.rows, {}
  local function solid(x, y) return rows[y] ~= nil and rows[y][x] ~= nil end
  local function key(x, y) return (y + ABOVE) * WIDTH + x end
  local left, right, top, bottom = 16 - HALF, 15 + HALF, -ABOVE, 31 + BELOW
  for y = top, bottom do
    for x = left, right do
      if not seen[key(x, y)] then
        local value, stack, found, at_edge = solid(x, y), { { x, y } }, {}, false
        seen[key(x, y)] = true
        while #stack > 0 do
          local q = table.remove(stack)
          if #found < 3 then found[#found + 1] = q end
          for _, d in ipairs(value and AROUND or SIDES) do
            local X, Y = q[1] + d[1], q[2] + d[2]
            if X < left or X > right or Y < top or Y > bottom then
              at_edge = true
            elseif not seen[key(X, Y)] and solid(X, Y) == value then
              seen[key(X, Y)] = true
              stack[#stack + 1] = { X, Y }
            end
          end
        end
        if #found <= 2 and not at_edge then
          for _, q in ipairs(found) do
            rows[q[2]] = rows[q[2]] or {}
            rows[q[2]][q[1]] = not value and "K" or nil
          end
        end
      end
    end
  end
end

-- Bow and arrows -------------------------------------------------------------

-- An arrow with its nock at (x, y).
local ARROW_LENGTH = 15
local function draw_arrow(c, x, y, degrees, length)
  local dx, dy = direction(degrees)
  length = length or 13
  local p = line(x, y, x + dx * length, y + dy * length, "h")
  for i = 0, 2 do
    local fx, fy = x + dx * (i + 1), y + dy * (i + 1)
    p:set(round(fx - dy), round(fy + dx), i == 1 and "T" or "W")
    p:set(round(fx + dy), round(fy - dx), i == 1 and "M" or "W")
  end
  local tx, ty = x + dx * length, y + dy * length
  p:set(round(tx), round(ty), "L")
  p:set(round(tx + dx), round(ty + dy), "W")
  if math.abs(dy) < 0.2 then
    p:set(round(tx), round(ty + 1), "S")
    p:set(round(tx), round(ty - 1), "L")
  else
    p:set(round(tx), round(ty) + 1, "S")
  end
  c:add(p)
end

-- A bow is { grip x, grip y, degrees it shoots along }, with:
--   back   how far behind the grip the string is held. At rest without it.
--   arrow  whether an arrow is on the string
--   up     how far up the bow she holds it, so that a tilted one clears the ground
--   L, c   its length, and how deep it curves
-- `only` draws just the string, and only below row `below`, for when the rest of it is
-- behind her face.
local function draw_bow(c, b, only, below)
  local dx, dy = direction(b[3])
  local nx, ny = -dy, dx
  local up = b.up or 0
  local x, y = b[1] + dy * up, b[2] - dx * up
  local half, curve = (b.L or 22) / 2, b.c or 5
  local function bend(t)
    local v = math.abs(t)
    return -curve * t * t + (v > 0.68 and (v - 0.68) / 0.32 or 0)
  end
  local tip = bend(1)
  local hold = b.back and { b[1] - dx * b.back, b[2] - dy * b.back } or { x + dx * tip, y + dy * tip }
  local string = line(x - nx * half + dx * tip, y - ny * half + dy * tip, hold[1], hold[2], "Q")
    :join(line(hold[1], hold[2], x + nx * half + dx * tip, y + ny * half + dy * tip, "Q"))
  if only then
    local shown = part()
    string:each(function(sx, sy, ch) if not below or sy >= below then shown:set(sx, sy, ch) end end)
    c:add(shown, { bare = true })
    return
  end
  if not b.no_string then c:add(string, { bare = true }) end
  if b.arrow then
    local from = b.back and hold or { b[1] - dx * 5, b[2] - dy * 5 }
    draw_arrow(c, from[1], from[2], b[3], ARROW_LENGTH)
  end
  local wood = part()
  local n = math.ceil(half * 8)
  for pass = 1, 2 do
    for i = -n, n do
      local t = i / n
      if pass <= (math.abs(t) > 0.86 and 1 or 2) then
        local f = bend(t) - (pass - 1)
        local shade = t > 0.25 and pass + 1 or pass
        local ch = WOOD:sub(shade, shade)
        if math.abs(t) < 0.15 then ch = "b" end
        if math.abs(t) > 0.93 then ch = "G" end
        wood:set(round(x + nx * t * half + dx * f), round(y + ny * t * half + dy * f), ch)
      end
    end
  end
  c:add(wood)
end

-- Lying on the ground, or standing on it by itself.
local function draw_dropped(c, d) draw_bow(c, { d[1], d[2], d[3], L = 20, c = 4 }) end

-- Body -----------------------------------------------------------------------

local EYES = {
  dot = { "WK", "WK" }, shut = { "ff", "KK" }, line = { "KK" }, wide = { "WW", "WK", "WW" },
  up = { "WK", "WW" }, down = { "WW", "WK" }, back = { "KW", "KW" },
}
local MOUTHS = {
  calm = { ".uu" }, grit = { "WWW" }, open = { ".KK", ".KK" }, smile = { "u.u", ".u." }, o = { ".KK" },
}
local HEAD = {
  "....OOOOOO....", "..OOhhOOOOOu..", ".OOhOOOOOOOOu.", ".OOOOFFFFOOOu.", "OOOFFFFFFFFOu.",
  "OOFFFFFFFFFFu.", "OOFFFFFFFFFFf.", "OOFFFFFFPFFFf.", "OOFFFFFFFFFf..", ".OOfFFFFFFf...",
}
local HEAD_BACK = {
  "....OOOOOO....", "..OOhhOOOOOu..", ".OOhOOOOOOOOu.", ".OOOOOOOOOOOu.", "OOOOOOOOOOOOu.",
  "OOOOOOOOOOOOu.", "OOOOOuOOOOOOu.", ".OOOOuOOOOOu..", ".OOOOOuOOOOu..", "..OOOOuOOuu...",
}
local TUNIC = { "TTTTTTTTMMt", "TTTTTTTTMMt", ".TTTTTTMMt.", ".bbbbGbBBB.", "TTTTTTTTMMt", "TTTTTTTTMMt", "TTM.TTM.Mtt" }
local TUNIC_BACK = { "TTTTTTTTMMt", "TTTTTTTTMMt", ".TTTTTTMMt.", ".bbbbbbBBB.", "TTTTTTTTMMt", "TTTTTTTTMMt", "TTM.TTM.Mtt" }
local COLLAR = { ".hh8hhh8hbBB.", "bhhbbhhbbbBB." }
local QUIVER = { "W.T.W", "WTTWW", ".hhh.", "bbbB.", "bbBB.", ".bbB.", ".bbBB", "..bBB" }
local FIST = { "FFf", "FFf", "ffa" }

local function draw_fist(c, h) c:add(grid(round(h[1]) - 1, round(h[2]) - 1, FIST)) end

-- The braid starts at (x, y) and bends from its first angle to its second: 90 hangs
-- straight down, 180 streams out behind her and 270 stands up.
local function draw_braid(c, x, y, bend)
  local from, to = bend and bend[1] or 100, bend and bend[2] or 88
  local points = { { x, y } }
  for i = 1, 5 do
    local dx, dy = direction(lerp(from, to, (i - 1) / 4))
    x, y = x + dx * 2.05, y + dy * 2.05
    points[#points + 1] = { x, y }
  end
  local braid, widths = part(), { 1.9, 1.9, 1.7, 1.5, 1.2, 1 }
  for i, p in ipairs(points) do
    braid:join(ball(p[1], p[2], widths[i], i == 5 and SLEEVE or (i % 2 == 1 and HAIR or HAIR_DARK)))
  end
  c:add(braid)
end

local function draw_face(c, at, p)
  local o = { x = at.x, y = at.y, bare = true }
  c:add(grid(9, 9, HEAD), at)
  local left = p.e or "dot"
  for _, eye in ipairs{ { left, 14 }, { p.e2 or left, 18 } } do
    local top = eye[1] == "wide" and 13 or (eye[1] == "line" and 15 or 14)
    c:add(grid(eye[2], top, EYES[eye[1]]), o)
  end
  if left ~= "wide" then c:add(grid(13, 13, { "OOO.OOO" }), o) end
  c:add(grid(15, 17, MOUTHS[p.m or "calm"]), o)
end

local function draw_head(c, at, p)
  if not p.behind then
    draw_braid(c, 8 + at.x, 15.5 + at.y, p.br)
    draw_face(c, at, p)
    return
  end
  -- Looking over her shoulder.
  local head = canvas(NO_GROUND)
  draw_braid(head, 8, 15.5, p.br)
  draw_face(head, { x = 0, y = 0 }, p)
  for y, row in pairs(head.rows) do for x, ch in pairs(row) do c:put(31 - x + at.x, y + at.y, ch) end end
end

local function draw_boot(c, x, up, hip)
  c:add(limb(hip, 25, x + 1.2, 27 - up, 1.5, 1.3, LEATHER))
  c:add(grid(x, 28 - up, { "jjJ.", "jjJJ", "JJJJ" }))
end

local function draw_arm(c, shoulder, elbow, hand)
  if elbow then
    c:add(limb(shoulder[1], shoulder[2], elbow[1], elbow[2], 1.7, 1.5, SLEEVE)
      :join(limb(elbow[1], elbow[2], hand[1], hand[2], 1.5, 1.2, SLEEVE)))
  else
    c:add(limb(shoulder[1], shoulder[2], hand[1], hand[2], 1.6, 1.2, SLEEVE))
  end
  draw_fist(c, hand)
end

-- Her side view. Everything is optional:
--   x, b     body moved forward and down       lean     shoulders forward
--   hx, h    head, from there                  behind   looking over her shoulder
--   e, e2, m eyes and mouth                    br       braid, as in draw_braid
--   nf, ff   near and far boot, { forward, up }          knee  down on her near knee
--   bow      as in draw_bow, held by the far hand; the near hand is on its string
--   sh, se   near hand and elbow               gh, fe   far hand and elbow
--   held     an arrow in her near hand, by its angle
--   high     bow and far arm behind her head    near_behind  her near arm too
--   sling    bow on her back                   drop     bow on the ground
local function draw_front(p, floor)
  local c = canvas(floor)
  local bx, by, lean = p.x or 0, p.b or 0, p.lean or 0
  local head = { x = bx + (p.hx or 0) + lean, y = by + (p.h or 0) }
  local nf, ff = p.nf or { 0, 0 }, p.ff or { 0, 0 }
  if p.sling then draw_bow(c, { 9.5 + bx, 21.5 + by, 135, L = 27, c = 6, no_string = true }) end
  c:add(grid(7, 18, QUIVER), { x = bx + lean, y = by })
  if p.knee then
    c:add(limb(12 + bx, 27, 8 + bx, 30, 1.6, 1.4, LEATHER))
    c:add(grid(5 + bx, 29, { "JJjj", "JJJJ" }))
    c:add(limb(18 + bx, 26, 21 + bx, 26.5, 1.7, 1.5, LEATHER))
    c:add(grid(20 + bx, 27, { "bb..", "jJ..", "jjJ.", "JJJJ" }))
  else
    draw_boot(c, 17 + ff[1], ff[2], 18.2 + bx)
    draw_boot(c, 10 + nf[1], nf[2], 12 + bx)
  end
  local tunic = part()
  for j, row in ipairs(TUNIC) do
    grid(10 + round(lean * (1 - (j - 1) / 6)) + bx, 19 + j + by, { row }):each(function(x, y, ch) tunic:set(x, y, ch) end)
  end
  c:add(tunic, { open = true })

  local near, far = { 12.5 + bx + lean, 22.3 + by }, { 20 + bx + lean, 22 + by }
  local bow = p.bow
  local near_hand = p.sh
  if bow and not near_hand then
    local dx, dy = direction(bow[3])
    near_hand = { bow[1] - dx * (bow.back or 5), bow[2] - dy * (bow.back or 5) }
  end
  local function far_arm()
    if bow or p.gh then draw_arm(c, far, p.fe, p.gh or { bow[1] - 0.4, bow[2] }) end
  end
  local function near_arm()
    if not near_hand then return end
    draw_arm(c, near, p.se, near_hand)
    if p.held then
      local dx, dy = direction(p.held)
      draw_arrow(c, near_hand[1] - dx * 2, near_hand[2] - dy * 2, p.held)
      draw_fist(c, near_hand)
    end
  end
  local function collar() c:add(grid(9, 19, COLLAR), { x = bx + lean, y = by }) end

  if p.high then
    draw_bow(c, bow)
    far_arm()
    if p.near_behind then near_arm() end
    draw_head(c, head, p)
    collar()
    if not p.near_behind then near_arm() end
  else
    if bow then draw_bow(c, bow, "string") end
    draw_head(c, head, p)
    collar()
    if p.sling then c:add(line(9 + bx, 20 + by, 19 + bx, 27 + by, "Q"), { bare = true }) end
    if bow then
      draw_bow(c, with(bow, { no_string = true }))
      draw_bow(c, bow, "string", 19 + head.y)
    end
    far_arm()
    near_arm()
  end
  if p.drop then draw_dropped(c, p.drop) end
  if p.over then p.over(c) end
  return c
end

-- From behind, on a ladder or spinning around. Hands and boots go where they are told.
local function draw_back(p, floor)
  local c = canvas(floor)
  local at, head = { x = 0, y = 0 }, { x = p.hx or 0, y = p.h or 0 }
  for _, q in ipairs{ { p.nf, 12.5 }, { p.ff, 18.5 } } do
    c:add(limb(q[2], 26, q[1][1] + 1.2, q[1][2], 1.5, 1.3, LEATHER))
    c:add(grid(round(q[1][1]), round(q[1][2]), { "jjJ", "jJJ", "JJJ" }))
  end
  -- A raised hand is on the far side of her head.
  local function hands(raised)
    for _, q in ipairs{ { p.nh, 12 }, { p.fh, 20 } } do
      local x, y = q[1][1], q[1][2]
      if (y < 20) == raised then
        local mx, my = lerp(q[2], x, 0.5), lerp(22, y, 0.5)
        c:add(limb(q[2], 22, mx, my, 1.7, 1.5, SLEEVE):join(limb(mx, my, x, y, 1.5, 1.2, SLEEVE)))
        draw_fist(c, q[1])
      end
    end
  end
  c:add(grid(10, 20, TUNIC_BACK), { open = true })
  hands(true)
  c:add(grid(12, 20, { "bbbB", "bbBB", ".bbB", ".bBB" }), at)
  if p.bow then
    draw_bow(c, p.bow)
  else
    draw_bow(c, { 12.5, 19.5, 150, L = 25, c = 4, no_string = true })
  end
  c:add(grid(10, 19, COLLAR), at)
  c:add(grid(10, 9, HEAD_BACK), head)
  draw_braid(c, 16.5 + head.x, 17.5 + head.y, p.br)
  hands(false)
  return c
end

-- Flat on her face, head forward.
local function draw_prone(p, floor)
  local c = canvas(floor)
  local at = { y = p.y or 0 }
  local low = { y = at.y + 1 }
  draw_dropped(c, p.drop)
  c:add(grid(29, 28, { "TFFf", "MFfa" }), at)
  c:add(grid(8, 21, { "......W.T", "bbbbbhWTW", "BBbbbhT.W" }), at)
  c:add(grid(1, 24, {
    ".....TTTTTTTTTT8h.", "jj.bbTTTTTTTTTT8hb", "JJjjbTTTTbTTTTTMhb",
    "JJJJbTMMMGMMMMMM8b", "JJJJBMMMMbMMMMMthb", "JJJ.Bttt.Bttttt.bB" }), low)
  c:add(grid(18, 21, {
    "...OOOOOO..", ".OOOOhhOOO.", "OOOOOOOhOOO", "OOOOOOOOOOu", "OOOOOOOOOOu",
    "fFFOOOOOOuu", "FFFFOOOOOu.", "fFKKFFOOuu.", "..fFFFfuu.." }), low)
  draw_braid(c, 19, 23 + at.y, p.br)
  return c
end

local function mirror(from)
  local c = canvas(from.floor)
  for y, row in pairs(from.rows) do for x, ch in pairs(row) do c:put(31 - x, y, ch) end end
  return c
end

-- Animations -----------------------------------------------------------------

-- Standing ready: bow low, arrow on the string, both hands on it.
local function ready(changes)
  return with({ bow = { 28, 24.5 + (changes.b or 0), 20, back = 8, arrow = true, up = 2 } }, changes)
end

local IDLE = {
  ready{ ms = 600 }, ready{ ms = 240, b = 1, br = { 120, 100 } }, ready{ ms = 420, b = 1, br = { 115, 95 } },
  ready{ ms = 120, b = 1, e = "shut" }, ready{ ms = 260, b = 1 }, ready{ ms = 260, br = { 112, 100 } },
  ready{ ms = 320, e2 = "line" }, ready{ ms = 240 },
}

-- Four strides per loop, 32 px in all. Each boot is planted while the ground moves 8 px under it. She
-- bounces a single pixel, and everything else only sways.
local WALK = {}
local function stride(k)
  k = k % 1
  if k < 0.5 then return 4 - 16 * k, 0 end
  local q = (k - 0.5) * 2
  return -4 + 8 * q, math.sin(q * math.pi) * 3
end
for i = 0, 15 do
  local sway, b = math.sin(i / 8 * 2 * math.pi), ({ 1, 1, 0, 0 })[i % 4 + 1]
  local n, n_up = stride(i / 8)
  local f, f_up = stride(i / 8 + 0.5)
  WALK[#WALK + 1] = { ms = 62.5, b = b, lean = 2, nf = { round(n) - 1, round(n_up) }, ff = { round(f), round(f_up) },
    br = { 118 + 9 * sway, 102 + 16 * sway }, bow = { 28.5 + 0.9 * sway, 24 + b, 20 + 3 * sway, back = 8, arrow = true, up = 2 } }
end

-- One second from letting go of an arrow to holding the next one: a kick back, reach for
-- the quiver, put the arrow on the string overhead, and draw as the bow comes down.
--   nock     where the string is held at full draw
--   behind   bow and arm pass behind her head, for aiming up
local function shoot(degrees, o)
  local dx, dy = direction(degrees)
  local full, px, py, lean = 11, o.pose.x or 0, o.pose.b or 0, o.pose.lean or 0
  local nx, ny = o.nock[1], o.nock[2]
  local gx, gy = nx + dx * full, ny + dy * full
  local function bow(b) return with({ L = 22, up = o.up or 0 }, b) end
  local function frame(ms, p, kick)
    local f = with(with({ ms = ms, high = o.behind }, p), o.pose)
    if kick then f.x, f.b = px - 1, py + kick end
    return f
  end
  -- From the final aim (0) to straight overhead (1).
  local function raised(k, back)
    local aim = lerp(degrees, -78, k)
    return { lerp(gx, 20 + px, k), lerp(gy, 7, k), aim, back = back, arrow = true, L = 22 }
  end
  local elbow = { nx - dx * 5 - 3.5, ny - dy * 4 + 1.2 }
  if not o.behind then elbow[2] = math.max(elbow[2], 20.5 + py) end
  local loose = { nx - dx * 2.5 - 0.5, math.max(ny - dy * 2.5 + 0.5, 19.5 + py) }
  local lowering = raised(0.16, 10)
  lowering[1] = gx + 1
  return {
    frame(60, { bow = bow{ gx + 1, gy, degrees }, sh = loose, se = elbow, e = "wide", nf = { -1, 0 }, ff = { 1, 2 }, br = { 70, 60 } }, -1),
    frame(90, { bow = bow{ gx, gy - 1, degrees - 6 }, sh = { loose[1] - 1, loose[2] + 1.5 }, ff = { 0, 1 }, br = { 95, 70 } }, 0),
    frame(120, { bow = bow{ gx, gy + 1, degrees + 4 }, sh = { 7 + lean + px, 16.5 + py }, se = { 4.5 + lean + px, 21 + py }, br = { 125, 120 } }),
    frame(110, { bow = bow{ gx + 0.5, gy - 1, degrees - (o.behind and 20 or 8) }, sh = { 5.5 + lean + px, 14 + py }, held = -88 }),
    frame(150, { bow = raised(1, 6), high = true, near_behind = true, e = "up", br = { 110, 95 } }),
    frame(110, { bow = raised(0.62, 8), high = true, near_behind = true, br = { 110, 100 } }),
    frame(110, { bow = lowering, br = { 115, 105 } }),
    frame(250, { bow = bow{ gx, gy, degrees, back = full, arrow = true, L = 21, c = 6 }, se = elbow, br = { 112, 100 }, e2 = "line" }),
  }, { nx + dx * ARROW_LENGTH - 16, ny + dy * ARROW_LENGTH - 32 }
end

-- `ranger_sprite.gd` has the same angles, and where the arrow's point is in each.
local AIMS = { { "", 0 }, { "_up", -35 }, { "_steep", -65 }, { "_lob", -80 }, { "_down", 28 }, { "_low", 50 } }
local SHOTS, LADDER_SHOTS = {}, {}
for _, aim in ipairs(AIMS) do
  local degrees = aim[2]
  local sine = math.sin(math.rad(degrees))
  local is_up = degrees < -20
  local o = { behind = is_up, up = degrees > 40 and 4 or (degrees > 0 and 2 or 0) }
  -- On one knee to shoot up, and out over the edge to shoot down.
  if degrees == 0 then
    o.nock, o.pose = { 16, 20 }, { h = -1 }
  elseif is_up then
    o.nock = degrees < -70 and { 21.5, 22 } or { 16.5 - sine, 22 - 3 * sine }
    o.pose = { knee = true, b = 3, lean = round(1.2 * sine), h = -1 }
  else
    o.nock = { 17.5 + 3 * sine, 20 }
    o.pose = { lean = round(4.6 * sine), h = -1, nf = { -3, degrees > 40 and 2 or 0 }, ff = { 2, 0 } }
  end
  local frames, tip = shoot(degrees, o)
  SHOTS[#SHOTS + 1] = { "attack" .. aim[1], frames, tip }
  -- On a ladder her boots stay on their rungs, and she leans out over the drop.
  o.nock = is_up and { degrees < -70 and 26.5 or 23.5 - sine, 20 - 3 * sine } or { 23, 20 }
  o.pose = { h = -1, lean = 2, x = 5, nf = { 1, 0 }, ff = { -1, 8 } }
  frames, tip = shoot(degrees, o)
  LADDER_SHOTS[#LADDER_SHOTS + 1] = { "ladder_shot" .. aim[1], frames, tip }
end

local HURT = {
  { ms = 70, x = -1, lean = -3, h = 1, e = "wide", m = "open", br = { 60, 20 }, nf = { -1, 0 }, ff = { 3, 3 }, bow = { 25, 18, -22, back = 8, arrow = true } },
  { ms = 90, x = -1, lean = -2, e = "wide", m = "open", br = { 90, 60 }, nf = { -1, 0 }, ff = { 2, 2 }, bow = { 26, 20, -8, back = 8, arrow = true } },
  { ms = 100, lean = -1, br = { 110, 95 }, bow = { 27, 23, 10, back = 8, arrow = true, up = 1 } },
}

-- Onto one knee and then flat on her face. Her bow stands a moment longer and topples
-- forward around its lower tip.
local function toppled(degrees, x)
  local dx, dy = direction(degrees)
  return { round(x + dy * 10 + 3 * dx), math.min(29, round(30 - dx * 10 + 3 * dy)), degrees }
end
local DEATH = {
  { ms = 90, b = 1, h = 1, e = "shut", m = "open", br = { 110, 100 }, bow = { 29, 21, 0 }, sh = { 18, 23 } },
  { ms = 190, knee = true, b = 3, h = 1, e = "shut", br = { 100, 92 }, bow = { 31, 20, 0 }, sh = { 19, 25 } },
  { ms = 90, knee = true, b = 3, lean = 3, hx = 1, h = 3, e = "shut", br = { 120, 125 }, drop = toppled(0, 29), gh = { 28, 24 }, sh = { 22, 27 } },
  { ms = 60, knee = true, b = 4, lean = 6, hx = 3, h = 6, e = "shut", br = { 175, 215 }, drop = toppled(0, 29), gh = { 31, 28 }, sh = { 24, 29 } },
  { ms = 70, prone = true, y = 1, br = { 235, 265 }, drop = toppled(3, 32) },
  { ms = 110, prone = true, br = { 215, 200 }, drop = toppled(6, 32) },
  { ms = 60, prone = true, br = { 180, 165 }, drop = toppled(28, 32) },
  { ms = 60, prone = true, br = { 175, 165 }, drop = toppled(62, 32) },
  { ms = 270, prone = true, br = { 175, 165 }, drop = toppled(90, 32) },
}

-- Steps. ox and oy are where her feet are drawn, from where she starts. `at_bow` and
-- `ledge`, where her far hand holds on, stay put in the world while she moves. Her near
-- hand has the bow then, so that no arm crosses her face.
local function steps(frames)
  for _, f in ipairs(frames) do
    f.oy = round(f.oy or 0)
    f.ox = f.ox or 0
    if f.at_bow then f.bow = { f.at_bow[1] - f.ox, f.at_bow[2] - f.oy, f.at_bow[3], L = 20 } end
    if f.ledge then f.gh = { f.ledge[1] - f.ox, f.ledge[2] - f.oy } end
    if f.gh then f.sh, f.high, f.near_behind = { f.bow[1], f.bow[2] }, true, true end
    f.low = f.oy ~= 0 and f.oy ~= round(frames[#frames].oy or 0)
  end
  return frames
end
-- One hand on the ledge, then her legs swing over it. The block starts at x 24 and its
-- top is 16 px up.
local CLIMB = steps{
  { ms = 80, b = 2, lean = 2, ledge = { 25, 14 }, at_bow = { 24, 9, -62 }, br = { 110, 100 } },
  { ms = 70, oy = -4, b = -1, lean = 2, ledge = { 25, 14 }, at_bow = { 26, 5, -66 }, nf = { -2, 0 }, ff = { 0, 1 }, br = { 95, 80 } },
  { ms = 80, ox = 2, oy = -10, lean = 1, ledge = { 25, 14 }, at_bow = { 29, 1, -70 }, nf = { 1, 5 }, ff = { 5, 7 }, br = { 130, 110 }, e = "wide" },
  { ms = 80, ox = 7, oy = -15, ledge = { 25, 14 }, at_bow = { 35, -1, -60 }, nf = { 3, 4 }, ff = { 7, 5 }, br = { 160, 150 } },
  { ms = 80, ox = 12, oy = -17, at_bow = { 42, 3, -25 }, sh = { 8, 20 }, nf = { 1, 1 }, ff = { 5, 2 }, br = { 170, 175 } },
  { ms = 90, ox = 16, oy = -16, b = 3, h = 1, bow = { 28, 24, 10 }, sh = { 10, 24 }, nf = { -1, 0 }, ff = { 2, 0 }, br = { 140, 160 } },
  { ms = 100, ox = 16, oy = -16, b = 1, bow = { 28, 25, 20, back = 6, arrow = true, up = 2 }, br = { 115, 105 } },
  ready{ ms = 120, ox = 16, oy = -16 },
}
-- She kicks off the wall first.
local CLIMB_TWO = steps{
  { ms = 90, b = 3, h = 1, lean = 1, sh = { 14, 25 }, bow = { 24, 12, -60, L = 20 }, e = "up", br = { 105, 100 } },
  { ms = 60, oy = -7, b = -1, gh = { 22, 13 }, at_bow = { 24, 0, -62 }, nf = { -2, -1 }, ff = { 3, 3 }, e = "up", br = { 80, 75 } },
  { ms = 80, ox = 1, oy = -13, b = -1, gh = { 23, 12 }, at_bow = { 24, -6, -66 }, nf = { -1, -1 }, ff = { 4, 5 }, e = "up", br = { 85, 85 } },
  { ms = 90, ox = 1, oy = -16, ledge = { 25, -2 }, at_bow = { 25, -9, -68 }, nf = { 3, 3 }, ff = { 3, -1 }, m = "grit", br = { 95, 100 } },
  { ms = 90, ox = 1, oy = -21, ledge = { 25, -2 }, at_bow = { 27, -13, -70 }, nf = { 2, -1 }, ff = { 4, 5 }, m = "grit", br = { 100, 95 } },
  { ms = 80, ox = 3, oy = -27, ledge = { 25, -2 }, at_bow = { 30, -15, -70 }, nf = { 2, 5 }, ff = { 5, 7 }, e = "wide", br = { 130, 115 } },
  { ms = 90, ox = 8, oy = -31, ledge = { 25, -2 }, at_bow = { 36, -17, -60 }, nf = { 3, 4 }, ff = { 7, 5 }, br = { 160, 150 } },
  { ms = 80, ox = 13, oy = -33, at_bow = { 43, -13, -25 }, sh = { 8, 20 }, nf = { 1, 1 }, ff = { 5, 2 }, br = { 170, 175 } },
  { ms = 110, ox = 16, oy = -32, b = 3, h = 1, bow = { 28, 24, 10 }, sh = { 10, 24 }, nf = { -1, 0 }, ff = { 2, 0 }, br = { 140, 160 } },
  { ms = 110, ox = 16, oy = -32, b = 1, bow = { 28, 25, 20, back = 6, arrow = true, up = 2 }, br = { 115, 105 } },
  ready{ ms = 240, ox = 16, oy = -32 },
}
-- A hop off the edge, into a crouch.
local function hop(drop, ms)
  return steps{
    ready{ ms = ms[1], ox = 5, b = 1, e = "down", br = { 110, 100 } },
    ready{ ms = ms[2], ox = 10, b = 2, h = 1, e = "down", nf = { -1, 0 }, ff = { 2, 0 }, br = { 115, 115 } },
    ready{ ms = ms[3], ox = 14, oy = -4, nf = { -1, 1 }, ff = { 3, 4 }, e = "wide", br = { 130, 120 } },
    ready{ ms = ms[4], ox = 16, oy = drop * 0.25, nf = { -1, 2 }, ff = { 2, 3 }, e = "wide", br = { 225, 262 } },
    ready{ ms = ms[5], ox = 16, oy = drop * 0.65, nf = { -1, 0 }, ff = { 1, 1 }, e = "wide", br = { 272, 285 } },
    ready{ ms = ms[6], ox = 16, oy = drop, b = 4, h = 1, nf = { -1, 0 }, ff = { 1, 0 }, e = "shut", br = { 275, 290 } },
    ready{ ms = ms[7], ox = 16, oy = drop, b = 2, br = { 95, 82 } },
    ready{ ms = ms[8], ox = 16, oy = drop },
  }
end
local ROLL = hop(16, { 100, 90, 80, 60, 50, 110, 100, 110 })
local ROLL_TWO = hop(32, { 110, 130, 90, 80, 70, 170, 150, 320 })

-- Arms stay close enough for a shaft one block wide.
local FALL = {
  { ms = 70, bow = { 25, 14, -40, L = 20 }, sh = { 9, 15 }, nf = { -3, 1 }, ff = { 4, 3 }, e = "wide", m = "open", br = { 250, 268 }, low = true },
  { ms = 70, bow = { 25, 19, 0, L = 20 }, sh = { 9, 20 }, nf = { -1, 4 }, ff = { 1, 0 }, e = "wide", m = "open", br = { 270, 285 }, low = true },
  { ms = 70, bow = { 25, 23, 25, L = 20 }, sh = { 9, 25 }, nf = { 2, 2 }, ff = { 3, 3 }, e = "wide", m = "open", br = { 285, 265 }, low = true },
  { ms = 70, bow = { 25, 18, -5, L = 20 }, sh = { 9, 19 }, nf = { 1, 0 }, ff = { -1, 4 }, e = "wide", m = "open", br = { 260, 248 }, low = true },
}
local LAND = {
  { ms = 100, b = 5, h = 1, nf = { 3, 0 }, ff = { 6, 1 }, bow = { 28, 21, -10 }, sh = { 9, 29 }, e = "shut", m = "open", br = { 265, 280 } },
  { ms = 100, b = 5, nf = { 3, 0 }, ff = { 6, 0 }, bow = { 28, 23, 5 }, sh = { 9, 29 }, e = "wide", br = { 150, 130 } },
  { ms = 110, b = 2, lean = 1, bow = { 27, 24, 20 }, sh = { 12, 26 }, br = { 120, 110 } },
  ready{ ms = 130 },
}

-- Climbing, one frame per pixel. Boots go on the rungs, which are at rows 18 and 26 when
-- she is level with a block, and drop 1 px per pixel climbed. So do planted hands, which
-- never reach above row `highest`, where the ladder ends.
local function climbing(highest)
  local frames = {}
  local function planted(k)
    k = k % 16
    return k < 9 and k or (16 - k) * 8 / 7
  end
  for i = 0, 15 do
    local sway = math.sin(i / 16 * 2 * math.pi)
    local top = highest(i)
    frames[#frames + 1] = { back = true, low = true, ms = 31.25,
      nh = { 9, math.max(11 + planted(i), top) }, fh = { 22, math.max(11 + planted(i + 8), top) },
      nf = { 11, 22 + planted(i + 8) }, ff = { 17, 22 + planted(i) },
      hx = round(-0.8 * sway), br = { 90 + 14 * sway, 90 + 24 * sway } }
  end
  return frames
end
local LADDER = climbing(function() return 0 end)
local LADDER_HIGH = climbing(function(i) return i + 2 end)
local LADDER_TOP = climbing(function(i) return math.min(18 + i, 24) end)
local LADDER_HURT = {}
for i, o in ipairs{ { 70, -2, 60, 25 }, { 90, -1, 105, 70 }, { 100, 0, 92, 100 } } do
  LADDER_HURT[i] = { back = true, ms = o[1], hx = o[2], h = i == 1 and -1 or 0, br = { o[3], o[4] },
    nh = { 9, 14 }, fh = { 22, 18 }, nf = { 11, 28 }, ff = { 17, i == 1 and 26 or 28 } }
end

-- The smoke lets go of her as she tosses her braid over her shoulder.
local function toss(changes) return with({ bow = { 28, 23, 5, L = 21 } }, changes) end
local ARRIVE = {
  toss{ ms = 180, sh = { 7, 19 }, se = { 4, 23 }, e = "shut", h = 1, br = { 112, 110 } },
  toss{ ms = 80, sh = { 3, 16 }, e = "shut", hx = 1, br = { 165, 190 } },
  toss{ ms = 90, sh = { 2, 14 }, e = "shut", hx = 1, h = -1, br = { 205, 240 }, m = "smile" },
  toss{ ms = 110, sh = { 6, 20 }, br = { 150, 140 }, m = "smile" },
  ready{ ms = 110, b = 1, br = { 115, 105 }, m = "smile" },
  ready{ ms = 110 },
}

-- Knocked onto her seat, seeing stars, and up again.
local function stars(turn)
  return function(c)
    for i = 0, 2 do
      local dx, dy = direction(math.deg(turn * 0.7 + i * 2.1))
      c:add(grid(round(15 + 9 * dx) - 1, round(11 + 2.4 * dy) - 1, { ".G.", i == turn % 3 and "GWG" or "GYG", ".G." }), { bare = true })
    end
  end
end
local FLYING = { ms = 170, lean = -5, hx = -1, h = 1, e = "shut", m = "open", sh = { 3, 17 }, low = true }
local KNOCKED = {
  with(FLYING, { nf = { 3, 3 }, ff = { 5, 5 }, bow = { 25, 15, -35 }, br = { 50, 20 } }),
  with(FLYING, { b = 2, lean = -3, nf = { 5, 3 }, ff = { 7, 4 }, bow = { 26, 17, -20 }, br = { 250, 230 } }),
}
local function sit(changes)
  return with({ b = 5, nf = { 5, 0 }, ff = { 7, 1 }, bow = { 27, 24, 60, L = 20 }, sh = { 6, 29 }, e = "shut" }, changes)
end
local SLAM = { sit{ ms = 80, b = 6, h = 1, m = "open", br = { 260, 275 } }, sit{ ms = 140, m = "grit", br = { 150, 150 } } }
local LIE = {}
for i = 0, 5 do
  LIE[#LIE + 1] = sit{ ms = 110, hx = ({ 0, 1, 1, 0, -1, -1 })[i + 1], m = "o", br = { 100, 95 }, over = stars(i) }
end
local GET_UP = {
  sit{ ms = 110, hx = -1 }, sit{ ms = 80, hx = 1, br = { 130, 140 } }, sit{ ms = 80, hx = -1, br = { 80, 70 } },
  { ms = 120, b = 4, lean = 2, nf = { -1, 0 }, ff = { 1, 0 }, bow = { 27, 24, 40 }, sh = { 14, 29 }, br = { 110, 100 } },
  { ms = 110, b = 2, lean = 1, bow = { 27, 24, 30 }, sh = { 14, 26 } },
  ready{ ms = 150 },
}

-- Shoots straight up, and catches the arrow behind her without looking.
local function loose_arrow(x, y, is_falling)
  return function(c) draw_arrow(c, x, is_falling and y or y + 13, is_falling and 90 or -90, 12) end
end
local function skyward(changes)
  return with({ high = true, bow = { 24, 8, -82, L = 21 }, nf = { -1, 0 }, ff = { 1, 0 }, e = "up" }, changes)
end
local function waiting(changes) return with({ bow = { 27, 24, 40, L = 20 }, e = "up", m = "open" }, changes) end
local CHEER = {
  skyward{ ms = 200, b = 1, bow = { 24, 9, -82, L = 20, c = 6, back = 11, arrow = true }, m = "grit" },
  skyward{ ms = 60, b = -1, sh = { 16, 20 }, over = loose_arrow(28, -20), m = "open", br = { 70, 60 } },
  skyward{ ms = 120, sh = { 14, 24 }, m = "smile", br = { 95, 85 } },
  waiting{ ms = 300, sh = { 11, 25 }, se = { 7, 23 }, m = "smile" },
  waiting{ ms = 60, sh = { 6, 15 }, se = { 4, 20 }, hx = -1, over = loose_arrow(7, -20, true) },
  waiting{ ms = 60, b = 1, sh = { 6, 13 }, se = { 4, 19 }, hx = -1, over = loose_arrow(7, -7, true) },
  waiting{ ms = 110, b = 2, bow = { 26, 24, 45, L = 20 }, sh = { 6, 14 }, se = { 4, 19 }, held = -88, e = "shut", m = "smile", br = { 120, 115 } },
  waiting{ ms = 160, sh = { 6, 9 }, se = { 4, 16 }, held = -88, e = "shut", m = "smile" },
  waiting{ ms = 160, b = 1, sh = { 6, 11 }, se = { 4, 17 }, held = -88, e = "dot", m = "smile" },
  waiting{ ms = 160, sh = { 6, 9 }, se = { 4, 16 }, held = -88, e = "dot", e2 = "line", m = "smile" },
}

-- Head down, bow dragging, kicking the dirt.
local function sad(changes)
  return with({ bow = { 26, 25, 62, L = 20 }, h = 2, e = "down", sh = { 11, 27 }, br = { 100, 92 } }, changes)
end
local function dirt(x, y, rows) return function(c) c:add(grid(x, y, rows), { bare = true }) end end
local SULK = {
  sad{ ms = 420 }, sad{ ms = 110, e = "shut" }, sad{ ms = 260 }, sad{ ms = 120, ff = { -3, 1 } }, sad{ ms = 80, ff = { 3, 1 } },
  sad{ ms = 160, ff = { 5, 3 }, hx = -1, over = dirt(29, 28, { "bb.", ".bB" }) }, sad{ ms = 110, ff = { 2, 1 }, over = dirt(33, 29, { "Bbb" }) },
  sad{ ms = 240, b = 1, e = "shut" },
}

-- Her order can't be finished: she scratches her head with an arrow.
local CONFUSED = {}
local function puzzled(changes)
  return with({ hx = 1, bow = { 27, 24, 28, L = 21 }, sh = { 6, 14 }, se = { 3.5, 20 }, held = -55, br = { 105, 95 } }, changes)
end
for i = 1, 6 do
  CONFUSED[i] = puzzled{ ms = 120, sh = { 6, i % 2 == 0 and 15 or 13 }, held = -62 + i % 2 * 10, e = "up", br = { 100, 90 } }
end
CONFUSED[7] = puzzled{ ms = 420 }
CONFUSED[8] = puzzled{ ms = 110, e = "shut" }
CONFUSED[9] = puzzled{ ms = 420, hx = 0, e = "up", m = "o" }

local ANIMATIONS = {
  { "idle", IDLE }, { "walk", WALK }, { "hurt", HURT }, { "death", DEATH },
  { "climb", CLIMB }, { "climb_two", CLIMB_TWO }, { "roll", ROLL }, { "roll_two", ROLL_TWO }, { "fall", FALL }, { "land", LAND },
  { "ladder", LADDER }, { "ladder_high", LADDER_HIGH }, { "ladder_top", LADDER_TOP }, { "ladder_hurt", LADDER_HURT },
  { "arrive", ARRIVE }, { "knocked", KNOCKED }, { "slam", SLAM }, { "lie", LIE }, { "get_up", GET_UP },
  { "cheer", CHEER }, { "sulk", SULK }, { "confused", CONFUSED },
}
for _, shots in ipairs{ SHOTS, LADDER_SHOTS } do for _, shot in ipairs(shots) do ANIMATIONS[#ANIMATIONS + 1] = shot end end

-- How high each step goes. Pixels inside a block are left out, as if she were behind it.
local STEPS = { climb = 16, climb_two = 32, roll = -16, roll_two = -32 }
local function is_in_block(rise, x, y)
  return y >= 32 - (x >= 24 and rise or 0)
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
spr.layers[1].name = "ranger"

local function draw(name, frame)
  local floor = frame.low and NO_GROUND or GROUND
  local c = (frame.prone and draw_prone or frame.back and draw_back or draw_front)(frame, floor)
  if frame.mirrored then c = mirror(c) end
  c:tidy()
  local image = Image(spr.spec)
  local rise = STEPS[name]
  for y, row in pairs(c.rows) do
    for x, ch in pairs(row) do
      local px, py = x - 16 + HALF, y + ABOVE
      local is_hidden = rise and is_in_block(rise, x + frame.ox, y + frame.oy)
      -- Only the arrows she shoots at the sky may leave the frame.
      if py >= 0 or name ~= "cheer" then
        assert(px >= 0 and py >= 0 and px < WIDTH and py < HEIGHT, name .. " is outside the frame at " .. px .. "," .. py)
        if not is_hidden then image:drawPixel(px, py, assert(INDEX[ch], ch)) end
      end
    end
  end
  return image
end

local n, ranges = 0, {}
for _, animation in ipairs(ANIMATIONS) do
  local name, first, places = animation[1], n + 1, {}
  local is_climbing = name == "ladder" or name == "ladder_high" or name == "ladder_top"
  for i, frame in ipairs(animation[2]) do
    n = n + 1
    if n > 1 then spr:newEmptyFrame(n) end
    spr.frames[n].duration = frame.ms / 1000
    spr:newCel(spr.layers[1], n, draw(name, frame), Point(0, 0))
    if STEPS[name] then places[i] = frame.ox .. "," .. frame.oy elseif is_climbing then places[i] = "0," .. 1 - i end
  end
  ranges[#ranges + 1] = { name, first, n, table.concat(places, " ") }
  local tip = animation[3]
  if tip then print(string.format("%-14s arrow point at %d, %d", name, round(tip[1]), round(tip[2]))) end
end
-- Tags come last: one that ends on the final frame grows as frames are added.
for _, range in ipairs(ranges) do
  local tag = spr:newTag(range[2], range[3])
  tag.name, tag.data = range[1], range[4]
end
local slice = spr:newSlice(Rectangle(HALF - 8, ABOVE, 16, 32))
slice.name = "body"
slice.pivot = Point(8, 32)
spr:saveAs(out)
print("drew " .. n .. " frames of " .. WIDTH .. "x" .. HEIGHT)
