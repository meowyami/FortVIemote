-- The icon atlas table, split into three parts so no module is near VISE's 256 KiB
-- require() source limit (it was 126 KB in one file).
local a = require("vi_emotes_icons_1")
local b = require("vi_emotes_icons_2")
local c = require("vi_emotes_icons_3")
local out = { tile = a.tile, icons = {} }
for k, v in pairs(a.icons) do out.icons[k] = v end
for k, v in pairs(b.icons) do out.icons[k] = v end
for k, v in pairs(c.icons) do out.icons[k] = v end
return out
