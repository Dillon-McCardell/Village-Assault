-- Draws the smoke every troop arrives in: a glowing ring, then smoke winding up out
-- of it. Saves an editable .aseprite file (one layer behind the troop and one in
-- front, one tag per size) and the .png the game loads. See assets/effects/README.md.
-- Run from the repository root:
--   aseprite -b --script-param out=village-assault/assets/effects/summon_smoke.aseprite \
--     --script tools/art/draw_summon_smoke.lua
-- To export the .png again after editing the file by hand, add export=1.
local out = assert(app.params.out, "missing out=")
local W, H, FOOT_X, FOOT_Y, FRAMES, FRAME_SEC = 72, 80, 36, 76, 16, 0.06
local pc = app.pixelColor
local function color(h) return pc.rgba(tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16), 255) end
local WHITE, GOLD, EDGE = color("f8fbff"), color("ffba49"), color("28569b")
local TONES = { WHITE, color("b4e6ff"), color("57caff"), color("3b8fd6") } -- lit from above
local RED = { [TONES[2]] = color("ffcfc4"), [TONES[3]] = color("ff8066"), [TONES[4]] = color("d9574f"), [EDGE] = color("ab3841") }

local function put(img, x, y, c)
  x, y = math.floor(x), math.floor(y)
  if x >= 0 and y >= 0 and x < W and y < H then img:drawPixel(x, y, c) end
end
local function sparkle(img, x, y)
  for _, d in ipairs{ { 0, -1 }, { -1, 0 }, { 1, 0 }, { 0, 1 } } do put(img, x + d[1], y + d[2], GOLD) end
  put(img, x, y, WHITE)
end
-- All puffs of a layer form one mass with a single edge around it.
local function smoke(img, puffs)
  local tone = {}
  for _, p in ipairs(puffs) do
    local cx, cy, r = math.floor(p[1] + 0.5), math.floor(p[2] + 0.5), p[3]
    local reach = math.ceil(r)
    for y = -reach, reach do for x = -reach, reach do
      local bump = 0.35 * math.sin(math.atan(y, x) * 5 + cx)
      local px, py = cx + x, cy + y
      if x * x + y * y <= (r + bump) ^ 2 and px >= 0 and py >= 0 and px < W and py < H then
        local low = (x * 0.45 + y * 0.9) / r
        local t = low < -0.38 and 1 or (low < 0.15 and 2 or (low < 0.62 and 3 or 4))
        local key = py * W + px
        if not tone[key] or t <= tone[key] then tone[key] = t end
      end
    end end
  end
  for y = 0, H - 1 do for x = 0, W - 1 do
    local key = y * W + x
    if tone[key] then put(img, x, y, TONES[tone[key]])
    elseif (x > 0 and tone[key - 1]) or (x < W - 1 and tone[key + 1]) or tone[key - W] or tone[key + W] then put(img, x, y, EDGE) end
  end end
end

-- `wide` and `tall` stretch the spiral around the troop inside it.
local function draw(front, t, size)
  local img = Image(W, H, ColorMode.RGB)
  if t < 0.62 then
    local w = math.min(1, t / 0.14) * (size.wide + 2) * (t > 0.5 and (0.62 - t) / 0.12 or 1)
    for a = 0, 71 do
      local r = a * math.pi / 36
      if (math.sin(r) >= 0) == front then
        put(img, FOOT_X + math.cos(r) * w, FOOT_Y - 1 + math.sin(r) * 1.6, (a // 6 + math.floor(t / 0.06)) % 2 == 0 and GOLD or WHITE)
      end
    end
  end
  local puffs = {}
  for i = 0, size.puffs do
    local age = (t - 0.08 - i * 0.32 / size.puffs) / 0.5
    local turn = i * 1.1 + t * 11
    if age > 0 and age < 1 and (math.cos(turn) >= 0) == front then
      local r = (age < 0.25 and 3 + age * 14 or 6.5 * (1 - (age - 0.25) / 0.75)) * size.puff
      if r >= 0.8 then
        puffs[#puffs + 1] = { FOOT_X + math.sin(turn) * (size.wide - i * 0.35), FOOT_Y - 3 - i * size.tall / size.puffs - age * 4, r }
      end
    end
  end
  smoke(img, puffs)
  if front and t > 0.1 and t < 0.6 then
    for i, x in ipairs{ -12, 11, -9, 13 } do
      sparkle(img, FOOT_X + x * size.wide / 9, FOOT_Y - 4 - (t * 60 + (i - 1) * 9) % (size.tall + 6))
    end
  end
  return img
end
local SIZES = {
  { name = "small", wide = 9, tall = 26, puffs = 10, puff = 1 }, -- up to one block
  { name = "large", wide = 17, tall = 40, puffs = 15, puff = 1.45 }, -- two wide or two tall
}

local spr
if app.params.export == "1" then
  spr = assert(app.open(out), "cannot open " .. out)
else
  if app.fs.isFile(out) and app.params.force ~= "1" then
    error(out .. " exists. Pass export=1 to export it, or force=1 to redraw it and lose hand edits.")
  end
  spr = Sprite(W, H, ColorMode.RGB)
  spr.layers[1].name = "back"
  spr:newLayer().name = "front"
  for s, size in ipairs(SIZES) do
    for k = 0, FRAMES - 1 do
      local f = (s - 1) * FRAMES + k + 1
      if f > 1 then spr:newEmptyFrame(f) end
      spr.frames[f].duration = FRAME_SEC
      for l, layer in ipairs(spr.layers) do spr:newCel(layer, f, draw(l == 2, (k + 0.5) * FRAME_SEC, size), Point(0, 0)) end
    end
  end
  for s, size in ipairs(SIZES) do spr:newTag((s - 1) * FRAMES + 1, s * FRAMES).name = size.name end
  spr:saveAs(out)
end

-- Rows: behind and in front for the blue team, then the same for the red team.
local sheet = Image(W * #spr.frames, H * 4, ColorMode.RGB)
for l, layer in ipairs(spr.layers) do
  for _, cel in ipairs(layer.cels) do
    for it in cel.image:pixels() do
      if pc.rgbaA(it()) > 0 then
        local x, y = (cel.frameNumber - 1) * W + cel.position.x + it.x, (l - 1) * H + cel.position.y + it.y
        sheet:drawPixel(x, y, it())
        sheet:drawPixel(x, y + H * 2, RED[it()] or it())
      end
    end
  end
end
sheet:saveAs((out:gsub("%.aseprite$", ".png")))
print("drew " .. #spr.frames .. " smoke frames")
