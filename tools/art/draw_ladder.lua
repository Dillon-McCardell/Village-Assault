-- Hand-placed 16x16 ladder blocks for the terrain, one variant per frame. Every
-- variant stacks seamlessly on every other, so they can be mixed in one column.
-- Run from the repository root:
--   aseprite -b --script-param out=village-assault/assets/terrain/ladder.aseprite \
--     --script tools/art/draw_ladder.lua
-- Then export it as described in assets/terrain/README.md. Refuses to overwrite
-- touched-up art unless force=1 is given.
local out = assert(app.params.out, "missing out=")
local existing = io.open(out, "r")
if existing then
  existing:close()
  assert(app.params.force == "1", "already exists, pass force=1 to redraw: " .. out)
end

local COLORS = {
  ["."] = nil,
  K = "24150f", -- outline
  D = "5b3520", -- shadow
  M = "8d5a2f", -- wood
  L = "b9803f", -- lit wood
  H = "dcab5e", -- highlight
  R = "b9a67c", -- rope
  r = "7c6c4d", -- rope shadow
}

local BASE = {
  "KLMDK......KLMDK",
  "KLMDKKKKKKKKLMDK",
  "KRRrKHHHHLLKRRrK",
  "KrRRKLMMMMMKrRRK",
  "KRRrKDDDDDDKRRrK",
  "KLMDKKKKKKKKLMDK",
  "KLMDK......KLMDK",
  "KLMDK......KLMDK",
  "KLMDK......KLMDK",
  "KLMDKKKKKKKKLMDK",
  "KRRrKHHHHLLKRRrK",
  "KrRRKLMMMMMKrRRK",
  "KRRrKDDDDDDKRRrK",
  "KLMDKKKKKKKKLMDK",
  "KLMDK......KLMDK",
  "KLMDK......KLMDK",
}

-- Small marks that keep a tall ladder from looking stamped: { x, y, color }.
local MARKS = {
  { { 1, 7, "H" }, { 2, 15, "D" }, { 13, 8, "D" }, { 8, 3, "D" } },
  { { 2, 7, "D" }, { 2, 8, "D" }, { 12, 14, "H" }, { 7, 11, "D" }, { 8, 11, "D" } },
  { { 13, 0, "D" }, { 12, 7, "H" }, { 12, 8, "H" }, { 6, 3, "D" }, { 9, 11, "L" } },
  { { 1, 14, "H" }, { 1, 15, "H" }, { 13, 6, "D" }, { 13, 7, "D" }, { 9, 3, "D" }, { 6, 11, "D" } },
}

local function color(h)
  return app.pixelColor.rgba(tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16), 255)
end

local spr = Sprite(16, 16, ColorMode.RGB)
spr.layers[1].name = "ladder"
for variant, marks in ipairs(MARKS) do
  if variant > 1 then spr:newEmptyFrame() end
  local image = Image(16, 16, ColorMode.RGB)
  for y, row in ipairs(BASE) do
    assert(#row == 16, "row " .. y .. " is " .. #row .. " wide")
    for x = 1, 16 do
      local c = COLORS[row:sub(x, x)]
      if c then image:drawPixel(x - 1, y - 1, color(c)) end
    end
  end
  for _, mark in ipairs(marks) do image:drawPixel(mark[1], mark[2], color(COLORS[mark[3]])) end
  spr:newCel(spr.layers[1], variant, image, Point(0, 0))
end
spr:saveAs(out)
print("drew " .. #spr.frames .. " ladder variants")
