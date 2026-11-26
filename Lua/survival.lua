-- HAYATTA KALMA: gece/gündüz, zombiler, silahlar, tarım, kapı, sandık, yemek/zırh.
-- game.lua'nın sonunda yüklenir (require "survival" (game)). Hepsi host'ta çalışır; client sonucu görür.
local world = require "world"
local items = require "items"
local blocks = require "blocks"
local registry = require "registry"

return function(game)

-- ================================================================ AYARLAR (istediğin gibi değiştir)
game.dayLength = 360          -- bir gün+gece kaç saniye
game.nightStart = 0.6         -- günün %60'ında gece başlar (gece = son %40, yani 144 sn)
game.zombieHp = 60
game.zombieWander = 40        -- dolaşma hızı (piksel/sn)
game.zombieChase = 95         -- kovalama hızı (oyuncu 200)
game.zombieSight = 280        -- bu kadar yakındaki oyuncuyu fark eder (piksel)
game.zombieDamage = 12
game.zombieHitEvery = 1.0     -- saldırı bekleme (sn)
game.zombiesPerPlayer = 5     -- gece oyuncu başına en çok kaç zombi
game.zombieCap = 30
game.zombieBurn = 20          -- gündüz zombiler saniyede bu kadar hasar yer (yanar)
game.zombieDrops = { "bone", "leather", "cloth" }

-- HAYVANLAR: zombilerle aynı listede (game.zombies) yaşar, z.kind ile ayrılır; zararsızdır, vurulunca kaçar.
-- loot = { {eşya, enAz, enÇok}, ... }. Gündüz çimenlik yerlerde doğar.
game.animalKinds = {
    chicken = { hp = 15, speed = 45, flee = 130, loot = { { "rawmeat", 1, 1 }, { "feather", 1, 3 } }, color = { 0.95, 0.95, 0.9 }, size = 18 },
    sheep   = { hp = 30, speed = 32, flee = 105, loot = { { "rawmeat", 1, 2 }, { "wool", 1, 3 } },    color = { 0.9, 0.88, 0.82 }, size = 26 },
    pig     = { hp = 40, speed = 36, flee = 115, loot = { { "rawmeat", 2, 3 }, { "leather", 0, 1 } }, color = { 0.95, 0.65, 0.65 }, size = 24 },
}
game.animalKindList = { "chicken", "sheep", "pig", "chicken", "sheep" }
game.animalsPerPlayer = 4
game.animalCap = 16
game.fishTime = 3               -- olta atma bekleme (sn)
game.fishCd = {}

game.foodSeconds = 700        -- tok -> aç kaç saniyede (100 puan)
game.waterSeconds = 500       -- tok -> susuz kaç saniyede
game.starveDamage = 1         -- aç ya da susuzken saniyede hasar
game.regenMinNeed = 30        -- can yenilenmesi için aç/susuzluk en az bu kadar olmalı
game.waterItemDrink = 35      -- 'water' eşyası içince susuzluk puanı
game.lakeDrink = 25           -- göle sağ tıkla içince
game.sleepFoodCost = 15       -- uyuyarak geçen gece aç/susuzluğu bu kadar düşürür
game.sleeping = {}            -- [oyuncu] = true
game.onNeeds = nil            -- function(name)

-- ================================================================ ZAMAN
game.clock = game.dayLength * 0.1      -- sabah başlar
game.nights = 0                         -- geçen gece sayısı (bitkiler buna göre büyür)
local timeTimer = 0

function game.phase()
    return game.clock / game.dayLength
end

function game.isNight()
    return game.phase() >= game.nightStart
end

-- 0 (gündüz) .. 1 (tam karanlık): akşam ve şafakta yumuşak geçiş
function game.darkness()
    local p = game.phase()
    local s = game.nightStart
    if p < s - 0.1 then
        return 0
    elseif p < s then
        return (p - (s - 0.1)) / 0.1
    elseif p < 0.9 then
        return 1
    end
    return math.max(0, 1 - (p - 0.9) / 0.1)
end

function game.timeText()
    local day = game.nights + 1
    if game.isNight() then
        return "Night " .. day
    end
    return "Day " .. day
end

function game.timeMessage()
    return string.format("%d:%d", math.floor(game.clock), game.nights)
end

function game.setTime(clock, nights)
    game.clock, game.nights = clock, nights
end

-- ================================================================ ZOMBİLER
game.zombies = {}          -- [id] = { id, x, y, hp, dir, turn, hitCd }  (x, y sol üst, 32 kutu gibi)
local nextZombie = 1
local spawnTimer = 0
local zombieTimer = 0
local animalTimer = 0
game.onZombies = nil       -- function(): hepsini yay (main.lua ağa bağlar)
game.onShot = nil          -- function(x1, y1, x2, y2)

local function boxFree(x, y)
    return not world.isBlocked(x + 2, y + 2, 28, 28)
end

local function alivePlayers()
    local list = {}
    for name, p in pairs(game.players) do
        if game.online[name] and not game.isDead(name) then
            list[#list + 1] = name
        end
    end
    table.sort(list)
    return list
end

local function lightNear(x, y)
    -- ışık veren blokların yakınında (lamba/ateş) zombi doğmaz
    local r0, c0 = math.floor(y / world.size) + 1, math.floor(x / world.size) + 1
    for r = r0 - 6, r0 + 6 do
        for c = c0 - 6, c0 + 6 do
            if world.inBounds(r, c) then
                local id = world.layers.elevation[r][c]
                if id ~= 0 and blocks.list[id].light then
                    return true
                end
            end
        end
    end
    return false
end

function game.spawnZombie(x, y)
    local z = { id = nextZombie, x = x, y = y, hp = game.zombieHp, dir = math.random() * 6.283,
                turn = 1 + math.random() * 3, hitCd = 0 }
    nextZombie = nextZombie + 1
    game.zombies[z.id] = z
    return z
end

local function zombieCount()
    local n = 0
    for _, z in pairs(game.zombies) do
        if z.kind == nil then
            n = n + 1
        end
    end
    return n
end

local function animalCount()
    local n = 0
    for _, z in pairs(game.zombies) do
        if z.kind ~= nil then
            n = n + 1
        end
    end
    return n
end

function game.spawnAnimal(x, y, kind)
    local k = game.animalKinds[kind]
    local z = { id = nextZombie, x = x, y = y, hp = k.hp, dir = math.random() * 6.283, turn = 1 + math.random() * 3,
                hitCd = 0, kind = kind, fleeT = 0 }
    nextZombie = nextZombie + 1
    game.zombies[z.id] = z
    return z
end

local function trySpawnAnimal()
    local list = alivePlayers()
    if #list == 0 or animalCount() >= math.min(game.animalCap, #list * game.animalsPerPlayer) then
        return
    end
    local p = game.players[list[math.random(1, #list)]]
    for _ = 1, 12 do
        local angle = math.random() * 6.283
        local dist = 300 + math.random() * 300
        local x, y = p.x + math.cos(angle) * dist, p.y + math.sin(angle) * dist
        if x > 0 and y > 0 and x < world.cols * world.size - 32 and y < world.rows * world.size - 32 and boxFree(x, y) then
            local r, c = math.floor((y + 16) / world.size) + 1, math.floor((x + 16) / world.size) + 1
            local ground = world.layers.ground[r][c]
            if ground == 0 or ground == blocks.byName["grass"].id then
                game.spawnAnimal(x, y, game.animalKindList[math.random(1, #game.animalKindList)])
                return
            end
        end
    end
end

local function trySpawn()
    local list = alivePlayers()
    if #list == 0 then
        return
    end
    local target = math.min(game.zombieCap, #list * game.zombiesPerPlayer)
    if zombieCount() >= target then
        return
    end
    local p = game.players[list[math.random(1, #list)]]
    for _ = 1, 12 do
        local angle = math.random() * 6.283
        local dist = 450 + math.random() * 250
        local x, y = p.x + math.cos(angle) * dist, p.y + math.sin(angle) * dist
        if x > 0 and y > 0 and x < world.cols * world.size - 32 and y < world.rows * world.size - 32
            and boxFree(x, y) and not lightNear(x, y) then
            local clear = true
            for _, other in ipairs(list) do
                local q = game.players[other]
                if (q.x - x) ^ 2 + (q.y - y) ^ 2 < 400 * 400 then
                    clear = false
                end
            end
            if clear then
                game.spawnZombie(x, y)
                return
            end
        end
    end
end

function game.killZombie(z, loot)
    game.zombies[z.id] = nil
    local animal = z.kind and game.animalKinds[z.kind]
    if animal then
        if loot then
            for _, entry in ipairs(animal.loot) do
                local n = math.random(entry[2], entry[3])
                if n > 0 then
                    game.spawnDrop(entry[1], n, z.x + 16 + (math.random() - 0.5) * 10, z.y + 16 + (math.random() - 0.5) * 10)
                end
            end
        end
        return
    end
    if loot then
        game.spawnDrop(game.zombieDrops[math.random(1, #game.zombieDrops)], math.random(1, 2), z.x + 16, z.y + 16)
        if math.random() < 0.15 then
            game.spawnDrop("bandage", 1, z.x + 16, z.y + 16)
        end
    end
end

function game.damageZombie(z, amount)
    z.hp = z.hp - amount
    if z.kind then
        z.fleeT = 4
    end
    if z.hp <= 0 then
        game.killZombie(z, true)
        return true
    end
    return false
end

local function moveZombie(z, dx, dy)
    local moved = false
    if dx ~= 0 and boxFree(z.x + dx, z.y) then
        z.x = z.x + dx
        moved = true
    end
    if dy ~= 0 and boxFree(z.x, z.y + dy) then
        z.y = z.y + dy
        moved = true
    end
    return moved
end

local function updateZombies(dt)
    local players = alivePlayers()
    for id, z in pairs(game.zombies) do
        z.hitCd = math.max(0, z.hitCd - dt)
        local animal = z.kind and game.animalKinds[z.kind]
        if animal then
            -- hayvan: dolaşır; vurulunca en yakın oyuncudan kaçar
            local vx, vy
            z.fleeT = math.max(0, (z.fleeT or 0) - dt)
            if z.fleeT > 0 then
                local near, nd = nil, math.huge
                for _, name in ipairs(players) do
                    local q = game.players[name]
                    local d = (q.x - z.x) ^ 2 + (q.y - z.y) ^ 2
                    if d < nd then
                        near, nd = q, d
                    end
                end
                if near then
                    local dx, dy = z.x - near.x, z.y - near.y
                    local len = math.max(1, math.sqrt(dx * dx + dy * dy))
                    vx, vy = dx / len * animal.flee, dy / len * animal.flee
                end
            end
            if vx == nil then
                z.turn = z.turn - dt
                if z.turn <= 0 then
                    z.turn = 1.5 + math.random() * 4
                    z.dir = math.random() * 6.283
                    z.idle = math.random() < 0.4
                end
                if z.idle then
                    vx, vy = 0, 0
                else
                    vx, vy = math.cos(z.dir) * animal.speed, math.sin(z.dir) * animal.speed
                end
            end
            if not moveZombie(z, vx * dt, vy * dt) and (vx ~= 0 or vy ~= 0) then
                z.dir = math.random() * 6.283
                z.turn = 0.5
            end
            goto continue
        end
        -- gündüz yanar
        if not game.isNight() then
            z.hp = z.hp - game.zombieBurn * dt
            if z.hp <= 0 then
                game.killZombie(z, false)
                goto continue
            end
        end
        -- en yakın oyuncu
        local best, bestD = nil, game.zombieSight ^ 2
        for _, name in ipairs(players) do
            local q = game.players[name]
            local d = (q.x - z.x) ^ 2 + (q.y - z.y) ^ 2
            if d <= bestD then
                best, bestD = name, d
            end
        end
        local vx, vy
        if best then
            local q = game.players[best]
            local dx, dy = q.x - z.x, q.y - z.y
            local len = math.sqrt(dx * dx + dy * dy)
            if len < 30 then
                if z.hitCd <= 0 then
                    z.hitCd = game.zombieHitEvery
                    game.damagePlayer(best, game.zombieDamage)
                end
                vx, vy = 0, 0
            else
                vx, vy = dx / len * game.zombieChase, dy / len * game.zombieChase
            end
        else
            z.turn = z.turn - dt
            if z.turn <= 0 then
                z.turn = 1.5 + math.random() * 3
                z.dir = math.random() * 6.283
            end
            vx, vy = math.cos(z.dir) * game.zombieWander, math.sin(z.dir) * game.zombieWander
        end
        if not moveZombie(z, vx * dt, vy * dt) and (vx ~= 0 or vy ~= 0) then
            z.dir = math.random() * 6.283       -- takıldı: yön değiştir
            z.turn = 0.5
        end
        ::continue::
    end
end

-- ağ metni: "id:x:y:hp,id:x:y:hp"
function game.zombiesText()
    local parts = {}
    for _, z in pairs(game.zombies) do
        parts[#parts + 1] = string.format("%d:%d:%d:%d:%s", z.id, math.floor(z.x), math.floor(z.y), math.ceil(z.hp), z.kind or "zombie")
    end
    return table.concat(parts, ",")
end

-- client: hosttan gelen zombi listesi (konumlar yumuşakça yaklaşır)
function game.readZombiesText(text)
    local seen = {}
    for idText, x, y, hp, kind in string.gmatch(text, "(%d+):(%-?%d+):(%-?%d+):(%d+):(%a+)") do
        local id = tonumber(idText)
        seen[id] = true
        local z = game.zombies[id]
        if z == nil then
            z = { id = id, x = tonumber(x), y = tonumber(y), kind = kind ~= "zombie" and kind or nil }
            game.zombies[id] = z
        end
        z.tx, z.ty, z.hp = tonumber(x), tonumber(y), tonumber(hp)
    end
    for id in pairs(game.zombies) do
        if not seen[id] then
            game.zombies[id] = nil
        end
    end
end

-- ================================================================ NİŞAN / SİLAHLAR
-- Yakın dövüş: elindeki kılıç/mızrak/bıçak/sopa, menzildeki en yakın oyuncu (pvp açıksa) ya da zombiye vurur.
local function nearestTarget(name, range)
    local p = game.players[name]
    local cx, cy = p.x + 16, p.y + 16
    local bestKind, best, bestD = nil, nil, range * range
    if game.pvp then
        for other, q in pairs(game.players) do
            if other ~= name and game.online[other] and not game.isDead(other) then
                local d = (q.x - p.x) ^ 2 + (q.y - p.y) ^ 2
                if d <= bestD then
                    bestKind, best, bestD = "player", other, d
                end
            end
        end
    end
    for _, z in pairs(game.zombies) do
        local d = (z.x - p.x) ^ 2 + (z.y - p.y) ^ 2
        if d <= bestD then
            bestKind, best, bestD = "zombie", z, d
        end
    end
    return bestKind, best
end

local function wearTool(name, slot, p, amount)
    slot.durability = slot.durability - amount
    if slot.durability < 0.0001 then
        print(name .. ": " .. slot.item .. " broke")
        p.slots[p.selected] = {}
    end
    if game.onInventory then
        game.onInventory(name)
    end
end

function game.attack(name)
    local p = game.players[name]
    if p == nil or not game.online[name] or game.isDead(name) then
        return false
    end
    local slot = p.slots[p.selected]
    local item = slot.item and items.list[slot.item]
    if item == nil or item.attack == nil or (slot.durability or 0) <= 0 then
        return false
    end
    local kind, target = nearestTarget(name, item.attack.range)
    if kind == nil then
        return false
    end
    if (game.cooldowns[name] or 0) > 0 then
        return true
    end
    game.cooldowns[name] = item.attack.cooldown
    if kind == "player" then
        game.damagePlayer(target, item.attack.damage)
    else
        game.damageZombie(target, item.attack.damage)
    end
    wearTool(name, slot, p, item.attack.wear)
    return true
end

-- envanterden 1 mermi al (listedeki ilk bulunan). Alınan mermi ismini döner, yoksa nil.
local function takeAmmo(p, list)
    for _, ammo in ipairs(list) do
        for i = game.slotCount, 1, -1 do
            local s = p.slots[i]
            if s.item == ammo and s.count > 0 then
                s.count = s.count - 1
                if s.count <= 0 then
                    p.slots[i] = {}
                end
                return ammo
            end
        end
    end
    return nil
end

function game.hasAmmo(p, list)
    for _, ammo in ipairs(list) do
        for i = 1, game.slotCount do
            if p.slots[i].item == ammo then
                return true
            end
        end
    end
    return false
end

-- (x, y) noktası katı bir bloğun içinde mi?
local function solidAt(x, y)
    local r, c = math.floor(y / world.size) + 1, math.floor(x / world.size) + 1
    if not world.inBounds(r, c) then
        return true
    end
    local id = world.layers.elevation[r][c]
    return id ~= 0 and blocks.list[id].solid
end

-- Menzilli silah: elinde silah varken sol tık basılıysa (r, c) hücresine doğru ateş.
-- Silahın kendi hasarı ve menzili geçerli (mermi hasar vermez). İsabet: ilk zombi/oyuncu; duvara çarparsa durur.
-- Silah elindeyse true döner (o zaman blok kırılmaz).
function game.shoot(name, r, c)
    local p = game.players[name]
    if p == nil or not game.online[name] or game.isDead(name) then
        return false
    end
    local slot = p.slots[p.selected]
    local item = slot.item and items.list[slot.item]
    if item == nil or item.ranged == nil or (slot.durability or 0) <= 0 then
        return false
    end
    if (game.cooldowns[name] or 0) > 0 then
        return true
    end
    local cx, cy = p.x + 16, p.y + 16
    local dx, dy = (c - 0.5) * world.size - cx, (r - 0.5) * world.size - cy
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1 then
        return true
    end
    if takeAmmo(p, item.ranged.ammo) == nil then
        return true                      -- mermi yok: ateş edilmez
    end
    game.cooldowns[name] = item.ranged.cooldown
    dx, dy = dx / len, dy / len

    local range = item.ranged.range
    local hitX, hitY = cx + dx * range, cy + dy * range
    local step = 6
    local done = false
    local d = 12                         -- vücudun içinden başlamasın
    while d <= range and not done do
        local x, y = cx + dx * d, cy + dy * d
        if solidAt(x, y) then
            hitX, hitY = x, y
            break
        end
        for _, z in pairs(game.zombies) do
            if math.abs(z.x + 16 - x) < 15 and math.abs(z.y + 16 - y) < 15 then
                game.damageZombie(z, item.ranged.damage)
                hitX, hitY, done = x, y, true
                break
            end
        end
        if not done and game.pvp then
            for other, q in pairs(game.players) do
                if other ~= name and game.online[other] and not game.isDead(other)
                    and math.abs(q.x + 16 - x) < 15 and math.abs(q.y + 16 - y) < 15 then
                    game.damagePlayer(other, item.ranged.damage)
                    hitX, hitY, done = x, y, true
                    break
                end
            end
        end
        d = d + step
    end
    if game.onShot then
        game.onShot(cx, cy, hitX, hitY)
    end
    wearTool(name, slot, p, 1)
    return true
end

-- ================================================================ TARIM
game.crops = {}            -- ["r,c"] = { seed, planted (gece sayısı), stage 1-3 }   (client'ta sadece seed + stage)
game.onCrop = nil          -- function(r, c, seed, stage)   stage 0 = kalktı

local function ckey(r, c)
    return r .. "," .. c
end

local function stageOf(crop)
    local need = items.list[crop.seed].days
    local passed = game.nights - crop.planted
    if passed >= need then
        return 3
    elseif passed >= need / 2 then
        return 2
    end
    return 1
end

local function setStage(r, c, crop, stage)
    if crop.stage ~= stage then
        crop.stage = stage
        if game.onCrop then
            game.onCrop(r, c, crop.seed, stage)
        end
    end
end

-- yeni gün (bir gece geçti): bitkileri büyüt
local function growCrops()
    for key, crop in pairs(game.crops) do
        local r, c = key:match("^(%d+),(%d+)$")
        setStage(tonumber(r), tonumber(c), crop, stageOf(crop))
    end
end

function game.cropAt(r, c)
    return game.crops[ckey(r, c)]
end

-- client: hosttan gelen bitki bilgisi
function game.setCrop(r, c, seed, stage)
    if stage == 0 then
        game.crops[ckey(r, c)] = nil
    else
        game.crops[ckey(r, c)] = { seed = seed, stage = stage }
    end
end

local function plant(name, r, c, slot)
    if world.layers.ground[r][c] ~= blocks.byName["farmland"].id or world.layers.elevation[r][c] ~= 0 then
        return false
    end
    if game.crops[ckey(r, c)] then
        return false
    end
    local p = game.players[name]
    local crop = { seed = slot.item, planted = game.nights, stage = 1 }
    crop.stage = stageOf(crop)
    game.crops[ckey(r, c)] = crop
    slot.count = slot.count - 1
    if slot.count <= 0 then
        p.slots[p.selected] = {}
    end
    if game.onCrop then
        game.onCrop(r, c, crop.seed, crop.stage)
    end
    if game.onInventory then
        game.onInventory(name)
    end
    return true
end

-- sol tık: bitkinin üstündeki hücreye vuruş = hasat (olgunsa bitki + tohum, değilse tohumu geri alır)
function game.harvest(name, m)
    local crop = game.crops[ckey(m.r, m.c)]
    if crop == nil then
        return false
    end
    if m.done then
        return true
    end
    local p = game.players[name]
    if p == nil or not game.inReach(p, m.r, m.c) then
        return true
    end
    local x, y = (m.c - 0.5) * world.size, (m.r - 0.5) * world.size
    local rule = registry.cropOf[crop.seed]
    if stageOf(crop) >= 3 then
        game.spawnDrop(rule.plant, math.random(rule.min, rule.max), x, y)
        game.spawnDrop(crop.seed, math.random(1, 2), x + 6, y + 4)
    else
        game.spawnDrop(crop.seed, 1, x, y)
    end
    game.crops[ckey(m.r, m.c)] = nil
    if game.onCrop then
        game.onCrop(m.r, m.c, crop.seed, 0)
    end
    m.done = true
    return true
end

function game.exportCrops()
    local list = {}
    for key, crop in pairs(game.crops) do
        local r, c = key:match("^(%d+),(%d+)$")
        list[#list + 1] = { r = tonumber(r), c = tonumber(c), seed = crop.seed, planted = crop.planted }
    end
    return list
end

function game.importCrops(list)
    game.crops = {}
    for _, d in ipairs(list or {}) do
        local item = items.list[d.seed or ""]
        if item and item.type == "seed" and type(d.r) == "number" and type(d.c) == "number"
            and type(d.planted) == "number" and world.inBounds(d.r, d.c)
            and world.layers.ground[d.r][d.c] == blocks.byName["farmland"].id then
            local crop = { seed = d.seed, planted = d.planted }
            crop.stage = stageOf(crop)
            game.crops[ckey(d.r, d.c)] = crop
        end
    end
end

-- ================================================================ KAPI
local function toggleDoor(name, r, c)
    local p = game.players[name]
    local id = world.layers.elevation[r][c]
    local block = id ~= 0 and blocks.list[id] or nil
    if block == nil or not block.door or not game.inReach(p, r, c) then
        return false
    end
    local newId
    if block.isOpen then
        if game.overlapsPlayer(r, c) then
            return false
        end
        for _, z in pairs(game.zombies) do
            if math.floor((z.y + 16) / world.size) + 1 == r and math.floor((z.x + 16) / world.size) + 1 == c then
                return false
            end
        end
        newId = block.closedId
    else
        newId = block.openId
    end
    world.set("elevation", r, c, newId)
    if game.onChange then
        game.onChange("elevation", r, c, newId)
    end
    return true
end

-- ================================================================ SANDIK
game.chests = {}           -- ["r,c"] = { slots = { [1..18] = { item, count, durability } } }
game.cwatchers = {}        -- [oyuncu] = { r, c }
game.dirtyChests = {}
game.onChest = nil         -- function(name, r, c)  izleyiciye içeriği gönder

function game.chestAtCell(r, c)
    if not world.inBounds(r, c) then
        return false
    end
    local id = world.layers.elevation[r][c]
    return id ~= 0 and blocks.list[id].chest == true
end

local function chestOf(r, c)
    local key = ckey(r, c)
    if game.chests[key] == nil then
        game.chests[key] = { slots = {} }
        for i = 1, 18 do
            game.chests[key].slots[i] = {}
        end
    end
    return game.chests[key]
end

local function canUseChest(name, r, c)
    local p = game.players[name]
    return p ~= nil and game.online[name] and not game.isDead(name) and game.chestAtCell(r, c)
        and game.nearCell(p, r, c)
end

-- ekranda gösterilecek içerik: 18 slot
function game.chestSnapshot(r, c)
    local chest = game.chests[ckey(r, c)]
    local slots = {}
    for i = 1, 18 do
        local s = chest and chest.slots[i] or {}
        slots[i] = { item = s.item, count = s.count or 0, durability = s.durability }
    end
    return { r = r, c = c, slots = slots }
end

function game.chestText(r, c)
    local snap = game.chestSnapshot(r, c)
    local parts = { r .. ":" .. c }
    for i = 1, 18 do
        local s = snap.slots[i]
        parts[#parts + 1] = s.item and string.format("%s:%d:%d", s.item, s.count, math.ceil((s.durability or 0) - 0.001)) or ""
    end
    return table.concat(parts, "|")
end

function game.readChestText(text)
    local parts = {}
    for piece in (text .. "|"):gmatch("([^|]*)|") do
        parts[#parts + 1] = piece
    end
    local r, c = parts[1]:match("^(%d+):(%d+)$")
    local slots = {}
    for i = 1, 18 do
        local item, count, dur = (parts[i + 1] or ""):match("^([%w_]+):(%d+):(%d+)$")
        if item then
            slots[i] = { item = item, count = tonumber(count), durability = tonumber(dur) }
        else
            slots[i] = { count = 0 }
        end
    end
    game.hud.chest = { r = tonumber(r), c = tonumber(c), slots = slots }
end

function game.watchChest(name, r, c)
    if not canUseChest(name, r, c) then
        return false
    end
    game.cwatchers[name] = { r = r, c = c }
    game.dirtyChests[ckey(r, c)] = true
    return true
end

function game.unwatchChest(name)
    game.cwatchers[name] = nil
end

-- slotIndex'teki eşyayı sandığa koy (amount 1: bir tane, 0: yığının tamamı). Bir şey konduysa true.
function game.chestPut(name, r, c, slotIndex, amount)
    if not canUseChest(name, r, c) or slotIndex < 1 or slotIndex > game.slotCount then
        return false
    end
    local p = game.players[name]
    local from = p.slots[slotIndex]
    if from.item == nil then
        return false
    end
    local chest = chestOf(r, c)
    local stack = items.list[from.item].stack
    local want = (amount == 1) and 1 or from.count
    local left = want
    if stack > 1 then
        for i = 1, 18 do
            local s = chest.slots[i]
            if left > 0 and s.item == from.item and s.count < stack then
                local add = math.min(left, stack - s.count)
                s.count = s.count + add
                left = left - add
            end
        end
    end
    for i = 1, 18 do
        if left > 0 and chest.slots[i].item == nil then
            local add = math.min(left, stack)
            chest.slots[i] = { item = from.item, count = add, durability = from.durability }
            left = left - add
        end
    end
    local moved = want - left
    if moved <= 0 then
        return false
    end
    from.count = from.count - moved
    if from.count <= 0 then
        p.slots[slotIndex] = {}
    end
    game.dirtyChests[ckey(r, c)] = true
    if game.onInventory then
        game.onInventory(name)
    end
    return true
end

-- sandık slotunu envantere al (amount 1: bir tane, 0: hepsi). Sığmayan kısım sandıkta kalır.
function game.chestTake(name, r, c, index, amount)
    if not canUseChest(name, r, c) or index < 1 or index > 18 then
        return false
    end
    local p = game.players[name]
    local chest = chestOf(r, c)
    local s = chest.slots[index]
    if s.item == nil then
        return false
    end
    local stack = items.list[s.item].stack
    local want = (amount == 1) and 1 or s.count
    local left = want
    if stack > 1 then
        for i = 1, game.slotCount do
            local t = p.slots[i]
            if left > 0 and t.item == s.item and t.count < stack then
                local add = math.min(left, stack - t.count)
                t.count = t.count + add
                left = left - add
            end
        end
    end
    for i = 1, game.slotCount do
        if left > 0 and p.slots[i].item == nil then
            local add = math.min(left, stack)
            p.slots[i] = { item = s.item, count = add, durability = s.durability }
            left = left - add
        end
    end
    local moved = want - left
    if moved <= 0 then
        return false
    end
    s.count = s.count - moved
    if s.count <= 0 then
        chest.slots[index] = {}
    end
    game.dirtyChests[ckey(r, c)] = true
    if game.onInventory then
        game.onInventory(name)
    end
    return true
end

function game.spillChest(r, c)
    local chest = game.chests[ckey(r, c)]
    if chest == nil then
        return
    end
    local x, y = (c - 0.5) * world.size, (r - 0.5) * world.size
    for i = 1, 18 do
        local s = chest.slots[i]
        local left = s.count or 0
        while s.item and left > 0 do
            local n = math.min(left, items.list[s.item].stack)
            game.spawnDrop(s.item, n, x + (math.random() - 0.5) * 12, y + (math.random() - 0.5) * 12)
            left = left - n
        end
    end
    game.chests[ckey(r, c)] = nil
end

local function updateChests()
    for name, w in pairs(game.cwatchers) do
        if not canUseChest(name, w.r, w.c) then
            game.cwatchers[name] = nil
        elseif game.dirtyChests[ckey(w.r, w.c)] and game.onChest then
            game.onChest(name, w.r, w.c)
        end
    end
    game.dirtyChests = {}
end

function game.exportChests()
    local list = {}
    for key, chest in pairs(game.chests) do
        local r, c = key:match("^(%d+),(%d+)$")
        local slots = {}
        for i = 1, 18 do
            local s = chest.slots[i]
            slots[i] = s.item and { item = s.item, count = s.count, durability = s.durability } or {}
        end
        list[#list + 1] = { r = tonumber(r), c = tonumber(c), slots = slots }
    end
    return list
end

function game.importChests(list)
    game.chests = {}
    for _, d in ipairs(list or {}) do
        if type(d.r) == "number" and type(d.c) == "number" and game.chestAtCell(d.r, d.c) and type(d.slots) == "table" then
            local chest = chestOf(d.r, d.c)
            for i = 1, 18 do
                local s = d.slots[i]
                local item = s and s.item and items.list[s.item]
                if item and type(s.count) == "number" and s.count >= 1 and s.count <= item.stack then
                    chest.slots[i] = { item = s.item, count = s.count, durability = s.durability or item.durability }
                end
            end
        end
    end
end

-- ================================================================ AÇLIK / SUSUZLUK / YATAK
local function needsOf(p)
    if p.food == nil then p.food = 100 end
    if p.water == nil then p.water = 100 end
end

function game.regenAllowed(name)
    local p = game.players[name]
    if p == nil then
        return true
    end
    needsOf(p)
    return p.food >= game.regenMinNeed and p.water >= game.regenMinNeed
end

function game.needsText(name)
    local p = game.players[name]
    needsOf(p)
    return string.format("%d:%d:%d", math.floor(p.food + 0.5), math.floor(p.water + 0.5), game.sleeping[name] and 1 or 0)
end

function game.setNeeds(food, water, sleeping)
    game.hud.food, game.hud.water, game.hud.sleeping = food, water, sleeping
end

function game.wake(name)
    if game.sleeping[name] then
        game.sleeping[name] = nil
        if game.onNeeds then
            game.onNeeds(name)
        end
    end
end

-- ================================================================ MEZAR
-- Ölen oyuncunun bütün eşyaları (slotlarıyla) ve zırhı bir mezara girer. Sahibi mezara sol tıklayınca
-- her eşya aynı slotuna geri döner (slot doluysa ilk boş slota; sığmayan yere düşer).
game.graves = {}            -- ["r,c"] = { owner, slots = { [1..24] = { item, count, durability } }, armor }
local graveBlock = blocks.byName["grave"]
graveBlock.grave = true
graveBlock.label = "RIP"

local function gkey(r, c)
    return r .. "," .. c
end

function game.graveAt(r, c)
    return game.graves[gkey(r, c)]
end

-- ölüm hücresine ya da yakınındaki ilk boş (elevation boş) hücreye
local function graveCell(p)
    local r0, c0 = math.floor((p.y + 16) / world.size) + 1, math.floor((p.x + 16) / world.size) + 1
    for radius = 0, 5 do
        for dr = -radius, radius do
            for dc = -radius, radius do
                if math.max(math.abs(dr), math.abs(dc)) == radius then
                    local r, c = r0 + dr, c0 + dc
                    if world.inBounds(r, c) and world.layers.elevation[r][c] == 0 then
                        return r, c
                    end
                end
            end
        end
    end
    return nil
end

function game.createGrave(name)
    local p = game.players[name]
    if p == nil then
        return false
    end
    local slots, any = {}, false
    for i = 1, game.slotCount do
        local s = p.slots[i]
        if s and s.item then
            slots[i] = { item = s.item, count = s.count, durability = s.durability }
            any = true
        end
    end
    if p.armor then
        any = true
    end
    if not any then
        return false                       -- taşıyacak bir şey yok: mezar yok
    end
    local armor = p.armor
    for i = 1, game.slotCount do
        p.slots[i] = {}
    end
    p.armor = nil
    local r, c = graveCell(p)
    if r == nil then
        -- yer yok: eşyalar yere düşer
        for _, s in pairs(slots) do
            game.spawnDrop(s.item, s.count, p.x + 16 + (math.random() - 0.5) * 20, p.y + 16 + (math.random() - 0.5) * 20)
        end
        if armor then
            game.spawnDrop(armor, 1, p.x + 16, p.y + 16)
        end
    else
        game.graves[gkey(r, c)] = { owner = name, slots = slots, armor = armor }
        world.set("elevation", r, c, graveBlock.id)
        if game.onChange then
            game.onChange("elevation", r, c, graveBlock.id)
        end
    end
    if game.onInventory then
        game.onInventory(name)
    end
    game.syncVitalsFor(name)
    return true
end

-- sol tık: mezarın sahibi eşyalarını geri alır. Mezar üstündeki tıklamayı her zaman tüketir (başkası bir şey yapamaz).
function game.claimGrave(name, m)
    local grave = game.graves[gkey(m.r, m.c)]
    if grave == nil then
        return false
    end
    if m.done then
        return true
    end
    local p = game.players[name]
    if p == nil or grave.owner ~= name or game.isDead(name) or not game.inReach(p, m.r, m.c) then
        return true
    end
    local x, y = (m.c - 0.5) * world.size, (m.r - 0.5) * world.size
    local leftovers = {}
    for i = 1, game.slotCount do
        local s = grave.slots[i]
        if s then
            if p.slots[i].item == nil then
                p.slots[i] = { item = s.item, count = s.count, durability = s.durability }
            else
                leftovers[#leftovers + 1] = s
            end
        end
    end
    for _, s in ipairs(leftovers) do
        -- eski slotu doluysa: aynı eşya yığınına, olmadı ilk boş slota; hiçbiri yoksa yere
        local stack = items.list[s.item].stack
        local left = s.count
        if stack > 1 then
            for i = 1, game.slotCount do
                local t = p.slots[i]
                if left > 0 and t.item == s.item and t.count < stack then
                    local add = math.min(left, stack - t.count)
                    t.count = t.count + add
                    left = left - add
                end
            end
        end
        for i = 1, game.slotCount do
            if left > 0 and p.slots[i].item == nil then
                local add = math.min(left, stack)
                p.slots[i] = { item = s.item, count = add, durability = s.durability }
                left = left - add
            end
        end
        while left > 0 do
            local add = math.min(left, stack)
            game.spawnDrop(s.item, add, x + (math.random() - 0.5) * 16, y + (math.random() - 0.5) * 16)
            left = left - add
        end
    end
    if grave.armor then
        if p.armor == nil then
            p.armor = grave.armor
        else
            game.giveOrDrop(name, grave.armor, 1)
        end
    end
    game.graves[gkey(m.r, m.c)] = nil
    world.set("elevation", m.r, m.c, 0)
    if game.onChange then
        game.onChange("elevation", m.r, m.c, 0)
    end
    m.done = true
    if game.onInventory then
        game.onInventory(name)
    end
    game.syncVitalsFor(name)
    return true
end

function game.exportGraves()
    local list = {}
    for key, g in pairs(game.graves) do
        local r, c = key:match("^(%d+),(%d+)$")
        local slots = {}
        for i, s in pairs(g.slots) do
            slots[#slots + 1] = { slot = i, item = s.item, count = s.count, durability = s.durability }
        end
        list[#list + 1] = { r = tonumber(r), c = tonumber(c), owner = g.owner, armor = g.armor, slots = slots }
    end
    return list
end

-- yüklerken: bozuk kayıtlar atılır; mezar bloğu olup kaydı olmayan (yetim) mezarlar silinir
function game.importGraves(list)
    game.graves = {}
    for _, d in ipairs(list or {}) do
        if type(d.r) == "number" and type(d.c) == "number" and type(d.owner) == "string" and world.inBounds(d.r, d.c)
            and world.layers.elevation[d.r][d.c] == graveBlock.id and type(d.slots) == "table" then
            local slots = {}
            for _, s in ipairs(d.slots) do
                local item = type(s.item) == "string" and items.list[s.item] or nil
                if item and type(s.slot) == "number" and s.slot >= 1 and s.slot <= game.slotCount
                    and type(s.count) == "number" and s.count >= 1 and s.count <= item.stack then
                    slots[s.slot] = { item = s.item, count = s.count, durability = s.durability or item.durability }
                end
            end
            local armor = (type(d.armor) == "string" and items.list[d.armor] and items.list[d.armor].bonus) and d.armor or nil
            game.graves[gkey(d.r, d.c)] = { owner = d.owner, slots = slots, armor = armor }
        end
    end
    for r = 1, world.rows do
        for c = 1, world.cols do
            if world.layers.elevation[r][c] == graveBlock.id and game.graves[gkey(r, c)] == nil then
                world.layers.elevation[r][c] = 0
            end
        end
    end
end

local baseDamage = game.damagePlayer
function game.damagePlayer(name, amount)
    if amount > 0 then
        game.wake(name)
    end
    local died = baseDamage(name, amount)
    if died then
        game.cancelCraft(name)   -- iş malzemeleri envantere dönsün, sonra mezara girsin
        game.createGrave(name)
    end
    return died
end

-- çalı (bush) kırılınca ara sıra rastgele bir tohum da düşer
game.bushSeeds = { "wheat_seed", "carrot_seed", "potato_seed", "herb_seed", "sugarcane_seed" }
game.bushSeedChance = 0.45
game.onBlockBroken = function(block, r, c)
    if block.name == "bush" and math.random() < game.bushSeedChance then
        game.spawnDrop(game.bushSeeds[math.random(1, #game.bushSeeds)], 1,
            (c - 0.5) * world.size + (math.random() - 0.5) * 12, (r - 0.5) * world.size + (math.random() - 0.5) * 12)
    end
end

local needsTimer = 0
local function updateNeeds(dt)
    for name, p in pairs(game.players) do
        if game.online[name] and not game.isDead(name) then
            needsOf(p)
            p.food = math.max(0, p.food - 100 / game.foodSeconds * dt)
            p.water = math.max(0, p.water - 100 / game.waterSeconds * dt)
            if p.food <= 0 or p.water <= 0 then
                p.starveAcc = (p.starveAcc or 0) + game.starveDamage * dt
                if p.starveAcc >= 1 then
                    p.starveAcc = p.starveAcc - 1
                    game.damagePlayer(name, 1)
                end
            end
            local k = game.keys[name]
            if game.sleeping[name] and k and (k.w + k.s + k.a + k.d) > 0 then
                game.wake(name)
            end
        end
    end
    needsTimer = needsTimer + dt
    if needsTimer >= 1 then
        needsTimer = 0
        if game.onNeeds then
            for name in pairs(game.players) do
                if game.online[name] then
                    game.onNeeds(name)
                end
            end
        end
    end
end

-- yatak: yeniden doğma noktası. Doğma yeri: yatak hâlâ duruyorsa orası, yoksa harita ortası.
function game.respawnPoint(name)
    local p = game.players[name]
    if p and p.bed then
        local id = world.inBounds(p.bed.r, p.bed.c) and world.layers.elevation[p.bed.r][p.bed.c] or 0
        if id ~= 0 and blocks.list[id].bed then
            return (p.bed.c - 1) * world.size, (p.bed.r - 1) * world.size
        end
        p.bed = nil
    end
    return game.findSpawn()
end

local function useBed(name, r, c)
    local p = game.players[name]
    p.bed = { r = r, c = c }
    if game.isNight() then
        for _, z in pairs(game.zombies) do
            if z.kind == nil and (z.x - p.x) ^ 2 + (z.y - p.y) ^ 2 < 300 * 300 then
                return true                      -- zombiler yakında: uyuyamazsın (ama yatak kaydedildi)
            end
        end
        game.sleeping[name] = true
        if game.onNeeds then
            game.onNeeds(name)
        end
    end
    return true
end

-- bütün canlı oyuncular uyuyorsa sabah olur
local function checkSleep()
    local list = alivePlayers()
    if #list == 0 then
        return
    end
    if not game.isNight() then
        for name in pairs(game.sleeping) do
            game.wake(name)
        end
        return
    end
    for _, name in ipairs(list) do
        if not game.sleeping[name] then
            return
        end
    end
    game.clock = 0
    game.nights = game.nights + 1
    growCrops()
    for _, z in pairs(game.zombies) do
        if z.kind == nil then
            game.zombies[z.id] = nil
        end
    end
    for _, name in ipairs(list) do
        local p = game.players[name]
        p.food = math.max(0, p.food - game.sleepFoodCost)
        p.water = math.max(0, p.water - game.sleepFoodCost)
        game.wake(name)
    end
    if game.onTime then
        game.onTime()
    end
end

-- ================================================================ YENİDEN DOĞMA (ağaç, damar)
game.regrowQueue = {}

function game.scheduleRegrow(r, c, id, seconds)
    game.regrowQueue[#game.regrowQueue + 1] = { r = r, c = c, id = id, left = seconds }
end

local function updateRegrow(dt)
    for i = #game.regrowQueue, 1, -1 do
        local g = game.regrowQueue[i]
        g.left = g.left - dt
        if g.left <= 0 then
            local free = world.layers.elevation[g.r][g.c] == 0 and not game.overlapsPlayer(g.r, g.c)
                and game.crops[ckey(g.r, g.c)] == nil
            if free then
                for _, z in pairs(game.zombies) do
                    if math.floor((z.y + 16) / world.size) + 1 == g.r and math.floor((z.x + 16) / world.size) + 1 == g.c then
                        free = false
                    end
                end
            end
            if free then
                world.set("elevation", g.r, g.c, g.id)
                if game.onChange then
                    game.onChange("elevation", g.r, g.c, g.id)
                end
                table.remove(game.regrowQueue, i)
            else
                g.left = 30                  -- yer dolu: biraz sonra tekrar dene
                if world.layers.elevation[g.r][g.c] ~= 0 then
                    table.remove(game.regrowQueue, i)   -- başka bir blok konmuş: vazgeç
                end
            end
        end
    end
end

function game.exportRegrow()
    local list = {}
    for _, g in ipairs(game.regrowQueue) do
        list[#list + 1] = { r = g.r, c = g.c, name = blocks.list[g.id].name, left = g.left }
    end
    return list
end

function game.importRegrow(list)
    game.regrowQueue = {}
    for _, d in ipairs(list or {}) do
        local block = type(d.name) == "string" and blocks.byName[d.name] or nil
        if block and block.regrow and type(d.r) == "number" and type(d.c) == "number" and world.inBounds(d.r, d.c)
            and type(d.left) == "number" then
            game.regrowQueue[#game.regrowQueue + 1] = { r = d.r, c = d.c, id = block.id, left = d.left }
        end
    end
end

-- ================================================================ SAĞ TIK: kapı, kürek, tohum, yemek, zırh, koyma
function game.maxHpOf(name)
    local p = game.players[name]
    local bonus = p and p.armor and items.list[p.armor] and items.list[p.armor].bonus or 0
    return game.maxHealth + bonus
end

local function eat(name, slot, item)
    local v = game.vitals[name]
    local p = game.players[name]
    if v == nil or v.dead then
        return false
    end
    needsOf(p)
    if item.type == "food" then
        -- yemek açlığı doldurur (+ canın yarısı kadar can); tokken yenmez
        if p.food >= 99.9 then
            return false
        end
        p.food = math.min(100, p.food + item.heal)
        game.healPlayer(name, item.heal * 0.5)
    else
        -- ilaç: sadece can; canı doluyken kullanılmaz
        if v.hp >= game.maxHpOf(name) - 0.001 then
            return false
        end
        game.healPlayer(name, item.heal)
    end
    slot.count = slot.count - 1
    if slot.count <= 0 then
        p.slots[p.selected] = {}
    end
    if game.onInventory then
        game.onInventory(name)
    end
    return true
end

local function equip(name, slot, item)
    local p = game.players[name]
    local old = p.armor
    p.armor = slot.item
    p.slots[p.selected] = {}
    if old then
        p.slots[p.selected] = { item = old, count = 1, durability = 0 }
    end
    local v = game.vitals[name]
    if v and v.hp > game.maxHpOf(name) then
        v.hp = game.maxHpOf(name)
    end
    game.syncVitalsFor(name)
    if game.onInventory then
        game.onInventory(name)
    end
    return true
end

local basePlace = game.place
function game.place(name, r, c)
    if game.crops[ckey(r, c)] then
        return false
    end
    return basePlace(name, r, c)
end

-- sağ tık: sırayla kapı aç/kapat, kürekle sür, tohum ek, ye/iç, zırh giy, yoksa elindeki bloğu koy
function game.interact(name, r, c)
    local p = game.players[name]
    if p == nil or not game.online[name] or game.isDead(name) or not world.inBounds(r, c) then
        return false
    end
    local slot = p.slots[p.selected]
    local item = slot.item and items.list[slot.item]

    -- göle sağ tık: su iç / kovayı doldur
    local lake = blocks.byName["lake"].id
    if world.layers.elevation[r][c] == lake and game.inReach(p, r, c) then
        needsOf(p)
        if item and item.name == "bucket" then
            game.giveOrDrop(name, "water", 1)
            return true
        end
        if item and item.type == "fishingrod" then
            if (game.fishCd[name] or 0) > 0 then
                return true
            end
            game.fishCd[name] = game.fishTime
            if math.random() * 100 < item.chance then
                game.giveOrDrop(name, "rawfish", 1)
            end
            wearTool(name, slot, p, 1)
            return true
        end
        if p.water >= 99.9 then
            return false
        end
        p.water = math.min(100, p.water + game.lakeDrink)
        game.onNeeds(name)
        return true
    end
    if item and item.name == "water" then
        needsOf(p)
        if p.water >= 99.9 then
            return false
        end
        p.water = math.min(100, p.water + game.waterItemDrink)
        slot.count = slot.count - 1
        if slot.count <= 0 then
            p.slots[p.selected] = {}
        end
        if game.onInventory then
            game.onInventory(name)
        end
        return true
    end
    if item and (item.type == "food" or item.type == "medical") then
        return eat(name, slot, item)
    end
    if item and item.bonus then
        return equip(name, slot, item)
    end
    if not game.inReach(p, r, c) then
        return false
    end
    if toggleDoor(name, r, c) then
        return true
    end
    local here = world.layers.elevation[r][c]
    if here ~= 0 and blocks.list[here].bed then
        return useBed(name, r, c)
    end
    if item and item.type == "seed" then
        return plant(name, r, c, slot)
    end
    if item and item.type == "shovel" and slot.durability and slot.durability > 0 and world.layers.elevation[r][c] == 0
        and game.crops[ckey(r, c)] == nil then
        local ground = world.layers.ground[r][c]
        local farm, grass = blocks.byName["farmland"].id, blocks.byName["grass"].id
        local newId = nil
        if ground == grass or ground == 0 then
            newId = farm
        elseif ground == farm then
            newId = grass
        end
        if newId then
            world.set("ground", r, c, newId)
            if game.onChange then
                game.onChange("ground", r, c, newId)
            end
            slot.durability = slot.durability - 1
            if slot.durability < 0.0001 then
                p.slots[p.selected] = {}
            end
            if game.onInventory then
                game.onInventory(name)
            end
            return true
        end
    end
    return game.place(name, r, c)
end

-- ================================================================ GÜNCELLEME
function game.survivalUpdate(dt)
    -- zaman
    game.clock = game.clock + dt
    if game.clock >= game.dayLength then
        game.clock = game.clock - game.dayLength
        game.nights = game.nights + 1
        growCrops()
    end
    timeTimer = timeTimer + dt
    if timeTimer >= 1 and game.onTime then
        timeTimer = 0
        game.onTime()
    end

    -- zombiler
    if game.isNight() then
        spawnTimer = spawnTimer + dt
        if spawnTimer >= 2 then
            spawnTimer = 0
            trySpawn()
        end
    end
    if not game.isNight() then
        animalTimer = animalTimer + dt
        if animalTimer >= 3 then
            animalTimer = 0
            trySpawnAnimal()
        end
    end
    for name, left in pairs(game.fishCd) do
        game.fishCd[name] = left > dt and left - dt or nil
    end
    updateZombies(dt)
    updateNeeds(dt)
    updateRegrow(dt)
    checkSleep()
    zombieTimer = zombieTimer + dt
    if zombieTimer >= 0.1 then
        zombieTimer = 0
        if game.onZombies then
            game.onZombies()
        end
    end
    updateChests()
end

-- Duvarın içinde kalan oyuncuyu en yakın boş yere çıkarır (çevrimdışıyken üstüne blok konmuş olabilir).
function game.unstick(name)
    local p = game.players[name]
    if p == nil or not world.isBlocked(p.x, p.y, 32, 32) then
        return false
    end
    local r0, c0 = math.floor((p.y + 16) / world.size) + 1, math.floor((p.x + 16) / world.size) + 1
    for radius = 1, 12 do
        for dr = -radius, radius do
            for dc = -radius, radius do
                if math.max(math.abs(dr), math.abs(dc)) == radius then
                    local r, c = r0 + dr, c0 + dc
                    if world.inBounds(r, c) then
                        local x, y = (c - 1) * world.size, (r - 1) * world.size
                        if not world.isBlocked(x, y, 32, 32) then
                            p.x, p.y = x, y
                            return true
                        end
                    end
                end
            end
        end
    end
    p.x, p.y = game.findSpawn()
    return true
end

-- client: her kare (host'ta game.update zaten çalışıyor)
-- Hosttan saniyede 20 kez konum gelir. Diğer oyuncular hedefe yumuşakça yaklaşır; kendi oyuncum ise
-- gecikme hissedilmesin diye aynı hız/çarpışma kuralıyla hemen yürütülür (tahmin), host'la fark büyürse düzeltilir.
game.snapDistance = 150      -- tahminle host arasında bu kadar fark olursa host'un konumuna ışınlan
function game.clientUpdate(dt)
    game.clock = game.clock + dt
    if game.clock >= game.dayLength then
        game.clock = game.clock - game.dayLength
    end
    local f = 1 - math.exp(-12 * dt)
    for _, z in pairs(game.zombies) do
        if z.tx then
            z.x = z.x + (z.tx - z.x) * f
            z.y = z.y + (z.ty - z.y) * f
        end
    end
    local fp = 1 - math.exp(-14 * dt)
    for name, p in pairs(game.players) do
        if p.tx then
            local ex, ey = p.tx - p.x, p.ty - p.y
            if name == game.me then
                local v = game.vitals[name]
                local k = game.myKeys
                local moving = k and (k.w + k.s + k.a + k.d) > 0 and not (v and v.dead) and not game.hud.sleeping
                if moving then
                    local dx = (k.d - k.a) * game.speed * dt
                    local dy = (k.s - k.w) * game.speed * dt
                    if not world.isBlocked(p.x + dx, p.y, 32, 32) then
                        p.x = p.x + dx
                    end
                    if not world.isBlocked(p.x, p.y + dy, 32, 32) then
                        p.y = p.y + dy
                    end
                    if ex * ex + ey * ey > game.snapDistance ^ 2 then
                        p.x, p.y = p.tx, p.ty
                    end
                else
                    p.x, p.y = p.x + ex * fp, p.y + ey * fp
                    if ex * ex + ey * ey > game.snapDistance ^ 2 then
                        p.x, p.y = p.tx, p.ty
                    end
                end
            else
                if ex * ex + ey * ey > 200 * 200 then
                    p.x, p.y = p.tx, p.ty
                else
                    p.x, p.y = p.x + ex * fp, p.y + ey * fp
                end
            end
        end
    end
end

-- ================================================================ ÇİZİM
game.shots = {}            -- görsel mermi izleri
function game.addShot(x1, y1, x2, y2)
    game.shots[#game.shots + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, life = 0.12 }
end

function game.drawLife(ox, oy, w, h)
    local g = love.graphics
    -- bitkiler
    local first = tonumber(blocks.byName["farmland"].id)
    for key, crop in pairs(game.crops) do
        local r, c = key:match("^(%d+),(%d+)$")
        r, c = tonumber(r), tonumber(c)
        local x, y = (c - 1) * world.size, (r - 1) * world.size
        if x + 32 >= ox and x <= ox + w and y + 32 >= oy and y <= oy + h then
            local rule = registry.cropOf[crop.seed]
            local col = items.list[rule.plant].color
            local s = crop.stage
            g.setColor(0.2, 0.55, 0.2)
            g.rectangle("fill", x + 16 - 2 - s * 2, y + 28 - s * 6 - 4, 4 + s * 4, s * 6 + 2)
            if s >= 3 then
                g.setColor(col[1], col[2], col[3])
                g.rectangle("fill", x + 9, y + 6, 14, 8)
            end
        end
    end
    -- zombiler
    for _, z in pairs(game.zombies) do
        local animal = z.kind and game.animalKinds[z.kind]
        local maxHp = animal and animal.hp or game.zombieHp
        if animal then
            local sz = animal.size
            local off = (32 - sz) / 2
            g.setColor(animal.color[1], animal.color[2], animal.color[3])
            g.rectangle("fill", z.x + off, z.y + off, sz, sz)
            g.setColor(0.1, 0.1, 0.1)
            g.rectangle("fill", z.x + off + 3, z.y + off + 4, 3, 3)
            g.rectangle("fill", z.x + off + sz - 6, z.y + off + 4, 3, 3)
        else
            g.setColor(0.25, 0.55, 0.25)
            g.rectangle("fill", z.x + 2, z.y + 2, 28, 28)
            g.setColor(0.8, 0.1, 0.1)
            g.rectangle("fill", z.x + 7, z.y + 9, 5, 5)
            g.rectangle("fill", z.x + 20, z.y + 9, 5, 5)
        end
        if z.hp and z.hp < maxHp then
            g.setColor(0, 0, 0, 0.7)
            g.rectangle("fill", z.x, z.y - 7, 32, 5)
            g.setColor(0.9, 0.2, 0.2)
            g.rectangle("fill", z.x + 1, z.y - 6, 30 * math.max(0, z.hp) / maxHp, 3)
        end
    end
    -- mermi izleri
    for i = #game.shots, 1, -1 do
        local s = game.shots[i]
        g.setColor(1, 0.95, 0.5, math.min(1, s.life * 8))
        g.line(s.x1, s.y1, s.x2, s.y2)
    end
    g.setColor(1, 1, 1)
end

function game.updateShots(dt)
    for i = #game.shots, 1, -1 do
        game.shots[i].life = game.shots[i].life - dt
        if game.shots[i].life <= 0 then
            table.remove(game.shots, i)
        end
    end
end

-- Gece aydınlatması: sahnenin üstüne, köşeleri yumuşak renkli (alfalı) bir ağ (Mesh) çizilir.
-- Her köşenin karanlığı = gece karanlığı x (1 - o noktadaki ışık). Işık lamba/ateş/oyuncu çevresinde
-- smoothstep ile yumuşakça söner; ışığın ortası tamamen şeffaf kalır (gündüz nasıl görünüyorsa öyle).
-- Canvas/shader/imageData gerekmez, sadece love.graphics.newMesh.
game.nightColor = { 0.02, 0.03, 0.12 }     -- karanlığın rengi
game.nightAlpha = 0.85                     -- tam gecede ışıksız yerin karartma gücü (1 = simsiyah)
game.playerLight = 120                     -- oyuncunun kendi ışığı (piksel yarıçap); 0 = kapalı
game.lightStep = 20                        -- ağ hücresi (piksel): küçük = daha pürüzsüz, daha yavaş

local mesh, meshCols, meshRows, meshStep, meshBroken = nil, 0, 0, 0, false

local function smooth(d)                   -- d: 0 (merkez) .. 1 (kenar)  ->  1 .. 0
    if d >= 1 then
        return 0
    end
    return 1 - d * d * (3 - 2 * d)
end

function game.drawNight(ox, oy, w, h)
    local dark = game.darkness()
    if dark <= 0 then
        return
    end
    local g = love.graphics
    local nc = game.nightColor
    local maxA = game.nightAlpha * dark

    -- ışık kaynakları
    local lights = {}
    local r1 = math.max(1, math.floor(oy / world.size) - 9)
    local r2 = math.min(world.rows, math.floor((oy + h) / world.size) + 10)
    local c1 = math.max(1, math.floor(ox / world.size) - 9)
    local c2 = math.min(world.cols, math.floor((ox + w) / world.size) + 10)
    local t = love.timer.getTime()
    for r = r1, r2 do
        for c = c1, c2 do
            local id = world.layers.elevation[r][c]
            local block = id ~= 0 and blocks.list[id] or nil
            if block and block.light then
                local flick = 1
                if block.campfire then
                    flick = 0.95 + 0.05 * math.sin(t * 9 + r * 7 + c) + 0.025 * math.sin(t * 23 + c)
                end
                lights[#lights + 1] = { (c - 0.5) * world.size, (r - 0.5) * world.size, block.light * flick, 1 }
            end
        end
    end
    if game.playerLight > 0 then
        for name, p in pairs(game.players) do
            if game.online[name] and not game.isDead(name) then
                lights[#lights + 1] = { p.x + 16, p.y + 16, game.playerLight, 0.9 }
            end
        end
    end

    local step = game.lightStep
    local cols, rows = math.ceil(w / step) + 1, math.ceil(h / step) + 1
    local ok = not meshBroken
    if ok then
        ok = pcall(function()
            if mesh == nil or meshCols ~= cols or meshRows ~= rows or meshStep ~= step then
                local verts, index = {}, {}
                for i = 1, cols * rows do
                    verts[i] = { 0, 0, 0, 0, 1, 1, 1, 1 }
                end
                for j = 0, rows - 2 do
                    for i = 0, cols - 2 do
                        local a = j * cols + i + 1
                        index[#index + 1], index[#index + 2], index[#index + 3] = a, a + 1, a + cols
                        index[#index + 1], index[#index + 2], index[#index + 3] = a + 1, a + cols + 1, a + cols
                    end
                end
                mesh = love.graphics.newMesh(verts, "triangles", "stream")
                mesh:setVertexMap(index)
                meshCols, meshRows, meshStep = cols, rows, step
            end
            local verts, n = {}, 0
            for j = 0, rows - 1 do
                local y = oy + j * step
                for i = 0, cols - 1 do
                    local x = ox + i * step
                    local level = 0
                    for k = 1, #lights do
                        local l = lights[k]
                        local dx, dy = x - l[1], y - l[2]
                        local rad = l[3]
                        if dx < rad and dx > -rad and dy < rad and dy > -rad then
                            level = level + smooth(math.sqrt(dx * dx + dy * dy) / rad) * l[4]
                        end
                    end
                    if level > 1 then
                        level = 1
                    end
                    n = n + 1
                    verts[n] = { x, y, 0, 0, nc[1], nc[2], nc[3], maxA * (1 - level) }
                end
            end
            mesh:setVertices(verts)
        end)
    end
    if not ok then
        meshBroken = true
        g.setColor(nc[1], nc[2], nc[3], 0.7 * dark)      -- ağ yoksa: düz karartma
        g.rectangle("fill", ox, oy, w, h)
        g.setColor(1, 1, 1)
        return
    end
    g.setColor(1, 1, 1, 1)
    g.draw(mesh, 0, 0)
end


end
