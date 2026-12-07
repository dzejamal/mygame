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
registry.stations = {}   -- registry.stations[blokİsmi] = { title = "Craft Table" }   (craft istasyonları)
registry.recipes = {}    -- registry.recipes[eşyaİsmi] = tarif
registry.recipeList = {} -- tarifler content.lua'da yazıldığı sırayla
registry.veinSpawns = {} -- maden damarı dağılımı (veinspawn satırları)
registry.processors = {}  -- registry.processors[istasyon] = { fuel = yakıtEşyası ya da nil }   (kendi slotları olan istasyonlar)
registry.processing = {}  -- registry.processing[istasyon][girişEşyası] = { output=, time=, fuel=, inCount=, yield= }
registry.layers = { "base", "ground", "elevation" }   -- çizim sırası (alttan üste)

-- kategori kodları (id'nin son iki hanesi)
registry.codes = {
    directresources = 1, rawores = 2, refinedmetals = 3, craftedmaterials = 4,
    axes = 5, pickaxes = 6, shovels = 7, hammers = 8, scissors = 9,
    wateringcans = 10, buckets = 11, fishingrods = 12, meleeweapons = 13,
    seeds = 14, plants = 15, walls = 16,
    grounds = 17,      -- zemin blokları (grass, dirt, sand ...)       [öneri, istersen değiştir]
    naturals = 18,     -- doğal bloklar (ağaç, maden damarı ...)       [öneri, istersen değiştir]
    ammo = 19, rangedweapons = 20, stations = 21, armor = 22, food = 23,
    medical = 24, electronics = 25, attachments = 26, lights = 27, misc = 28,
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

-- alet kademesi: güce göre 1 taş (10), 2 demir (15), 3 çelik (22), 4 titanyum (30). Maden damarları bu kademeyi ister.
local function tierOf(strength)
    if strength >= 30 then
        return 4
    elseif strength >= 22 then
        return 3
    elseif strength >= 15 then
        return 2
    end
    return 1
end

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
        item.tier = tierOf(d.strength)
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

-- mermi, elektronik, eklenti, ışık, çeşitli: (id, isim, renk, etiket [, stack])   kategori 19, 25, 26, 27, 28
registry.ammo = resourceKind("ammo", "ammo")
registry.electronic = resourceKind("electronics", "electronic")
registry.attachment = resourceKind("attachments", "attachment")
registry.light = resourceKind("lights", "light")
registry.misc = resourceKind("misc", "misc")

-- yemek ve ilaç: (id, isim, can, renk, etiket [, stack])   can = yenince dolan can. kategori 23, 24
local function healKind(category, itemType)
    return function(...)
        local d = readArgs({ "id", "name", "heal", "color", "label", "stack" }, ...)
        local item = baseItem(d, category, itemType, stackOf(d))
        checkPositive(d.heal, "can (heal)", d.name)
        item.heal = d.heal
    end
end
registry.food = healKind("food", "food")
registry.medical = healKind("medical", "medical")

-- zırh seti: (id, isim, canBonusu, renk, etiket)   giyince maksimum can bu kadar artar. kategori 22. Tek yığın.
function registry.armor(...)
    local d = readArgs({ "id", "name", "bonus", "color", "label" }, ...)
    local item = baseItem(d, "armor", "armor", 1)
    checkPositive(d.bonus, "can bonusu (bonus)", d.name)
    item.bonus = d.bonus
end

-- ateşli silah / yay: (id, isim, hasar, menzil, bekleme, dayanıklılık, mermi, renk, etiket)   kategori 20
-- hasar = vuruş başına hasar (silahın kendisi belirler, mermi hasar vermez). menzil HÜCRE cinsinden.
-- bekleme = iki atış arası saniye. mermi = kullandığı mermi eşyası (yazı, ya da birden çok için liste).
function registry.rangedweapon(...)
    local d = readArgs({ "id", "name", "damage", "range", "cooldown", "durability", "ammo", "color", "label" }, ...)
    local item = baseItem(d, "rangedweapons", "rangedweapon", 1)
    checkPositive(d.damage, "hasar (damage)", d.name)
    checkPositive(d.range, "menzil (range, hücre)", d.name)
    checkPositive(d.cooldown, "bekleme (cooldown)", d.name)
    checkPositive(d.durability, "dayanıklılık (durability)", d.name)
    local ammo = d.ammo
    if type(ammo) == "string" then
        ammo = { ammo }
    end
    if type(ammo) ~= "table" or #ammo == 0 then
        fail("'" .. d.name .. "' için mermi (ammo) yazmalısın")
    end
    item.durability = d.durability
    item.ranged = { damage = d.damage, range = d.range * 32, cooldown = d.cooldown, ammo = ammo, where = where() }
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

-- craft istasyonu: (id, isim, başlık, renk, can, alet [, etiket])   kategori 21, elevation katmanı, katı
-- Yere konur, E ile açılır. Hangi tariflerin burada yapılacağı 'recipe' satırlarında yazılır (istasyon = bu isim).
function registry.station(...)
    local d = readArgs({ "id", "name", "title", "color", "health", "tool", "label" }, ...)
    d.layer, d.solid, d.stack = "elevation", true, 16
    if type(d.title) ~= "string" then
        fail("istasyon '" .. tostring(d.name) .. "' için başlık (title) yazmalısın")
    end
    if d.health == nil then
        fail("istasyon '" .. tostring(d.name) .. "' için can (health) yazmalısın")
    end
    addBlock(d, "stations")
    registry.blocks[d.id].station = d.name
    registry.blocks[d.id].label = d.label or defaultLabel(d.name)
    registry.stations[d.name] = { title = d.title }
end

-- blok sprite ile çizilsin: sprite("tree", "Assets/Sprites/TreeBottom.png", "Assets/Sprites/TreeTop.png")
--   alt resim = bloğun kendi hücresi (16x16). üst resim (isteğe bağlı) hücrenin ÜSTÜNE biner:
--   alt-orta 16x16'sı bloğun hücresine oturur, geri kalanı yukarı ve yanlara taşar. Oyuncu üst resmin ARKASINDA kalır.
function registry.sprite(blockName, bottomPath, topPath, fallPath)
    local block = registry.byName[blockName]
    if block == nil then
        fail("sprite('" .. tostring(blockName) .. "'): böyle bir blok yok (önce bloğu tanımla)")
    end
    if type(bottomPath) ~= "string" then
        fail("sprite('" .. blockName .. "'): alt resim yolu yazı olmalı")
    end
    block.sprite, block.topSprite, block.fallSprite = bottomPath, topPath, fallPath
end

-- duvar resmi: wallSprite("stone_wall", "Assets/Sprites/StoneWall.png")
--   resim 4 parça yan yana (tek, sol uç, orta, sağ uç); her parçanın alt karesi hücreye oturur, üst kısmı yukarıya taşar.
--   Taşan üst kısım karakterlerin ÜSTÜNE çizilir (karakter duvarın arkasına geçebilir), alt hücre ise engeldir.
function registry.wallSprite(blockName, path)
    local block = registry.byName[blockName]
    if block == nil then
        fail("wallSprite('" .. tostring(blockName) .. "'): böyle bir blok yok (önce bloğu tanımla)")
    end
    if type(path) ~= "string" then
        fail("wallSprite('" .. blockName .. "'): resim yolu yazı olmalı")
    end
    block.wallSprite = path
end

-- boy resim: tallSprite("crafttable", "Assets/Sprites/CraftTable.png")  (örn. 16x32)
--   alt kare (genişlik x genişlik) bloğun hücresine oturur, üst kısım yukarıdaki hücreye taşar ve karakterin ÜSTÜNE çizilir.
function registry.tallSprite(blockName, path)
    local block = registry.byName[blockName]
    if block == nil then
        fail("tallSprite('" .. tostring(blockName) .. "'): böyle bir blok yok (önce bloğu tanımla)")
    end
    if type(path) ~= "string" then
        fail("tallSprite('" .. blockName .. "'): resim yolu yazı olmalı")
    end
    block.tallSprite = path
end

-- blok gölge düşürsün: shadow("tree", genişlik, yükseklik, koyuluk, aşağıKayma)   (ölçüler tile cinsinden; gölge bloğun altına, yere çizilir)
function registry.shadow(blockName, width, height, alpha, dy)
    local block = registry.byName[blockName]
    if block == nil then
        fail("shadow('" .. tostring(blockName) .. "'): böyle bir blok yok (önce bloğu tanımla)")
    end
    if type(width) ~= "number" or type(height) ~= "number" or width <= 0 or height <= 0 then
        fail("shadow('" .. blockName .. "'): genişlik ve yükseklik pozitif sayı olmalı")
    end
    block.shadow = { width = width, height = height, alpha = alpha or 0.3, dy = dy or 0 }
end

-- blok resimle çizilsin: tileset("grass", "Sprites/grass.png")  (4x4, 16 tile; komşulara göre otomatik seçilir)
function registry.tileset(blockName, path)
    local block = registry.byName[blockName]
    if block == nil then
        fail("tileset('" .. tostring(blockName) .. "'): böyle bir blok yok (önce bloğu tanımla)")
    end
    if type(path) ~= "string" then
        fail("tileset('" .. blockName .. "'): resim yolu yazı olmalı")
    end
    block.tileset = path
end

-- zemin kaplama: replaces("wooden_floor", "grass")  -> bu blok sağ tıkla konurken hedef hücrede
-- yalnızca belirtilen blok varsa ONUN YERİNE konur (ör. çimenin üstüne ahşap zemin serilir).
-- Yazılmazsa blok yalnızca boş hücreye konur.
function registry.replaces(blockName, targetName)
    local block = registry.byName[blockName]
    if block == nil then
        fail("replaces('" .. tostring(blockName) .. "'): böyle bir blok yok (önce bloğu tanımla)")
    end
    if registry.byName[targetName] == nil then
        fail("replaces('" .. blockName .. "'): kapatılacağı blok yok: " .. tostring(targetName))
    end
    block.replaces = targetName
end

-- işlem istasyonu: processor("furnace", "coal")  -> o istasyon blok envanteri olur (giriş / yakıt / çıkış). Yakıtsız: processor("fermentationbarrel")
function registry.processor(station, fuel)
    if registry.stations[station] == nil then
        fail("processor('" .. tostring(station) .. "'): önce station(...) ile tanımlanmalı")
    end
    registry.processors[station] = { fuel = fuel }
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
    local d = readArgs({ "id", "name", "color", "health", "tool", "drop", "label", "placeable" }, ...)
    d.layer, d.solid = "elevation", true
    if d.health == nil or d.drop == nil then
        fail("doğal blok '" .. tostring(d.name) .. "' için can (health) ve düşen eşya (drop) yazmalısın")
    end
    if d.placeable == nil then
        d.placeable = false
    end
    addBlock(d, "naturals")
end

-- maden damarı: (id, isim, renk, can, alet, düşen, kademe, enAz, enÇok [, etiket])   kategori 18, elevation, katı
-- kademe: bu damarı kırmak için aletin en az hangi kademede olması gerek (1 taş, 2 demir, 3 çelik, 4 titanyum).
-- Doğru tür alet + yeterli kademe yoksa damar hiç hasar almaz. Kırılınca enAz..enÇok tane düşen eşya düşer.
function registry.vein(...)
    local d = readArgs({ "id", "name", "color", "health", "tool", "drop", "tier", "dropMin", "dropMax", "label" }, ...)
    d.layer, d.solid, d.placeable = "elevation", true, false
    if d.health == nil or d.drop == nil then
        fail("damar '" .. tostring(d.name) .. "' için can (health) ve düşen eşya (drop) yazmalısın")
    end
    for _, key in ipairs({ "tier", "dropMin", "dropMax" }) do
        if type(d[key]) ~= "number" or d[key] < 1 or d[key] % 1 ~= 0 then
            fail("damar '" .. tostring(d.name) .. "' için " .. key .. " 1 ya da daha büyük tam sayı olmalı")
        end
    end
    if d.tier > 4 then
        fail("damar '" .. d.name .. "' kademesi 1 ile 4 arasında olmalı")
    end
    if d.dropMin > d.dropMax then
        fail("damar '" .. d.name .. "' için enAz, enÇok'tan büyük olamaz")
    end
    addBlock(d, "naturals")
    local block = registry.blocks[d.id]
    block.vein = true
    block.tier, block.dropMin, block.dropMax = d.tier, d.dropMin, d.dropMax
    block.label = d.label or defaultLabel(d.name)
end

-- damarların dünyada nerede çıkacağı: veinspawn(damar, enAzMesafe, enÇokMesafe, küme, enAzBoyut, enÇokBoyut)
-- mesafe: doğma noktasından hücre cinsinden. Değerli damarlar uzakta. Her küme enAz..enÇok blokluk bir yığın.
function registry.veinspawn(name, from, to, clusters, min, max)
    local at = where()
    for _, v in ipairs({ from, to, clusters, min, max }) do
        if type(v) ~= "number" then
            error(at .. ": veinspawn('" .. tostring(name) .. "', mesafe, mesafe, küme, boyut, boyut) için sayı yazmalısın", 0)
        end
    end
    registry.veinSpawns[#registry.veinSpawns + 1] =
        { name = name, from = from, to = to, clusters = clusters, min = min, max = max, where = at }
end

-- ---- işlevli bloklar: kapı, sandık, kamp ateşi, lamba -----------------------------------
-- (id, isim, renk, can, alet, etiket [, stack, ışıkYarıçapı])   elevation katmanı, yere konur, sağ tık / E ile kullanılır
--   door: sağ tıkla açılır/kapanır. Kapalıyken katı, açıkken geçilir. Zombiler kapıyı açamaz.
--   chest: E ile açılır, içine eşya konur (herkes erişebilir). Kırılınca içindekiler yere düşer.
--   campfire / lamp: gece ışık verir (ışıkYarıçapı piksel). Yakıt/elektrik gerekmez.
local function functional(kind, category, solid)
    return function(...)
        local d = readArgs({ "id", "name", "color", "health", "tool", "label", "stack", "radius" }, ...)
        d.layer, d.solid, d.drop = "elevation", solid, d.name
        d.stack = d.stack or 16
        if d.health == nil or d.tool == nil then
            fail(kind .. " '" .. tostring(d.name) .. "' için can (health) ve alet (tool) yazmalısın")
        end
        if kind == "campfire" or kind == "lamp" then
            checkPositive(d.radius, "ışık yarıçapı (radius, piksel)", d.name)
        end
        addBlock(d, category)
        local block = registry.blocks[d.id]
        block.label = d.label or defaultLabel(d.name)
        block[kind] = true
        if kind == "campfire" or kind == "lamp" then
            block.light = d.radius
            block.glow = { math.min(1, block.color[1] + 0.3), math.min(1, block.color[2] + 0.2), 0.45 }
        end
        if kind == "chest" then
            block.slots = 18
            block.station = "chest"          -- E ile açılır (istasyon gibi); tarifi yok
            registry.stations.chest = { title = "Chest" }
        end
        if kind == "door" then
            -- açık hali: ayrı blok (katı değil), kırılınca yine kapı düşer
            local open = { id = d.id + 100000, name = d.name .. "_open",
                           color = { block.color[1] * 0.6, block.color[2] * 0.6, block.color[3] * 0.6 },
                           layer = "elevation", solid = false, health = d.health, tool = d.tool,
                           drop = d.name, placeable = false }
            addBlock(open, nil)
            local ob = registry.blocks[open.id]
            ob.door, ob.isOpen, ob.label = true, true, "open"
            ob.closedId = d.id
            block.openId = open.id
        end
    end
end
registry.door = functional("door", "misc", true)
registry.chest = functional("chest", "misc", true)
registry.campfire = functional("campfire", "misc", false)
registry.lamp = functional("lamp", "lights", true)
registry.bed = functional("bed", "misc", false)

-- yeniden doğma: regrow(blokİsmi, saniye): bu blok kırılınca o kadar saniye sonra aynı yerde tekrar çıkar
registry.regrows = {}
function registry.regrow(name, seconds)
    registry.regrows[#registry.regrows + 1] = { name = name, seconds = seconds, where = where() }
end

-- ekim: crop(tohum, bitki, enAz, enÇok): olgun bitkiden enAz..enÇok bitki + 1..2 tohum düşer
registry.crops = {}
registry.cropSprites = {}   -- [tohum] = resim yolu (4 aşamalı yatay şerit)
function registry.cropSprite(seed, path)
    registry.cropSprites[seed] = path
end
function registry.crop(seed, plant, min, max)
    local at = where()
    registry.crops[#registry.crops + 1] = { seed = seed, plant = plant, min = min, max = max, where = at }
end

-- kategorisiz, tamamen serbest blok (isimli yazım): block{ id=, name=, layer=, color=, solid=, ... }
function registry.block(d)
    if type(d) ~= "table" then
        fail("block{...} isimli yazımla kullanılır")
    end
    addBlock(d, nil)
end

-- TARİF: recipe(çıkanEşya, istasyon, "malzeme sayı, malzeme sayı" [, verim, süre])
--   istasyon: "hand" (envanterden, istasyonsuz) ya da bir istasyon bloğunun ismi ("crafttable", "furnace" ...).
--             Birden çok yerde yapılacaksa boşlukla yaz: "hand crafttable".
--   verim:  bir seferde kaç tane çıkar (varsayılan 1).     süre: saniye (varsayılan 3).
-- Aynı eşya için tek tarif tanımlanabilir.
function registry.recipe(output, stationText, inputText, yield, seconds)
    local at = where()
    if registry.recipes[output] then
        error(at .. ": '" .. tostring(output) .. "' için zaten tarif var", 0)
    end
    local stations = {}
    for word in tostring(stationText):gmatch("%S+") do
        stations[#stations + 1] = word
    end
    if #stations == 0 then
        error(at .. ": '" .. tostring(output) .. "' tarifinde istasyon yazılmamış", 0)
    end
    local inputs = {}
    if type(inputText) == "table" then
        inputs = inputText
    else
        for item, count in tostring(inputText):gmatch("([%a_][%w_]*)%s+(%d+)") do
            inputs[#inputs + 1] = { item = item, count = tonumber(count) }
        end
    end
    if #inputs == 0 then
        error(at .. ": '" .. tostring(output) .. "' tarifinde malzeme yok ya da yanlış yazılmış (örnek: \"stick 2, stone 3\")", 0)
    end
    local r = { output = output, stations = stations, inputs = inputs,
                yield = yield or 1, time = seconds or 3, where = at }
    registry.recipes[output] = r
    registry.recipeList[#registry.recipeList + 1] = r
end

-- istasyondaki (ya da "hand") tarifler, content.lua'daki sırayla
function registry.recipesFor(station)
    local list = {}
    for _, r in ipairs(registry.recipeList) do
        for _, st in ipairs(r.stations) do
            if st == station then
                list[#list + 1] = r
            end
        end
    end
    return list
end

-- yeni oyuncunun başlangıç eşyası: kit("stone_wall", 16)
function registry.kit(itemName, count, slot)
    registry.startKit[#registry.startKit + 1] = { item = itemName, count = count or 1, slot = slot, where = where() }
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
    for _, item in pairs(registry.items) do
        if item.ranged then
            for _, ammo in ipairs(item.ranged.ammo) do
                if registry.items[ammo] == nil or registry.items[ammo].category ~= "ammo" then
                    error(item.ranged.where .. ": '" .. item.name .. "' silahının mermisi '" .. tostring(ammo) .. "' tanımlı bir mermi değil", 0)
                end
            end
            item.ranged.where = nil
        end
    end
    local cropOf = {}
    for _, cr in ipairs(registry.crops) do
        local seed, plant = registry.items[cr.seed], registry.items[cr.plant]
        if seed == nil or seed.type ~= "seed" then
            error(cr.where .. ": crop'taki '" .. tostring(cr.seed) .. "' bir tohum (seed) değil", 0)
        end
        if plant == nil then
            error(cr.where .. ": crop'taki '" .. tostring(cr.plant) .. "' diye bir eşya yok", 0)
        end
        if cr.min < 1 or cr.max < cr.min then
            error(cr.where .. ": crop '" .. cr.seed .. "' için enAz/enÇok tutarsız", 0)
        end
        cropOf[cr.seed] = cr
    end
    for _, item in pairs(registry.items) do
        if item.type == "seed" and cropOf[item.name] == nil then
            error("tohum '" .. item.name .. "' için content.lua'da crop(...) satırı yok", 0)
        end
    end
    registry.cropOf = cropOf
    for _, g in ipairs(registry.regrows) do
        local block = registry.byName[g.name]
        if block == nil or type(g.seconds) ~= "number" or g.seconds <= 0 then
            error(g.where .. ": regrow('" .. tostring(g.name) .. "', saniye) için geçerli blok ve pozitif süre yazmalısın", 0)
        end
        block.regrow = g.seconds
    end
    for _, v in ipairs(registry.veinSpawns) do
        local block = registry.byName[v.name]
        if block == nil or not block.vein then
            error(v.where .. ": veinspawn'daki '" .. v.name .. "' diye bir maden damarı (vein) yok", 0)
        end
        if v.min < 1 or v.max < v.min or v.clusters < 0 or v.to < v.from then
            error(v.where .. ": '" .. v.name .. "' dağılımındaki sayılar tutarsız", 0)
        end
        v.where = nil
    end
    for st, proc in pairs(registry.processors) do
        if proc.fuel and registry.items[proc.fuel] == nil then
            error("processor('" .. st .. "') yakıtı '" .. proc.fuel .. "' diye bir eşya yok", 0)
        end
    end
    for _, r in ipairs(registry.recipeList) do
        local out = registry.items[r.output]
        if out == nil then
            error(r.where .. ": tarifin çıkardığı '" .. r.output .. "' diye bir eşya yok", 0)
        end
        if type(r.yield) ~= "number" or r.yield < 1 or r.yield % 1 ~= 0 or r.yield > out.stack then
            error(r.where .. ": '" .. r.output .. "' verimi 1 ile " .. out.stack .. " arasında tam sayı olmalı", 0)
        end
        if type(r.time) ~= "number" or r.time < 0 then
            error(r.where .. ": '" .. r.output .. "' süresi sıfır ya da pozitif sayı olmalı", 0)
        end
        for _, st in ipairs(r.stations) do
            local proc = registry.processors[st]
            if proc then
                -- işlem istasyonu tarifi = tek bir giriş eşyası (istediğin sayıda) + varsa istasyonun yakıtı.
                -- İstasyonun KENDİ giriş / yakıt / çıkış slotlarında pişer.
                local source, inCount, fuel = nil, 1, 0
                for _, input in ipairs(r.inputs) do
                    if proc.fuel and input.item == proc.fuel then
                        fuel = fuel + input.count
                    elseif source == nil then
                        source, inCount = input.item, input.count
                    else
                        error(r.where .. ": " .. st .. " tarifi '" .. r.output .. "' tek bir giriş eşyası ve istersen " .. tostring(proc.fuel) .. " içermeli", 0)
                    end
                end
                if source == nil then
                    error(r.where .. ": " .. st .. " tarifi '" .. r.output .. "' için giriş eşyası yok", 0)
                end
                registry.processing[st] = registry.processing[st] or {}
                if registry.processing[st][source] then
                    error(r.where .. ": '" .. source .. "' zaten başka bir " .. st .. " tarifinin girişi", 0)
                end
                registry.processing[st][source] = { output = r.output, time = r.time, fuel = fuel, inCount = inCount, yield = r.yield }
            end
            if st ~= "hand" and registry.stations[st] == nil then
                error(r.where .. ": '" .. r.output .. "' tarifindeki istasyon '" .. st .. "' tanımlı değil (hand ya da bir station)", 0)
            end
        end
        for _, input in ipairs(r.inputs) do
            if registry.items[input.item] == nil then
                error(r.where .. ": '" .. r.output .. "' tarifindeki malzeme '" .. input.item .. "' tanımlı değil", 0)
            end
            if input.count < 1 then
                error(r.where .. ": '" .. r.output .. "' tarifinde '" .. input.item .. "' sayısı 1 ya da daha fazla olmalı", 0)
            end
        end
        r.where = nil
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
