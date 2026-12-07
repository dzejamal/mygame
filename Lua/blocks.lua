-- Blok tablosu. Blokların kendisi content.lua'da tanımlanır; burası onları oyunun
-- beklediği biçimde verir. id 0 her zaman "boş" demektir ve yazılmaz.
local registry = require "registry"
require "content"

local blocks = {}

-- çizim sırası (alttan üste)
blocks.layers = registry.layers

-- save'e yazılan ve ağdan gönderilen katmanlar.
-- base her açılışta kodla doldurulur, o yüzden burada yok.
blocks.syncLayers = { "ground", "floor", "elevation" }

blocks.list = registry.blocks       -- blocks.list[id]

-- isimden bloğa ulaşmak için: blocks.byName["grass"]
blocks.byName = registry.byName

return blocks
