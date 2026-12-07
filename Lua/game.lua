local game = {}

local utils = require "utils"
local key = utils.key
local world = require "world"
local items = require "items"
local blocks = require "blocks"
local registry = require "registry"

game.speed = 200
-- MOD AYARLARI (mod menüsü > Settings). true = normal oyun, false = o özellik kapalı. Host belirler, clientlara yayılır.
game.settingList = { "zombies", "animals", "night", "hunger", "death" }
game.settings = { zombies = true, animals = true, night = true, hunger = true, death = true }
game.onSettings = nil        -- function(): değişince main.lua ağa bağlar

function game.setSetting(key, value)
    if game.settings[key] == nil then
        return false
    end
    game.settings[key] = value and true or false
    if game.onSettings then
        game.onSettings()
    end
    return true
end

function game.settingsText()
    local bits = {}
    for i, key in ipairs(game.settingList) do
        bits[i] = game.settings[key] and "1" or "0"
    end
    return table.concat(bits)
end

function game.readSettingsText(text)
    for i, key in ipairs(game.settingList) do
        local c = text:sub(i, i)
        if c == "1" or c == "0" then
            game.settings[key] = c == "1"
        end
    end
end

game.modMenu = true          -- F1 mod menüsü (eşya verme). Oyunu yayınlarken false yap; false ise host client isteklerini de reddeder

-- ZIPLAMA (Space): havadayken duvar / istasyon / sandık gibi katı bloklardan geçilir (ağaçlardan geçilmez).
game.jumpSpeed = 300         -- ilk yukarı hız (piksel/sn); yükseklik = hız² / (2 * yerçekimi)
game.jumpGravity = 1100      -- yerçekimi; ~41 piksel yükselir, ~0.55 sn havada kalır
game.jumpClear = 8           -- bu yüksekliğin üstündeyken engellerin üstünden geçilir (piksel)
game.players = {}
game.keys = {}
game.keysAt = {}          -- [oyuncu] = tuş mesajının geldiği an (netClock). Çok eskiyse hareket durur (paket kaybı güvenliği)
game.netClock = 0
game.keyTimeout = 0.6
game.online = {}
game.me = nil

game.slotCount = 24    -- 1-8 hotbar, 9-24 envanter
game.hotbarSize = 8

-- CAN SİSTEMİ (host belirler, clientlar sonucu görür)
game.maxHealth = 100
game.respawnDelay = 3      -- ölünce kaç saniye sonra doğar
game.regenDelay = 5        -- son hasardan kaç saniye sonra can yenilenmeye başlar
game.regenRate = 2         -- saniyede yenilenen can
game.debug = true          -- true: K tuşu kendine 25 hasar verir (savaş gelince false yap)
game.debugDamage = 25

-- SAVAŞ: elinde saldırı aleti (kılıç) varken sol tık basılıysa menzildeki en yakın oyuncuya vurulur
game.pvp = true            -- false: oyuncular birbirine vuramaz
game.cooldowns = {}        -- cooldowns[isim] = kalan bekleme (sn)

-- vitals[isim] = { hp, dead, timer, sinceHit, sent }  (hp host'ta ondalıklı olabilir)
game.vitals = {}

-- bir oyuncunun canı / ölüm durumu değişince (tam sayı olarak) çağrılır: function(name)
game.onVitals = nil

-- ekranda gösterilen kendi envanterim (host: kendi kaydımdan, client: hostun mesajından)
local function emptySlots()
    local slots = {}
    for i = 1, game.slotCount do
        slots[i] = {}
    end
    return slots
end
game.hud = { selected = 1, slots = emptySlots() }

-- ekranda gösterilecek tam sayı dayanıklılık (180.0000000001 -> 180)
local function shown(durability)
    return math.ceil(durability - 0.001)
end

-- kim hangi hücreyi kırıyor: mining[nickname] = { r = ..., c = ..., done = false }
-- done = true: o hücredeki blok kırıldı, fare bırakılana/başka hücreye geçilene kadar vurma
game.mining = {}

-- bir blok değişince çağrılır: function(layer, r, c, id). main.lua bağlar.
game.onChange = nil

-- bir bloğun hasarı 1 puan arttığında çağrılır: function(layer, r, c, tamSayiHasar)
game.onDamage = nil

-- bir oyuncunun envanteri değişince çağrılır: function(name)
game.onInventory = nil

-- yerdeki eşyalar: drops[id] = { id, x, y, item, count }  (x, y = merkez, piksel)
game.drops = {}
local nextDropId = 1
local PICKUP_RADIUS = 24

-- bir oyuncunun craft işi başladı / bitti / iptal oldu: function(name). main.lua ağa bağlar.
game.onJob = nil

-- bir yerdeki eşya oluştu ya da değişti / toplandı: main.lua ağa bağlar
game.onDropChange = nil   -- function(drop)
game.onDropRemove = nil   -- function(id)

-- ---- can ----

function game.isDead(name)
    local v = game.vitals[name]
    return v ~= nil and v.dead == true
end

-- ekranda gösterilecek tam sayı can (0.3 can = 1 görünsün, ölü değil)
local function shownHp(v)
    if v.dead then
        return 0
    end
    return math.ceil(v.hp - 0.001)
end

-- değişiklik varsa kaydet + haber ver (host)
local function syncVitals(name)
    local v = game.vitals[name]
    local text = shownHp(v) .. ":" .. (v.dead and 1 or 0) .. ":" .. game.maxHpOf(name)
    if v.sent == text then
        return
    end
    v.sent = text
    local p = game.players[name]
    if p then
        p.health = shownHp(v)     -- save'e yazılır
    end
    if game.onVitals then
        game.onVitals(name)
    end
end

game.syncVitalsFor = syncVitals

-- doğma noktası (üstü doluysa en yakın boş yer)
function game.findSpawn()
    local x, y = world.spawnPixel()
    if not world.isBlocked(x, y, 32, 32) then
        return x, y
    end
    for radius = 1, 10 do
        for dr = -radius, radius do
            for dc = -radius, radius do
                if math.max(math.abs(dr), math.abs(dc)) == radius then
                    local nx, ny = x + dc * world.size, y + dr * world.size
                    if not world.isBlocked(nx, ny, 32, 32) then
                        return nx, ny
                    end
                end
            end
        end
    end
    return x, y
end

local function respawn(name)
    local v = game.vitals[name]
    local p = game.players[name]
    v.dead = false
    v.hp = game.maxHpOf(name)
    v.sinceHit = 0
    if p then
        p.x, p.y = game.respawnPoint(name)
        p.food, p.water = 60, 60
    end
    syncVitals(name)
end

-- host: oyuncuya hasar ver. Öldüyse true döner.
function game.damagePlayer(name, amount)
    local v = game.vitals[name]
    if v == nil or v.dead or amount <= 0 then
        return false
    end
    v.hp = v.hp - amount
    v.sinceHit = 0
    local died = false
    if v.hp <= 0 then
        v.hp = 0
        v.dead = true
        v.timer = game.respawnDelay
        game.mining[name] = nil
        died = true
    end
    syncVitals(name)
    return died
end

function game.healPlayer(name, amount)
    local v = game.vitals[name]
    if v == nil or v.dead or amount <= 0 then
        return
    end
    v.hp = math.min(game.maxHpOf(name), v.hp + amount)
    syncVitals(name)
end

-- host: her karede çağrılır (ölü sayacı + yavaş can yenilenmesi)
function game.updateVitals(dt)
    for name, v in pairs(game.vitals) do
        if v.dead then
            v.timer = v.timer - dt
            if v.timer <= 0 then
                respawn(name)
            end
        elseif game.online[name] then
            v.sinceHit = v.sinceHit + dt
            if v.sinceHit >= game.regenDelay and v.hp < game.maxHpOf(name) and game.regenAllowed(name) then
                v.hp = math.min(game.maxHpOf(name), v.hp + game.regenRate * dt)
                syncVitals(name)
            end
        end
    end
end

-- client: hosttan gelen can bilgisi
function game.setVitals(name, hp, dead, max)
    game.vitals[name] = { hp = hp, dead = dead, max = max or game.maxHealth }
end

-- ağ metni: "hp:dead"
function game.vitalsText(name)
    local v = game.vitals[name]
    if v == nil then
        return nil
    end
    return shownHp(v) .. ":" .. (v.dead and 1 or 0) .. ":" .. game.maxHpOf(name)
end

-- p'ye en yakın boş (engelsiz) hücrenin sol üst köşesi (piksel); yoksa nil
local function freeSpotNear(p)
    local r0, c0 = math.floor((p.y + 16) / world.size) + 1, math.floor((p.x + 16) / world.size) + 1
    local bx, by, bd = nil, nil, math.huge
    for radius = 0, 6 do
        for dr = -radius, radius do
            for dc = -radius, radius do
                if math.max(math.abs(dr), math.abs(dc)) == radius then
                    local r, c = r0 + dr, c0 + dc
                    if world.inBounds(r, c) then
                        local x, y = (c - 1) * world.size, (r - 1) * world.size
                        if not world.isBlocked(x, y, 32, 32) then
                            local d = (x - p.x) ^ 2 + (y - p.y) ^ 2
                            if d < bd then
                                bx, by, bd = x, y, d
                            end
                        end
                    end
                end
            end
        end
        if bx and radius >= 1 then
            break
        end
    end
    return bx, by
end

function game.update(dt)
    game.keys[game.me] = { w = key("w"), s = key("s"), a = key("a"), d = key("d"), j = key("space") }
    game.updateVitals(dt)
    game.updateCrafting(dt)
    game.updateFurnaces(dt)
    game.survivalUpdate(dt)
    game.updateShots(dt)
    game.netClock = game.netClock + dt
    for name, p in pairs(game.players) do
        local k = game.keys[name]
        local at = game.keysAt[name]
        if at and game.netClock - at > game.keyTimeout then
            k = nil                  -- tuş mesajları kesildi: son tuş basılı kalmasın
        end
        local grounded = game.isDead(name) or game.sleeping[name]
        if grounded then
            p.z, p.vz, p.slide = 0, 0, nil
        end
        -- girdiğin yön (çaprazda 1/√2)
        local ix, iy = 0, 0
        if k then
            ix, iy = k.d - k.a, k.s - k.w
            if ix ~= 0 and iy ~= 0 then
                ix, iy = ix * 0.7071, iy * 0.7071
            end
        end
        -- zıplama: Space'e basılınca (basılı tutmakla tekrar zıplamaz), havadayken yerçekimi
        local jumpKey = k ~= nil and k.j == 1 and not grounded and p.slide == nil
        if jumpKey and not p.jHeld and (p.z or 0) <= 0 then
            p.z, p.vz = 0.01, game.jumpSpeed
            p.jdx, p.jdy = ix, iy            -- havada bu yönde devam eder (ortada durup engelin üstüne düşmesin)
        end
        p.jHeld = jumpKey
        if (p.z or 0) > 0 then
            p.vz = (p.vz or 0) - game.jumpGravity * dt
            p.z = p.z + p.vz * dt
            if p.z <= 0 then
                p.z, p.vz = 0, 0
                if world.isBlocked(p.x, p.y, 32, 32) then
                    local tx, ty = freeSpotNear(p)       -- engelin üstüne indi: en yakın boş yere yumuşakça kayar
                    if tx then
                        p.slide = { x = tx, y = ty }
                    end
                end
            end
        end
        local air = (p.z or 0) > game.jumpClear
        if p.slide then
            -- kayarak çıkış: girdi yok sayılır, engel yok sayılır
            local sx, sy = p.slide.x - p.x, p.slide.y - p.y
            local dist = math.sqrt(sx * sx + sy * sy)
            local step = 260 * dt
            if dist <= step then
                p.x, p.y, p.slide = p.slide.x, p.slide.y, nil
            else
                p.x, p.y = p.x + sx / dist * step, p.y + sy / dist * step
            end
        elseif k and not game.isDead(name) and not game.sleeping[name] then
            local mx, my = ix, iy
            if (p.z or 0) > 0 and ((p.jdx or 0) ~= 0 or (p.jdy or 0) ~= 0) then
                mx, my = p.jdx, p.jdy         -- havada yön kilitli
            end
            local dx, dy = mx * game.speed * dt, my * game.speed * dt

            -- adımı en çok 16 px'lik parçalara böl: kare atlamasında (büyük dt) ince duvarın içinden geçmeyi engeller
            local steps = math.max(1, math.ceil(math.max(math.abs(dx), math.abs(dy)) / 16))
            local sx, sy = dx / steps, dy / steps
            for _ = 1, steps do
                if not world.isBlocked(p.x + sx, p.y, 32, 32, air) then
                    p.x = p.x + sx
                end
                if not world.isBlocked(p.x, p.y + sy, 32, 32, air) then
                    p.y = p.y + sy
                end
            end
        end
    end

    for name, left in pairs(game.cooldowns) do
        game.cooldowns[name] = left > dt and left - dt or nil
    end
    for name, m in pairs(game.mining) do
        if not game.attack(name) and not game.shoot(name, m.r, m.c) and not game.harvest(name, m) and not game.claimGrave(name, m) and not m.done then
            game.mine(name, m.r, m.c, dt)
        end
    end

    game.pickupDrops()
    game.refreshHud()
end

-- name oyuncusu (r, c) hücresini kırmaya başlasın / bıraksın (r = nil -> bırak)
function game.setMining(name, r, c)
    if r == nil then
        game.mining[name] = nil
        return
    end
    local m = game.mining[name]
    if m and m.r == r and m.c == c then
        return   -- zaten bu hücre (kırılıp bitmiş de olabilir), olduğu gibi bırak
    end
    game.mining[name] = { r = r, c = c, done = false }
end

-- menzil: oyuncunun bulunduğu hücre ortada, her yöne 2 hücre (5x5)
local function inReach(p, r, c)
    local pr = math.floor((p.y + 16) / world.size) + 1
    local pc = math.floor((p.x + 16) / world.size) + 1
    return math.abs(r - pr) <= 2 and math.abs(c - pc) <= 2
end
game.inReach = inReach

-- Bir kare boyunca (dt saniye) name oyuncusunun (r, c) hücresine vurması.
-- Hasar = alet gücü * dt. Verilen hasar kadar alet yıpranır.
function game.mine(name, r, c, dt)
    local p = game.players[name]
    if p == nil or not game.online[name] or game.isDead(name) then
        return
    end
    if not inReach(p, r, c) then
        return
    end

    local layer, id = world.target(r, c)
    if layer == nil then
        return
    end
    local block = blocks.list[id]

    -- elimdeki alet (boş slot, blok/kaynak ya da kırık alet = el)
    local slot = p.slots[p.selected]
    local itemName = nil
    if slot.item and items.digs(slot.item) and (slot.durability or 0) > 0 then
        itemName = slot.item
    end

    -- kademeli blok (maden damarı): alet türü/kademesi yetmezse hasar yok
    if not items.canBreak(itemName, block) then
        return
    end
    local amount = items.damagePerSecond(itemName, block) * dt
    -- bloğun kalan canından ve aletin kalan dayanıklılığından fazla hasar verme
    local left = block.health - world.getDamage(layer, r, c)
    if amount > left then
        amount = left
    end
    if itemName and amount > slot.durability then
        amount = slot.durability
    end

    local before = world.getDamage(layer, r, c)
    local broke = world.hit(layer, r, c, amount)
    if broke then
        game.mining[name].done = true
        if game.onChange then
            game.onChange(layer, r, c, 0)
        end
        if block.station and registry.processors[block.station] and layer == "elevation" then
            game.spillFurnace(r, c)
        end
        if block.chest and layer == "elevation" then
            game.spillChest(r, c)
        end
        if block.regrow and layer == "elevation" then
            game.scheduleRegrow(r, c, id, block.regrow)
        end
        if block.drop then
            local jitter = 12
            local count = 1
            if block.dropMin then
                count = math.random(block.dropMin, block.dropMax)
            end
            game.spawnDrop(block.drop, count,
                (c - 0.5) * world.size + (math.random() - 0.5) * jitter,
                (r - 0.5) * world.size + (math.random() - 0.5) * jitter)
        end
        if game.onBlockBroken then
            game.onBlockBroken(block, r, c)
        end
    elseif game.onDamage then
        local after = world.getDamage(layer, r, c)
        if math.floor(after) ~= math.floor(before) then
            game.onDamage(layer, r, c, math.floor(after))
        end
    end

    -- yıpranma = verilen hasar
    if itemName then
        local oldDurability = slot.durability
        slot.durability = slot.durability - amount
        local itemBroke = slot.durability < 0.0001
        if itemBroke then
            p.slots[p.selected] = {}
            print(name .. ": " .. itemName .. " broke")
        end
        if game.onInventory and (itemBroke or shown(oldDurability) ~= shown(slot.durability)) then
            game.onInventory(name)
        end
    end
end

-- Seçili slottaki eşyayı (r, c) hücresine koy: sağ tık. Başarılıysa true.
function game.place(name, r, c)
    local p = game.players[name]
    if p == nil or not game.online[name] or game.isDead(name) or not world.inBounds(r, c) then
        return false
    end
    if not inReach(p, r, c) then
        return false
    end

    local slot = p.slots[p.selected]
    local item = slot.item and items.list[slot.item]
    if item == nil or item.places == nil then
        return false
    end
    local block = blocks.byName[item.places]

    if world.get(block.layer, r, c) ~= 0 or world.fxBusy(r, c) then
        return false
    end
    if block.solid and (game.overlapsPlayer(r, c) or game.dropInCell(r, c)) then
        return false
    end

    world.set(block.layer, r, c, block.id)
    slot.count = slot.count - 1
    if slot.count <= 0 then
        p.slots[p.selected] = {}
    end
    if game.onChange then
        game.onChange(block.layer, r, c, block.id)
    end
    if game.onInventory then
        game.onInventory(name)
    end
    return true
end

-- ---------------------------------------------------------------- yerdeki eşyalar

local function makeStack(itemName, count)
    return { item = itemName, count = count, durability = items.list[itemName].durability }
end

-- host: yere eşya bırak
function game.spawnDrop(item, count, x, y)
    -- tam sayıya yuvarla: host ve client'larda konum birebir aynı olsun
    local drop = { id = nextDropId, x = math.floor(x + 0.5), y = math.floor(y + 0.5), item = item, count = count }
    nextDropId = nextDropId + 1
    game.drops[drop.id] = drop
    if game.onDropChange then
        game.onDropChange(drop)
    end
    return drop
end

-- client: hostun bildirdiği eşyayı ekle/güncelle ve sil
function game.setDrop(id, x, y, item, count)
    game.drops[id] = { id = id, x = x, y = y, item = item, count = count }
end

function game.removeDrop(id)
    game.drops[id] = nil
end

-- (r, c) hücresinde yerde eşya var mı?
function game.dropInCell(r, c)
    for _, d in pairs(game.drops) do
        if math.floor(d.y / world.size) + 1 == r and math.floor(d.x / world.size) + 1 == c then
            return true
        end
    end
    return false
end

-- name oyuncusunun envanterine eşya ekle. Önce aynı eşyanın yığınları dolar,
-- sonra boş slotlar (hotbar'dan başlayarak). Sığmayan miktarı döndürür.
function game.addToInventory(name, itemName, count)
    local p = game.players[name]
    local stack = items.list[itemName].stack
    local left = count

    for i = 1, game.slotCount do
        local s = p.slots[i]
        if left > 0 and s.item == itemName and s.count < stack then
            local add = math.min(left, stack - s.count)
            s.count = s.count + add
            left = left - add
        end
    end
    for i = 1, game.slotCount do
        if left > 0 and p.slots[i].item == nil then
            local add = math.min(left, stack)
            p.slots[i] = makeStack(itemName, add)
            left = left - add
        end
    end

    if left < count and game.onInventory then
        game.onInventory(name)
    end
    return left
end

-- host: oyuncuların üstüne geldiği eşyaları topla
function game.pickupDrops()
    for id, drop in pairs(game.drops) do
        for name, p in pairs(game.players) do
            if game.online[name] and not game.isDead(name) then
                local dx = (p.x + 16) - drop.x
                local dy = (p.y + 16) - drop.y
                if dx * dx + dy * dy <= PICKUP_RADIUS * PICKUP_RADIUS then
                    local left = game.addToInventory(name, drop.item, drop.count)
                    if left == 0 then
                        game.drops[id] = nil
                        if game.onDropRemove then
                            game.onDropRemove(id)
                        end
                        break
                    elseif left < drop.count then
                        drop.count = left
                        if game.onDropChange then
                            game.onDropChange(drop)
                        end
                    end
                end
            end
        end
    end
end

-- save için: yerdeki eşyaların listesi
function game.exportDrops()
    local list = {}
    for _, d in pairs(game.drops) do
        list[#list + 1] = { x = math.floor(d.x), y = math.floor(d.y), item = d.item, count = d.count }
    end
    return list
end

-- save'den yükle (geçersiz kayıtlar atlanır)
function game.importDrops(list)
    game.drops = {}
    if list == nil then
        return
    end
    for _, d in ipairs(list) do
        local item = items.list[d.item]
        if item and type(d.count) == "number" and d.count >= 1 and d.count <= item.stack
            and type(d.x) == "number" and type(d.y) == "number"
            and d.x >= 0 and d.y >= 0 and d.x <= world.cols * world.size and d.y <= world.rows * world.size then
            game.spawnDrop(d.item, d.count, d.x, d.y)
        end
    end
end

-- yerdeki eşyaları çiz: renkli kare, yukarı aşağı sallanır (sadece görsel)
function game.drawDrops()
    local t = love.timer.getTime()
    for id, d in pairs(game.drops) do
        local item = items.list[d.item]
        if item then
            local bob = math.sin(t * 3 + id) * 3
            love.graphics.setColor(0, 0, 0, 0.25)
            love.graphics.rectangle("fill", d.x - 6, d.y + 7, 12, 4)
            love.graphics.setColor(item.color)
            love.graphics.rectangle("fill", d.x - 7, d.y - 9 + bob, 14, 14)
            love.graphics.setColor(0, 0, 0, 0.5)
            love.graphics.rectangle("line", d.x - 7, d.y - 9 + bob, 14, 14)
        end
    end
    love.graphics.setColor(1, 1, 1)
end

-- ---------------------------------------------------------------- CRAFT
-- Tarifler content.lua'da (recipe satırları). Oyuncu aynı anda tek iş yapar.
-- Malzemeler craft BAŞLARKEN harcanır; iş bitince eşya envantere gelir. İptal / uzaklaşma /
-- ölüm / çıkış olursa malzemeler geri verilir. Çıkacak eşya sığmıyorsa craft hiç başlamaz.
-- İş oyuncunun kaydında (p.job) durur: host kapanıp açılsa da kaybolmaz.

game.craftReach = 112      -- istasyona en fazla bu kadar yakın olmalı (piksel, merkezler arası, ~3.5 hücre)

-- p oyuncusunun menzilindeki en yakın craft istasyonu: blokİsmi, r, c  (yoksa nil).
-- stationName verilirse sadece o istasyona bakar. Client da kullanır (dünya her yerde aynı).
function game.nearestStation(p, stationName)
    if p == nil then
        return nil
    end
    local cx, cy = p.x + 16, p.y + 16
    local pr = math.floor(cy / world.size) + 1
    local pc = math.floor(cx / world.size) + 1
    local span = math.ceil(game.craftReach / world.size) + 1
    local best, bestR, bestC = nil, nil, nil
    local bestD = game.craftReach * game.craftReach
    for r = pr - span, pr + span do
        for c = pc - span, pc + span do
            if world.inBounds(r, c) then
                local id = world.layers.elevation[r][c]
                local block = id ~= 0 and blocks.list[id] or nil
                if block and block.station and (stationName == nil or block.station == stationName) then
                    local dx = (c - 0.5) * world.size - cx
                    local dy = (r - 0.5) * world.size - cy
                    local d = dx * dx + dy * dy
                    if d <= bestD then
                        best, bestR, bestC, bestD = block.station, r, c, d
                    end
                end
            end
        end
    end
    return best, bestR, bestC
end

-- slots içinde (gerçek ya da ekrandaki envanter) bu eşyadan kaç tane var
function game.countItem(slots, item)
    local n = 0
    for i = 1, game.slotCount do
        local s = slots[i]
        if s and s.item == item then
            n = n + s.count
        end
    end
    return n
end

-- Bu tarif şimdi yapılabilir mi? Hem malzeme var mı hem çıkan eşya sığıyor mu (malzemeler
-- harcanınca boşalan yerler hesaba katılır). Yapılamazsa false, "malzeme" ya da "yer yok".
function game.canCraft(slots, r)
    for _, input in ipairs(r.inputs) do
        if game.countItem(slots, input.item) < input.count then
            return false, "malzeme"
        end
    end
    local sim = {}
    for i = 1, game.slotCount do
        local s = slots[i]
        sim[i] = { item = s and s.item, count = s and s.count or 0 }
    end
    for _, input in ipairs(r.inputs) do
        local need = input.count
        for i = game.slotCount, 1, -1 do
            if need > 0 and sim[i].item == input.item then
                local take = math.min(need, sim[i].count)
                sim[i].count = sim[i].count - take
                need = need - take
                if sim[i].count <= 0 then
                    sim[i].item = nil
                end
            end
        end
    end
    local stack = items.list[r.output].stack
    local room = 0
    for i = 1, game.slotCount do
        if sim[i].item == nil then
            room = room + stack
        elseif sim[i].item == r.output then
            room = room + math.max(0, stack - sim[i].count)
        end
    end
    if room < r.yield then
        return false, "yer yok"
    end
    return true
end

-- malzemeyi envanterden al (önce envanter slotları, en son hotbar)
local function removeItems(slots, item, count)
    local need = count
    for i = game.slotCount, 1, -1 do
        local s = slots[i]
        if need > 0 and s.item == item then
            local take = math.min(need, s.count)
            s.count = s.count - take
            need = need - take
            if s.count <= 0 then
                slots[i] = {}
            end
        end
    end
end

-- envantere ver; sığmayan kısım oyuncunun ayağının dibine düşer (hiçbir şey kaybolmaz)
local function giveOrDrop(name, itemName, count)
    local p = game.players[name]
    local left = game.addToInventory(name, itemName, count)
    local stack = items.list[itemName].stack
    while left > 0 do
        local n = math.min(left, stack)
        game.spawnDrop(itemName, n, p.x + 16, p.y + 16)
        left = left - n
    end
end
game.giveOrDrop = giveOrDrop

-- mod menüsü: sadece envantere SIĞAN kadarını verir (500 kazma istenince 500 yere düşen eşya + ağ trafiği olmasın)
function game.modGive(name, itemName, count)
    if items.list[itemName] == nil or game.players[name] == nil or game.isDead(name)
        or type(count) ~= "number" or count < 1 then
        return false
    end
    game.addToInventory(name, itemName, math.min(math.floor(count), 1000))
    return true
end

local function jobChanged(name)
    if game.onInventory then
        game.onInventory(name)
    end
    if game.onJob then
        game.onJob(name)
    end
end

local function finishCraft(name)
    local p = game.players[name]
    local r = registry.recipes[p.job.output]
    p.job = nil
    giveOrDrop(name, r.output, r.yield)
    jobChanged(name)
end

-- host: name oyuncusu output'u stationName'de ("hand" ya da istasyon ismi) yapmaya başlasın. Başladıysa true.
function game.startCraft(name, output, stationName)
    local p = game.players[name]
    local r = registry.recipes[output]
    if p == nil or r == nil or p.job ~= nil or not game.online[name] or game.isDead(name) then
        return false
    end
    local allowed = false
    for _, st in ipairs(r.stations) do
        allowed = allowed or st == stationName
    end
    if not allowed or registry.processors[stationName] then      -- furnace / stove / barrel kendi slotlarında işler (aşağıda)
        return false
    end
    if stationName ~= "hand" and game.nearestStation(p, stationName) == nil then
        return false
    end
    if not game.canCraft(p.slots, r) then
        return false
    end
    for _, input in ipairs(r.inputs) do
        removeItems(p.slots, input.item, input.count)
    end
    p.job = { output = output, station = stationName, left = r.time, total = r.time }
    if r.time <= 0 then
        finishCraft(name)
    else
        jobChanged(name)
    end
    return true
end

-- host: işi iptal et, malzemeleri geri ver
function game.cancelCraft(name)
    local p = game.players[name]
    if p == nil or p.job == nil then
        return false
    end
    local r = registry.recipes[p.job.output]
    p.job = nil
    if r then
        for _, input in ipairs(r.inputs) do
            giveOrDrop(name, input.item, input.count)
        end
    end
    jobChanged(name)
    return true
end

-- host: her karede çağrılır
function game.updateCrafting(dt)
    for name, p in pairs(game.players) do
        local job = p.job
        if job then
            local ok = registry.recipes[job.output] ~= nil and game.online[name] and not game.isDead(name)
            if ok and job.station ~= "hand" and game.nearestStation(p, job.station) == nil then
                ok = false     -- istasyondan uzaklaştı ya da istasyon kırıldı
            end
            if not ok then
                game.cancelCraft(name)
            else
                job.left = job.left - dt
                if job.left <= 0 then
                    finishCraft(name)
                end
            end
        end
    end
end

-- ağ metni: "çıkanEşya:süre" ya da iş yoksa "none"
function game.jobText(name)
    local p = game.players[name]
    if p == nil or p.job == nil then
        return "none"
    end
    return p.job.output .. ":" .. p.job.total
end

-- client: hostun bildirdiği işi ekrana yaz (nil = iş yok)
function game.setJob(output, total)
    if output == nil then
        game.hud.job = nil
    else
        game.hud.job = { output = output, total = total, started = love.timer.getTime() }
    end
end

-- ekranda gösterilecek: çıkanEşya, ilerleme (0-1). İş yoksa nil.
function game.jobProgress()
    local j = game.hud.job
    if j == nil then
        return nil
    end
    local fraction = 1
    if j.total > 0 then
        if j.started then
            fraction = (love.timer.getTime() - j.started) / j.total
        else
            fraction = 1 - j.left / j.total
        end
    end
    return j.output, math.max(0, math.min(1, fraction))
end

-- ---------------------------------------------------------------- FURNACE
-- Furnace, Cooking Stove ve Fermentation Barrel blok envanteridir: giriş (input), yakıt (fuel; barrel'da yok) ve çıkış (output) slotları vardır.
-- Oyuncu uzaklaşsa da host'ta pişmeye devam eder; kim açarsa içini görür ve her slottan alabilir.
-- Ne piştiği registry.smelting'den gelir (content.lua'daki "furnace" tarifleri).
-- Slotlar 64'lük yığın tutar. Blok kırılırsa içindekiler yere düşer. Save'e yazılır.

game.furnaces = {}        -- ["r,c"] = { input = {item=, count=}, fuel = {...}, output = {...}, progress = sn }
game.watchers = {}        -- [oyuncu] = { r =, c = }   furnace menüsü açık olanlar (durumu onlara gönderilir)
game.dirtyFurnaces = {}   -- ["r,c"] = true: bu karede değişti, izleyicilere hemen gönder
game.onFurnace = nil      -- function(name, r, c): izleyiciye furnace durumunu gönder (main.lua ağa bağlar)
local watchTimer = 0

local function fkey(r, c)
    return r .. "," .. c
end

local function newFurnace()
    return { input = { count = 0 }, fuel = { count = 0 }, output = { count = 0 }, progress = 0 }
end

local PARTS = { "input", "fuel", "output" }

-- (r, c) hücresindeki istasyonun blok ismi (yoksa nil). Client da kullanır.
function game.stationAtCell(r, c)
    if not world.inBounds(r, c) then
        return nil
    end
    local id = world.layers.elevation[r][c]
    local block = id ~= 0 and blocks.list[id] or nil
    return block and block.station or nil
end

-- p, (r, c) hücresine craft menzilinde mi?
function game.nearCell(p, r, c)
    if p == nil then
        return false
    end
    local dx = (c - 0.5) * world.size - (p.x + 16)
    local dy = (r - 0.5) * world.size - (p.y + 16)
    return dx * dx + dy * dy <= game.craftReach * game.craftReach
end

-- ekranda gösterilecek durum: { r, c, input = {item, count}, fuel, output, progress (0-1) }
function game.furnaceSnapshot(r, c)
    local f = game.furnaces[fkey(r, c)] or newFurnace()
    local st = game.stationAtCell(r, c)
    local rule = f.input.item and st and registry.processing[st] and registry.processing[st][f.input.item]
    local fraction = 0
    if rule and rule.time > 0 then
        fraction = math.min(1, f.progress / rule.time)
    end
    return {
        r = r, c = c, progress = fraction,
        input = { item = f.input.item, count = f.input.count or 0 },
        fuel = { item = f.fuel.item, count = f.fuel.count or 0 },
        output = { item = f.output.item, count = f.output.count or 0 },
    }
end

-- oyuncu bu furnace'a erişebilir mi? (çevrimiçi, yaşıyor, furnace gerçekten orada, menzilde)
local function canUseFurnace(name, r, c)
    local p = game.players[name]
    return p ~= nil and game.online[name] and not game.isDead(name)
        and registry.processors[game.stationAtCell(r, c) or ""] ~= nil and game.nearCell(p, r, c)
end

-- host: slotIndex'teki eşyayı furnace'a koy. Kömür yakıt slotuna, eritilebilen eşya giriş slotuna gider.
-- amount == 1: sadece 1 tane, yoksa mümkün olduğu kadar (yığının tamamı). Dolu/uyumsuzsa false.
function game.furnacePut(name, r, c, slotIndex, amount)
    if not canUseFurnace(name, r, c) or type(slotIndex) ~= "number" or slotIndex < 1 or slotIndex > game.slotCount then
        return false
    end
    local p = game.players[name]
    local s = p.slots[slotIndex]
    if s == nil or s.item == nil then
        return false
    end
    local st = game.stationAtCell(r, c)
    local proc = registry.processors[st]
    local part
    if proc.fuel and s.item == proc.fuel then
        part = "fuel"
    elseif registry.processing[st] and registry.processing[st][s.item] then
        part = "input"
    else
        return false
    end
    local f = game.furnaces[fkey(r, c)] or newFurnace()
    local target = f[part]
    if target.item ~= nil and target.item ~= s.item then
        return false          -- önce içindekini alman gerek
    end
    local room = items.list[s.item].stack - (target.count or 0)
    local n = math.min(s.count, room)
    if amount == 1 then
        n = math.min(n, 1)
    end
    if n <= 0 then
        return false
    end
    if (target.count or 0) == 0 and part == "input" then
        f.progress = 0
    end
    target.item = s.item
    target.count = (target.count or 0) + n
    s.count = s.count - n
    if s.count <= 0 then
        p.slots[slotIndex] = {}
    end
    game.furnaces[fkey(r, c)] = f
    game.dirtyFurnaces[fkey(r, c)] = true
    if game.onInventory then
        game.onInventory(name)
    end
    return true
end

-- host: furnace'ın bir slotundaki her şeyi envantere al (sığmayan kalır). part: "input" | "fuel" | "output"
function game.furnaceTake(name, r, c, part)
    if not canUseFurnace(name, r, c) then
        return false
    end
    local f = game.furnaces[fkey(r, c)]
    local valid = part == "input" or part == "fuel" or part == "output"
    if f == nil or not valid then
        return false
    end
    local slot = f[part]
    if slot.item == nil or (slot.count or 0) <= 0 then
        return false
    end
    local left = game.addToInventory(name, slot.item, slot.count)
    if left >= slot.count then
        return false          -- hiç yer yok
    end
    slot.count = left
    if left == 0 then
        slot.item = nil
        if part == "input" then
            f.progress = 0
        end
    end
    game.dirtyFurnaces[fkey(r, c)] = true
    return true
end

-- host: furnace menüsünü açan oyuncuyu izleyici yap (durum ona gönderilir)
function game.watchFurnace(name, r, c)
    if not canUseFurnace(name, r, c) then
        return false
    end
    game.watchers[name] = { r = r, c = c }
    game.dirtyFurnaces[fkey(r, c)] = true
    return true
end

function game.unwatchFurnace(name)
    game.watchers[name] = nil
end

-- host: blok kırılınca furnace'ın içindekiler yere düşer
function game.spillFurnace(r, c)
    local f = game.furnaces[fkey(r, c)]
    if f == nil then
        return
    end
    local x, y = (c - 0.5) * world.size, (r - 0.5) * world.size
    for _, part in ipairs(PARTS) do
        local slot = f[part]
        local left = slot.count or 0
        while slot.item and left > 0 do
            local n = math.min(left, items.list[slot.item].stack)
            game.spawnDrop(slot.item, n, x + (math.random() - 0.5) * 12, y + (math.random() - 0.5) * 12)
            left = left - n
        end
    end
    game.furnaces[fkey(r, c)] = nil
end

-- host: her karede çağrılır. Pişirir, izleyicilere durumu gönderir.
function game.updateFurnaces(dt)
    for key, f in pairs(game.furnaces) do
        local r, c = key:match("^(%d+),(%d+)$")
        local st = game.stationAtCell(tonumber(r), tonumber(c))
        local proc = st and registry.processors[st]
        local rule = proc and f.input.item and registry.processing[st][f.input.item]
        if rule and (f.input.count or 0) >= rule.inCount then
            local fuelOk = proc.fuel == nil or (f.fuel.item == proc.fuel and (f.fuel.count or 0) >= rule.fuel)
            local outOk = f.output.item == nil
                or (f.output.item == rule.output and (f.output.count or 0) + rule.yield <= items.list[rule.output].stack)
            if fuelOk and outOk then
                f.progress = f.progress + dt
                if f.progress >= rule.time then
                    f.progress = f.progress - rule.time
                    f.input.count = f.input.count - rule.inCount
                    if f.input.count <= 0 then
                        f.input.item, f.input.count, f.progress = nil, 0, 0
                    end
                    if proc.fuel then
                        f.fuel.count = f.fuel.count - rule.fuel
                        if f.fuel.count <= 0 then
                            f.fuel.item, f.fuel.count = nil, 0
                        end
                    end
                    f.output.item = rule.output
                    f.output.count = (f.output.count or 0) + rule.yield
                    game.dirtyFurnaces[key] = true
                end
            end
        else
            f.progress = 0
        end
    end

    watchTimer = watchTimer + dt
    local tick = watchTimer >= 0.25
    if tick then
        watchTimer = 0
    end
    for name, w in pairs(game.watchers) do
        if not canUseFurnace(name, w.r, w.c) then
            game.watchers[name] = nil
        elseif tick or game.dirtyFurnaces[fkey(w.r, w.c)] then
            if game.onFurnace then
                game.onFurnace(name, w.r, w.c)
            end
        end
    end
    game.dirtyFurnaces = {}

    for key, f in pairs(game.furnaces) do
        if f.input.item == nil and f.fuel.item == nil and f.output.item == nil then
            game.furnaces[key] = nil
        end
    end
end

-- client: hostun yolladığı furnace durumunu ekrana yaz
function game.setFurnace(snapshot)
    game.hud.furnace = snapshot
end

-- save için / save'den
function game.exportFurnaces()
    local list = {}
    for key, f in pairs(game.furnaces) do
        local r, c = key:match("^(%d+),(%d+)$")
        list[#list + 1] = {
            r = tonumber(r), c = tonumber(c), progress = f.progress,
            input = { item = f.input.item, count = f.input.count },
            fuel = { item = f.fuel.item, count = f.fuel.count },
            output = { item = f.output.item, count = f.output.count },
        }
    end
    return list
end

function game.importFurnaces(list)
    game.furnaces = {}
    if list == nil then
        return
    end
    for _, d in ipairs(list) do
        local st = type(d.r) == "number" and type(d.c) == "number" and game.stationAtCell(d.r, d.c) or nil
        local proc = st and registry.processors[st]
        if proc then
            local f = newFurnace()
            for _, part in ipairs(PARTS) do
                local slot = d[part]
                local item = slot and items.list[slot.item]
                if item and type(slot.count) == "number" and slot.count >= 1 and slot.count <= item.stack then
                    f[part].item, f[part].count = slot.item, slot.count
                end
            end
            -- yalnızca doğru türde eşya kalsın
            if f.input.item and not (registry.processing[st] and registry.processing[st][f.input.item]) then
                f.input.item, f.input.count = nil, 0
            end
            if f.fuel.item and f.fuel.item ~= proc.fuel then
                f.fuel.item, f.fuel.count = nil, 0
            end
            if type(d.progress) == "number" and d.progress >= 0 and f.input.item then
                f.progress = d.progress
            end
            game.furnaces[fkey(d.r, d.c)] = f
        end
    end
end

-- OYUNCU ANİMASYONU: Assets/Sprites/Char.png = 6 sütun x 6 satır, her kare 32x32.
-- Satırlar: 1 down idle, 2 right idle, 3 up idle, 4 down walk, 5 right walk, 6 up walk. Sol = right'ın aynası.
-- Resimdeki 1 piksel oyunda 2 piksel kaplar (game.playerScale). Dosya yoksa eski beyaz kutu çizilir.
game.playerScale = 2
game.playerOffsetY = -6          -- çizimi hücreye göre yukarı/aşağı kaydır (piksel); ayaklar kutunun altına otursun diye
local charSheet
local function getCharSheet()
    if charSheet == nil then
        charSheet = false
        pcall(function()
            for _, path in ipairs({ "Assets/Sprites/Char.png", "Assets/Sprites/char.png" }) do
                if love.graphics and love.graphics.newImage and love.graphics.newQuad and love.filesystem.getInfo(path) then
                    local image = love.graphics.newImage(path)
                    image:setFilter("nearest", "nearest")
                    local iw, ih = image:getDimensions()
                    local quads = {}
                    for row = 1, 6 do
                        quads[row] = {}
                        for col = 1, 6 do
                            quads[row][col] = love.graphics.newQuad((col - 1) * 32, (row - 1) * 32, 32, 32, iw, ih)
                        end
                    end
                    charSheet = { image = image, quads = quads }
                    break
                end
            end
        end)
    end
    return charSheet or nil
end

local playerAnim = {}            -- [isim] = { x, y, dir = 1 down / 2 right / 3 up, flip, moveT, t }
local lastDrawTime
local frameDt = 0

function game.draw(pass)
    local air = pass == "air"
    -- İki geçiş: havadaki oyuncular (zıplarken) üst resimlerden (duvar / masa tepesi) SONRA çizilir, yani onların üstünde görünür;
    -- yerdekiler normal sırada. Zaman farkı yalnız ilk (yer) geçişinde hesaplanır.
    if not air then
        local now = love.timer and love.timer.getTime and love.timer.getTime() or 0
        frameDt = lastDrawTime and (now - lastDrawTime) or 0
        lastDrawTime = now
        if frameDt < 0 or frameDt > 0.25 then frameDt = 0 end
    end
    local dt = frameDt
    local sheet = getCharSheet()
    local sc = game.playerScale

    for name, p in pairs(game.players) do
        if game.online[name] and not game.isDead(name) and (((p.z or 0) > game.jumpClear) == air) then
            love.graphics.setColor(1, 1, 1)
            if sheet then
                local an = playerAnim[name]
                if an == nil then
                    an = { x = p.x, y = p.y, dir = 1, flip = false, moveT = 0, t = 0 }
                    playerAnim[name] = an
                end
                local mx, my = p.x - an.x, p.y - an.y
                an.x, an.y = p.x, p.y
                if math.abs(mx) + math.abs(my) > 0.05 then
                    an.moveT = 0.15
                    if math.abs(mx) >= math.abs(my) then
                        an.dir, an.flip = 2, mx < 0
                    else
                        an.dir, an.flip = (my > 0) and 1 or 3, false
                    end
                end
                an.moveT = math.max(0, an.moveT - dt)
                local moving = an.moveT > 0
                an.t = an.t + dt
                local frame = math.floor(an.t * (moving and 10 or 5)) % 6 + 1
                local row = an.dir + (moving and 3 or 0)
                local z = p.z or 0
                -- inince kısa süre yassılır (squash)
                if (an.lastZ or 0) > 0 and z <= 0 then
                    an.squash = 0.12
                end
                an.lastZ = z
                an.squash = math.max(0, (an.squash or 0) - dt)
                local q = an.squash / 0.12
                local sx, sy = sc * (1 + 0.1 * q), sc * (1 - 0.14 * q)
                -- yer gölgesi: yükseldikçe küçülür ve silikleşir
                if love.graphics.ellipse then
                    local k = math.max(0, 1 - z / 70)
                    love.graphics.setColor(0, 0, 0, 0.28 * k)
                    love.graphics.ellipse("fill", p.x + 16, p.y + 27, 11 * k + 3, 4 * k + 1.5)
                    love.graphics.setColor(1, 1, 1)
                end
                local bottom = p.y + 16 + 16 * sc + game.playerOffsetY - z     -- karenin alt çizgisi (ayaklar)
                love.graphics.draw(sheet.image, sheet.quads[row][frame],
                    p.x + 16 + (an.flip and 16 * sx or -16 * sx), bottom - 32 * sy, 0, an.flip and -sx or sx, sy)
            else
                love.graphics.rectangle("fill", p.x, p.y, 32, 32)
            end
            -- hasar almışsa kafasının üstünde küçük can çubuğu
            local v = game.vitals[name]
            local maxHp = v and (v.max or game.maxHpOf(name)) or game.maxHealth
            if v and v.hp < maxHp then
                local top = sheet and (p.y - 14 - (p.z or 0)) or (p.y - 8)
                local fraction = math.max(0, math.min(1, v.hp / maxHp))
                love.graphics.setColor(0, 0, 0, 0.7)
                love.graphics.rectangle("fill", p.x - 1, top - 1, 34, 6)
                love.graphics.setColor(1 - fraction, fraction, 0.1)
                love.graphics.rectangle("fill", p.x, top, 32 * fraction, 4)
            end
        end
    end
    for name in pairs(air and {} or playerAnim) do
        if not game.players[name] or not game.online[name] then
            playerAnim[name] = nil
        end
    end
    love.graphics.setColor(1, 1, 1)
end

-- (r, c) hücresinin içinde online bir oyuncu var mı?
function game.overlapsPlayer(r, c)
    local x0 = (c - 1) * world.size
    local y0 = (r - 1) * world.size
    for name, p in pairs(game.players) do
        if game.online[name] and not game.isDead(name) then
            if p.x < x0 + world.size and p.x + 32 > x0
                and p.y < y0 + world.size and p.y + 32 > y0 then
                return true
            end
        end
    end
    return false
end

-- oyuncu yoksa oluştur, eksik alanları (envanter, seçili slot) tamamla.
-- Eski kayıtlar (4 aletli) 24 slota dönüştürülür. Yeni oyuncuysa true döner.
function game.ensurePlayer(name)
    local isNew = game.players[name] == nil
    if isNew then
        local x, y = world.spawnPixel()     -- haritanın ortası
        game.players[name] = { x = x, y = y }
    end
    local p = game.players[name]

    if p.slots == nil then
        p.slots = emptySlots()
        local nextSlot = 1
        local reserved = {}
        for _, entry in ipairs(items.startKit) do
            if entry.slot then reserved[entry.slot] = true end
        end
        for _, entry in ipairs(items.startKit) do
            if entry.slot then
                p.slots[entry.slot] = makeStack(entry.item, entry.count)   -- sabit slot (kit(eşya, adet, slot))
            else
                while reserved[nextSlot] do nextSlot = nextSlot + 1 end    -- sabit slotların üstüne yazma
                p.slots[nextSlot] = makeStack(entry.item, entry.count)
                nextSlot = nextSlot + 1
            end
        end
    else
        local oldSave = #p.slots <= 5
        for i = 1, game.slotCount do
            local s = p.slots[i]
            if s == nil then
                p.slots[i] = {}
            elseif s.item and s.count == nil then
                s.count = 1
            end
        end
        if oldSave and p.slots[5].item == nil then
            p.slots[5] = makeStack("stone_wall", 16)
        end
    end

    if p.selected == nil or p.selected < 1 or p.selected > game.hotbarSize then
        p.selected = 1
    end
    if not isNew then
        p.z, p.vz, p.slide, p.jHeld, p.jdx, p.jdy = nil, nil, nil, nil, nil, nil   -- zıplama durumu save'de kalmasın
        game.unstick(name)       -- çevrimdışıyken üstüne blok konduysa duvarda kalma
    end

    -- can: bu oturumda zaten varsa dokunma, yoksa kayıttan (ya da dolu) başlat
    if game.vitals[name] == nil then
        local hp = p.health
        if hp == nil or hp <= 0 or hp > game.maxHpOf(name) then
            hp = game.maxHpOf(name)
        end
        game.vitals[name] = { hp = hp, dead = false, timer = 0, sinceHit = 0 }
        syncVitals(name)
    end
    return isNew
end

-- Envanterde bir slotu başka slota taşı (iki tıkla taşıma).
-- Hedef boşsa taşınır, aynı eşyaysa birleşir (yığın sınırına kadar, artan kaynakta kalır),
-- farklıysa yer değiştirir. Bir şey değiştiyse true döner.
function game.moveSlot(name, from, to)
    local p = game.players[name]
    if p == nil or from == to then
        return false
    end
    if from ~= math.floor(from) or to ~= math.floor(to) then
        return false
    end
    if from < 1 or from > game.slotCount or to < 1 or to > game.slotCount then
        return false
    end

    local a, b = p.slots[from], p.slots[to]
    if a.item == nil then
        return false
    end

    if b.item == nil then
        p.slots[to] = a
        p.slots[from] = {}
    elseif a.item == b.item and items.list[a.item].stack > 1 and b.count < items.list[b.item].stack then
        local add = math.min(a.count, items.list[b.item].stack - b.count)
        b.count = b.count + add
        a.count = a.count - add
        if a.count <= 0 then
            p.slots[from] = {}
        end
    else
        p.slots[from], p.slots[to] = b, a
    end

    if game.onInventory then
        game.onInventory(name)
    end
    return true
end

-- hotbar: 1-8
function game.select(name, n)
    local p = game.players[name]
    if p == nil or n ~= math.floor(n) or n < 1 or n > game.hotbarSize then
        return false
    end
    p.selected = n
    return true
end

-- hosttan o oyuncuya gidecek metin: "seçili|slot1|slot2|...|slot24"
-- slot: boşsa "", doluysa "eşya:sayı:dayanıklılık"
function game.inventoryText(name)
    local p = game.players[name]
    local parts = { tostring(p.selected) }
    for i = 1, game.slotCount do
        local s = p.slots[i]
        if s.item then
            parts[#parts + 1] = string.format("%s:%d:%d", s.item, s.count, shown(s.durability or 0))
        else
            parts[#parts + 1] = ""
        end
    end
    return table.concat(parts, "|")
end

-- client: hostun gönderdiği metni ekran envanterine çevir
function game.readInventoryText(text)
    local parts = utils.split(text, "|")
    local slots = {}
    for i = 1, game.slotCount do
        local item, count, durability = string.match(parts[i + 1] or "", "^([%w_]+):(%d+):(%d+)$")
        if item then
            slots[i] = { item = item, count = tonumber(count), durability = tonumber(durability) }
        else
            slots[i] = {}
        end
    end
    game.hud.selected = tonumber(parts[1]) or 1
    game.hud.slots = slots
end

-- host: ekran envanterini kendi kaydıma bağla
function game.refreshHud()
    local me = game.players[game.me]
    if me then
        game.hud.selected = me.selected
        game.hud.slots = me.slots
        game.hud.job = me.job
        local w = game.watchers[game.me]
        game.hud.furnace = w and game.furnaceSnapshot(w.r, w.c) or nil
        local cw = game.cwatchers[game.me]
        game.hud.chest = cw and game.chestSnapshot(cw.r, cw.c) or nil
        game.hud.armor = me.armor
        game.hud.food, game.hud.water = me.food or 100, me.water or 100
        game.hud.sleeping = game.sleeping[game.me]
    end
end

require("survival")(game)

return game
