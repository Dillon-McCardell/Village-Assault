-- Draws the first version of grunt_lvl1.aseprite: every part is a text grid, one
-- character per pixel, and every frame places those parts. After that the
-- .aseprite file is the source of truth, so this refuses to replace it (and any
-- hand edits) unless run with --script-param force=1.
-- Run: aseprite -b --script-param out=FILE.aseprite --script tools/art/draw_grunt.lua
local out = app.params.out
if app.fs.isFile(out) and app.params.force ~= "1" then
  error(out .. " exists. Pass --script-param force=1 to redraw it and lose hand edits.")
end

-- Shared with the Village Hall and terrain. T, M and t are the team colors that
-- export_troop.lua swaps for the red team.
local COLORS = {
  { "K", "241f31" }, { "W", "f8fbff" }, { "L", "c9d2de" }, { "S", "929db0" }, { "D", "5b6478" },
  { "F", "f7cfa3" }, { "P", "ef8f7c" }, { "O", "c4682f" }, { "B", "62382c" }, { "b", "a5663e" },
  { "G", "ffba49" }, { "g", "b8752a" }, { "T", "57caff" }, { "M", "3b8fd6" }, { "t", "28569b" },
}
local INDEX = {}
for i, c in ipairs(COLORS) do INDEX[c[1]] = i end
local SIZE, GROUND = 32, 31 -- the outline's lowest row

local PARTS = {
  boot = { 0, 29, { ".bb", "BBB" } },
  leg = { 0, 26, { ".bb", ".bb", ".bb", ".bb", "BBB" } }, -- dangling
  boot_up = { 0, 28, { "BB.", "BBb", "BB." } },
  tunic = { 11, 25, {
    ".TTTTTTTM.",
    ".TTTTTTTMt",
    "TTTGGTTTMt",
    "TTTGGTTTMt",
    "MTMTMTMTtt" } },
  face = { 11, 21, {
    "OFFFFFFFFF",
    "OFWKFFFFWK",
    "OFWKFFFFWK",
    ".PFFKWKFP." } },
  face_shut = { 11, 21, {
    "OFFFFFFFFF",
    "OFFFFFFFFF",
    "OFKKFFFFKK",
    ".PFFKWKFP." } },
  face_shock = { 11, 19, {
    "OOOOOOOOOO",
    "OOFFFFFFFO",
    "OWWWFFFWWW",
    "OWKWFFFWKW",
    "OWWWFFFWWW",
    ".PFFKKKFP." } },
  face_pain = { 11, 21, {
    "OFFFFFFFFF",
    "OKFFFFFFFK",
    "OFKFFFFFKF",
    "OKPFKWKPFK" } },
  face_daze = { 11, 21, {
    "OFFFFFFFFF",
    "OFKWFFFFKW",
    "OFWKFFFFWK",
    ".PFFKWKFP." } },
  -- Climbing needs both hands, so the knife goes between his teeth.
  knife_teeth = { 12, 24, { "bbGWLLLS" } },
  -- One tucked ball, turned a quarter at a time so it stays pixel perfect.
  ball = { 9, 17, {
    ".....LLLLS....",
    "...LLWWLGGSS..",
    "..LLWWLLGGSSS.",
    "..LLWLLGGSSSS.",
    ".TgLLLLGGSSSg.",
    ".TTgGGGGGGGGg.",
    "TTTTOFWKFFWKO.",
    "TTTTOFWKFFWKFP",
    "TTTTTFFKWKFFbb",
    "MTGGTTSSSLLbbB",
    ".MGGTTMSDLLbBB",
    ".MMTTTMMtbbBB.",
    "..tMMTTTtBBB..",
    "....tttttt...." } },
  star = { 0, 0, { ".G.", "GWG", ".G." } },
  helmet = { 10, 17, {
    "....LLSS....",
    "..LLLGGSSS..",
    ".LWWLGGSSSS.",
    ".LWLLGGSSSD.",
    "gGGGGGGGGGGg",
    ".....SS.....",
    ".....SS....." } },
  helmet_down = { 10, 17, { -- resting on the ground
    "....LLSS....",
    "..LLLGGSSS..",
    ".LWWLGGSSSS.",
    ".LWLLGGSSSD.",
    "gGGGGGGGGGGg" } },
  hand = { 8, 25, { "..MM", ".SMt", "LSS.", "LSD." } },
  hand_up = { 7, 20, { "LS..", "LSS.", ".SM.", "..MM", "..Mt", "...M" } },
  hand_out = { 6, 24, { "LS...", "LSSMM", ".SDMt" } },
  knife_up = { 22, 18, { "...W.", "..WL.", "..WL.", ".gGGg", ".LLS.", ".LSSD", "MLSD.", "Mt..." } },
  knife_forward = { 20, 23, { "....g....", "MMLLGWWWW", "MtLSGLLL.", "..SDg...." } },
  knife_low = { 20, 24, { "MM....", "MLLg..", "tLSGW.", "..GLWL", ".g..LW" } },
  knife_back = { 18, 12, {
    "W.....", "LW....", ".LW.g.", "..LG..", "..gLLS", "...LSD", "...MM.", "...MM.", "...Mt.", "...Mt.", "...Mt.", "...Mt.", "...Mt." } },
  knife_flat = { 21, 28, { "...g...", "bbbGWWW", "...gLL." } },
  -- Seen from behind, facing a ladder.
  helmet_back = { 10, 17, {
    "....LLSS....",
    "..LLLGGSSS..",
    ".LWWLGGSSSS.",
    ".LWLLGGSSSD.",
    "gGGGGGGGGGGg" } },
  hair_back = { 11, 21, {
    "OOOOOOOOOB",
    "OOOOOOOOOB",
    "POOOOOOOBP",
    "...PFFP..." } },
  hair_tall = { 11, 19, { -- when the helmet flies up
    ".OOOOOOOO.",
    "OOOOOOOOOB",
    "OOOOOOOOOB",
    "OOOOOOOOOB",
    "POOOOOOOBP",
    "...PFFP..." } },
  tunic_back = { 11, 25, {
    ".TTTTTTTM.",
    ".TTTTTTTMt",
    "TTTTTTTTMt",
    "BBBBBBBBBB",
    "MTMTMTMTtt" } },
  tunic_knife = { 11, 25, { -- the knife is tucked in his belt while he climbs
    ".TTTTTTbb.",
    ".TTTTGbbMt",
    "TTTTWGGTMt",
    "BBBWLSBBBB",
    "MTWLSTMTtt" } },
  -- Boots go on the rungs, between the rails.
  leg_left = { 12, 21, { "bb.", "bb.", "bb.", "bb.", "bb.", "bb.", "bb.", "bb.", "bbb", "BBB" } },
  leg_right = { 17, 21, { ".bb", ".bb", ".bb", ".bb", ".bb", ".bb", ".bb", ".bb", "bbb", "BBB" } },
  crouch_left = { 8, 26, { ".bb....", "bbbb...", ".bbbb..", "...bbb.", "....BBB" } },
  crouch_right = { 17, 26, { "....bb.", "...bbbb", "..bbbb.", ".bbb...", "BBB...." } },
  stab_up = { 0, 0, { "..W..", ".WL..", ".WL..", ".WL..", ".WL..", "gGGGg", ".LLS.", ".LSD." } },
  stab_down = { 0, 0, { ".LLS.", ".LSD.", "gGGGg", ".LW..", ".LW..", ".LW..", ".LW..", "..W.." } },
  spark = { 0, 0, { "..G..", "..W..", "GWWWG", "..W..", "..G.." } },
  -- Knives with a fist around the handle, at other angles.
  diag_up = { 0, 0, { ".....WW", "....WWL", ".g.WWL.", ".gGWL..", "LLSGg..", "LSD.gg." } },
  diag_down = { 0, 0, { "LLS.gg.", "LSSGg..", ".gGLW..", ".g.LWW.", "....LWW", ".....LW" } },
  fwd = { 0, 0, { "...g...", "LLSGWWWW", "LSDGLLL.", "...g..." } },
  back_up = { 0, 0, { "WW.....", "LWW....", ".LWW.g.", "..LWGg.", "..gGLLS", "...gLSD" } },
  knife_dropped = { 1, 28, { "...g...", "bbbGWWW", "...gLL." } },
  leg_back = { 0, 25, { "....bb", "..bbb.", "BBbb..", "BB...." } },
  leg_out = { 0, 28, { "....BB", "bbbbBB", "bbbbBB" } }, -- sitting, toes up
  -- Lying on his back, flat on the ground. Only the near leg shows.
  flat_body = { 14, 24, {
    ".TTTT...",
    "TTTTTTM.",
    "TTGGTTMt",
    "TTGGTTMt",
    "TTTTTTMt",
    "MTTTTMtt",
    "MMMMMttt" } },
  flat_breath = { 14, 23, {
    ".TTTT...",
    "TTTTTTM.",
    "TTTTTTMt",
    "TTGGTTMt",
    "TTGGTTMt",
    "TTTTTTMt",
    "MTTTTMtt",
    "MMMMMttt" } },
  flat_leg = { 0, 26, { "...BB.", "...BBB", "bbbBBB", "bbbBB.", "bbbBB." } },
  flat_toe = { 0, 26, { "......", "...BBB", "bbbBBBB", "bbbBBB", "bbbBB." } }, -- the boot rolls outward
  leg_high = { 0, 0, { "BBB..", "BBbb.", ".bbb.", ".bbb.", "..bbb", "..bbb", "..bbb" } },
  leg_mid = { 0, 0, { ".....BB.", "....BBBB", "..bbbBBB", ".bbbbbB.", "bbbbb...", "bbb....." } },
  flat_arm = { 14, 27, { "MM....", "MMLLS.", ".tLSSD", "..SSDD" } },
  tear = { 0, 0, { "W", "L" } },
  tear_side = { 0, 0, { "WL" } },
  dust_l = { 0, 27, { "..bb.", ".bbbb", "bbbbb", "bbb.b" } },
  dust_s = { 0, 29, { ".b", "bb" } },
  slash = { 0, 0, { "WWW....", "..WWW..", "...WWW.", "....WWL", ".....WL", ".....WL", ".....WL", "....WL.", "....L.." } },
  slash_down = { 0, 0, { "WW....", ".WWW..", "...WW.", "...WWL", "....WL", "....WL", "....L." } },
  glint = { 0, 0, { "...W...", "...W...", "..WWW..", "WWWWWWW", "..WWW..", "...W...", "...W..." } },
}
-- Drawn as they are, without an outline.
local UNLINED = { tear = true, tear_side = true, dust_l = true, dust_s = true, slash = true, slash_down = true, glint = true }
-- Faces for louder moments. The "fly" ones show his hair when the helmet lifts off.
for name, rows in pairs{
  happy = { "OFFKFFFFKF", "OFKFKFFKFK", "OFFFFFFFFF", ".PKKWKKPP." },
  yell = { "OFFKFFFFKF", "OFKFKFFKFK", "OFFKKKKFFF", ".PFKPPKFP." },
  wide = { "OWWWFFFWWW", "OWKWFFFWKW", "OWWWFFFWWW", ".PFFKKKFP." },
  cry = { "OKFFFFFFFK", "OFKKFFFKKF", "OFFKKKKFFF", ".PFKPPKFP." },
} do
  PARTS["face_" .. name] = { 11, 21, rows }
  PARTS["fly_" .. name] = { 11, 17, { ".O..O..O.O", ".OO.OO.OO.", "OOOOOOOOOB", "OOFOOFFOOB", table.unpack(rows) } }
end
local function turned(rows)
  local out = {}
  for y = 1, #rows do
    local line = {}
    for x = 1, #rows do line[x] = rows[#rows + 1 - x]:sub(y, y) end
    out[y] = table.concat(line)
  end
  return out
end
for quarter = 1, 3 do
  local before = quarter == 1 and "ball" or "ball_" .. (quarter - 1)
  PARTS["ball_" .. quarter] = { 9, 17, turned(PARTS[before][3]) }
end
-- The rim sits right on the face and the hem on the boots, with no line between.
local OPEN_BELOW = { helmet = true, tunic = true, helmet_back = true, hair_back = true }
-- "seal" closes gaps in the outline, and "back" layers are arms on the far side of
-- him, between his chest and a ladder.
local LAYERS = { "under", "seal", "flat", "far boot", "near boot", "off hand", "back arm", "back knife", "tunic", "face",
  "helmet", "front arm", "knife", "near hand", "flat arm", "ball", "star", "over" }

-- Frame helpers. Each entry is { part, dx, dy, lean }: lean slides the top row
-- sideways and lower rows proportionally less, which tilts without blurring.
local function pose(p)
  local bx, by, bl = p.x or 0, p.y or 0, p.lean or 0
  local hx, hy, hl = bx + (p.hx or 0), by + (p.hy or 0), p.hl or 0
  return {
    ms = p.ms,
    ["far boot"] = not p.no_boots and { p.boot or "boot", 17 + (p.fx or 0), -(p.fy or 0) } or nil,
    ["near boot"] = not p.no_boots and { p.boot or "boot", 12 + (p.nx or 0), -(p.ny or 0) } or nil,
    ["off hand"] = p.off ~= false and { p.off or "hand", bx + (p.ox or 0), by + (p.oy or 0) } or nil,
    tunic = p.tunic ~= false and { "tunic", bx, by, bl } or nil,
    face = p.face ~= false and { p.face or "face", bx + (p.facex or bl), by + (p.facey or 0) } or nil,
    helmet = p.helmet ~= false and { p.helmet or "helmet", hx, hy, hl } or nil,
    at = p.at,
    ball = p.ball and { p.ball, 0, 0 } or nil,
    ["near hand"] = p.near and { p.near, bx + (p.rx or 0), p.ry or 0 } or nil,
    star = p.star and { "star", p.star[1], p.star[2] } or nil,
    knife = p.knife ~= false and { p.knife or "knife_up", bx + (p.kx or 0), (p.knife == "knife_flat" and 0 or by) + (p.ky or 0) } or nil,
  }
end

-- Walk: 16 frames of 62.5 ms cover 32 px, two full strides, at the Grunt's
-- 32 px/s. A planted boot slides back exactly 2 px per frame, so it never skates.
-- The helmet sways over both strides, always about to take the Grunt with it.
local STRIDE = { { 3, 0 }, { 1, 0 }, { -1, 0 }, { -3, 0 }, { -3, 1 }, { -1, 2 }, { 1, 2 }, { 3, 1 } }
local SWAY = { 0, 1, 1, 2, 2, 2, 1, 1, 0, -1, -1, -2, -2, -2, -1, -1 }
local DROP = { 0, 0, 0, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
local walk = {}
for i = 1, 16 do
  local near, far = STRIDE[(i - 1) % 8 + 1], STRIDE[(i + 3) % 8 + 1]
  local s = SWAY[i]
  local lean = s >= 2 and 1 or (s <= -2 and -1 or 0)
  walk[i] = pose{ ms = 62.5,
    y = ((i - 1) % 4 == 1 or (i - 1) % 4 == 2) and -1 or 0, lean = lean,
    nx = near[1] + 2, ny = near[2], fx = far[1] - 2, fy = far[2],
    hx = s, hy = DROP[i], hl = lean,
    off = (s >= 2 or s <= -2) and "hand_out" or "hand", ox = 0, oy = s == 1 and -1 or 0,
    ky = s <= -1 and -1 or (s >= 2 and 1 or 0) }
end

-- Steps between blocks. `at` is where the feet are drawn, in pixels from the block
-- he leaves (x forward, y down). The game shows these by distance covered, so they
-- always fit the 16 px step. Nothing may overlap the block: while climbing that is
-- x >= 24 below its top edge, and after a roll x < 8.
-- An arm from the shoulder to a fist, for hands that stay put while he moves.
-- Below row `top` they stay left of `wall`, bending over the ledge at the elbow.
local function arm(name, sx, sy, hx, hy, far, wall, top)
  local grid = {}
  local function put(x, y, ch)
    grid[y] = grid[y] or {}
    grid[y][x] = ch
  end
  local steps = math.max(math.abs(hx - sx), math.abs(hy - sy), 1)
  for i = 0, steps do
    local x, y = math.floor(sx + (hx - sx) * i / steps + 0.5), math.floor(sy + (hy - sy) * i / steps + 0.5)
    if wall and y >= top - 1 then x = math.min(x, wall - 3) end
    put(x, y, far and "t" or "M"); put(x + 1, y, "t")
  end
  local fist = far and { "SS", "SD" } or { "LLS", "LSD" }
  for r, row in ipairs(fist) do for c = 1, #row do put(hx + c - 1, hy + r - 2, row:sub(c, c)) end end
  local rows = {}
  for y = 1, SIZE do
    local line = {}
    for x = 1, SIZE do line[x] = grid[y - 1] and grid[y - 1][x - 1] or "." end
    rows[y] = table.concat(line)
  end
  PARTS[name] = { 0, 0, rows }
  OPEN_BELOW[name] = true -- a fist rests right on the ledge
end
local climb_count = 0
-- hands: how far past the ledge's corner his fists hold on, or nil for none.
-- They are placed from `at`, so they never slip as the body rises.
local function climb(p)
  climb_count = climb_count + 1
  p.knife, p.off = p.knife or "knife_teeth", p.off or false
  local frame = pose(p)
  if p.hands then
    local bx, by = p.x or 0, p.y or 0
    local corner, top = 24 - p.at[1], 32 - 16 - p.at[2]
    local near, far = "near arm " .. climb_count, "far arm " .. climb_count
    arm(near, 19 + bx, 26 + by, corner + p.hands, top - 1, false, corner, top)
    arm(far, 17 + bx, 24 + by, corner + p.hands + 4, top - 1, true, corner, top)
    frame["near hand"] = { near, 0, 0 }
    frame["off hand"] = { far, 0, 0 }
  elseif p.reach then
    local near, far = "near arm " .. climb_count, "far arm " .. climb_count
    arm(near, 19, 25 + (p.y or 0), 21, p.reach, false)
    arm(far, 12, 25 + (p.y or 0), 10, p.reach + 1, false)
    frame["near hand"] = { near, 0, 0 }
    frame["off hand"] = { far, 0, 0 }
  end
  if p.near_leg then frame["near boot"] = p.near_leg end
  if p.far_leg then frame["far boot"] = p.far_leg end
  return frame
end
local function ball(turn, x, y)
  return pose{ ms = 60, at = { x, y }, ball = turn == 0 and "ball" or "ball_" .. turn,
    off = false, tunic = false, face = false, helmet = false, knife = false } -- his boots poke out behind
end
local daze = {}
for i = 1, 6 do
  local frame = {}
  for k, v in pairs(walk[i]) do frame[k] = v end
  frame.face = { "face_daze", frame.face[2], frame.face[3] }
  frame["off hand"] = { "hand", 1, 0 }
  frame.star = { "star", ({ 8, 12, 17, 21, 17, 12 })[i], ({ 13, 11, 12, 13, 11, 12 })[i] }
  daze[i] = frame
end

-- Ladders: he faces the rungs, so these show his back. Rungs are 8 px apart. In a
-- frame whose feet are drawn i px above the bottom of a ladder tile, a boot resting
-- on a rung has its sole on row 17 + i, give or take a rung, and a hand holding one
-- is centered on row 19 + i.
local bent_arm_count, REACH = 0, 48
-- An arm from shoulder to elbow to fist. A bare one has no fist, for knife arms.
local function bent_arm(sx, sy, ex, ey, hx, hy, bare)
  bent_arm_count = bent_arm_count + 1
  local grid = {}
  local function put(x, y, ch)
    if x < 0 or y < 0 or x >= REACH or y >= REACH then return end
    grid[y] = grid[y] or {}
    grid[y][x] = ch
  end
  local function line(ax, ay, bx, by)
    local steps = math.max(math.abs(bx - ax), math.abs(by - ay), 1)
    for i = 0, steps do
      local x, y = math.floor(ax + (bx - ax) * i / steps + 0.5), math.floor(ay + (by - ay) * i / steps + 0.5)
      put(x, y, "M"); put(x + 1, y, "t")
    end
  end
  line(sx, sy, ex, ey); line(ex, ey, hx, hy + 1)
  if not bare then
    for r, row in ipairs{ "LLS", "LSS", "SDD" } do for c = 1, 3 do put(hx + c - 2, hy + r - 2, row:sub(c, c)) end end
  end
  local rows = {}
  for y = 1, REACH do
    local row = {}
    for x = 1, REACH do row[x] = grid[y - 1] and grid[y - 1][x - 1] or "." end
    rows[y] = table.concat(row)
  end
  local name = "bent arm " .. bent_arm_count
  PARTS[name] = { 0, 0, rows }
  return { name, 0, 0 }
end
-- `out` swings a moving hand wide, clear of his helmet.
local function left_arm(x, y, hy, out)
  return bent_arm(11 + x, 26 + y, 7 - out, math.max(22 + y, hy + 1), 8 - out, hy)
end
local function right_arm(x, y, hy, out)
  return bent_arm(19 + x, 26 + y, 22 + out, math.max(22 + y, hy + 1), 22 + out, hy)
end
-- A limb's row at frame i of 16. It holds a rung for 8 frames from `start`, sinking
-- 1 px per frame as he rises, then swings up two rungs. Second result: how wide.
local function gait(i, start, first)
  local k = (i - start) % 16
  if k < 8 then return first + k, 0 end
  local t = (k - 8) / 8
  local row = first + 8 - 8 * t * t * (3 - 2 * t) - ((t > 0.6 and t < 0.95) and 1 or 0)
  return math.floor(row + 0.5), (k == 8 or k == 15) and 1 or 2
end
-- A raised leg is hidden by his tunic until a whole boot shows below it.
local function on_rungs(frame, left, right, hem)
  frame["far boot"] = left >= hem + 3 and { "leg_left", 0, left - 30 } or nil
  frame["near boot"] = right >= hem + 3 and { "leg_right", 0, right - 30 } or nil
end

local LADDER_SWAY = { 0, 0, 1, 1, 1, 1, 1, 0, 0, 0, -1, -1, -1, -1, -1, 0 }
local LADDER_BOB = { 0, 0, -1, -1, -1, 0, 0, 0, 0, 0, -1, -1, -1, 0, 0, 0 }
-- One tile, 1 px per frame: two rungs, one for each hand. Backward, he climbs down.
local ladder = {}
for i = 0, 15 do
  local left, left_out = gait(i, 1, 12)
  local right, right_out = gait(i, 9, 12)
  local s = LADDER_SWAY[i + 1]
  local frame = { ms = 52.5, at = { 0, -i },
    ["off hand"] = left_arm(s, -6, left, left_out),
    ["back arm"] = right_arm(s, -6, right, right_out),
    tunic = { "tunic_knife", s, -6 },
    face = { "hair_back", s, -6 },
    helmet = { "helmet_back", s, LADDER_BOB[i + 1] - 6, s } }
  on_rungs(frame, gait(i, 13, 22), gait(i, 5, 22), 23)
  ladder[i + 1] = frame
end

-- The last tile. There are no rungs above it, so he pushes down on the top one
-- until he can step up. { left hand, right hand, left boot, right boot, body }
local TOP = {
  { 15, 19, 25, 28, -6 }, { 20, 20, 26, 29, -6 }, { 21, 21, 27, 30, -6 }, { 22, 22, 28, 29, -6 },
  { 23, 23, 29, 26, -6 }, { 24, 24, 30, 22, -6 }, { 25, 25, 29, 23, -6 }, { 26, 26, 27, 24, -6 },
  { 27, 27, 24, 25, -6 }, { 28, 28, 23, 26, -5 }, { 28, 28, 23, 27, -5 }, { 27, 28, 24, 28, -4 },
  { 27, 27, 26, 29, -4 }, { 26, 27, 27, 30, -4 }, { 26, 26, 28, 29, -4 }, { 26, 26, 29, 29, -3 },
}
local ladder_top = {}
for i, p in ipairs(TOP) do
  local y = p[5]
  local function side_arm(x, hx, ex, hy)
    if hy <= 22 + y + 3 then return hx == 8 and left_arm(0, y, hy, i == 1 and 1 or 0) or right_arm(0, y, hy, 0) end
    return bent_arm(x, 26 + y, ex, math.floor((26 + y + hy) / 2), hx, hy)
  end
  local frame = { ms = 52.5, at = { 0, 1 - i },
    ["off hand"] = side_arm(10, 8, 7, p[1]),
    ["back arm"] = side_arm(20, 22, 22, p[2]),
    tunic = { "tunic_knife", 0, y },
    face = { "hair_back", 0, y },
    helmet = { "helmet_back", 0, y + ((i >= 5 and i <= 9) and 1 or 0) } }
  on_rungs(frame, p[3], p[4], 29 + y)
  ladder_top[i] = frame
end

-- Fighting from a ladder: one hand holds on and both boots stay on one rung. `at`
-- makes room in the frame for a knife pointing down.
local function ladder_fighter(p)
  local up = p.at and -p.at or 0
  local x, y = p.x or 0, (p.y or 0) + up - 4
  local legs = (p.y or 0) >= 1 and "crouch_" or "leg_"
  local kind, kx, ky, ex, ey = table.unpack(p.knife)
  local knife = { kind, kx - 2, ky + up - (kind == "stab_up" and 6 or 1) }
  local arm_part = bent_arm((p.front and 21 or 19) + x, 26 + y, ex, ey + up, kx, ky + up, true)
  local spark = p.spark and { p.spark[3] or "spark", p.spark[1], p.spark[2] + up } or nil
  return { ms = p.ms, at = { 0, p.at or 0 },
    ["far boot"] = { legs .. "left", 0, up }, ["near boot"] = { legs .. "right", 0, up },
    ["off hand"] = left_arm(x, y, 16 + up, 0),
    [p.front and "front arm" or "back arm"] = arm_part,
    [p.front and "knife" or "back knife"] = knife,
    tunic = { "tunic_back", x, y },
    face = { p.hair or "hair_back", x, y },
    helmet = { "helmet_back", x + (p.hx or 0), y + (p.hy or 0), p.lean or 0 },
    star = spark }
end

-- Poses with free arms, for everything he does off the beaten path. L and R are
-- where his hands go, { x, y } in the frame with an optional elbow, never further
-- than `reach` from the shoulder. K is the knife in his right hand.
local GRIP = { stab_up = { -2, -6 }, stab_down = { -2, -1 }, diag_up = { -1, -5 }, diag_down = { -1, -1 }, fwd = { -1, -2 }, back_up = { -5, -5 } }
local function fig(p)
  p.knife, p.off = false, false
  local frame, x, y = pose(p), p.x or 0, p.y or 0
  local function arm_to(hand, side, shoulder, bare)
    local dx, dy, reach = hand[1] - shoulder - x, hand[2] - 26 - y, p.reach or 9
    local far = math.sqrt(dx * dx + dy * dy)
    if far > reach then
      hand = { math.floor(shoulder + x + dx * reach / far + 0.5), math.floor(26 + y + dy * reach / far + 0.5) }
    end
    local sx = (side < 0 and 11 or 19) + x
    return bent_arm(sx, 26 + y, hand[3] or math.floor((sx + hand[1]) / 2) + side,
      hand[4] or math.floor((26 + y + hand[2]) / 2) + 1, hand[1], hand[2], bare), hand
  end
  if p.L then frame[p.over_face and "near hand" or "off hand"] = arm_to(p.L, -1, 11) end
  if p.R then
    local hand
    frame["front arm"], hand = arm_to(p.R, 1, 20, p.K)
    if p.K then frame.knife = { p.K, hand[1] + GRIP[p.K][1], hand[2] + GRIP[p.K][2] } end
  end
  if p.near_leg then frame["near boot"] = p.near_leg end
  if p.far_leg then frame["far boot"] = p.far_leg end
  -- `turn` lays the whole figure on its back, a quarter turn at a time, and `move`
  -- slides it into place. `over` and `under` stay upright.
  frame.turn, frame.move, frame.shift, frame.over, frame.under, frame.sealed = p.turn, p.move, p.shift, p.over, p.under, true
  return frame
end
local function leg(x, y) return { "leg", x, y } end
local function star(x, y) return { "star", x, y } end
-- Drawn 4 px back and 8 px up, to fit a knife below the ledge he stands on.
local function downhill(p) p.shift, p.at = { -4, -8 }, { 4, 8 }; return fig(p) end
local function sit(p)
  p.y = p.y or 2
  p.near_leg, p.far_leg = { "leg_out", 19, 0 }, { "leg_out", 21, -2 }
  return fig(p)
end
local function sob(ms, y, hy, wailing, tears)
  local over = {}
  for _, t in ipairs(tears) do over[#over + 1] = { t[3] and "tear_side" or "tear", t[1], t[2] } end
  return sit{ ms = ms, y = y, hy = hy, hl = wailing and -1 or 0, face = wailing and "face_cry" or "face_pain", over_face = true,
    L = wailing and { 7, 28 } or { 11, 25, 7, 29 }, R = wailing and { 24, 28 } or { 21, 25, 24, 29 }, under = { { "knife_dropped" } }, over = over }
end
-- Flat on the ground: his head is turned on its side and the rest is drawn lying down.
local function flat(p)
  local frame = fig{ ms = p.ms, turn = 1, move = { -8, 9 }, y = -3, face = p.face, facex = -1, tunic = false, no_boots = true, hy = p.hy, over = p.over }
  frame.flat = { p.leg or { "flat_leg", 20, 0 }, { p.body or "flat_body", -1, 0 } }
  frame.flat_arm = p.arm or { "flat_arm" }
  return frame
end
local dazed = {}
for i, orbit in ipairs{ { 2, 11, 13, 11 }, { 5, 9, 10, 13 }, { 13, 11, 2, 11 }, { 10, 13, 5, 9 } } do
  dazed[i] = flat{ ms = 110, face = "face_daze", body = i >= 3 and "flat_breath" or nil, leg = i == 2 and { "flat_toe", 20, 0 } or nil,
    over = { star(orbit[1], orbit[2]), star(orbit[3], orbit[4]) } }
end

local ANIMATIONS = {
  { "idle", { -- the helmet slides over his eyes and he shoves it back up
    pose{ ms = 420 },
    pose{ ms = 320, hy = 1, ky = 1 },
    pose{ ms = 380 },
    pose{ ms = 110, face = "face_shut" },
    pose{ ms = 320 },
    pose{ ms = 240, hy = 1, hx = 1, ky = 1 },
    pose{ ms = 420, hy = 2, hx = 1, ky = 1 },
    pose{ ms = 160, hy = 2, hx = 1, off = "hand_up" },
    pose{ ms = 160, hy = -1, hx = -1, hl = -1, off = "hand_up", oy = -2, ky = -1 },
    pose{ ms = 220, off = "hand", hl = 0 },
  } },
  { "walk", walk },
  -- Starts on the hit: damage lands the instant this plays, and the wind-up at
  -- the end leads into the next hit one attack interval (1 s) later.
  { "attack", {
    pose{ ms = 100, x = 1, lean = 1, nx = -2, fx = 3, hx = 1, hy = 1, hl = 1, knife = "knife_forward", kx = 1, off = "hand_out" },
    pose{ ms = 110, x = 1, lean = 1, nx = -2, fx = 3, hx = 1, hy = 2, hl = 1, knife = "knife_low", kx = 1, off = "hand_out", oy = -1 },
    pose{ ms = 130, x = 1, lean = 1, nx = -1, fx = 3, hx = 1, hy = 2, hl = 1, knife = "knife_low", kx = 1, off = "hand_out" },
    pose{ ms = 120, nx = 0, fx = 1, hx = 1, hy = 2, knife = "knife_low", off = "hand" },
    pose{ ms = 120, hx = 0, hy = 2, knife = "knife_up", ky = 1, off = "hand_up" },
    pose{ ms = 120, hx = -1, hy = -1, hl = -1, knife = "knife_up", off = "hand_up", oy = -2 },
    pose{ ms = 140, x = -1, lean = -1, hx = -1, hl = -1, knife = "knife_back", off = "hand" },
    pose{ ms = 160, x = -1, lean = -1, y = -1, hx = -1, hl = -1, knife = "knife_back", ky = -1, off = "hand_out" },
  } },
  -- He folds up under the helmet until only it and his boots are left.
  { "death", {
    pose{ ms = 90, x = -1, lean = -1, hx = -1, hl = -1, face = "face_shut", off = "hand_out", ky = -1 },
    pose{ ms = 90, x = 0, hx = 1, hy = 2, face = "face_shut", off = "hand_out", knife = "knife_low" },
    pose{ ms = 80, y = 2, hx = 0, hy = 3, face = false, knife = "knife_flat", kx = 1 },
    pose{ ms = 70, y = 4, hx = 0, hy = 3, face = false, off = false, knife = "knife_flat", kx = 2, nx = -3, fx = 3 },
    pose{ ms = 90, tunic = false, face = false, off = false, helmet = "helmet_down", hy = 9, hx = 1, hl = 1, knife = "knife_flat", kx = 2, boot = "boot_up", nx = -4, fx = 4 },
    pose{ ms = 90, tunic = false, face = false, off = false, helmet = "helmet_down", hy = 9, hx = -1, hl = -1, knife = "knife_flat", kx = 2, boot = "boot_up", nx = -4, fx = 4 },
    pose{ ms = 90, tunic = false, face = false, off = false, helmet = "helmet_down", hy = 9, hl = 1, knife = "knife_flat", kx = 2, boot = "boot_up", nx = -4, fx = 4 },
    pose{ ms = 400, tunic = false, face = false, off = false, helmet = "helmet_down", hy = 9, knife = "knife_flat", kx = 2, boot = "boot_up", nx = -4, fx = 4 },
  } },
  -- Short on purpose: the helmet pops up in surprise, he winces, then recovers.
  -- The game adds the knockback.
  { "hurt", {
    pose{ ms = 80, x = -1, lean = -1, nx = -1, fx = 2, face = "face_shock", hx = -1, hy = -3, hl = -1, off = "hand_out", oy = -2, ky = -2, star = { 23, 10 } },
    pose{ ms = 110, x = -1, lean = -1, nx = -1, fx = 1, face = "face_pain", hx = -1, hl = -1, off = "hand_out", ky = 1, star = { 6, 12 } },
    pose{ ms = 80, face = "face_pain", hx = 0, hy = 1, ky = 1 },
  } },
  { "climb", {
    -- Size it up, crouch deep, and spring.
    climb{ ms = 70, at = { -4, 0 }, hx = -1, hl = -1, off = "hand", ky = 0 },
    climb{ ms = 80, at = { -4, 0 }, y = 3, hy = 0, face = "face_pain", off = "hand_out", nx = -1, fx = 0 },
    climb{ ms = 40, at = { -2, -4 }, y = -1, face = "face_shock", hy = -1, reach = 13, near_leg = { "leg", 12, 0 }, far_leg = { "leg", 17, 0 } },
    -- Catch the ledge, drop to arm's length, and kick for a foothold.
    climb{ ms = 60, at = { 0, -6 }, face = "face_shock", hy = -2, hands = -1, nx = -2, fx = -2, fy = 1 },
    climb{ ms = 80, at = { 0, -3 }, y = -1, face = "face_pain", hy = 1, hands = -1, near_leg = { "leg", 12, 0 }, far_leg = { "leg", 16, 0 } },
    climb{ ms = 60, at = { 0, -4 }, y = -1, face = "face_pain", hands = -1, near_leg = { "leg", 9, -1 }, far_leg = { "leg", 18, -2 } },
    climb{ ms = 60, at = { 0, -5 }, y = -1, face = "face_pain", hy = 1, hands = -1, near_leg = { "leg", 14, -2 }, far_leg = { "leg", 13, -1 } },
    -- Heave: chin over, chest over, then a leg.
    climb{ ms = 60, at = { 0, -8 }, face = "face_pain", hx = 1, hands = -1, nx = -1, fx = 0, fy = 2 },
    climb{ ms = 60, at = { 0, -11 }, lean = 1, face = "face_pain", hx = 1, hy = 1, hl = 1, hands = -1, nx = -2, fx = 0, fy = 2 },
    climb{ ms = 70, at = { 1, -14 }, lean = 1, face = "face_pain", hx = 2, hy = 1, hl = 1, hands = 0, nx = -4, ny = 1, far_leg = { "boot", 20, -3 } },
    -- Flop onto the top, find his knees, and stagger up.
    climb{ ms = 80, at = { 6, -16 }, y = 3, lean = 1, face = "face_shut", hx = 3, hy = 1, hl = 1, off = false, nx = -5, fx = -2 },
    climb{ ms = 60, at = { 10, -16 }, y = 2, lean = 1, face = "face_shut", hx = 2, hy = 2, hl = 1, off = "hand", ox = 1, nx = -3, fx = 1 },
    climb{ ms = 60, at = { 12, -16 }, face = "face_daze", hx = -1, hl = -1, off = "hand_out", nx = -1, fx = 1 },
  } },
  { "roll", {
    pose{ ms = 60, at = { 3, 0 }, x = 1, lean = 1, face = "face_shock", hx = 3, hy = -1, hl = 1, off = "hand_out", oy = -2, nx = -2, ny = 1, fx = 2 },
    ball(0, 8, 0), ball(1, 12, 1), ball(2, 15, 4), ball(3, 16, 10), ball(0, 16, 16),
    pose{ ms = 60, at = { 16, 16 }, y = 3, face = false, hy = 1, hx = 1, off = false, knife = "knife_low", ky = -3, nx = -1, fx = 3, star = { 12, 12 } },
    pose{ ms = 60, at = { 16, 16 }, y = 2, face = "face_daze", hx = 1, hy = 1, off = "hand", ox = 1, knife = "knife_low", ky = -2, fx = 2, star = { 19, 10 } },
    pose{ ms = 60, at = { 16, 16 }, y = 1, face = "face_daze", lean = 1, hx = 2, hl = 1, off = "hand", ox = 1, star = { 21, 11 } },
    pose{ ms = 60, at = { 16, 16 }, face = "face_daze", hx = 1, off = "hand", ox = 1, star = { 14, 11 } },
  } },
  { "daze", daze }, -- the first steps after a roll
  { "ladder", ladder },
  { "ladder_top", ladder_top },
  -- Both start on the hit and share the timing of "attack".
  { "ladder_up", {
    ladder_fighter{ ms = 100, y = -3, hy = 1, lean = -1, knife = { "stab_up", 21, 11, 22, 16 }, spark = { 18, 4 } },
    ladder_fighter{ ms = 110, y = -3, hy = 1, lean = -1, knife = { "stab_up", 21, 10, 22, 16 } },
    ladder_fighter{ ms = 130, y = -2, hy = 1, lean = -1, knife = { "stab_up", 21, 11, 22, 17 } },
    ladder_fighter{ ms = 120, y = -1, hy = 1, knife = { "stab_up", 22, 14, 23, 19 } },
    ladder_fighter{ ms = 120, front = true, knife = { "stab_up", 24, 17, 23, 21 } },
    ladder_fighter{ ms = 120, front = true, y = 1, knife = { "stab_up", 24, 20, 23, 23 } },
    ladder_fighter{ ms = 140, front = true, y = 2, lean = 1, knife = { "stab_up", 24, 22, 23, 25 } },
    ladder_fighter{ ms = 160, front = true, y = 2, hy = 1, lean = 1, knife = { "stab_up", 24, 23, 23, 25 } },
  } },
  { "ladder_down", {
    ladder_fighter{ ms = 100, at = 8, front = true, x = 1, y = 2, hx = 1, lean = 1, knife = { "stab_down", 23, 28, 24, 26 }, spark = { 20, 34 } },
    ladder_fighter{ ms = 110, at = 8, front = true, x = 1, y = 2, hx = 1, hy = 1, lean = 1, knife = { "stab_down", 23, 29, 24, 26 } },
    ladder_fighter{ ms = 130, at = 8, front = true, x = 1, y = 2, hx = 1, hy = 1, lean = 1, knife = { "stab_down", 23, 28, 24, 26 } },
    ladder_fighter{ ms = 120, at = 8, front = true, y = 1, hx = 1, knife = { "stab_down", 23, 25, 23, 24 } },
    ladder_fighter{ ms = 120, at = 8, knife = { "stab_down", 23, 21, 23, 22 } },
    ladder_fighter{ ms = 120, at = 8, y = -1, lean = -1, knife = { "stab_down", 24, 16, 20, 21 } },
    ladder_fighter{ ms = 140, at = 8, y = -1, lean = -1, knife = { "stab_down", 24, 13, 20, 20 } },
    ladder_fighter{ ms = 160, at = 8, y = -2, lean = -1, knife = { "stab_down", 24, 12, 20, 19 } },
  } },
  -- He is jolted against the ladder and his helmet pops up. Same timing as "hurt".
  { "ladder_hurt", {
    ladder_fighter{ ms = 80, y = -1, hy = -3, lean = -1, hair = "hair_tall", knife = { "stab_down", 24, 20, 23, 22 }, spark = { 22, 6, "star" } },
    ladder_fighter{ ms = 110, y = 1, lean = -1, knife = { "stab_down", 24, 22, 23, 23 }, spark = { 5, 8, "star" } },
    ladder_fighter{ ms = 80, y = 1, hy = 1, knife = { "stab_down", 24, 21, 23, 23 } },
  } },
  -- He flails all the way down, and his helmet falls a little slower than he does.
  { "fall", {
    fig{ ms = 60, y = -4, face = "fly_wide", hy = -5, hx = 0, L = { 5, 17 }, R = { 24, 19 }, K = "diag_up", near_leg = leg(10, -1), far_leg = leg(18, -3) },
    fig{ ms = 60, y = -4, face = "fly_wide", hy = -6, hx = 1, hl = 1, L = { 4, 22 }, R = { 25, 16 }, K = "stab_up", near_leg = leg(12, -3), far_leg = leg(17, 0) },
    fig{ ms = 60, y = -4, face = "fly_wide", hy = -7, hx = 0, L = { 6, 27 }, R = { 24, 17 }, K = "diag_up", near_leg = leg(13, -2), far_leg = leg(16, -1) },
    fig{ ms = 60, y = -4, face = "fly_wide", hy = -6, hx = -1, hl = -1, L = { 4, 20 }, R = { 24, 24 }, K = "fwd", near_leg = leg(11, 0), far_leg = leg(18, -2) },
  } },
  { "land", {
    fig{ ms = 70, y = 3, face = false, hy = 2, L = { 6, 28 }, R = { 24, 28 }, K = "fwd", nx = -5, fx = 5, over = { { "dust_s", 3, 0 }, { "dust_s", 28, 0 } } },
    fig{ ms = 90, y = 4, face = false, hy = 2, L = { 6, 29 }, R = { 24, 29 }, K = "fwd", nx = -5, fx = 5, over = { { "dust_l", 0, 0 }, { "dust_l", 27, 0 } } },
    fig{ ms = 80, y = 1, face = "face_shut", hy = 1, L = { 6, 26 }, R = { 24, 26 }, K = "diag_up", nx = -3, fx = 3, over = { { "dust_s", 0, -1 }, { "dust_s", 30, -1 } } },
    fig{ ms = 80, y = -1, face = "fly_wide", hy = -4, L = { 7, 23 }, R = { 24, 22 }, K = "stab_up", nx = -1, fx = 1 },
    fig{ ms = 120, y = 0, face = "face_daze", hy = 2, hx = 1, L = { 8, 27 }, R = { 23, 25 }, K = "stab_up", over = { star(6, 12) } },
  } },
  -- At an enemy one block higher or lower, with the frame order and length of "attack".
  { "attack_up", {
    fig{ ms = 100, at = { 1, -6 }, y = -3, face = "face_yell", hx = 1, hl = 1, x = 1, lean = 1, L = { 6, 19 }, R = { 24, 18, 24, 22 }, K = "fwd", near_leg = { "leg_back", 9, -1 }, far_leg = leg(17, -1), over = { { "slash", 22, 6 }, { "spark", 25, 15 } } },
    fig{ ms = 110, at = { 1, -7 }, y = -3, face = "face_yell", hx = 1, hy = 1, hl = 1, x = 1, lean = 1, L = { 6, 17 }, R = { 24, 21, 24, 23 }, K = "diag_down", near_leg = { "leg_back", 9, -1 }, far_leg = leg(17, 0) },
    fig{ ms = 90, at = { 0, -5 }, face = "face_wide", hy = -2, x = 0, L = { 5, 19 }, R = { 22, 24 }, K = "stab_up", near_leg = leg(12, 0), far_leg = leg(17, 0) },
    fig{ ms = 130, face = false, y = 3, hy = 1, L = { 6, 28 }, R = { 23, 26 }, K = "stab_up", nx = -4, fx = 3, over = { { "dust_s", 3, 0 } } },
    fig{ ms = 140, y = 0, face = "face", hy = 1, L = { 8, 27 }, R = { 23, 24 }, K = "stab_up" },
    fig{ ms = 130, x = -1, lean = -1, hx = -1, hl = -1, y = 0, L = { 7, 27 }, R = { 21, 14, 23, 20 }, K = "back_up", nx = -1 },
    fig{ ms = 170, x = -1, lean = -1, hx = -1, hl = -1, y = 3, face = "face_pain", L = { 6, 29 }, R = { 21, 16, 23, 22 }, K = "back_up", nx = -3, fx = 2 },
    fig{ ms = 130, x = -1, lean = -1, hx = -1, hl = -1, y = 4, face = "face_pain", L = { 5, 29 }, R = { 21, 17, 23, 23 }, K = "back_up", nx = -3, fx = 2 },
  } },
  { "attack_down", {
    downhill{ ms = 100, x = 5, y = 3, lean = 2, hx = 2, hy = 1, hl = 1, face = "face_yell", L = { 9, 22 }, R = { 29, 29, 28, 27 }, K = "stab_down", near_leg = { "leg_back", 11, 0 }, far_leg = { "boot", 20, 0 }, over = { { "slash_down", 29, 17 }, { "spark", 27, 34 } } },
    downhill{ ms = 110, x = 5, y = 3, lean = 2, hx = 3, hy = 2, hl = 1, face = false, L = { 9, 21 }, R = { 29, 30, 28, 28 }, K = "stab_down", near_leg = { "leg_back", 11, -2 }, far_leg = { "boot", 20, 0 } },
    downhill{ ms = 130, x = 5, y = 1, lean = 1, hx = 3, hy = -1, hl = 1, face = "face_wide", L = { 8, 18 }, R = { 28, 21 }, K = "diag_up", near_leg = { "leg_back", 11, -2 }, far_leg = { "leg", 20, 0 } },
    downhill{ ms = 120, x = 4, y = 0, lean = 0, hx = 1, hy = -2, face = "face_wide", L = { 6, 26 }, R = { 27, 16 }, K = "stab_up", near_leg = { "leg_back", 10, 0 }, far_leg = { "leg", 19, 0 } },
    downhill{ ms = 120, x = 1, y = 0, hx = 0, hy = 1, L = { 8, 27 }, R = { 24, 23 }, K = "stab_up", fx = 2 },
    downhill{ ms = 120, x = 0, y = 0, hy = 1, L = { 9, 21 }, over_face = true, R = { 24, 20 }, K = "stab_up", fx = 1 },
    downhill{ ms = 140, x = -1, y = -1, lean = -1, hx = -1, hl = -1, L = { 9, 18 }, over_face = true, R = { 22, 15 }, K = "back_up", fx = 1 },
    downhill{ ms = 160, x = -1, y = -2, lean = -1, hx = -1, hl = -1, L = { 9, 17 }, over_face = true, R = { 21, 13 }, K = "back_up", near_leg = leg(12, 0), far_leg = leg(17, 0) },
  } },
  -- The end of the match, behind the result screen.
  { "cheer", {
    fig{ ms = 110, y = 2, hy = 1, face = "face_happy", L = { 7, 28 }, R = { 24, 26 }, K = "stab_up", nx = -2, fx = 2 },
    fig{ ms = 60, at = { 0, -4 }, y = -1, hy = 0, face = "face_yell", L = { 6, 20 }, R = { 25, 19 }, K = "stab_up", near_leg = leg(12, 0), far_leg = leg(17, 0) },
    fig{ ms = 80, at = { 0, -6 }, y = -3, hy = -1, face = "face_yell", L = { 6, 14, 6, 21 }, R = { 25, 13, 25, 20 }, K = "stab_up", near_leg = leg(10, -1), far_leg = leg(19, -1) },
    fig{ ms = 110, at = { 0, -7 }, y = -3, hy = -3, face = "fly_yell", L = { 6, 13, 6, 20 }, R = { 25, 12, 25, 20 }, K = "stab_up", near_leg = leg(9, -1), far_leg = leg(20, -1) },
    fig{ ms = 80, at = { 0, -4 }, y = -3, hy = -3, face = "fly_yell", L = { 6, 14, 6, 20 }, R = { 25, 13, 25, 20 }, K = "stab_up", near_leg = leg(11, 0), far_leg = leg(18, 0) },
    fig{ ms = 90, y = 2, hy = 1, face = "face_happy", L = { 6, 23 }, R = { 25, 22 }, K = "stab_up", nx = -3, fx = 3, over = { { "dust_s", 4, 0 }, { "dust_s", 27, 0 } } },
    fig{ ms = 130, y = 0, face = "face_yell", hl = 1, L = { 7, 27 }, R = { 25, 13, 25, 20 }, K = "stab_up" },
    fig{ ms = 110, y = 1, face = "face_happy", L = { 7, 27 }, R = { 24, 21 }, K = "stab_up" },
    fig{ ms = 130, y = 0, face = "face_yell", hl = 1, L = { 7, 27 }, R = { 25, 12, 25, 20 }, K = "stab_up" },
    fig{ ms = 110, y = 1, face = "face_happy", L = { 7, 27 }, R = { 24, 21 }, K = "stab_up" },
  } },
  { "sulk", {
    sob(130, 2, 0, true, { { 7, 23 }, { 24, 23 } }), sob(110, 1, 0, true, { { 7, 22, 1 }, { 24, 22, 1 }, { 8, 26 }, { 24, 26 } }),
    sob(130, 2, 0, true, { { 5, 24 }, { 27, 24 }, { 8, 23, 1 }, { 23, 23, 1 } }), sob(110, 1, 0, true, { { 4, 27 }, { 28, 27 }, { 7, 22, 1 }, { 24, 22, 1 } }),
    sob(130, 2, 0, true, { { 5, 25 }, { 27, 25 }, { 8, 23, 1 }, { 23, 23, 1 } }), sob(150, 2, 1, false, { { 4, 28 }, { 28, 28 } }),
    sob(110, 3, 1, false, {}), sob(150, 2, 1, false, {}), sob(110, 3, 1, false, {}), sob(180, 2, 1, false, {}),
  } },
  -- He drops out of the summoning smoke and strikes a pose.
  { "arrive", {
    fig{ ms = 60, at = { 0, -9 }, y = -1, hy = -2, face = "face_wide", L = { 6, 17 }, R = { 25, 17 }, K = "stab_up", near_leg = leg(11, -1), far_leg = leg(18, -1) },
    fig{ ms = 50, at = { 0, -5 }, y = -1, hy = -2, face = "face_wide", L = { 6, 17 }, R = { 25, 17 }, K = "stab_up", near_leg = leg(12, 0), far_leg = leg(17, 0) },
    fig{ ms = 110, y = 3, hy = 1, face = "face_shut", L = { 6, 29 }, R = { 24, 28 }, K = "stab_up", nx = -4, fx = 4, over = { { "dust_s", 3, 0 }, { "dust_s", 29, 0 } } },
    fig{ ms = 80, y = -1, hy = 0, face = "face_yell", L = { 9, 27, 6, 24 }, over_face = true, R = { 25, 16, 25, 22 }, K = "stab_up", near_leg = leg(11, 0), far_leg = leg(18, 0) },
    fig{ ms = 90, y = 0, face = "face_happy", L = { 9, 28, 6, 25 }, over_face = true, R = { 25, 13, 25, 20 }, K = "stab_up", nx = -1, fx = 2, over = { { "spark", 23, 3 } } },
    fig{ ms = 90, y = 0, face = "face_happy", L = { 9, 28, 6, 25 }, over_face = true, R = { 25, 13, 25, 20 }, K = "stab_up", nx = -1, fx = 2, over = { { "glint", 22, 2 } } },
    fig{ ms = 200, y = 0, face = "face_happy", L = { 9, 28, 6, 25 }, over_face = true, R = { 25, 13, 25, 20 }, K = "stab_up", nx = -1, fx = 2 },
  } },
  -- A heavy blow: through the air, onto his back, dazed, and up again.
  { "knocked", {
    fig{ ms = 60, x = -2, y = -3, lean = -2, face = "face_wide", hy = -2, L = { 5, 17 }, R = { 26, 20 }, near_leg = { "leg_out", 17, -1 }, far_leg = { "leg_out", 19, -4 } },
    fig{ ms = 80, turn = 1, move = { -8, 4 }, face = "face_wide", hy = -1, y = -3, L = { 8, 19 }, R = { 26, 20 }, near_leg = leg(13, 0), far_leg = leg(18, -1) },
    fig{ ms = 200, turn = 1, move = { -8, 5 }, face = "face_wide", hy = -2, y = -3, L = { 8, 18 }, R = { 26, 18 }, near_leg = leg(12, 0), far_leg = leg(19, -1) },
  } },
  { "slam", {
    flat{ ms = 70, face = "face_wide", hy = -2, leg = { "leg_high", 17, 18 }, arm = bent_arm(15, 25, 14, 22, 15, 20), over = { { "dust_l", 0, 0 }, { "dust_l", 27, 0 } } },
    flat{ ms = 70, face = "face_pain", hy = -1, leg = { "leg_mid", 18, 23 }, arm = bent_arm(15, 26, 16, 23, 18, 23), over = { { "dust_s", 0, -1 }, { "dust_s", 30, -2 } } },
    flat{ ms = 80, face = "face_shut", over = { { "dust_s", 0, 0 } } },
  } },
  { "lie", dazed },
  { "get_up", {
    sit{ ms = 130, x = -2, lean = -1, hx = -1, hl = -1, face = "face_daze", L = { 6, 29 }, R = { 21, 28 }, over = { star(3, 13) } },
    sit{ ms = 130, face = "face_daze", y = 3, hx = 1, hy = 1, hl = 1, L = { 9, 21, 6, 26 }, over_face = true, R = { 22, 28 }, over = { star(22, 12) } },
    fig{ ms = 110, y = 3, x = 1, lean = 1, hx = 2, hy = 1, hl = 1, face = "face_shut", L = { 8, 29 }, R = { 23, 29 }, nx = -3, fx = 2 },
    fig{ ms = 100, y = 1, hx = -1, hl = -1, face = "face_daze", L = { 6, 24 }, R = { 24, 26 }, K = "stab_up", nx = -1, fx = 1, over = { star(6, 12) } },
    fig{ ms = 100, y = 0, hx = 2, hy = 1, hl = 1, face = "face_daze", L = { 7, 26 }, R = { 24, 24 }, K = "stab_up" },
    fig{ ms = 80, y = 0, hx = -1, hy = -1, face = "face_shut", L = { 7, 26 }, R = { 23, 25 }, K = "stab_up" },
  } },
}

local function draw_part(spec, placed, shift)
  local name, dx, dy, lean = placed[1], placed[2] or 0, placed[3] or 0, placed[4] or 0
  if shift then dx, dy = dx + shift[1], dy + shift[2] end
  local px, py, rows = table.unpack(PARTS[name])
  local img = Image(spec)
  local floor = (shift or UNLINED[name]) and SIZE or GROUND
  local function inside(x, y) return x >= 0 and x < SIZE and y >= 0 and y < floor end
  for r, row in ipairs(rows) do
    local slide = lean * (#rows - r) / math.max(1, #rows - 1)
    slide = slide >= 0 and math.floor(slide + 0.5) or -math.floor(-slide + 0.5)
    for c = 1, #row do
      local ch = row:sub(c, c)
      local x, y = px + dx + c - 1 + slide, py + dy + r - 1
      if ch ~= "." and inside(x, y) then img:drawPixel(x, y, INDEX[ch]) end
    end
  end
  if UNLINED[name] then return img end
  local lined = img:clone()
  for y = 0, SIZE - 1 do for x = 0, SIZE - 1 do
    if img:getPixel(x, y) == 0 then
      local function solid(nx, ny) return nx >= 0 and ny >= 0 and nx < SIZE and ny < SIZE and img:getPixel(nx, ny) ~= 0 end
      if solid(x - 1, y) or solid(x + 1, y) or solid(x, y + 1) or (solid(x, y - 1) and not OPEN_BELOW[name]) then
        lined:drawPixel(x, y, INDEX.K)
      end
    end
  end end
  -- The buck tooth hangs over his chin.
  if name:sub(1, 4) == "face" or name:sub(1, 4) == "fly_" then lined:drawPixel(px + dx + 5, py + dy + #rows, INDEX.W) end
  return lined
end

-- Outline pixels for the ladder frames, where parts that open downward can end in
-- mid-air and overlapping parts can leave pinholes.
local function draw_seal(spec, parts)
  local whole, seal = Image(spec), Image(spec)
  for _, part in ipairs(parts) do
    for it in part:pixels() do if it() ~= 0 then whole:drawPixel(it.x, it.y, it()) end end
  end
  local SIDES = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
  local function at(x, y) return x >= 0 and y >= 0 and x < SIZE and y < SIZE and whole:getPixel(x, y) or 0 end
  for y = 0, SIZE - 1 do for x = 0, SIZE - 1 do
    for _, d in ipairs(SIDES) do
      if at(x, y) == 0 and at(x + d[1], y + d[2]) > INDEX.K then seal:drawPixel(x, y, INDEX.K) end
    end
  end end
  for it in seal:pixels() do if it() ~= 0 then whole:drawPixel(it.x, it.y, INDEX.K) end end
  local seen = {}
  for y = 0, SIZE - 1 do for x = 0, SIZE - 1 do
    if at(x, y) == 0 and not seen[y * SIZE + x] then
      local open, hole, outside = { { x, y } }, {}, false
      seen[y * SIZE + x] = true
      while #open > 0 do
        local p = table.remove(open)
        hole[#hole + 1] = p
        for _, d in ipairs(SIDES) do
          local nx, ny = p[1] + d[1], p[2] + d[2]
          if nx < 0 or ny < 0 or nx >= SIZE or ny >= SIZE then outside = true
          elseif at(nx, ny) == 0 and not seen[ny * SIZE + nx] then
            seen[ny * SIZE + nx] = true
            open[#open + 1] = { nx, ny }
          end
        end
      end
      if not outside and #hole <= 3 then for _, p in ipairs(hole) do seal:drawPixel(p[1], p[2], INDEX.K) end end
    end
  end end
  return seal
end

-- Lays a drawn part on its back, a quarter turn at a time, then slides it.
local function turned_part(img, turn, move)
  if not turn then return img end
  local out = Image(img.spec)
  for it in img:pixels() do
    local x, y = it.x, it.y
    for _ = 1, turn do x, y = y, SIZE - 1 - x end
    x, y = x + move[1], y + move[2]
    if it() ~= 0 and x >= 0 and y >= 0 and x < SIZE and y < SIZE then out:drawPixel(x, y, it()) end
  end
  return out
end

local spr = Sprite(SIZE, SIZE, ColorMode.INDEXED)
local pal = Palette(#COLORS + 1)
pal:setColor(0, Color{ r = 0, g = 0, b = 0, a = 0 })
for i, c in ipairs(COLORS) do
  local h = c[2]
  pal:setColor(i, Color{ r = tonumber(h:sub(1, 2), 16), g = tonumber(h:sub(3, 4), 16), b = tonumber(h:sub(5, 6), 16) })
end
spr:setPalette(pal)
local layers = {}
for i, name in ipairs(LAYERS) do
  layers[name] = i == 1 and spr.layers[1] or spr:newLayer()
  layers[name].name = name
end
local n, ranges = 0, {}
for _, animation in ipairs(ANIMATIONS) do
  local first = n + 1
  for _, frame in ipairs(animation[2]) do
    n = n + 1
    if n > 1 then spr:newEmptyFrame(n) end
    spr.frames[n].duration = frame.ms / 1000
    local parts = {}
    local function draw(layer, places, turn)
      local cel = Image(spr.spec)
      for _, place in ipairs(places) do
        local part = turned_part(draw_part(spr.spec, place, frame.shift), turn and frame.turn, frame.move)
        for it in part:pixels() do if it() ~= 0 then cel:drawPixel(it.x, it.y, it()) end end
      end
      spr:newCel(layers[layer], n, cel, Point(0, 0))
      return cel
    end
    for _, name in ipairs(LAYERS) do
      if name == "under" or name == "over" then
        if frame[name] then draw(name, frame[name]) end
      elseif name == "flat" then
        if frame.flat then parts[#parts + 1] = draw(name, frame.flat) end
      elseif name == "flat arm" then
        if frame.flat_arm then parts[#parts + 1] = draw(name, { frame.flat_arm }) end
      elseif frame[name] then
        parts[#parts + 1] = draw(name, { frame[name] }, true)
      end
    end
    if frame.sealed or animation[1]:sub(1, 6) == "ladder" then
      spr:newCel(layers.seal, n, draw_seal(spr.spec, parts), Point(0, 0))
    end
  end
  local places = {}
  local moves = false
  for _, frame in ipairs(animation[2]) do moves = moves or frame.at ~= nil end
  for _, frame in ipairs(animation[2]) do
    local at = frame.at or { 0, 0 }
    if moves then places[#places + 1] = at[1] .. "," .. at[2] end
  end
  ranges[#ranges + 1] = { animation[1], first, n, table.concat(places, " ") }
end
-- Tags come last: one that ends on the final frame grows as frames are added.
-- A step's `at` positions are kept in the tag's user data, one "x,y" per frame.
for _, range in ipairs(ranges) do
  local tag = spr:newTag(range[2], range[3])
  tag.name, tag.data = range[1], range[4]
end
local slice = spr:newSlice(Rectangle(8, 16, 16, 16))
slice.name = "body"
slice.pivot = Point(8, 16)
spr:saveAs(out)
print("drew " .. n .. " frames")
