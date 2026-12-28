-- Draws brute_lvl1.aseprite. Unlike the Grunt, the Brute is a jointed figure: each
-- frame is a pose (where his hips, boots, hands and mace are), and this works out his
-- knees, elbows and which parts are in front. Every frame ends up on one layer, because
-- that order changes from pose to pose. The file is then the source of truth, so this
-- refuses to replace it unless run with --script-param force=1.
-- Run: aseprite -b --script-param out=FILE.aseprite --script tools/art/draw_brute.lua
local out = app.params.out
if app.fs.isFile(out) and app.params.force ~= "1" then
  error(out .. " exists. Pass --script-param force=1 to redraw it and lose hand edits.")
end

-- Shared with the Grunt, plus rust, a second skin tone and a grey beard. T, M and t are
-- the team colors that export_troop.lua swaps for the red team.
local COLORS = {
  { "K", "241f31" }, { "W", "f8fbff" }, { "L", "c9d2de" }, { "S", "929db0" }, { "D", "5b6478" },
  { "F", "f7cfa3" }, { "f", "dfa277" }, { "O", "c4682f" }, { "u", "8d4f35" }, { "B", "62382c" }, { "b", "a5663e" },
  { "G", "ffba49" }, { "H", "8b8178" }, { "j", "5e5650" }, { "J", "3d3837" },
  { "T", "57caff" }, { "M", "3b8fd6" }, { "t", "28569b" },
}
local INDEX = {}
for i, c in ipairs(COLORS) do INDEX[c[1]] = i end
-- From light to dark.
local SKIN, STEEL, IRON, TEAM = "FFff", "LSSD", "LSDD", "TTMt"
local WOOD, LEATHER, TROUSERS, GREY = "bbBB", "bbBB", "jjJJ", "HjjJ"

-- Poses use his footprint: x 0 to 31 and y 0 to 31, with the ground under y = 31. The
-- frame is centered on x = 16 so that it can be mirrored.
local HALF, ABOVE, BELOW = 62, 28, 18
local WIDTH, HEIGHT = HALF * 2, ABOVE + 32 + BELOW

local function round(v) return math.floor(v + 0.5) end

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
-- f(x, y, ch) returns a new character, false to erase, or nil to keep it.
function Part:paint(f)
  local all = {}
  self:each(function(x, y, ch) all[#all + 1] = { x, y, ch } end)
  for _, p in ipairs(all) do
    local ch = f(p[1], p[2], p[3])
    if ch == false then self.rows[p[2]][p[1]] = nil elseif ch then self.rows[p[2]][p[1]] = ch end
  end
  return self
end
function Part:join(other)
  other:each(function(x, y, ch) self:set(x, y, ch) end)
  return self
end
function Part:moved(dx, dy)
  local copy = part()
  self:each(function(x, y, ch) copy:set(x + dx, y + dy, ch) end)
  return copy
end
-- Leans it: row y0 moves by `lean`, row y1 stays, and rows between move less.
function Part:sheared(lean, y0, y1)
  local copy = part()
  self:each(function(x, y, ch)
    copy:set(x + round(lean * math.max(0, math.min(1.25, (y1 - y) / (y1 - y0)))), y, ch)
  end)
  return copy
end
-- Turned partly away, so he looks narrower.
function Part:narrowed(scale, cx)
  if scale == 1 then return self end
  local copy = part()
  for y, row in pairs(self.rows) do
    for x = -20, 60 do
      local ch = row[round(cx + (x - cx) / scale)]
      if ch and math.abs(x - cx) <= scale * 14 then copy:set(x, y, ch) end
    end
  end
  return copy
end

local function tone(ramp, light, bias)
  light = light - (bias or 0)
  return ramp:sub(1, 4):sub(light > 0.62 and 1 or (light > -0.12 and 2 or (light > -0.62 and 3 or 4))):sub(1, 1)
end
-- A rounded shape lit from the upper left. A higher `power` makes it squarer.
local function blob(cx, cy, rx, ry, ramp, power, bias)
  local p = part()
  power = power or 2
  for y = math.floor(cy - ry), math.ceil(cy + ry) do for x = math.floor(cx - rx), math.ceil(cx + rx) do
    local u, v = (x - cx) / rx, (y - cy) / ry
    if math.abs(u) ^ power + math.abs(v) ^ power <= 1 then
      p:set(x, y, tone(ramp, 1.02 - math.sqrt((u + 0.34) ^ 2 + (v + 0.46) ^ 2) * 1.18, bias))
    end
  end end
  return p
end
-- A tapered tube from one point to another.
local function limb(x0, y0, x1, y1, r0, r1, ramp)
  local p = part()
  local dx, dy = x1 - x0, y1 - y0
  local length2, reach = dx * dx + dy * dy, math.max(r0, r1) + 1
  for y = math.floor(math.min(y0, y1) - reach), math.ceil(math.max(y0, y1) + reach) do
    for x = math.floor(math.min(x0, x1) - reach), math.ceil(math.max(x0, x1) + reach) do
      local k = length2 == 0 and 0 or math.max(0, math.min(1, ((x - x0) * dx + (y - y0) * dy) / length2))
      local r, u, v = r0 + (r1 - r0) * k, x - x0 - dx * k, y - y0 - dy * k
      if u * u + v * v <= r * r + 0.3 then p:set(x, y, tone(ramp, -(u * 0.6 + v * 0.8) / math.max(r, 1))) end
    end
  end
  return p
end
local function grid(x, y, rows)
  local p = part()
  for j, row in ipairs(rows) do for i = 1, #row do
    local ch = row:sub(i, i)
    if ch ~= "." then p:set(x + i - 1, y + j - 1, ch) end
  end end
  return p
end

-- One frame. Each part gets an outline as it is stacked on the ones before it.
local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local Canvas = {}
Canvas.__index = Canvas
local function canvas(floor) return setmetatable({ rows = {}, floor = floor }, Canvas) end
function Canvas:get(x, y) return self.rows[y] and self.rows[y][x] end
function Canvas:put(x, y, ch)
  if y > self.floor then return end
  self.rows[y] = self.rows[y] or {}
  self.rows[y][x] = ch
end
-- `bare` leaves out the outline, and `open` leaves it out below.
function Canvas:add(p, o)
  o = o or {}
  p = p:moved(round(o.x or 0), round(o.y or 0))
  if not o.bare then
    p:each(function(x, y)
      for _, d in ipairs(SIDES) do
        if not p:get(x + d[1], y + d[2]) and not (o.open and d[2] == 1) then self:put(x + d[1], y + d[2], "K") end
      end
    end)
  end
  p:each(function(x, y, ch) self:put(x, y, ch) end)
end
-- Closes gaps of one or two pixels between parts, and drops specks.
function Canvas:tidy()
  local seen = {}
  local left, right, top, bottom = -HALF + 16, HALF + 15, -ABOVE, 31 + BELOW
  for y = top, bottom do for x = left, right do
    if not seen[y * 1000 + x] then
      local solid = self:get(x, y) ~= nil
      local stack, found, edge = { { x, y } }, {}, false
      seen[y * 1000 + x] = true
      while #stack > 0 do
        local p = table.remove(stack)
        if #found < 3 then found[#found + 1] = p end
        for _, d in ipairs(SIDES) do
          local nx, ny = p[1] + d[1], p[2] + d[2]
          if nx < left or ny < top or nx > right or ny > bottom then
            edge = true
          elseif not seen[ny * 1000 + nx] and (self:get(nx, ny) ~= nil) == solid then
            seen[ny * 1000 + nx] = true
            stack[#stack + 1] = { nx, ny }
          end
        end
      end
      if #found <= 2 and not edge then
        for _, p in ipairs(found) do
          self.rows[p[2]] = self.rows[p[2]] or {}
          self.rows[p[2]][p[1]] = not solid and "K" or nil
        end
      end
    end
  end end
end

-- The Brute ------------------------------------------------------------------

local MACE = 38.6 -- from the butt to the middle of the head
-- His mace, from the butt at (x, y), pointing `degrees` counterclockwise from ahead. A
-- shorter one points toward us or away. The rust stays put on the head as it turns.
local function draw_mace(c, x, y, degrees, length)
  local R = 5
  local dx, dy = math.cos(math.rad(degrees)), -math.sin(math.rad(degrees))
  local hx, hy = x + dx * length, y + dy * length
  c:add(limb(x, y, hx, hy, 1.1, 1.1, WOOD))
  c:add(limb(hx - dx * (R + 1.6), hy - dy * (R + 1.6), hx - dx * (R + 0.6), hy - dy * (R + 0.6), 1.8, 1.8, "SDDD"))
  local lit = dy * 0.5 - dx * 0.85 > 0
  local head = part()
  for py = round(hy) - 9, round(hy) + 9 do for px = round(hx) - 9, round(hx) + 9 do
    local u, v = (px - hx) * dx + (py - hy) * dy, -(px - hx) * dy + (py - hy) * dx
    local wide = u >= 0 and R * (1 - (u / (R + 0.4)) ^ 2 * 0.75) or R * (1 - (u / (R + 0.8)) ^ 2 * 0.45)
    if (u > -R and u <= R and math.abs(v) <= wide) or (u > R - 1 and u < R + 2.4 and math.abs(v) < 1.1) then
      local q = (lit and -v or v) / R
      local ch = q < -0.62 and "L" or (q < -0.34 and "K" or (q < -0.02 and "L" or (q < 0.3 and "S" or (q < 0.56 and "K" or "D"))))
      local rust = math.sin(u * 0.95 + 0.6) * math.cos(v * 0.75 + 1.9) + 0.25 * math.sin(u * 2.3 + v)
      if ch ~= "K" and rust > 0.28 then ch = (ch == "D" or rust > 0.62) and "u" or "O" end
      head:set(px, py, ch)
    end
  end end
  c:add(head)
end

local TORSO, PLATE, BACK = part(), blob(15, 12.8, 8.6, 4.2, STEEL, 3, 0.08), nil
for y = 9, 21 do
  local w = y < 13 and 11.6 or 11.6 - (math.min(y, 17) - 13) * 0.95
  if y > 18 then w = 8 + (y - 18) * 0.4 end
  for x = math.ceil(15.5 - w), math.floor(15.5 + w) do
    local k = (x - 15.5) / w
    local ch = k < 0.3 and "T" or (k < 0.72 and "M" or "t")
    if y > 18 and (x - 1) % 4 == 0 then ch = ch == "T" and "M" or "t" end
    if y == 17 or y == 18 then ch = y == 17 and "b" or "B" end
    TORSO:set(x, y, ch)
  end
end
BACK = TORSO:moved(0, 0)
for y = 9, 16 do for _, x in ipairs{ 8 + (y - 9) * 0.9, 22 - (y - 9) * 0.9 } do
  BACK:set(round(x), y, "b")
  BACK:set(round(x) + 1, y, "B")
end end
TORSO:join(grid(16, 17, { "SSD", "SDD" }))
for y = 0, 31 do
  if PLATE:get(17, y) then
    PLATE:set(17, y, "L")
    PLATE:set(18, y, "D")
  end
end
for _, d in ipairs{ { 8, 15, "O" }, { 8, 16, "u" }, { 9, 16, "u" }, { 22, 14, "O" }, { 22, 15, "u" } } do
  if PLATE:get(d[1], d[2]) then PLATE:set(d[1], d[2], d[3]) end
end

local function streaks(p, shift) -- strands of beard and hair
  return p:paint(function(x, y) if (x + y // (shift and 3 or 4) + (shift and 0 or 1)) % 3 == 0 then return "J" end end)
end
local HELM = { "....LLSS.....", "..LLLLSSSS...", ".LLWLLSSSSD..", ".LWLLLSSOSDD.", "SLLLLLSSuSSDD", "uDSDSDSSDODDD", ".......S.....", ".......D....." }
local HELM_BACK = { "....LLSS.....", "..LLLLSSSS...", ".LLWLLSSSSD..", ".LWLLLSSSSDD.", "SLLLLLSSSSSDD", "uDSDSDSSDODDD" }

local function draw_head(c, x, y, p)
  local blown = p.blown > 0
  if not blown then
    c:add(streaks(blob(16.5, 10, 5.8, 4.6, GREY, 2.5):join(limb(16.5, 12, 16.8, 16.6, 3.9, 1.5, GREY))), { x = x, y = y + p.beard })
  end
  c:add(grid(11, 6, { "KKKKKKKKKKK", "KKKKKKKKKKK" }), { x = x, y = y, bare = true })
  if not blown then c:add(grid(13, 8, { "HHj..jjJ", "jjjjjjjJ" }), { x = x, y = y, bare = true }) end
  c:add(grid(17, 8, { "ff" }), { x = x, y = y, bare = true })
  c:add(grid(10, 1, HELM), { x = x, y = y, open = true })
  -- Falling blows his beard up over the helm.
  if blown then
    c:add(streaks(blob(16.5, 9.4, 5.6, 3.4, GREY, 2.5):join(limb(16.5, 8, p.blown > 1 and 17 or 15, 0.6, 4.6, 1.5, GREY))), { x = x, y = y + 1 })
  end
end
local function draw_sleeve(c, x, y)
  c:add(blob(5, 11.8, 4.7, 4, TEAM, 2.6), { x = x - 5, y = y - 11.8 })
  c:add(grid(1, 15, { "MTMTMtMt" }), { x = x - 5, y = y - 11.8, bare = true })
end
local function draw_fist(c, x, y) c:add(blob(0, 0, 2.8, 2.6, SKIN), { x = x, y = y }) end

-- Where a knee or elbow goes: of the two places it could be, the one `prefer` likes.
local function bend(x0, y0, x1, y1, l0, l1, prefer)
  local best, bx, by
  local dx, dy = x1 - x0, y1 - y0
  local far = math.max(0.5, math.sqrt(dx * dx + dy * dy))
  local d = math.min(far, l0 + l1)
  local along = (l0 * l0 - l1 * l1 + d * d) / (2 * d)
  local out_by = math.sqrt(math.max(0, l0 * l0 - along * along))
  for _, side in ipairs{ 1, -1 } do
    local x, y = x0 + dx / far * along - dy / far * out_by * side, y0 + dy / far * along + dx / far * out_by * side
    local score = prefer(x, y)
    if not best or score > best then best, bx, by = score, x, y end
  end
  return bx, by
end

-- Standing at ease, with the mace across his body. Every pose starts from this:
-- x, y       hips                    lean        shoulders, ahead of the hips
-- hx, hy     head                    s1, s2      shoulders, down
-- f1x, f1y   far boot, and up        f2x, f2y    near boot, and up
-- mx, my     butt of the mace        ma, length  its angle and drawn length
-- d1, d2     hands, from the butt    h1x ...     a hand that isn't on the mace
-- beard      down                    turn        0 facing us, 1 side-on
local EASE = {
  x = 0, y = 0, lean = 0, hx = 0, hy = 0, s1 = 0, s2 = 0, f1x = 0, f1y = 0, f2x = 0, f2y = 0,
  mx = 2.5, my = 24.6, ma = 26, length = MACE, d1 = 8, d2 = 21.6, h1x = 9.7, h1y = 21.1, h2x = 21.9, h2y = 15.1,
  beard = 0, turn = 0, blown = 0, at_x = 0, at_y = 0,
}
-- Flags, which last until changed. grip: "both", "near" (only the near hand is on the
-- mace) or "none". kneel: one knee down. hang: a loose arm hangs straight. floor: the
-- lowest row to draw in. from_behind: the ladder poses. stowed: the mace is on his back.
local FLAGS = { grip = "both", kneel = false, hang = false, floor = 31, straight = false, from_behind = false, mace_last = false, planted = false }

local function draw_front(p)
  local c = canvas(p.floor)
  if p.under then p.under(c) end
  local a = math.rad(p.ma)
  local function on_mace(d) return p.mx + math.cos(a) * d, p.my - math.sin(a) * d end
  local h1x, h1y = on_mace(p.d1)
  local h2x, h2y = on_mace(p.d2)
  if p.grip ~= "both" then h1x, h1y = p.h1x, p.h1y end
  if p.grip == "none" then h2x, h2y = p.h2x, p.h2y end
  local narrow = 1 - p.turn * 0.4
  if p.kneel then
    c:add(blob(3.5, 28.8, 4, 2.1, LEATHER, 2.8), { x = p.x })
    c:add(limb(4 + p.x, 27, 11 + p.x, 27.6, 2.4, 2.6, TROUSERS))
    c:add(limb(10.8 + p.x, 19 + p.y, 13 + p.x, 27.4, 3.4, 3, TROUSERS))
    c:add(limb(20.2 + p.x, 19 + p.y, 25 + p.x, 22.5, 3.4, 3, TROUSERS))
    c:add(limb(25 + p.x, 22.5, 25 + p.x, 26, 3, 2.7, TROUSERS))
    c:add(blob(26.2, 28.8, 4.2, 2.1, LEATHER, 2.8), { x = p.x })
  else
    for _, leg in ipairs{ { 10.8, 9.6, 9.2, 3.9, p.f1x, p.f1y }, { 20.2, 21.4, 22.2, 4.2, p.f2x, p.f2y } } do
      local hip, ankle_x, ankle_y = 15.5 + (leg[1] - 15.5) * narrow + p.x, leg[2] + leg[5], 26 - leg[6]
      local kx, ky
      if p.straight then
        kx, ky = (hip + ankle_x) / 2 + math.max(0, leg[6]) * 0.5, (19 + p.y + ankle_y) / 2
      else
        kx, ky = bend(hip, 19 + p.y, ankle_x, ankle_y, 5, 5, function(x) return x end)
        kx, ky = math.min(kx, (hip + ankle_x) / 2 + 3), math.min(ky, ankle_y + 0.5)
      end
      c:add(limb(hip, 19 + p.y, kx, ky, 3.4, 3.1, TROUSERS):join(limb(kx, ky, ankle_x, ankle_y, 3.1, 2.8, TROUSERS)))
      c:add(blob(leg[3], 28.8, leg[4], 2.1, LEATHER, 2.8), { x = leg[5], y = -leg[6] })
    end
  end
  c:add(TORSO:narrowed(narrow, 15.5):sheared(p.lean, 10, 18), { x = p.x, y = p.y })
  c:add(PLATE:narrowed(narrow, 15.5):sheared(p.lean, 10, 18), { x = p.x, y = p.y })
  draw_head(c, p.x + p.lean + p.hx, p.y + p.hy, p)
  local function upper_arm(sx, sy, hx, hy, side)
    local ex, ey = bend(sx, sy + 1, hx, hy, 6.8, 6.8, function(x, y) return x * side * (p.hang and 4 or 1) + y end)
    c:add(limb(sx, sy + 1, ex, ey, 3.7, 2.9, SKIN))
    draw_sleeve(c, sx, sy)
    return ex, ey
  end
  local function forearm(ex, ey, hx, hy)
    c:add(limb(ex, ey, ex + (hx - ex) * 0.62, ey + (hy - ey) * 0.62, 2.7, 2.4, LEATHER))
    draw_fist(c, hx, hy)
  end
  local shoulder1, shoulder2 = 15.5 - 10.5 * narrow + p.x + p.lean, 15.5 + 10.9 * narrow + p.x + p.lean
  local e1x, e1y = upper_arm(shoulder1, 11.8 + p.y + p.s1, h1x, h1y, -0.6)
  local e2x, e2y = upper_arm(shoulder2, 11.8 + p.y + p.s2, h2x, h2y, 0.6)
  if p.grip ~= "none" then
    draw_mace(c, p.mx, p.my, p.ma, p.length)
  elseif p.planted then
    draw_mace(c, 31, p.my, -90, 25.5 - p.my) -- standing on its head beside him
  end
  forearm(e1x, e1y, h1x, h1y)
  forearm(e2x, e2y, h2x, h2y)
  if p.over then p.over(c) end
  return c
end

-- Facing a ladder that is under the left half of his footprint. f1 and f2 are the soles
-- of his boots here. From behind, only sleeves, forearms and fists show of his arms, and
-- a raised arm is hidden by his head.
local function draw_back(p)
  local c = canvas(31 + BELOW)
  local narrow = 1 - p.turn * 0.4
  local a = math.rad(p.ma)
  local h2x, h2y = p.h2x, p.h2y
  if p.grip == "near" then h2x, h2y = p.mx + math.cos(a) * p.d2, p.my - math.sin(a) * p.d2 end
  local s1x, s1y = 15.5 - 10.5 * narrow + p.x + p.lean, 11.8 + p.y + p.s1
  local s2x, s2y = 15.5 + 10.9 * narrow + p.x + p.lean, 11.8 + p.y + p.s2
  local function arm(sx, sy, hx, hy, side)
    local ex, ey
    if hy < sy then
      ex, ey = sx + (hx - sx) * 0.35, sy - 0.5
    else
      ex, ey = (sx + hx) / 2 + side * 1.6, math.min(hy - 1, sy + 5.5)
      c:add(limb(sx, sy + 1, ex, ey, 3.5, 2.8, SKIN))
    end
    c:add(limb(ex, ey, hx, hy, 2.8, 2.5, LEATHER))
    c:add(blob(0, 0, 2.7, 2.5, SKIN), { x = hx, y = hy })
  end
  if not p.mace_last then draw_mace(c, p.mx, p.my, p.ma, p.length) end
  arm(s1x, s1y, p.h1x, p.h1y, -1)
  local hangs = h2y >= s2y
  if not hangs then arm(s2x, s2y, h2x, h2y, 1) end
  for i, f in ipairs{ { p.f1x, p.f1y }, { p.f2x, p.f2y } } do
    local side = i == 1 and -1 or 1
    local hip = 15.5 + side * 4.6 * narrow + p.x
    local kx, ky = bend(hip, 19 + p.y, f[1], f[2] - 5, 5.4, 5.4, function(x) return x * side end)
    ky = math.min(ky, f[2] - 4)
    c:add(limb(hip, 19 + p.y, kx, ky, 3.4, 3.1, TROUSERS):join(limb(kx, ky, f[1], f[2] - 5, 3.1, 2.8, TROUSERS)))
    c:add(blob(f[1], f[2] - 2.2, 3.4, 2.1, LEATHER, 2.8))
  end
  c:add(BACK:narrowed(narrow, 15.5):sheared(p.lean, 10, 18), { x = p.x, y = p.y })
  if hangs then arm(s2x, s2y, h2x, h2y, 1) end
  draw_sleeve(c, s1x, s1y)
  draw_sleeve(c, s2x, s2y)
  if h2x > s2x + 2 then c:add(blob(0, 0, 2.7, 2.5, SKIN), { x = h2x, y = h2y }) end
  local hx, hy = p.x + p.lean + p.hx, p.y + p.hy
  c:add(blob(16, 8.6, 5.4, 3, GREY, 2.6):paint(function(x, y) if (x + y // 4) % 3 == 0 then return "J" end end), { x = hx, y = hy })
  c:add(grid(10, 1, HELM_BACK), { x = hx, y = hy, open = true })
  if p.mace_last then
    draw_mace(c, p.mx, p.my, p.ma, p.length)
    if p.grip == "near" then c:add(blob(0, 0, 2.7, 2.5, SKIN), { x = h2x, y = h2y }) end
  end
  if p.over then p.over(c) end
  return c
end

-- Effects --------------------------------------------------------------------

-- The trail of a swing around (cx, cy), brightest where it is headed.
local function trail(cx, cy, radius, width, from, to, flat)
  return function(c)
    local p = part()
    for y = math.floor(cy - radius * flat) - 1, math.ceil(cy + radius * flat) + 1 do
      for x = math.floor(cx - radius) - 1, math.ceil(cx + radius) + 1 do
        local dx, dy = x - cx, (cy - y) / flat
        local d, angle = math.sqrt(dx * dx + dy * dy), math.deg(math.atan(dy, dx))
        for _, turned in ipairs{ angle - 360, angle, angle + 360 } do
          local k = (turned - from) / (to - from)
          if k >= 0 and k <= 1 and not c:get(x, y) and d <= radius and d >= radius - width * k ^ 0.8 then
            p:set(x, y, k > 0.7 and "W" or "L")
          end
        end
      end
    end
    c:add(p, { bare = true })
  end
end
local function speed_lines(lines)
  return function(c)
    for _, l in ipairs(lines) do
      c:add(grid(l[1], l[2], { l[3] }):paint(function(x, y) if c:get(x, y) then return false end end), { bare = true })
    end
  end
end
local PUFFS = { { "..bbb..", ".bbbbb.", "bbbbbbB", "bbBb.bB" }, { "..bb.", ".bbbb", "bbbbB", "bbB.B" }, { ".bb", "bbB" } }
-- Dust kicked up at x, with the size (1 is biggest) and the ground's height.
local function dust(puffs)
  return function(c)
    for _, p in ipairs(puffs) do
      local rows = {}
      for i, row in ipairs(PUFFS[p[2]]) do rows[i] = p[1] > 16 and row:reverse() or row end
      c:add(grid(0, 0, rows), { x = p[1] - #rows[1] // 2, y = (p[3] or 32) - #rows, bare = true })
    end
  end
end
local function flash(x, y)
  return function(c)
    c:add(grid(x - 3, y - 3, { "...W...", ".G.W.G.", "..WWW..", "WWWWWWW", "..WWW..", ".G.W.G.", "...W..." }), { bare = true })
  end
end

-- Animations -----------------------------------------------------------------

-- Each key is { ms, ...what changes }. `n` splits it into that many frames on the way
-- there, and `ease` is "in", "out" or "both". `under` and `over` only last one key.
local function animate(start, keys)
  local frames, now, flags = {}, {}, {}
  for k, v in pairs(EASE) do now[k] = v end
  for k, v in pairs(FLAGS) do flags[k] = v end
  for k, v in pairs(start) do if FLAGS[k] ~= nil then flags[k] = v else now[k] = v end end
  for _, key in ipairs(keys) do
    local goal = {}
    for k, v in pairs(now) do goal[k] = v end
    for k, v in pairs(key) do
      if FLAGS[k] ~= nil then flags[k] = v elseif EASE[k] then goal[k] = v end
    end
    local n = key.n or 1
    for i = 1, n do
      local k = i / n
      if key.ease == "in" then k = k * k elseif key.ease == "out" then k = 1 - (1 - k) ^ 2 elseif key.ease == "both" then k = k * k * (3 - 2 * k) end
      local frame = { ms = key[1] / n, under = key.under, over = key.over }
      for name, v in pairs(goal) do frame[name] = now[name] + (v - now[name]) * k end
      for name, v in pairs(flags) do frame[name] = v end
      frames[#frames + 1] = frame
    end
    now = goal
  end
  return frames
end
local function length_of(keys)
  local ms = 0
  for _, key in ipairs(keys) do ms = ms + key[1] end
  return ms
end
local function joined(...)
  local all = {}
  for _, list in ipairs{ ... } do for _, key in ipairs(list) do all[#all + 1] = key end end
  return all
end
-- A key with some of EASE's values, so he goes back to standing at ease.
local function ease(key)
  for k, v in pairs(EASE) do if key[k] == nil and k:sub(1, 1) ~= "h" and k:sub(1, 2) ~= "at" then key[k] = v end end
  key.hx, key.hy = key.hx or 0, key.hy or 0
  return key
end
-- At ease `x` ahead and `y` down from where the pose began.
local function ease_at(key, x, y)
  key.x, key.y, key.mx, key.my = x, y, EASE.mx + x, EASE.my + y
  key.f1x, key.f1y, key.f2x, key.f2y = x, -y, x, -y
  return ease(key)
end
local BREATH = {
  { 260, s1 = 1, s2 = 1, my = 25.6 }, { 420, y = 1 }, { 260, beard = 1 },
  { 260, s1 = 0, s2 = 0, my = 24.6 }, { 300, y = 0, beard = 0 },
}
local ATTACK_MS = 3000 -- the Brute's attack_interval; each blow lands 900 ms in
local function fill(keys, total) -- breathes until the next blow
  local left = total - length_of(keys)
  local all = joined(keys)
  while left > 0 do
    for _, breath in ipairs(BREATH) do
      if left <= 0 then break end
      local key = {}
      for k, v in pairs(breath) do key[k] = v end
      key[1] = math.min(left, breath[1])
      left = left - key[1]
      all[#all + 1] = key
    end
  end
  return all
end

-- 32 px in 16 frames. A planted boot slides back exactly 2 px per frame.
local walk = {}
local function stride(i)
  i = i % 16
  if i < 8 then return 7 - 2 * i, 0 end
  local k = (i - 7) / 9
  return 14 * k - 7, math.sin(k * math.pi) * 3.2
end
for i = 0, 15 do
  local j, roll = i % 8 + 1, math.sin(i / 8 * math.pi)
  local f1x, f1y = stride(i)
  local f2x, f2y = stride(i + 8)
  local down = ({ 1, 2, 2, 1, 0, 0, 0, 0 })[j]
  walk[#walk + 1] = { 78.125, x = -1, y = down, lean = 2, hy = ({ 0, 0, 1, 1, 0, 0, 0, 0 })[j], beard = ({ 0, 0, 0, 1, 1, 0, 0, 0 })[j],
    s1 = roll * 1.2, s2 = -roll * 1.2, mx = 3.5, my = 24.6 + down + 0.4 * roll, ma = 26 + 3 * math.sin(i / 8 * math.pi + 0.6),
    f1x = f1x + 4, f1y = f1y, f2x = f2x - 4, f2y = f2y }
end

-- He winds up low: the mace drops in front of his belly and comes around behind him,
-- never past his face.
local function wind_up(near_boot)
  return {
    { 120, lean = 1, x = 1 },
    { 100, mx = 10, my = 19, ma = -45, length = 19, d1 = 5, d2 = 12, lean = 0, x = 0, y = 1 },
    { 80, mx = 18, my = 16, ma = -118, length = 15, d1 = 8, d2 = 3, lean = -2, x = -1, y = 2 },
    { 180, n = 3, ease = "out", mx = 27, my = 20, ma = -190, length = MACE, d1 = 17, d2 = 7, lean = -4, x = -3, y = 2, hx = 1, f1x = -3, f2x = near_boot },
  }
end
local sweep = fill(joined(wind_up(1), {
  { 280, n = 3, ease = "both", ma = -187, mx = 26, my = 20.5, y = 3, lean = -5 },
  { 60, ma = -184, y = 3 },
  { 40, mx = 20, my = 16, ma = -150, length = 25, d1 = 9, d2 = 4, lean = -1, x = 0, y = 3, over = trail(16, 20, 40, 10, 176, 226, 0.42) },
  { 40, mx = 17, my = 17, ma = -60, length = 14, d1 = 2, d2 = 7, lean = 3, x = 2, f2x = 4, over = trail(17, 19, 43, 12, 190, 310, 0.42) },
  { 110, mx = 18, my = 20, ma = -3, length = MACE, d1 = 3, d2 = 12, lean = 6, x = 3, y = 3, hx = 1, over = trail(20, 18, 46, 13, 225, 352, 0.42) },
  { 90, ma = 8, my = 20.5, y = 2, over = trail(20, 17, 46, 9, 300, 366, 0.42) },
  { 120, ma = 17, mx = 17, my = 21.5, lean = 5 },
  { 320, n = 2, ma = 20, mx = 16, my = 22.5, y = 3, lean = 5 },
  ease{ 440, n = 5, ease = "both" },
}), ATTACK_MS)
-- At an enemy a block higher: he drives the mace forward like a battering ram.
local ram = fill({
  { 120, y = 1 },
  { 340, n = 4, ease = "out", mx = -12, my = 26, ma = 19, d1 = 14, d2 = 26, lean = -4, x = -3, y = 3, f1x = -4, hx = 1 },
  { 340, n = 3, ease = "both", mx = -14, y = 5, my = 27, lean = -5 },
  { 60 },
  { 40, mx = 0, my = 21, lean = 2, x = 1, y = 1, f2x = 3, over = speed_lines{ { 2, 6, "LLLLLWWW" }, { 8, 14, "LLLLLWWWW" } } },
  { 120, mx = 12, my = 18.5, ma = 19, d1 = 5, d2 = 18, lean = 6, x = 3, y = 0, s1 = -1, s2 = -1,
    over = speed_lines{ { 22, 1, "LLLLLLWWWWW" }, { 30, -5, "LLLLLWWW" }, { 26, 12, "LLLLLWWWW" } } },
  { 90, mx = 13 },
  { 360, n = 2, mx = 11, my = 19.5, y = 1, lean = 5 },
  ease{ 420, n = 4, ease = "both" },
}, ATTACK_MS)
-- At an enemy a block lower: he drops to one knee and sweeps below his feet.
local low_sweep = fill(joined(wind_up(0), {
  { 280, n = 3, ease = "both", ma = -187, mx = 26, my = 21, y = 4, lean = -5 },
  { 60, y = 4 },
  { 40, kneel = true, mx = 21, my = 22, ma = -165, length = 22, d1 = 9, d2 = 4, lean = 0, x = 0, y = 5 },
  { 40, floor = 47, mx = 19, my = 23, ma = -60, length = 19, d1 = 2, d2 = 7, lean = 4, x = 0, y = 5, over = trail(20, 22, 40, 11, 200, 305, 0.55) },
  { 110, mx = 20, my = 22.5, ma = -29, length = MACE, d1 = 3, d2 = 11, lean = 6, y = 5, hx = 1, hy = 0, over = trail(22, 22, 45, 14, 265, 330, 0.85) },
  { 90, ma = -22, my = 23, over = trail(22, 22, 45, 9, 308, 338, 0.9) },
  { 420, n = 3, ease = "out", ma = -12, my = 23.5, mx = 18, lean = 5 },
  { 160, kneel = false, ma = 5, my = 24, lean = 3, y = 3, mx = 10 },
  ease{ 400, n = 4, ease = "both", floor = 31 },
}), ATTACK_MS)

local hurt = { { 60, hx = -1, s2 = -1 }, { 80, x = -1, lean = -1, hx = 0, s1 = 1, beard = 1 }, { 100, x = 0, lean = 0, s1 = 0, s2 = 0 } }

-- He sinks onto his mace and dies kneeling.
local death = {
  { 120, lean = -2, x = -1, hx = -1 },
  { 100, grip = "near", hang = true, h1x = 2, h1y = 22, mx = 29, my = 2, ma = -78, d2 = 5, s2 = -2, length = 26, lean = 0, x = 0, hx = 0 },
  { 110, grip = "none", planted = true, y = 1, lean = 2, s2 = 0, h1x = 3, h1y = 23, h2x = 32, h2y = 6, my = 5, over = dust{ { 25, 3 }, { 38, 3 } } },
  { 380, y = 2, hy = 1 },
  { 130, y = 5, h2y = 7 },
  { 100, kneel = true, y = 8, lean = 3, h1x = 6, h1y = 27, h2y = 8, my = 6, over = dust{ { 0, 2 } } },
  { 460 },
  { 220, lean = 4, hy = 3, hx = 1, h2y = 9 },
  { 1000, y = 9, hy = 5, hx = 2, s1 = 1, s2 = 1 },
}

-- Steps. at_x and at_y are where the game draws his feet, from where he starts. A climb
-- starts against the wall at x = 32 and ends 24 px on: the step itself is 16 px, and the
-- game draws a Brute who is half over a drop up to 8 px back onto the ground.
local function jump(up, crouch_ms, hold_ms, fly, land, rise)
  return joined({
    { crouch_ms, n = crouch_ms > 200 and 3 or 2, ease = "out", y = crouch_ms > 200 and 6 or 5, lean = 3, my = crouch_ms > 200 and 29 or 28, x = -1 },
    { hold_ms },
  }, fly, land, { ease_at({ rise, n = rise > 200 and 4 or 3, ease = "both" }, 24, -up) })
end
local step_up = jump(16, 200, 60, {
  { 60, x = 3, y = -10, lean = 3, my = 15, mx = 6, f1x = 2, f1y = 3, f2x = 2, f2y = 4, beard = 1, over = dust{ { 2, 2 }, { 29, 2 } } },
  { 170, n = 3, ease = "out", x = 14, y = -24, lean = 2, mx = 17, my = 2, f1x = 10, f1y = 22, f2x = 14, f2y = 26 },
  { 90, n = 2, ease = "in", x = 23, y = -17, mx = 26, my = 9, f1x = 22, f1y = 16, f2x = 25, f2y = 16, beard = -1 },
}, { { 130, x = 24, y = -10, lean = 3, hy = 1, my = 13, mx = 27, ma = 24, f1x = 22, f2x = 26, beard = 1, over = dust{ { 26, 2, 16 }, { 58, 2, 16 } } } }, 190)
local step_up_two = jump(32, 240, 120, {
  { 60, x = 1, y = -12, lean = 1, my = 13, mx = 3, f1x = 1, f1y = 4, f2x = 0, f2y = 6, beard = 1, over = dust{ { 0, 1 }, { 31, 1 } } },
  { 250, n = 5, ease = "out", x = 5, y = -41, lean = 1, mx = 8, my = -15, f1x = 4, f1y = 37, f2x = 5, f2y = 42 },
  { 130, n = 3, ease = "in", x = 23, y = -33, mx = 26, my = -7, f1x = 22, f1y = 32, f2x = 25, f2y = 32, beard = -1 },
}, { { 170, x = 24, y = -26, lean = 3, hy = 1, my = -3, mx = 27, ma = 24, f1x = 21, f2x = 27, beard = 1, over = dust{ { 20, 1, 0 }, { 61, 1, 0 } } } }, 260)
-- Down from a ledge that ends at x = 24, landing beyond it.
local step_down = {
  { 110, x = 2, y = 1, lean = 3, f2x = 8, f2y = 3, mx = 5 },
  { 90, x = 10, y = 5, lean = 4, f1x = 2, f2x = 16, f2y = -6, mx = 13, my = 29 },
  { 60, x = 21, y = 12, lean = 2, f1x = 20, f1y = -7, f2x = 24, f2y = -16, mx = 25, my = 35, beard = -1 },
  { 140, x = 23, y = 22, lean = 3, hy = 1, f1x = 22, f1y = -16, f2x = 26, my = 45, mx = 26, ma = 24, beard = 1, over = dust{ { 27, 2, 48 }, { 61, 2, 48 } } },
  ease_at({ 200, n = 3, ease = "both" }, 24, 16),
}
local step_down_two = {
  -- Clear of the edge first, then down.
  { 110, x = 0, y = 4, lean = 4, my = 28 },
  { 90, n = 2, x = 21, y = -2, lean = 2, f1x = 20, f1y = 4, f2x = 24, f2y = 4, mx = 25, my = 22 },
  { 170, n = 4, ease = "in", x = 23, y = 29, lean = 1, f1x = 22, f1y = -29, f2x = 25, f2y = -29, mx = 26, my = 53, beard = -1, blown = 1 },
  { 60, x = 24, y = 38, lean = 3, hy = 1, f1x = 21, f1y = -32, f2x = 27, f2y = -32, my = 61, mx = 27, ma = 23, blown = 0, beard = 1, over = dust{ { 27, 1, 64 }, { 61, 1, 64 } } },
  { 230, y = 39, my = 61.4, over = dust{ { 26, 3, 63 }, { 65, 3, 63 } } },
  ease_at({ 360, n = 4, ease = "both" }, 24, 32),
}
local FALLING = { y = 1, blown = 1, f1x = -1, f1y = 4, f2x = 2, f2y = 6, my = 22, ma = 20, s1 = -1, s2 = -1, lean = 1 }
local fall = { { 80 }, { 80, blown = 1.6, f1y = 5, f2y = 5, my = 21.4 } }
local land = {
  { 70, y = 6, lean = 3, hy = 1, my = 29.2, mx = 3.5, ma = 23, f1x = -3, f2x = 3, f1y = 0, f2y = 0, beard = 1, blown = 0, over = dust{ { 0, 1 }, { 34, 1 } } },
  { 260, y = 7, hy = 1, my = 29.4, over = dust{ { -3, 3, 31 }, { 37, 3, 31 } } },
  ease{ 420, n = 5, ease = "both" },
}

-- On a ladder: squeezed in, with the mace on his back. Rungs are at y = 3, 11, 19 and 27
-- when he is level with a block, and drop 1 px per pixel climbed. So do planted hands
-- and boots, which then reach two rungs up.
local LADDER = {
  from_behind = true, mace_last = true, grip = "none", x = -6, y = -3, turn = 1, h1x = 2.5, h1y = 3, h2x = 13.5, h2y = 3,
  f1x = 4.5, f1y = 27, f2x = 11.5, f2y = 27, mx = 5, my = 28, ma = 53, d2 = 11, length = 26,
}
local function reach(i, start, highest)
  local phase = (i - start) % 16
  if phase <= 10 then return highest + phase end
  local k = (phase - 10) / 6
  k = k * k * (3 - 2 * k)
  return highest + 10 - 10 * k
end
-- `lowest_hand` keeps his hands on the ladder when it ends below where he would reach.
local function climbing(lowest_hand)
  local keys = {}
  for i = 0, 15 do
    local sway = math.sin(i / 8 * math.pi)
    keys[#keys + 1] = { 62.5, lean = 0.5 * sway, s1 = -1.2 * sway, s2 = 1.2 * sway, at_y = -i,
      h1y = math.max(reach(i, 0, -5), lowest_hand(i)), h2y = math.max(reach(i, 8, -5), lowest_hand(i)),
      f1y = reach(i, 11, 22), f2y = reach(i, 3, 22) }
  end
  return keys
end
local ladder = climbing(function() return -99 end)
local ladder_high = climbing(function(i) return i + 1 end)
local ladder_top = climbing(function(i) return math.min(17 + i, 22) end)
-- He draws the mace, rams it up, and slings it back.
local ladder_up = {
  { 80 }, { 140, n = 2, h2x = 18.5, h2y = 14, y = -2 }, { 80, h2x = 11.6, h2y = 19.2 },
  { 80, grip = "near", mx = 12, my = 33, ma = 70, length = 30, d2 = 13 },
  { 160, n = 2, mace_last = false, mx = 22.5, my = 38, ma = 95, length = MACE, d2 = 19, y = -1, lean = 0.5 },
  { 280, n = 3, ease = "both", my = 40, y = 0 }, { 40 },
  { 40, mx = 25, my = 27, ma = 106, d2 = 19, y = -3, lean = 0, s2 = -1 },
  { 120, mx = 27, my = 16, ma = 118, d2 = 19, y = -5, s2 = -2, over = flash(9, -17) }, { 340, my = 16.7 },
  { 200, n = 2, mx = 24, my = 30, ma = 98, y = -3, s2 = 0 }, { 80, mx = 22, my = 36, ma = 92, length = 33 },
  { 80, mace_last = true, mx = 12, my = 33, ma = 70, length = 30, d2 = 13 }, { 80, mx = 5, my = 28, ma = 53, length = 26, d2 = 11 },
  { 60, grip = "none", h2x = 11.6, h2y = 19.2 }, { 140, n = 2, h2x = 18, h2y = 11 }, { 80, h2x = 13.5, h2y = 3 }, { 920 },
}
local ladder_down = {
  { 140, y = -2, my = 29 }, { 330, n = 4, ease = "out", f2x = 15.5, f2y = 21, y = -6, my = 25, lean = -0.5 },
  { 330, n = 3, ease = "both", f2y = 20, y = -7, my = 24 }, { 60 },
  { 40, f2x = 12, f2y = 29, y = -3, my = 28 },
  { 120, f2x = 10.5, f2y = 36, y = 0, my = 31, lean = 0, hy = 1, over = flash(10, 38) },
  { 340, f2y = 35, y = -0.6 }, { 240, n = 2, f2x = 12.5, f2y = 29, y = -3, my = 28, hy = 0 }, { 120, f2x = 11.5, f2y = 27 }, { 1280 },
}
local ladder_hurt = { { 60, hx = 1, s2 = -1 }, { 80, x = -5, hx = 0, s1 = 1 }, { 100, x = -6, s1 = 0, s2 = 0 } }

-- He kneels as the smoke clears, the way he will die.
local arrive = {
  { 420 }, { 220, n = 2, hy = 1 },
  { 360, n = 4, ease = "both", kneel = false, y = 2, lean = 1, hy = 0, mx = 31, my = 5, ma = -90, d2 = 1.5, length = 20.5, h1x = 2.5, h1y = 22.5 },
  { 200, y = 0, lean = 0, my = 4, length = 21.5 },
  { 320, n = 4, ease = "both", mx = EASE.mx, my = EASE.my, ma = EASE.ma, d2 = EASE.d2, length = MACE, h1x = EASE.h1x, h1y = EASE.h1y },
}
local KNEELING = { grip = "near", hang = true, kneel = true, y = 8, lean = 3, hy = 3, mx = 31, my = 9, ma = -90, d2 = 1.5, length = 16.5, h1x = 5, h1y = 27 }
-- Three slow beats on the ground with the butt of the mace.
local DRUMMING = { grip = "near", hang = true, mx = 31.5, my = 30.4, ma = 90, d2 = 15, h1x = 2.5, h1y = 22.5 }
local cheer = { { 500 } }
for _ = 1, 3 do
  for _, key in ipairs{
    { 200, n = 2, ease = "out", my = 22, y = -1 }, { 120 }, { 60, my = 29, y = 0 },
    { 90, my = 30.4, y = 1, beard = 1, hy = 1, over = dust{ { 26, 2 }, { 37, 2 } } }, { 230, beard = 0, hy = 0 },
  } do cheer[#cheer + 1] = key end
end
cheer[#cheer + 1] = { 500 }
local sulk = {
  { 500 }, { 460, n = 5, ease = "both", mx = 12, my = 20.5, ma = -14, d1 = 3, d2 = 11, y = 1, lean = 2, s1 = 1, s2 = 1 },
  { 360, n = 3, ease = "both", hy = 3, hx = 1, s1 = 2, s2 = 2, y = 2, my = 21 }, { 700 }, { 300, y = 1, my = 20.5 }, { 700, y = 2, my = 21 },
  ease{ 520, n = 5, ease = "both" },
}

-- { tag, start, keys, how the game is told where the feet are }
local STRAIGHT = { straight = true }
local ANIMATIONS = {
  { "idle", STRAIGHT, joined({ { 620 } }, BREATH) },
  { "walk", STRAIGHT, walk },
  { "attack", STRAIGHT, sweep },
  { "attack_up", STRAIGHT, ram },
  { "attack_down", STRAIGHT, low_sweep },
  { "hurt", STRAIGHT, hurt },
  { "death", STRAIGHT, death },
  { "climb", {}, step_up, 0 },
  { "climb_two", {}, step_up_two, 0 },
  { "roll", {}, step_down, -8 },
  { "roll_two", {}, step_down_two, -8 },
  { "fall", FALLING, fall },
  { "land", FALLING, land },
  { "ladder", LADDER, ladder, "at" },
  { "ladder_high", LADDER, ladder_high, "at" },
  { "ladder_top", LADDER, ladder_top, "at" },
  { "ladder_up", LADDER, ladder_up, "at" },
  { "ladder_down", LADDER, ladder_down, "at" },
  { "ladder_hurt", LADDER, ladder_hurt, "at" },
  { "arrive", KNEELING, arrive },
  { "cheer", DRUMMING, cheer },
  { "sulk", STRAIGHT, sulk },
}

-- Output ---------------------------------------------------------------------

local spr = Sprite(WIDTH, HEIGHT, ColorMode.INDEXED)
local pal = Palette(#COLORS + 1)
pal:setColor(0, Color{ r = 0, g = 0, b = 0, a = 0 })
for i, c in ipairs(COLORS) do
  local h = c[2]
  pal:setColor(i, Color{ r = tonumber(h:sub(1, 2), 16), g = tonumber(h:sub(3, 4), 16), b = tonumber(h:sub(5, 6), 16) })
end
spr:setPalette(pal)
spr.layers[1].name = "brute"

local function draw(frame, dx, dy)
  local c = (frame.from_behind and draw_back or draw_front)(frame)
  local drawn = canvas(math.huge)
  for y, row in pairs(c.rows) do for x, ch in pairs(row) do drawn:put(x - dx, y - dy, ch) end end
  drawn:tidy()
  local image = Image(spr.spec)
  for y, row in pairs(drawn.rows) do for x, ch in pairs(row) do
    local px, py = x - 16 + HALF, y + ABOVE
    assert(px >= 0 and py >= 0 and px < WIDTH and py < HEIGHT, "drawn outside the frame at " .. px .. "," .. py)
    image:drawPixel(px, py, INDEX[ch])
  end end
  return image
end

local n, ranges = 0, {}
for _, animation in ipairs(ANIMATIONS) do
  local first, places, last_image, last_place = n + 1, {}, nil, nil
  for _, frame in ipairs(animate(animation[2], animation[3])) do
    if animation[4] == "at" then frame.floor = 47 end
    local steps = type(animation[4]) == "number"
    if steps then frame.floor = 80 end
    local dx, dy = steps and round(frame.x) or 0, steps and round(frame.y) or 0
    local place = steps and (dx + animation[4]) .. "," .. dy or "0," .. round(frame.at_y)
    local image = draw(frame, dx, dy)
    if last_image and place == last_place and image:isEqual(last_image) and not animation[1]:match("^ladder$") and not animation[1]:match("^ladder_[ht][io]") then
      spr.frames[n].duration = spr.frames[n].duration + frame.ms / 1000
    else
      n = n + 1
      if n > 1 then spr:newEmptyFrame(n) end
      spr.frames[n].duration = frame.ms / 1000
      spr:newCel(spr.layers[1], n, image, Point(0, 0))
      places[#places + 1] = place
      last_image, last_place = image, place
    end
  end
  ranges[#ranges + 1] = { animation[1], first, n, animation[4] and table.concat(places, " ") or "" }
end
-- Tags come last: one that ends on the final frame grows as frames are added.
for _, range in ipairs(ranges) do
  local tag = spr:newTag(range[2], range[3])
  tag.name, tag.data = range[1], range[4]
end
local slice = spr:newSlice(Rectangle(HALF - 16, ABOVE, 32, 32))
slice.name = "body"
slice.pivot = Point(16, 32)
spr:saveAs(out)
print("drew " .. n .. " frames of " .. WIDTH .. "x" .. HEIGHT)
