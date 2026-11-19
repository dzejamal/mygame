local game = {}

local utils = require "utils"
local key = utils.key
local world = require "world"
local items = require "items"
local blocks = require "blocks"
local registry = require "registry"

game.speed = 200
game.players = {}
game.keys = {}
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
    local text = shownHp(v) .. ":" .. (v.dead and 1 or 0)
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
    v.hp = game.maxHealth
    v.sinceHit = 0
    if p then
        p.x, p.y = game.findSpawn()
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
    v.hp = math.min(game.maxHealth, v.hp + amount)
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
            if v.sinceHit >= game.regenDelay and v.hp < game.maxHealth then
                v.hp = math.min(game.maxHealth, v.hp + game.regenRate * dt)
                syncVitals(name)
            end
        end
    end
end

-- client: hosttan gelen can bilgisi
function game.setVitals(name, hp, dead)
    game.vitals[name] = { hp = hp, dead = dead }
end

-- ağ metni: "hp:dead"
function game.vitalsText(name)
    local v = game.vitals[name]
    if v == nil then
        return nil
    end
    return shownHp(v) .. ":" .. (v.dead and 1 or 0)
end

-- name oyuncusunun menzilindeki (merkezler arası piksel) en yakın canlı, online başka oyuncu
local function findTarget(name, range)
    local p = game.players[name]
    local best, bestDist = nil, range * range
    for other, q in pairs(game.players) do
        if other ~= name and game.online[other] and not game.isDead(other) then
            local dx, dy = q.x - p.x, q.y - p.y
            local d = dx * dx + dy * dy
            if d <= bestDist then
                best, bestDist = other, d
            end
        end
    end
    return best
end

-- Sol tık basılıyken çağrılır. Menzilde hedef varsa true döner (o zaman blok kırılmaz).
-- Bekleme süresi bitmişse vurur: hasar verir, alet 'wear' kadar yıpranır.
function game.attack(name)
    local p = game.players[name]
    if p == nil or not game.pvp or not game.online[name] or game.isDead(name) then
        return false
    end
    local slot = p.slots[p.selected]
    local item = slot.item and items.list[slot.item]
    if item == nil or item.attack == nil or (slot.durability or 0) <= 0 then
        return false
    end
    local target = findTarget(name, item.attack.range)
    if target == nil then
        return false
    end
    if (game.cooldowns[name] or 0) > 0 then
        return true
    end

    game.cooldowns[name] = item.attack.cooldown
    game.damagePlayer(target, item.attack.damage)

    local oldDurability = slot.durability
    slot.durability = slot.durability - item.attack.wear
    local itemBroke = slot.durability < 0.0001
    if itemBroke then
        p.slots[p.selected] = {}
        print(name .. ": " .. slot.item .. " broke")
    end
    if game.onInventory then
        game.onInventory(name)
    end
    return true
end

function game.update(dt)
    game.keys[game.me] = { w = key("w"), s = key("s"), a = key("a"), d = key("d")}
    game.updateVitals(dt)
    game.updateCrafting(dt)
    for name, p in pairs(game.players) do
        local k = game.keys[name]
        if k and not game.isDead(name) then
            local dx = (k.d - k.a) * game.speed * dt
            local dy = (k.s - k.w) * game.speed * dt

            if not world.isBlocked(p.x + dx, p.y, 32, 32) then
                p.x = p.x + dx
            end
            if not world.isBlocked(p.x, p.y + dy, 32, 32) then
                p.y = p.y + dy
            end
        end
    end

    for name, left in pairs(game.cooldowns) do
        game.cooldowns[name] = left > dt and left - dt or nil
    end
    for name, m in pairs(game.mining) do
        if not game.attack(name) and not m.done then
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
        if block.drop then
            local jitter = 12
            game.spawnDrop(block.drop, 1,
                (c - 0.5) * world.size + (math.random() - 0.5) * jitter,
                (r - 0.5) * world.size + (math.random() - 0.5) * jitter)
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

    if world.get(block.layer, r, c) ~= 0 then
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
    if not allowed then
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

function game.draw()
    for name, p in pairs(game.players) do
        if game.online[name] and not game.isDead(name) then
            love.graphics.setColor(1, 1, 1)
            love.graphics.rectangle("fill", p.x, p.y, 32, 32)
            -- hasar almışsa kafasının üstünde küçük can çubuğu
            local v = game.vitals[name]
            if v and v.hp < game.maxHealth then
                local fraction = math.max(0, math.min(1, v.hp / game.maxHealth))
                love.graphics.setColor(0, 0, 0, 0.7)
                love.graphics.rectangle("fill", p.x - 1, p.y - 9, 34, 6)
                love.graphics.setColor(1 - fraction, fraction, 0.1)
                love.graphics.rectangle("fill", p.x, p.y - 8, 32 * fraction, 4)
            end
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
        for i, entry in ipairs(items.startKit) do
            p.slots[i] = makeStack(entry.item, entry.count)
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

    -- can: bu oturumda zaten varsa dokunma, yoksa kayıttan (ya da dolu) başlat
    if game.vitals[name] == nil then
        local hp = p.health
        if hp == nil or hp <= 0 or hp > game.maxHealth then
            hp = game.maxHealth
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
    end
end

return game
