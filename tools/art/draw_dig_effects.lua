-- Draws the marks and bits that go with mining: how a dug tile looks, the sack a Miner
-- leaves at the Hall, its coins, and the mark over one who needs attention. All in 16 x 16
-- cells, listed in assets/effects/README.md. Run from the repository root:
--   aseprite -b --script-param out=village-assault/assets/effects/dig_effects.aseprite \
--     --script-param export=1 --script tools/art/draw_dig_effects.lua
-- Refuses to overwrite touched-up art unless force=1 is given. export=1 also saves the PNG.
local out = assert(app.params.out, "missing out=")
if app.fs.isFile(out) and app.params.force ~= "1" then
  error(out .. " exists. Pass --script-param force=1 to redraw it and lose hand edits.")
end
local pc = app.pixelColor
local CELL, COLUMNS, ROWS = 16, 4, 4
local spr = Sprite(CELL * COLUMNS, CELL * ROWS, ColorMode.RGB)
spr.layers[1].name = "effects"
local image = Image(spr.spec)

local function hex(h, alpha)
  return pc.rgba(tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16), alpha or 255)
end
local COLORS = {
  K = hex "241f31", W = hex "f8fbff", L = hex "c9d2de", E = hex "e5483c", G = hex "ffba49", g = hex "b8752a", Y = hex "ffe9b0",
  ["8"] = hex "e0c493", ["9"] = hex "bf9c68", ["0"] = hex "94714a", ["_"] = hex "5f4630",
}
local function put(column, row, x, y, color)
  if x >= 0 and y >= 0 and x < CELL and y < CELL then image:drawPixel(column * CELL + x, row * CELL + y, color) end
end
local function put_grid(column, row, x, y, rows)
  for j, line in ipairs(rows) do
    for i = 1, #line do
      local color = COLORS[line:sub(i, i)]
      if color then put(column, row, x + i - 1, y + j - 1, color) end
    end
  end
end

-- Marks ----------------------------------------------------------------------
-- What is left of a tile hit from its left side (first row) or its top left corner
-- (second). The hole shows the same cave wall the game draws behind dug ground. The rim
-- and cracks are see-through, so they suit every soil.

local caves = Image{ fromFile = "village-assault/assets/terrain/terrain_tiles.png" }
local CAVE_ROW, CAVE_SHADE = 2, 0.62 -- TerrainTiles.UNDERGROUND, UNDERGROUND_LAYER_MODULATE
local function cave(x, y)
  local c = caves:getPixel(CELL + x, CAVE_ROW * CELL + y)
  local function shaded(v) return math.floor(v * CAVE_SHADE + 0.5) end
  return pc.rgba(shaded(pc.rgbaR(c)), shaded(pc.rgbaG(c)), shaded(pc.rgbaB(c)), 255)
end
local DARK, CRACK, LIGHT = hex("180f0c", 155), hex("180f0c", 178), hex("fff4dc", 50)
local function jitter(i)
  local v = math.sin(i * 127.1 + 7 * 311.7) * 43758.5453
  return (v - math.floor(v) - 0.5) * 2
end

local function draw_mark(column, row, radius, cracks)
  local corner = row == 1
  local function is_hole(x, y)
    if corner then return math.sqrt((x + 1.5) ^ 2 + (y + 1.5) ^ 2) < radius * 1.3 + jitter((x - y) // 2) * 0.8 end
    return math.sqrt((x + 1.5) ^ 2 + ((y - 8) * 0.92) ^ 2) < radius + jitter(y // 2) * 0.8
  end
  for y = 0, CELL - 1 do
    for x = 0, CELL - 1 do
      if is_hole(x, y) then
        put(column, row, x, y, (is_hole(x + 1, y) and is_hole(x, y - 1) and is_hole(x, y + 1)) and cave(x, y) or hex "2a1b15")
      elseif is_hole(x - 1, y) or is_hole(x, y - 1) then
        put(column, row, x, y, LIGHT)
      elseif is_hole(x, y + 1) then
        put(column, row, x, y, DARK)
      end
    end
  end
  for _, q in ipairs(cracks) do
    if not is_hole(q[1], q[2]) then put(column, row, q[1], q[2], CRACK) end
  end
end

local SIDE_CRACKS = {
  { 7, 8 }, { 8, 8 }, { 9, 8 }, { 10, 9 }, { 11, 9 }, { 8, 6 }, { 9, 5 }, { 10, 4 }, { 11, 3 }, { 12, 3 }, { 13, 2 },
  { 7, 11 }, { 8, 12 }, { 9, 12 }, { 10, 13 },
}
local CORNER_CRACKS = {
  { 7, 7 }, { 8, 8 }, { 9, 8 }, { 10, 9 }, { 11, 10 }, { 11, 11 }, { 12, 12 }, { 9, 3 }, { 10, 3 }, { 11, 4 }, { 12, 4 }, { 13, 5 },
  { 3, 9 }, { 3, 10 }, { 4, 11 }, { 4, 12 },
}
for row, cracks in ipairs{ SIDE_CRACKS, CORNER_CRACKS } do
  draw_mark(0, row - 1, 7, cracks)
  -- Ore with three quarters, half and a quarter left.
  for column, radius in ipairs{ 5.5, 8.5, 11.5 } do draw_mark(column, row - 1, radius, {}) end
end

-- Sack, coins and the attention mark -----------------------------------------

local SACKS = {
  {
    ".....KKKKK......", "....K9G_90K.....", ".....K0_0K......", "....KK_9_KK.....", "...K888999KK....", "..K88899999KK...",
    ".K8888999999K...", "K88890999909K...", "K8890999909990K.", "K8890999909990K.", "K9890999909990K.", "K9990999099900K.",
    ".K9G999909900K..", ".KgGYg99990KK...", "..KKKKKKKKK.....",
  },
  {
    "....KKKK........", "...K9_90K.......", "....K00KK.......", "...K88999K......", "..K8889999K.....", ".K8890999090K...",
    ".K9890999090K...", ".K9990990990K...", ".K99G9909900K...", "..KKKKKKKKKK....",
  },
  { "...KKKK.........", "..K8999KK.......", ".K88999900K.....", ".KKKKKKKKKK....." },
}
for i, rows in ipairs(SACKS) do put_grid(i - 1, 2, 0, CELL - #rows, rows) end
put_grid(3, 2, 1, 1, {
  "..KKKKKKKKK..", ".KWWWWWWWWWK.", "KWWWWEEEWWWWK", "KWWWWEEEWWWWK", "KWWWWEEEWWWWK", "KWWWWEEEWWWWK", "KWWWWWEWWWWWK",
  "KWWWWWWWWWWWK", "KWWWWEEEWWWLK", "KWWWWEEEWWLLK", ".KWWWWWWWLLK.", "..KKKWWKKKK..", "....KWK......", "....KK.......",
})
for i, rows in ipairs{
  { ".KKKKK.", "KYYGGGK", "KYGGGGK", "KYGGGgK", ".KKKKK." }, { "..KKK..", ".KYGGK.", ".KYGGK.", ".KGGgK.", "..KKK.." },
  { "..KKK..", "..KYK..", "..KGK..", "..KGK..", "..KKK.." }, { "..KKK..", ".KGGYK.", ".KGGGK.", ".KgGGK.", "..KKK.." },
} do put_grid(i - 1, 3, 4, 5, rows) end

spr:newCel(spr.layers[1], 1, image, Point(0, 0))
spr:saveAs(out)
if app.params.export == "1" then spr:saveCopyAs((out:gsub("%.aseprite$", ".png"))) end
print("drew " .. out)
