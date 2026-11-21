-- Eşya tablosu. Eşyaların kendisi content.lua'da tanımlanır; burası onları oyunun
-- beklediği biçimde (items.list[isim]) verir ve alet hasarı hesaplar.
-- durability'si olan eşya alettir. places olan eşya sağ tıkla yere konabilir.
local registry = require "registry"
require "content"

local items = {}

items.list = registry.items

-- yeni oyuncunun başlangıç eşyaları (slot 1'den başlayarak), content.lua'daki kit satırları
items.startKit = registry.startKit

items.handStrength = 10        -- elin gücü
items.wrongToolFactor = 0.2    -- yanlış alet veya el: gücün %20'si

function items.isTool(name)
    local item = items.list[name]
    return item ~= nil and item.durability ~= nil
end

-- Blok kırarken kullanılan ve yıpranan alet mi? (balta, kazma, kürek, çekiç, makas)
-- Silah, kova, sulama kabı, olta blok kırarken sayılmaz: el gibi davranırlar.
function items.digs(name)
    local item = items.list[name]
    return item ~= nil and item.durability ~= nil and item.strength ~= nil and item.attack == nil
end

-- Bu alet (isim ya da nil = el) bu bloğu kırabilir mi? Kademesi (tier) olan blokta (maden damarı)
-- doğru türde ve yeterli kademede alet şart; el ya da yanlış alet hiç hasar vermez.
function items.canBreak(itemName, block)
    if block.tier == nil then
        return true
    end
    local item = itemName and items.digs(itemName) and items.list[itemName] or nil
    return item ~= nil and item.type == block.tool and item.tier ~= nil and item.tier >= block.tier
end

-- Verilen alet (isim ya da nil = el) bu bloğa saniyede kaç hasar verir?
-- Bloğa uygun alet tam gücünü, değilse %20'sini uygular.
function items.damagePerSecond(itemName, block)
    local item = itemName and items.digs(itemName) and items.list[itemName] or nil
    if item and item.type == block.tool then
        return item.strength
    end
    local strength = item and item.strength or items.handStrength
    return strength * items.wrongToolFactor
end

return items
