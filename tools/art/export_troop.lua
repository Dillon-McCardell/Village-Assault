-- Exports one troop .aseprite file for the game: a sheet PNG with the blue team
-- on the top row and the red team below, plus a TroopSheet resource with the
-- animation timing. A sheet too wide for one texture continues in more pairs of rows.
-- It only reads the .aseprite file.
-- Run: aseprite -b --script-param src=FILE.aseprite --script tools/art/export_troop.lua
local RED = { ["57caff"] = "ff8066", ["3b8fd6"] = "d9574f", ["28569b"] = "ab3841" }
local LOOPS = { idle = true, walk = true, fall = true, cheer = true, sulk = true, lie = true,
  call = true, call_low = true, blocked = true, confused = true }

local src = app.params.src
local base = src:gsub("%.aseprite$", "")
local res = "res://" .. base:match("village%-assault/(.*)$")
local spr = app.open(src)
assert(spr and spr.colorMode == ColorMode.INDEXED, "expected an indexed sprite: " .. src)

local pc = app.pixelColor
local function hex(c) return string.format("%02x%02x%02x", pc.rgbaR(c), pc.rgbaG(c), pc.rgbaB(c)) end
local function color(h)
  return pc.rgba(tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16), 255)
end

local w, h, count = spr.width, spr.height, #spr.frames
local columns = w * count <= 8192 and count or 4096 // w
local sheet = Image(w * columns, h * 2 * math.ceil(count / columns), ColorMode.RGB)
-- Where a frame starts, counting from 0. The red team is one row further down.
local function corner(f) return (f % columns) * w, (f // columns) * h * 2 end
for f = 1, count do
  local image = Image(w, h, ColorMode.RGB)
  image:drawSprite(spr, f)
  local left, top = corner(f - 1)
  for it in image:pixels() do
    local value = it()
    local alpha = pc.rgbaA(value)
    assert(alpha == 0 or alpha == 255, "soft pixel in frame " .. f)
    if alpha == 255 then
      sheet:drawPixel(left + it.x, top + it.y, value)
      local red = RED[hex(value)]
      sheet:drawPixel(left + it.x, top + h + it.y, red and color(red) or value)
    end
  end
end
sheet:saveAs(base .. ".png")

local pivot, body_width
for _, slice in ipairs(spr.slices) do
  if slice.name == "body" and slice.pivot then
    pivot = Point(slice.bounds.x + slice.pivot.x, slice.bounds.y + slice.pivot.y)
    body_width = slice.bounds.width
  end
end
assert(pivot, "the sprite needs a 'body' slice with a pivot at the feet")

-- How high the head is in each frame, for the health bar to follow. Only the
-- middle columns count, so a raised weapon doesn't push the bar up.
local heads = {}
for f = 0, count - 1 do
  local top = pivot.y
  local left, row = corner(f)
  for y = 0, pivot.y - 1 do
    for x = pivot.x - 5, pivot.x + 3 do
      if top == pivot.y and pc.rgbaA(sheet:getPixel(left + x, row + y)) > 0 then top = y end
    end
  end
  heads[#heads + 1] = tostring(pivot.y - top)
end

local entries = {}
for _, tag in ipairs(spr.tags) do
  local times = {}
  for f = tag.fromFrame.frameNumber, tag.toFrame.frameNumber do
    times[#times + 1] = string.format("%.4f", spr.frames[f].duration)
  end
  -- Step animations list where the feet are drawn in each frame, as "x,y" pairs
  -- in the tag's user data.
  local offsets = {}
  for x, y in tag.data:gmatch("(%-?%d+),(%-?%d+)") do offsets[#offsets + 1] = x .. ", " .. y end
  assert(#offsets == 0 or #offsets == tag.frames, tag.name .. " needs one x,y per frame in its user data")
  entries[#entries + 1] = string.format('"%s": {\n"first": %d,\n"durations": PackedFloat32Array(%s),\n"loop": %s,\n"offsets": PackedVector2Array(%s)\n}',
    tag.name, tag.fromFrame.frameNumber - 1, table.concat(times, ", "), tostring(LOOPS[tag.name] == true), table.concat(offsets, ", "))
end
local file = assert(io.open(base .. ".tres", "w"))
file:write(string.format([[
[gd_resource type="Resource" script_class="TroopSheet" load_steps=3 format=3]

[ext_resource type="Script" path="res://scripts/troops/troop_sheet.gd" id="1"]
[ext_resource type="Texture2D" path="%s.png" id="2"]

[resource]
script = ExtResource("1")
texture = ExtResource("2")
frame_size = Vector2i(%d, %d)
foot = Vector2i(%d, %d)
%shead_heights = PackedInt32Array(%s)
animations = {
%s
}
]], res, w, h, pivot.x, pivot.y,
  -- Left out when they are the defaults.
  (columns < count and "columns = " .. columns .. "\n" or "") .. (body_width ~= 16 and "width_tiles = " .. body_width // 16 .. "\n" or ""),
  table.concat(heads, ", "), table.concat(entries, ",\n")))
file:close()
print("exported " .. count .. " frames, " .. #spr.tags .. " animations")
