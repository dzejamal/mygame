-- Kayıt sistemi: content.lua'daki satırları okur, items.lua ve blocks.lua'nın kullandığı
-- tabloları üretir. Yanlış yazılmış satır olursa oyun AÇILIRKEN hangi satırın hatalı olduğunu söyler.
--
-- ID KURALI:  id = sıra * 100 + kategori kodu      (wood = 101: 1. sıra, kategori 01)
-- Her kurucu id'nin son iki hanesini kendi kategorisiyle karşılaştırır. Yanlışlıkla
-- kazma satırına 105 (balta kodu) yazarsan oyun açılırken hata verir.
--
-- Bu dosyayı genelde değiştirmen gerekmez. Yeni eşya/blok için content.lua'ya satır yaz;
-- yeni bir KATEGORİ için aşağıdaki 'categories' listesine bakıp bir kurucu eklenir.
local registry = {}

registry.items = {}      -- registry.items[isim] = eşya
registry.blocks = {}     -- registry.blocks[id] = blok
registry.byName = {}     -- registry.byName[isim] = blok
registry.startKit = {}   -- yeni oyuncunun başlangıç eşyaları ({item=, count=} listesi)
registry.layers = { "base", "ground", "elevation" }   -- çizim sırası (alttan üste)

-- kategori kodları (id'nin son iki hanesi)
registry.codes = {
    directresources = 1, rawores = 2, refinedmetals = 3, craftedmaterials = 4,
    axes = 5, pickaxes = 6, shovels = 7, hammers = 8, scissors = 9,
    wateringcans = 10, buckets = 11, fishingrods = 12, meleeweapons = 13,
    seeds = 14, plants = 15, walls = 16,
    grounds = 17,      -- zemin blokları (grass, dirt, sand ...)       [öneri, istersen değiştir]
    naturals = 18,     -- doğal bloklar (ağaç, maden damarı ...)       [öneri, istersen değiştir]
}

local idOwner = {}       -- id -> isim (çakışma kontrolü)
local nameUsed = {}      -- isim -> true

-- hata mesajına content.lua'daki satırı yaz
local function where()
    for level = 3, 14 do
        local info = debug.getinfo(level, "Sl")
        if info == nil then
            break
        end
        if not info.short_src:find("registry", 1, true) then
            return info.short_src .. ":" .. info.currentline
        end
    end
    return "?"
end

local function fail(message)
    error(where() .. ": " .. message, 0)
end

-- code = nil: kategori kuralı yok (genel block{} için)
local function checkId(id, name, category)
    if type(id) ~= "number" or id < 1 or id % 1 ~= 0 then
        fail("'" .. tostring(name) .. "' id'si 1 veya daha büyük bir tam sayı olmalı (verilen: " .. tostring(id) .. ")")
    end
    if category then
        local code = registry.codes[category]
        if id < 100 or id % 100 ~= code then
            fail(string.format("'%s' (%s) id'si ...%02d ile bitmeli (sıra*100+%d, örnek %d), verilen: %s",
                tostring(name), category, code, code, 100 + code, tostring(id)))
        end
    end
    if idOwner[id] then
        fail("id " .. id .. " zaten '" .. idOwner[id] .. "' tarafından kullanılıyor ('" .. tostring(name) .. "' ile çakışıyor)")
    end
end

local function checkName(name)
    if type(name) ~= "string" or not name:match("^[%a_][%w_]*$") then
        fail("isim harf/rakam/_ içeren bir yazı olmalı (verilen: " .. tostring(name) .. ")")
    end
    if nameUsed[name] then
        fail("'" .. name .. "' ismi zaten tanımlı")
    end
end

local function checkColor(color, name)
    if type(color) ~= "table" or #color ~= 3 then
        fail("'" .. name .. "' rengi {r, g, b} olmalı, örnek {0.5, 0.5, 0.5}")
    end
    for i = 1, 3 do
        if type(color[i]) ~= "number" or color[i] < 0 or color[i] > 1 then
            fail("'" .. name .. "' renk değerleri 0 ile 1 arasında olmalı")
        end
    end
    return { color[1], color[2], color[3] }
end

local function checkPositive(value, what, name)
    if type(value) ~= "number" or value <= 0 then
        fail("'" .. name .. "' için " .. what .. " pozitif sayı olmalı (verilen: " .. tostring(value) .. ")")
    end
end

local function claim(id, name)
    idOwner[id] = name
    nameUsed[name] = true
end

local function defaultLabel(name)
    return name:sub(1, 4)
end

-- sıralı ya da isimli (tablo) yazımı tek tabloya çevir
local function readArgs(params, first, ...)
    if type(first) == "table" then
        return first
    end
    local values = { first, ... }
    local d = {}
    for i, key in ipairs(params) do
        d[key] = values[i]
    end
    return d
end

-- ---- eşya kategorileri ---------------------------------------------------------------

-- yerleşmeyen eşya: ortak kısım (id, isim, renk, etiket, yığın)
local function baseItem(d, category, itemType, stackSize)
    checkId(d.id, d.name, category)
    checkName(d.name)
    local item = {
        id = d.id, name = d.name, category = category, type = itemType,
        stack = stackSize,
        label = d.label or defaultLabel(d.name),
        color = checkColor(d.color, d.name),
    }
    claim(d.id, d.name)
    registry.items[d.name] = item
    return item
end

local function stackOf(d)
    local size = d.stack or 64
    checkPositive(size, "stack", d.name)
    return size
end

-- kaynak kategorileri: (id, isim, renk, etiket [, stack])
local function resourceKind(category, itemType)
    return function(...)
        local d = readArgs({ "id", "name", "color", "label", "stack" }, ...)
        baseItem(d, category, itemType or "resource", stackOf(d))
    end
end
registry.directresource = resourceKind("directresources")
registry.rawore = resourceKind("rawores")
registry.refinedmetal = resourceKind("refinedmetals")
registry.craftedmaterial = resourceKind("craftedmaterials")
registry.plant = resourceKind("plants", "plant")

-- kazma aletleri: (id, isim, güç, dayanıklılık, renk, etiket). Hep tek yığın.
-- tip (item.type) = blokların 'tool' alanıyla eşleşen isim: axe, pickaxe, shovel, hammer, scissors
local function diggerKind(category, itemType)
    return function(...)
        local d = readArgs({ "id", "name", "strength", "durability", "color", "label" }, ...)
        local item = baseItem(d, category, itemType, 1)
        checkPositive(d.strength, "güç (strength)", d.name)
        checkPositive(d.durability, "dayanıklılık (durability)", d.name)
        item.strength = d.strength
        item.durability = d.durability
    end
end
registry.axe = diggerKind("axes", "axe")
registry.pickaxe = diggerKind("pickaxes", "pickaxe")
registry.shovel = diggerKind("shovels", "shovel")
registry.hammer = diggerKind("hammers", "hammer")
registry.scissors = diggerKind("scissors", "scissors")

-- su kapları: (id, isim, dayanıklılık, hacim, renk, etiket)
local function containerKind(category, itemType)
    return function(...)
        local d = readArgs({ "id", "name", "durability", "volume", "color", "label" }, ...)
        local item = baseItem(d, category, itemType, 1)
        checkPositive(d.durability, "dayanıklılık (durability)", d.name)
        checkPositive(d.volume, "hacim (volume)", d.name)
        item.durability = d.durability
        item.volume = d.volume
    end
end
registry.wateringcan = containerKind("wateringcans", "wateringcan")
registry.bucket = containerKind("buckets", "bucket")

-- olta: (id, isim, dayanıklılık, şans, renk, etiket)
function registry.fishingrod(...)
    local d = readArgs({ "id", "name", "durability", "chance", "color", "label" }, ...)
    local item = baseItem(d, "fishingrods", "fishingrod", 1)
    checkPositive(d.durability, "dayanıklılık (durability)", d.name)
    checkPositive(d.chance, "şans (chance)", d.name)
    item.durability = d.durability
    item.chance = d.chance
end

-- yakın dövüş silahı: (id, isim, güç, dayanıklılık, renk, etiket [, {range=, cooldown=, wear=}])
-- güç = vuruş başına hasar. range piksel (merkezler arası), cooldown saniye, wear = vuruş başına yıpranma.
-- Silahla blok kırmak elle kırmakla aynı hızdadır ve silahı yıpratmaz.
function registry.meleeweapon(...)
    local d = readArgs({ "id", "name", "strength", "durability", "color", "label", "attack" }, ...)
    local item = baseItem(d, "meleeweapons", "meleeweapon", 1)
    checkPositive(d.strength, "güç (strength)", d.name)
    checkPositive(d.durability, "dayanıklılık (durability)", d.name)
    local extra = d.attack or {}
    if type(extra) ~= "table" then
        fail("'" .. d.name .. "' attack bir tablo olmalı: { range=, cooldown=, wear= }")
    end
    local attack = { damage = d.strength, range = extra.range or 64,
                     cooldown = extra.cooldown or 0.5, wear = extra.wear or 5 }
    for _, field in ipairs({ "range", "cooldown", "wear" }) do
        checkPositive(attack[field], "attack." .. field, d.name)
    end
    item.strength = d.strength
    item.durability = d.durability
    item.attack = attack
end

-- tohum: (id, isim, gün, renk, etiket [, stack])   gün = tam büyümesi için kaç gün
function registry.seed(...)
    local d = readArgs({ "id", "name", "days", "color", "label", "stack" }, ...)
    local item = baseItem(d, "seeds", "seed", stackOf(d))
    checkPositive(d.days, "büyüme günü (days)", d.name)
    item.days = d.days
end

-- ---- bloklar --------------------------------------------------------------------------

-- ortak blok oluşturucu. category = nil: id kuralı yok
--   health yoksa kırılamaz. drop yoksa ve health varsa kırılınca kendi eşyası düşer.
--   Kırılabilir ve kendi eşyasını düşüren blok için aynı isimde eşya OTOMATİK oluşur
--   (envanterde taşınır, sağ tıkla konur). placeable = false ya da true bunu değiştirir.
local function addBlock(d, category)
    checkId(d.id, d.name, category)
    checkName(d.name)
    local layerOk = false
    for _, l in ipairs(registry.layers) do
        layerOk = layerOk or l == d.layer
    end
    if not layerOk then
        fail("'" .. d.name .. "' katmanı base, ground veya elevation olmalı (verilen: " .. tostring(d.layer) .. ")")
    end
    if type(d.solid) ~= "boolean" then
        fail("'" .. d.name .. "' için solid true ya da false olmalı")
    end
    local block = { id = d.id, name = d.name, layer = d.layer,
                    color = checkColor(d.color, d.name), solid = d.solid }
    if d.health ~= nil then
        checkPositive(d.health, "can (health)", d.name)
        block.health = d.health
        if type(d.tool) ~= "string" then
            fail("'" .. d.name .. "' kırılabilir blok, hangi aletle kırılacağını (tool) yazmalısın")
        end
        block.tool = d.tool
        block.drop = d.drop or d.name
    elseif d.tool ~= nil or d.drop ~= nil then
        fail("'" .. d.name .. "' can (health) yazılmadan alet/düşen eşya yazılamaz")
    end
    claim(d.id, d.name)
    registry.blocks[d.id] = block
    registry.byName[d.name] = block

    local makeItem = block.health ~= nil and block.drop == d.name
    if d.placeable ~= nil then
        makeItem = d.placeable
    end
    if makeItem then
        local stackSize = stackOf(d)
        registry.items[d.name] = {
            id = d.id, name = d.name, category = category, type = "block",
            places = d.name, stack = stackSize,
            label = d.label or defaultLabel(d.name),
            color = { block.color[1], block.color[2], block.color[3] },
        }
    end
end

-- duvar: (id, isim, renk, can, alet [, düşen, etiket, stack])   elevation katmanı, katı
function registry.wall(...)
    local d = readArgs({ "id", "name", "color", "health", "tool", "drop", "label", "stack" }, ...)
    d.layer, d.solid = "elevation", true
    if d.health == nil then
        fail("duvar '" .. tostring(d.name) .. "' için can (health) yazmalısın")
    end
    addBlock(d, "walls")
end

-- zemin: (id, isim, katman, renk [, can, alet, düşen, etiket, stack])   katı değil; katman base veya ground
function registry.ground(...)
    local d = readArgs({ "id", "name", "layer", "color", "health", "tool", "drop", "label", "stack" }, ...)
    d.solid = false
    if d.layer ~= "base" and d.layer ~= "ground" then
        fail("zemin '" .. tostring(d.name) .. "' katmanı base ya da ground olmalı")
    end
    addBlock(d, "grounds")
end

-- doğal blok: (id, isim, renk, can, alet, düşen [, etiket])   elevation katmanı, katı, eşyası olmaz
function registry.natural(...)
    local d = readArgs({ "id", "name", "color", "health", "tool", "drop", "label" }, ...)
    d.layer, d.solid = "elevation", true
    if d.health == nil or d.drop == nil then
        fail("doğal blok '" .. tostring(d.name) .. "' için can (health) ve düşen eşya (drop) yazmalısın")
    end
    if d.placeable == nil then
        d.placeable = false
    end
    addBlock(d, "naturals")
end

-- kategorisiz, tamamen serbest blok (isimli yazım): block{ id=, name=, layer=, color=, solid=, ... }
function registry.block(d)
    if type(d) ~= "table" then
        fail("block{...} isimli yazımla kullanılır")
    end
    addBlock(d, nil)
end

-- yeni oyuncunun başlangıç eşyası: kit("stone_wall", 16)
function registry.kit(itemName, count)
    registry.startKit[#registry.startKit + 1] = { item = itemName, count = count or 1, where = where() }
end

-- content.lua'nın sonunda çağrılır: eşya/blok/alet isimlerinin birbirine uyup uymadığını kontrol eder
function registry.finish()
    local toolTypes = {}
    for _, item in pairs(registry.items) do
        if item.durability and item.strength then
            toolTypes[item.type] = true
        end
    end
    for _, block in pairs(registry.blocks) do
        if block.health then
            if registry.items[block.drop] == nil then
                error("blok '" .. block.name .. "' kırılınca '" .. block.drop .. "' düşecek ama böyle bir eşya yok", 0)
            end
            if not toolTypes[block.tool] then
                error("blok '" .. block.name .. "' '" .. block.tool .. "' aletiyle kırılacak ama bu tipte alet tanımlı değil", 0)
            end
        end
    end
    for _, entry in ipairs(registry.startKit) do
        local item = registry.items[entry.item]
        if item == nil then
            error(entry.where .. ": kit eşyası '" .. entry.item .. "' tanımlı değil", 0)
        end
        if entry.count < 1 or entry.count > item.stack then
            error(entry.where .. ": kit'te '" .. entry.item .. "' sayısı 1 ile " .. item.stack .. " arasında olmalı", 0)
        end
        entry.where = nil
    end
end

return registry
