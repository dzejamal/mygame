local blocks = require "blocks"
local registry = require "registry"

local world = {}

world.size = 32      -- bir hücrenin pikseli
world.cols = 100
world.rows = 100

-- her katman: layers[katman][r][c] = blok id (0 = boş)
world.layers = {}

local function emptyLayer(fill)
    local layer = {}
    for r = 1, world.rows do
        layer[r] = {}
        for c = 1, world.cols do
            layer[r][c] = fill
        end
    end
    return layer
end

-- alınan hasar: damage[katman][idx] = hasar (sadece hasar almış hücreler)
-- idx = (r - 1) * cols + c
world.damage = {}

local autotile = require "autotile"

local function index(r, c)
    return (r - 1) * world.cols + c
end

-- yeni dünya: base her yer dirt, ground ve elevation boş (çimeni oyuncu koyar).
-- world.startGround = "grass" yazılırsa (test için) ground baştan o blokla dolar.
function world.load()
    for _, name in ipairs(blocks.layers) do
        world.layers[name] = emptyLayer(0)
    end
    world.damage = { ground = {}, floor = {}, elevation = {} }
    for r = 1, world.rows do
        for c = 1, world.cols do
            world.layers.base[r][c] = blocks.byName["dirt"].id
            if world.startGround then
                world.layers.ground[r][c] = blocks.byName[world.startGround].id
            end
        end
    end
    world.placeStartLand()
end

-- yeni dünya için (sadece save yoksa): world.startLand = "grass" yazılırsa haritanın ortasında
-- world.startLandSize.cols x rows (varsayılan 30 x 20) büyüklüğünde o zeminden bir kara parçası kalır (geri kalanı startGround).
function world.placeStartLand()
    if not world.startLand then
        return
    end
    local size = world.startLandSize or { cols = 30, rows = 20 }
    local id = blocks.byName[world.startLand].id
    local r0 = math.floor((world.rows - size.rows) / 2) + 1
    local c0 = math.floor((world.cols - size.cols) / 2) + 1
    for r = r0, r0 + size.rows - 1 do
        for c = c0, c0 + size.cols - 1 do
            if world.inBounds(r, c) then
                world.layers.ground[r][c] = id
            end
        end
    end
end

-- haritanın ortası: yeni oyuncular burada doğar
function world.spawnCell()
    return math.floor(world.rows / 2) + 1, math.floor(world.cols / 2) + 1
end

-- spawn hücresinin sol üst köşesi (piksel); 32x32 oyuncu tam o hücreye oturur
function world.spawnPixel()
    local r, c = world.spawnCell()
    return (c - 1) * world.size, (r - 1) * world.size
end

-- yeni bir dünya üret: elevation'a dağınık ağaçlar ve taş kümeleri koy.
-- Spawn'ın çevresi boş kalır. Sadece host çağırır, sonra save/import üstüne yazar.
function world.generate()
    local tree = blocks.byName["tree"].id
    local stone = blocks.byName["stone_wall"].id
    local sr, sc = world.spawnCell()

    local function nearSpawn(r, c)
        return math.abs(r - sr) <= 6 and math.abs(c - sc) <= 6
    end

    for r = 1, world.rows do
        for c = 1, world.cols do
            if not nearSpawn(r, c) then
                local x = math.random()
                if x < 0.05 then
                    world.layers.elevation[r][c] = tree
                elseif x < 0.058 then
                    -- taş kümesi: rastgele yürüyerek 4-10 hücre
                    local rr, cc = r, c
                    for _ = 1, math.random(4, 10) do
                        if world.inBounds(rr, cc) and not nearSpawn(rr, cc) then
                            world.layers.elevation[rr][cc] = stone
                        end
                        local dir = math.random(1, 4)
                        if dir == 1 then
                            rr = rr + 1
                        elseif dir == 2 then
                            rr = rr - 1
                        elseif dir == 3 then
                            cc = cc + 1
                        else
                            cc = cc - 1
                        end
                    end
                end
            end
        end
    end
end

-- maden damarlarını yerleştir (registry.veinSpawns). Boş elevation hücrelerine, doğma noktasından
-- uzaklığa göre kümeler halinde. Yeni haritada bir kez, eski save'lerde de bir kez çalışır (main.lua).
function world.placeVeins()
    local sr, sc = world.spawnCell()
    for _, v in ipairs(registry.veinSpawns) do
        local id = blocks.byName[v.name].id
        for _ = 1, v.clusters do
            for _ = 1, 60 do
                local r, c = math.random(1, world.rows), math.random(1, world.cols)
                local dist = math.sqrt((r - sr) ^ 2 + (c - sc) ^ 2)
                if dist >= v.from and dist <= v.to and world.layers.elevation[r][c] == 0 then
                    local rr, cc = r, c
                    for _ = 1, math.random(v.min, v.max) do
                        if world.inBounds(rr, cc) and world.layers.elevation[rr][cc] == 0 then
                            world.layers.elevation[rr][cc] = id
                        end
                        local dir = math.random(1, 4)
                        if dir == 1 then rr = rr + 1 elseif dir == 2 then rr = rr - 1
                        elseif dir == 3 then cc = cc + 1 else cc = cc - 1 end
                    end
                    break
                end
            end
        end
    end
end

-- göller: zemin (ground) katmanında 15-40 hücrelik su kütleleri (rastgele yürüyüş). Dirtin üstünde durur.
function world.placeLakes(count)
    local pool = blocks.byName["waterpool"].id
    local sr, sc = world.spawnCell()
    for _ = 1, count do
        for _ = 1, 60 do
            local r, c = math.random(1, world.rows), math.random(1, world.cols)
            if math.sqrt((r - sr) ^ 2 + (c - sc) ^ 2) >= 12 and world.layers.elevation[r][c] == 0 then
                local rr, cc = r, c
                for _ = 1, math.random(15, 40) do
                    if world.inBounds(rr, cc) and world.layers.elevation[rr][cc] == 0
                        and math.sqrt((rr - sr) ^ 2 + (cc - sc) ^ 2) >= 8 then
                        world.layers.ground[rr][cc] = pool
                    end
                    local dir = math.random(1, 4)
                    if dir == 1 then rr = rr + 1 elseif dir == 2 then rr = rr - 1
                    elseif dir == 3 then cc = cc + 1 else cc = cc - 1 end
                end
                break
            end
        end
    end
end

function world.inBounds(r, c)
    return r >= 1 and r <= world.rows and c >= 1 and c <= world.cols
end

function world.get(layer, r, c)
    return world.layers[layer][r][c]
end

-- ---- AĞAÇ DEVRİLME EFEKTİ (sadece görüntü; blok mantıksal olarak hemen kalkar, çarpışma ve düşen eşyalar etkilenmez) ----
-- world.fxEnabled: oyun başlayınca main açar (harita yüklerken / testlerde animasyon çıkmasın)
-- world.fallDirection(r, c): -1 sola, 1 sağa devrilir; game kırana göre belirler (varsayılan: sağa)
world.fxEnabled = false
local getShadowMesh, drawOneShadow       -- aşağıda tanımlanır (gölge çizimi, efekt de kullanır)
world.fallDirection = function() return 1 end
world.fx = {}
local fadeDt = 1 / 60
local FALL, BOUNCE, HOLD, FADE = 0.85, 0.28, 0.35, 0.95
local MAX_FX = 40

local function spawnFall(r, c, block)
    if #world.fx >= MAX_FX then
        table.remove(world.fx, 1)
    end
    local dir = world.fallDirection(r, c) or 1
    world.fx[#world.fx + 1] = { r = r, c = c, block = block, dir = dir >= 0 and 1 or -1, t = 0, leaves = nil }
end

function world.updateFx(dt)
    fadeDt = dt
    for i = #world.fx, 1, -1 do
        local fx = world.fx[i]
        fx.t = fx.t + dt
        -- yere çarpınca yapraklar saçılır
        if fx.t >= FALL and fx.leaves == nil then
            fx.leaves = {}
            for k = 1, 12 do
                local a = math.random() * math.pi * 2
                local sp = 25 + math.random() * 70
                fx.leaves[k] = { x = 0, y = 0, vx = math.cos(a) * sp, vy = math.sin(a) * sp * 0.5 - 20, size = 2 + math.random() * 2 }
            end
        end
        if fx.leaves then
            for _, l in ipairs(fx.leaves) do
                l.x, l.y = l.x + l.vx * dt, l.y + l.vy * dt
                l.vy = l.vy + 90 * dt
                l.vx = l.vx * (1 - math.min(1, 2.5 * dt))
            end
        end
        if fx.t >= FALL + BOUNCE + HOLD + FADE then
            table.remove(world.fx, i)
        end
    end
end

-- devrilme açısı (radyan, işaretsiz) ve saydamlık, zamana göre
local function fallPose(t)
    local target = math.pi / 2
    local angle, alpha
    if t < FALL then
        local u = t / FALL
        angle = target * u * u                          -- yerçekimi gibi hızlanarak devrilir
    elseif t < FALL + BOUNCE then
        local u = (t - FALL) / BOUNCE
        angle = target - math.sin(u * math.pi) * (1 - u) * 0.14   -- yere çarpıp hafif seker
    else
        angle = target
    end
    local fadeStart = FALL + BOUNCE + HOLD
    if t < fadeStart then
        alpha = 1
    else
        local u = math.min(1, (t - fadeStart) / FADE)
        alpha = 1 - u * u * (3 - 2 * u)                 -- smoothstep: yumuşak kaybolma
    end
    return angle, alpha
end
world.fallPose = fallPose

function world.set(layer, r, c, id)
    if world.layers[layer] and world.inBounds(r, c) then
        if world.fxEnabled and layer == "elevation" and id == 0 then
            local old = world.layers[layer][r][c]
            if old ~= 0 and blocks.list[old] and blocks.list[old].topSprite then
                spawnFall(r, c, blocks.list[old])
            end
        end
        world.layers[layer][r][c] = id
        if world.damage[layer] then
            world.damage[layer][index(r, c)] = nil
        end
    end
end

function world.getDamage(layer, r, c)
    return world.damage[layer][index(r, c)] or 0
end

-- client: hostun bildirdiği hasarı yaz (sadece görüntü için)
function world.setDamage(layer, r, c, amount)
    if world.damage[layer] and world.inBounds(r, c) and world.layers[layer][r][c] ~= 0 then
        world.damage[layer][index(r, c)] = amount
    end
end

-- bir katmanın hasarını "idx=hasar,idx=hasar" metnine çevir (tam sayıya yuvarlanır)
function world.serializeDamage(layer)
    local parts = {}
    for idx, d in pairs(world.damage[layer]) do
        parts[#parts + 1] = idx .. "=" .. math.floor(d)
    end
    return table.concat(parts, ",")
end

function world.deserializeDamage(layer, text)
    if not world.damage[layer] then
        return
    end
    for idx, d in string.gmatch(text, "(%d+)=(%d+)") do
        local i = tonumber(idx)
        local r = math.floor((i - 1) / world.cols) + 1
        local c = (i - 1) % world.cols + 1
        world.setDamage(layer, r, c, tonumber(d))
    end
end

-- (r, c) hücresindeki en üstteki kırılabilir bloğu bul: layer, id (yoksa nil)
function world.target(r, c)
    local e = world.layers.elevation[r][c]
    if e ~= 0 then
        if blocks.list[e].health then
            return "elevation", e
        end
        return nil
    end
    local f = world.layers.floor[r][c]
    if f ~= 0 and blocks.list[f].health then
        return "floor", f
    end
    local g = world.layers.ground[r][c]
    if g ~= 0 and blocks.list[g].health then
        return "ground", g
    end
    return nil
end

-- hasar ver. Blok kırıldıysa true döner.
function world.hit(layer, r, c, amount)
    local id = world.layers[layer][r][c]
    if id == 0 or not blocks.list[id].health then
        return false
    end
    local idx = index(r, c)
    local total = (world.damage[layer][idx] or 0) + amount
    if total >= blocks.list[id].health - 0.0001 then
        if world.fxEnabled and layer == "elevation" and blocks.list[id].topSprite then
            spawnFall(r, c, blocks.list[id])
        end
        world.layers[layer][r][c] = 0
        world.damage[layer][idx] = nil
        return true
    end
    world.damage[layer][idx] = total
    return false
end

-- Sadece ekranda görünen hücreleri çizer. (left, top, width, height) = görünen
-- dünya dikdörtgeni (piksel). Verilmezse bütün dünya çizilir.
-- Üst resimler (ağaç tepesi): karakterlerin ve eşyaların ÜSTÜNE çizilir, karakter arkada kalır.
-- Üst resim bloğun hücresine alt-ortasından oturur; 48x64 ise hücrenin 1 sol, 3 yukarı tarafına taşar.
-- karakter üst resmin arkasına girince yaprak kısmı yarı saydam olur (yumuşak geçişle)
world.coverRects = function() return {} end   -- survival.lua doldurur: { {x=,y=,w=,h=}, ... } dünya pikseli
world.topAlpha = {}
world.topFadeMin = 0.4
-- ağaç resimleri (kütük, yapraklar, devrilme) hücreye göre bu kadar piksel yukarı çizilir (eksi = yukarı). Gölge ve çarpışma kutusu da aynı kadar kayar.
world.treeOffsetY = -4
-- saydamlık bölgesi üst resimden bu kadar piksel İÇERİ çekilir (yaklaşınca değil, gerçekten arkasına girince saydamlaşsın)
world.topFadeInset = { left = 16, right = 16, top = 38, bottom = 38 }
local topPics = {}   -- yeniden kullanılan liste (her karede alokasyon yok): ağaç üstleri burada birikir, duvar üstlerinden SONRA çizilir

function world.drawTops(left, top, width, height)
    local layer = world.layers.elevation
    local c1, c2, r1, r2 = 1, world.cols, 1, world.rows
    if left then
        c1 = math.max(1, math.floor(left / world.size) + 1 - 2)
        c2 = math.min(world.cols, math.floor((left + width) / world.size) + 1 + 2)
        r1 = math.max(1, math.floor(top / world.size) + 1)
        r2 = math.min(world.rows, math.floor((top + height) / world.size) + 1 + 4)
    end
    love.graphics.setColor(1, 1, 1)
    local covers = world.coverRects()
    local pics = topPics
    local np = 0
    for r = r1, r2 do
        for c = c1, c2 do
            local id = layer[r][c]
            local key = r * 100000 + c
            if id == 0 then
                if world.topAlpha[key] then
                    world.topAlpha[key] = nil
                end
            else
                local block = blocks.list[id]
                local wall = block.wallSprite and autotile.wallSheet(block.wallSprite)
                local picture = block.topSprite and autotile.picture(block.topSprite)
                if wall and wall.top[1] then
                    -- duvarın yukarı taşan kısmı: üst satırlar önce, alt satırlar sonra çizilir (alttaki duvar üsttekinin altını örter)
                    local piece = autotile.wallPiece(c > 1 and layer[r][c - 1] == id, c < world.cols and layer[r][c + 1] == id)
                    local shade = 1
                    local dmg = world.damage.elevation[(r - 1) * world.cols + c]
                    if dmg then
                        shade = 1 - 0.6 * dmg / block.health
                    end
                    local scale = world.size / wall.fw
                    love.graphics.setColor(shade, shade, shade)
                    love.graphics.draw(wall.image, wall.top[piece], (c - 1) * world.size, (r - 1) * world.size - wall.topH * scale, 0, scale, scale)
                    love.graphics.setColor(1, 1, 1, 1)
                elseif picture then
                    local scale = world.size / 16
                    local x = (c - 1) * world.size - (picture.w / 16 - 1) / 2 * world.size
                    local y = (r - 1) * world.size - (picture.h / 16 - 1) * world.size + world.treeOffsetY
                    local ins = world.topFadeInset
                    x = x + ins.left
                    y = y + ins.top
                    local w2 = picture.w * scale - ins.left - ins.right
                    local h2 = picture.h * scale - ins.top - ins.bottom
                    local target = 1
                    for _, q in ipairs(covers) do
                        if q.x < x + w2 and q.x + q.w > x and q.y < y + h2 and q.y + q.h > y then
                            target = world.topFadeMin
                            break
                        end
                    end
                    local a = world.topAlpha[key] or 1
                    a = a + (target - a) * math.min(1, fadeDt * 10)
                    if math.abs(a - target) < 0.01 then a = target end
                    world.topAlpha[key] = a ~= 1 and a or nil
                    -- ağaç üstünü şimdi değil, duvar üstleri bittikten sonra çiz (ağaç üstü hep duvarın önünde kalsın)
                    np = np + 1
                    local e = pics[np]
                    if e == nil then
                        e = {}
                        pics[np] = e
                    end
                    e.image = picture.image
                    e.x = x - ins.left
                    e.y = y - ins.top
                    e.s = scale
                    e.a = a
                    e.q = nil                                  -- eski karede bu tablo lamba/chest üstüydüyse kalan quad'ı temizle
                    e.cr, e.cg, e.cb = 1, 1, 1                 -- aynı şekilde eski gölge renk tonu kalmasın
                end
            end
        end

        -- 2. geçiş: boy sprite üstleri (chest, streetlamp). Bu satırın ağaç tepelerinden SONRA biriktirilir:
        -- aynı satırda lamba üstü ağacın üstünde; lamba ağacın alt satırındaysa üstünde, üst satırındaysa altında çizilir.
        for c = c1, c2 do
            local id = layer[r][c]
            if id ~= 0 then
                local block = blocks.list[id]
                local tall = block.tallSprite and autotile.tallSheet(block.tallSprite)
                if tall and tall.top then
                    local shade = 1
                    local dmg = world.damage.elevation[(r - 1) * world.cols + c]
                    if dmg then
                        shade = 1 - 0.6 * dmg / block.health
                    end
                    local scale = world.size / tall.fw
                    np = np + 1
                    local e = pics[np]
                    if e == nil then
                        e = {}
                        pics[np] = e
                    end
                    e.image = tall.image
                    e.q = tall.top
                    e.x = (c - 1) * world.size
                    e.y = (r - 1) * world.size - tall.topH * scale
                    e.s = scale
                    e.cr, e.cg, e.cb = shade, shade, shade
                    e.a = 1
                end
            end
        end
    end
    for i = 1, np do
        local e = pics[i]
        love.graphics.setColor(e.cr or 1, e.cg or 1, e.cb or 1, e.a or 1)
        if e.q then
            love.graphics.draw(e.image, e.q, e.x, e.y, 0, e.s, e.s)
        else
            love.graphics.draw(e.image, e.x, e.y, 0, e.s, e.s)
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
    world.drawFx()
end
    

-- devrilen ağaçlar: bütün ağaç (kütük + yapraklar) dibinden dönerek yere yatar, çarpınca yapraklar saçılır, sonra yumuşakça solar
function world.drawFx()
    if #world.fx == 0 or not (love.graphics.rotate and love.graphics.push) then
        return
    end
    local mesh = getShadowMesh()
    for _, fx in ipairs(world.fx) do
        local block = fx.block
        local angle, alpha = fallPose(fx.t)
        local s = world.size / 16
        local px, py = (fx.c - 0.5) * world.size, fx.r * world.size + world.treeOffsetY       -- dönme noktası: kütüğün tabanı (orta)
        -- gölge ağaçla birlikte solar
        if block.shadow then
            love.graphics.push()
            drawOneShadow(mesh, block.shadow, fx.c, fx.r, alpha * 0.8)
            love.graphics.pop()
        end
        love.graphics.setColor(1, 1, 1, alpha)
        -- alt kısım (kütük) yerinde durur, sadece solar
        local bottom = block.sprite and autotile.picture(block.sprite)
        if bottom then
            love.graphics.draw(bottom.image, (fx.c - 1) * world.size, (fx.r - 1) * world.size + world.treeOffsetY, 0, s, s)
        end
        -- karakter devrilen üst resmin arkasındaysa o da saydamlaşır (dönüşü tersine çevirip karakter merkezini resmin yerel uzayında ölç)
        local topPic = block.topSprite and (block.fallSprite and autotile.picture(block.fallSprite) or autotile.picture(block.topSprite))
        if topPic then
            local ins = world.topFadeInset
            local lx = (fx.c - 1) * world.size - (topPic.w / 16 - 1) / 2 * world.size + ins.left
            local ly = (fx.r - 1) * world.size - (topPic.h / 16 - 1) * world.size + ins.top + world.treeOffsetY
            local lw = topPic.w * s - ins.left - ins.right
            local lh = topPic.h * s - ins.top - ins.bottom
            local ang = -angle * fx.dir
            local ca, sa = math.cos(ang), math.sin(ang)
            local hit = false
            for _, q in ipairs(world.coverRects()) do
                local dx, dy = q.x + q.w / 2 - px, q.y + q.h / 2 - py
                local ux, uy = px + dx * ca - dy * sa, py + dx * sa + dy * ca
                if ux > lx and ux < lx + lw and uy > ly and uy < ly + lh then hit = true break end
            end
            local want = hit and world.topFadeMin or 1
            fx.ta = (fx.ta or 1) + (want - (fx.ta or 1)) * math.min(1, fadeDt * 10)
        end
        -- üst kısım kütüğün tabanından devrilir
        love.graphics.push()
        love.graphics.setColor(1, 1, 1, alpha * (fx.ta or 1))
        love.graphics.translate(px, py)
        love.graphics.rotate(angle * fx.dir)
        love.graphics.translate(-px, -py)
        local top = block.topSprite and (block.fallSprite and autotile.picture(block.fallSprite) or autotile.picture(block.topSprite))
        if top then
            love.graphics.draw(top.image, (fx.c - 1) * world.size - (top.w / 16 - 1) / 2 * world.size,
                (fx.r - 1) * world.size - (top.h / 16 - 1) * world.size + world.treeOffsetY, 0, s, s)
        end
        love.graphics.pop()
        -- yaprak parçacıkları (çarpma noktasından)
        if fx.leaves then
            local hx = px + fx.dir * (top and top.h / 16 * world.size * 0.55 or world.size * 2)
            for _, l in ipairs(fx.leaves) do
                love.graphics.setColor(0.25, 0.55, 0.2, alpha)
                love.graphics.rectangle("fill", hx + l.x, py + l.y - 4, l.size, l.size)
            end
        end
    end
    love.graphics.setColor(1, 1, 1)
end

-- gölgeler: tüm katmanlardan SONRA çizilir (zemine ve kütüğün üstüne düşer); karakterler ve yapraklar bunun üstüne gelir.
-- Yumuşak kenar: merkezi koyu, kenarı tamamen saydam bir daire Mesh'i (köşe alfa değerleri arasında GPU geçiş yapar),
-- birim yarıçaplı bir kez kurulur, her gölge için elips olarak ölçeklenir.
local shadowMesh
function getShadowMesh()
    if shadowMesh == nil then
        shadowMesh = false
        pcall(function()
            if love.graphics and love.graphics.newMesh then
                local segments = 32
                -- halkalar: (yarıçap, alfa). Yumuşak, çan eğrisine yakın düşüş
                local rings = { { 0, 1.0 }, { 0.6, 0.95 }, { 0.85, 0.7 }, { 0.95, 0.25 }, { 1.0, 0 } }
                local function vertex(ring, i)
                    local angle = (i % segments) / segments * math.pi * 2
                    local rad, alpha = ring[1], ring[2]
                    return { math.cos(angle) * rad, math.sin(angle) * rad, 0, 0, 0, 0, 0, alpha }
                end
                local vertices = {}
                for k = 1, #rings - 1 do
                    local inner, outer = rings[k], rings[k + 1]
                    for i = 0, segments - 1 do
                        local a1, a2 = vertex(inner, i), vertex(inner, i + 1)
                        local b1, b2 = vertex(outer, i), vertex(outer, i + 1)
                        vertices[#vertices + 1] = a1
                        vertices[#vertices + 1] = b1
                        vertices[#vertices + 1] = b2
                        vertices[#vertices + 1] = a1
                        vertices[#vertices + 1] = b2
                        vertices[#vertices + 1] = a2
                    end
                end
                shadowMesh = love.graphics.newMesh(vertices, "triangles", "static")
            end
        end)
    end
    return shadowMesh or nil
end

-- güneş gölgesinin gücü (0..1): survival.lua geceye doğru düşürür. Varsayılan: hep tam güç
world.shadowStrength = function() return 1 end

function drawOneShadow(mesh, sh, c, r, mult)
    mult = mult * world.shadowStrength()
    if mult <= 0.001 then
        return
    end
    local cx = (c - 0.5) * world.size
    local cy = (r - 0.5 + sh.dy) * world.size + world.treeOffsetY
    local rx, ry = sh.width * world.size / 2, sh.height * world.size / 2
    if mesh then
        love.graphics.setColor(1, 1, 1, sh.alpha * mult)
        love.graphics.draw(mesh, cx, cy, 0, rx, ry)
    else
        love.graphics.setColor(0, 0, 0, sh.alpha * mult * 0.6)
        love.graphics.ellipse("fill", cx, cy, rx, ry)
    end
end

local function drawShadows(c1, c2, r1, r2)
    local mesh = getShadowMesh()
    if not mesh and not (love.graphics and love.graphics.ellipse) then
        return
    end
    local layer = world.layers.elevation
    for r = r1, r2 do
        for c = math.max(1, c1 - 2), math.min(world.cols, c2 + 2) do
            local id = layer[r][c]
            if id ~= 0 then
                local sh = blocks.list[id].shadow
                if sh then
                    drawOneShadow(mesh, sh, c, r, 1)
                end
            end
        end
    end
end


-- duvar taban gölgesi: bloğun alt karesinin kenarında yumuşak köşeli kare gölge; mesh ağaç gölgesiyle aynı mantık, bir kez kurulur.
-- Kenarlar süperelips (kuvvet 8): neredeyse kare, sadece köşeler hafif yumuşak; dış halka tamamen saydam.
local wallShadowMesh
world.wallShadowAlpha = 0.6     -- duvar gölgesinin koyuluğu (ağaç gölgesi 0.45 ama geniş ve yumuşak; duvarınki dar olduğu için daha yüksek tutuldu)
local function getWallShadowMesh()
    if wallShadowMesh == nil then
        wallShadowMesh = false
        pcall(function()
            if love.graphics and love.graphics.newMesh then
                local segments = 48
                local rings = { { 0, 1.0 }, { 0.85, 1.0 }, { 0.95, 0.6 }, { 1.0, 0 } }   -- dolu kısım 0.85'e kadar sürer, son %15'te hızla söner (sert kenar)
                local function vertex(ring, i)
                    local t = (i % segments) / segments * math.pi * 2
                    local rad, alpha = ring[1], ring[2]
                    local ct, st = math.cos(t), math.sin(t)
                    -- kuvvet 8 süperelips: neredeyse kare, sadece köşeler hafif yumuşak
                    local x = (ct < 0 and -1 or 1) * math.abs(ct) ^ 0.25 * rad
                    local y = (st < 0 and -1 or 1) * math.abs(st) ^ 0.25 * rad
                    return { x, y, 0, 0, 0, 0, 0, alpha }
                end
                local vertices = {}
                for k = 1, #rings - 1 do
                    local inner, outer = rings[k], rings[k + 1]
                    for i = 0, segments - 1 do
                        local a1, a2 = vertex(inner, i), vertex(inner, i + 1)
                        local b1, b2 = vertex(outer, i), vertex(outer, i + 1)
                        vertices[#vertices + 1] = a1
                        vertices[#vertices + 1] = b1
                        vertices[#vertices + 1] = b2
                        vertices[#vertices + 1] = a1
                        vertices[#vertices + 1] = b2
                        vertices[#vertices + 1] = a2
                    end
                end
                wallShadowMesh = love.graphics.newMesh(vertices, "triangles", "static")
            end
        end)
    end
    return wallShadowMesh or nil
end

-- her duvar kendi dört yönüne de taşan gölgesini çizer; çakışanlar canvas'ta lighten (max) aldığı için
-- üst üste binme kararma/boşluk/dikiş oluşturamaz. Komşuluk analizi gerekmez, her şekil doğru çıkar.
local function drawWallShadow(c, r, e)
    local s = world.shadowStrength()
    if s <= 0.001 then
        return
    end
    local cx = (c - 0.5) * world.size
    local cy = (r - 0.5) * world.size
    local hx = world.size / 2 + e
    local hy = world.size / 2 + e
    local mesh = getWallShadowMesh()
    if mesh then
        love.graphics.setColor(1, 1, 1, world.wallShadowAlpha * s)
        love.graphics.draw(mesh, cx, cy, 0, hx, hy)
    else
        love.graphics.setColor(0, 0, 0, world.wallShadowAlpha * 0.33 * s)
        love.graphics.rectangle("fill", cx - hx, cy - hy, hx * 2, hy * 2)
    end
end

-- gölgeleri ayrı bir tuvale "lighten" (kanal başına max) blend ile çizip elevation resimlerinden ÖNCE sahneye basar.
-- Çakışan gölgeler max aldığı için asla kararmaz; resimlerden önce basıldığı için duvar yüzüne binen kısım resimle örülür.
local shadowCanvas
local canvasOK                                    -- nil: henüz denenmedi / true / false (desteklenmiyor)
local function drawWallShadows(left, top, width, height, c1, c2, r1, r2)
    if canvasOK == false or not left then
        if not left then canvasOK = false end
        return
    end
    if not (love.graphics and love.graphics.newCanvas and love.graphics.setCanvas and love.graphics.clear) then
        canvasOK = false
        return
    end
    local w = width or love.graphics.getWidth()
    local h = height or love.graphics.getHeight()
    if shadowCanvas == nil or shadowCanvas:getWidth() ~= w or shadowCanvas:getHeight() ~= h then
        if shadowCanvas ~= nil then
            pcall(function() shadowCanvas:release() end)
            shadowCanvas = nil
        end
        local ok, cnv = pcall(love.graphics.newCanvas, w, h)
        if not ok then
            canvasOK = false
            return
        end
        shadowCanvas = cnv
    end
    if canvasOK == nil then
        -- lighten yalnizca "premultiplied" BlendAlphaMode ile calisir; onsuz LÖVE hata verir ve yedek yola düserdik
        local lightenOK = pcall(function() love.graphics.setBlendMode("lighten", "premultiplied") end)
        love.graphics.setBlendMode("alpha")
        if not lightenOK then
            canvasOK = false
            return
        end
        canvasOK = true
    end
    local layer = world.layers.elevation
    -- ekranda hiç duvar yoksa tuvali temizleyip çizmeye gerek yok
    local anyWall = false
    for r = math.max(1, r1 - 1), math.min(world.rows, r2 + 1) do
        for c = math.max(1, c1 - 1), math.min(world.cols, c2 + 1) do
            local id = layer[r][c]
            if id ~= 0 and (blocks.list[id].wallSprite or blocks.list[id].tallSprite) then
                anyWall = true
                break
            end
        end
        if anyWall then break end
    end
    if not anyWall then
        return
    end
    love.graphics.push()
    love.graphics.setCanvas(shadowCanvas)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setBlendMode("lighten", "premultiplied")
    local e = 10
    for r = math.max(1, r1 - 1), math.min(world.rows, r2 + 1) do
        for c = math.max(1, c1 - 1), math.min(world.cols, c2 + 1) do
            local id = layer[r][c]
            if id ~= 0 then
                local block = blocks.list[id]
                if (block.wallSprite and autotile.wallSheet(block.wallSprite))
                    or (block.tallSprite and autotile.tallSheet(block.tallSprite)) then
                    drawWallShadow(c, r, e)
                end
            end
        end
    end
    love.graphics.setBlendMode("alpha")
    love.graphics.setCanvas()
    love.graphics.pop()
    -- canvas içeriği önceden çarpılmış (premultiplied) alfa taşır; öyle basılmazsa gölge iki kez kararır
    love.graphics.setBlendMode("alpha", "premultiplied")
    love.graphics.draw(shadowCanvas, left, top)
    love.graphics.setBlendMode("alpha")
end


function world.draw(left, top, width, height)
    local c1, c2, r1, r2 = 1, world.cols, 1, world.rows
    if left then
        c1 = math.max(1, math.floor(left / world.size) + 1)
        c2 = math.min(world.cols, math.floor((left + width) / world.size) + 1)
        r1 = math.max(1, math.floor(top / world.size) + 1)
        r2 = math.min(world.rows, math.floor((top + height) / world.size) + 1)
    end

    local waterId = blocks.byName["waterpool"].id
    for _, name in ipairs(blocks.layers) do
        local layer = world.layers[name]
        local dmg = world.damage[name]
        if name == "elevation" then
            drawWallShadows(left, top, width, height, c1, c2, r1, r2)
        end
        for r = r1, r2 do
            for c = c1, c2 do
                local id = layer[r][c]
                if id ~= 0 then
                    local color = blocks.list[id].color
                    local shade = 1
                    if dmg then
                        local d = dmg[(r - 1) * world.cols + c]
                        if d then
                            shade = 1 - 0.6 * d / blocks.list[id].health
                        end
                    end
                    local block = blocks.list[id]
                    local sheet = block.tileset and autotile.sheet(block.tileset)
                    -- suya komşu toprak: kenarları mavi olan Dirt-Water sayfası kullanılır
                    local waterEdge = false
                    if block.name == "dirt" then
                        local g = world.layers.ground
                        if (r > 1 and g[r - 1][c] == waterId) or (r < world.rows and g[r + 1][c] == waterId)
                            or (c > 1 and g[r][c - 1] == waterId) or (c < world.cols and g[r][c + 1] == waterId) then
                            local waterSheet = autotile.sheet("Assets/Sprites/Dirt-Water.png")
                            if waterSheet then
                                sheet, waterEdge = waterSheet, true
                            end
                        end
                    end
                    local picture = block.sprite and autotile.picture(block.sprite)
                    local wall = block.wallSprite and autotile.wallSheet(block.wallSprite)
                    local tall = block.tallSprite and autotile.tallSheet(block.tallSprite)
                    if tall then
                        if canvasOK == false then
                            drawWallShadow(c, r, 10)
                        end
                        love.graphics.setColor(shade, shade, shade)
                        local scale = world.size / tall.fw
                        love.graphics.draw(tall.image, tall.bottom, (c - 1) * world.size, (r - 1) * world.size, 0, scale, scale)
                    elseif wall then
                        -- duvar: resmin alt karesi hücreye oturur (üst kısmı drawTops'ta, karakterin üstüne çizilir)
                        -- taban gölgesi canvas'ta çizilip resimlerden önce basıldı; canvas yoksa eski yöntemle burada çizilir
                        if canvasOK == false then
                            drawWallShadow(c, r, 10)
                        end
                        local piece = autotile.wallPiece(c > 1 and layer[r][c - 1] == id, c < world.cols and layer[r][c + 1] == id)
                        love.graphics.setColor(shade, shade, shade)
                        local scale = world.size / wall.fw
                        love.graphics.draw(wall.image, wall.bottom[piece], (c - 1) * world.size, (r - 1) * world.size, 0, scale, scale)
                    elseif picture then
                        love.graphics.setColor(shade, shade, shade)
                        local scale = world.size / picture.w
                        love.graphics.draw(picture.image, (c - 1) * world.size, (r - 1) * world.size + world.treeOffsetY, 0, scale, scale)
                    elseif sheet then
                        local same = function(rr, cc)
                            if not world.inBounds(rr, cc) then
                                return true
                            end
                            -- su ground katmanında, toprak base katmanında: toprağın maskesi suyu buradan görür
                            if waterEdge and world.layers.ground[rr][cc] == waterId then
                                return false
                            end
                            return layer[rr][cc] == id
                        end
                        love.graphics.setColor(shade, shade, shade)
                        autotile.draw(sheet, autotile.tileFor(same, r, c), (c - 1) * world.size, (r - 1) * world.size, world.size)
                    else
                        love.graphics.setColor(color[1] * shade, color[2] * shade, color[3] * shade)
                        love.graphics.rectangle("fill", (c - 1) * world.size, (r - 1) * world.size, world.size, world.size)
                    end
                    -- craft istasyonlarının üstüne kısa etiket (hangisi olduğu görünsün)
                    if (block.station or block.vein or block.door or block.light or block.grave) and not block.tallSprite then
                        love.graphics.setColor(1, 1, 1)
                        love.graphics.print(block.label, (c - 1) * world.size + 2, (r - 1) * world.size + 9)
                    end
                end
            end
        end
    end
    -- gölge en son: yere de, ağacın kütüğünün üstüne de düşer (karakterler ve yapraklar bunun üstüne çizilir)
    drawShadows(c1, c2, r1, r2)
    love.graphics.setColor(1, 1, 1)
end

-- mouse koordinatından hücre bul, dışardaysa nil
function world.cell(mx, my)
    local c = math.floor(mx / world.size) + 1
    local r = math.floor(my / world.size) + 1
    if not world.inBounds(r, c) then
        return nil
    end
    return r, c
end

-- (x, y, w, h) kutusu solid bir elevation bloğuna veya harita dışına değiyor mu?
-- air = true: havada (zıplarken); ağaç dışındaki katı bloklar (duvar, masa, sandık ...) engel olmaz
function world.isBlocked(x, y, w, h, air)
    local c1 = math.floor(x / world.size) + 1
    local c2 = math.floor((x + w - 1) / world.size) + 1
    local r1 = math.floor(y / world.size) + 1
    local r2 = math.floor((y + h - 1) / world.size) + 1

    for r = r1, r2 do
        for c = c1, c2 do
            if not world.inBounds(r, c) then
                return true
            end
        end
    end
    -- ağaçlar yukarı kayık çizildiği için çarpışma kutuları da aynı kadar yukarı kayar (alttaki boşluğa çarpılmaz)
    local off = world.treeOffsetY
    for r = math.max(1, r1), math.min(world.rows, r2 + 1) do
        for c = math.max(1, c1), math.min(world.cols, c2) do
            local id = world.layers.elevation[r][c]
            if id ~= 0 then
                local block = blocks.list[id]
                if block.solid and not (air and not block.topSprite) then
                    local by = (r - 1) * world.size + (block.topSprite and off or 0)
                    if y < by + world.size and y + h > by then
                        return true
                    end
                end
            end
        end
    end
    -- kesilen ağacın kütüğü animasyon bitip tamamen silinene kadar hâlâ engel olur
    for _, fx in ipairs(world.fx) do
        if fx.block.solid then
            local fx1, fy1 = (fx.c - 1) * world.size, (fx.r - 1) * world.size + (fx.block.topSprite and world.treeOffsetY or 0)
            if x < fx1 + world.size and x + w > fx1 and y < fy1 + world.size and y + h > fy1 then
                return true
            end
        end
    end
    return false
end

-- bu hücrede hâlâ devrilen/silinen bir ağaç animasyonu var mı? (üstüne blok koymayı engellemek için)
function world.fxBusy(r, c)
    for _, fx in ipairs(world.fx) do
        if fx.r == r and fx.c == c then
            return true
        end
    end
    return false
end

-- bir katmanı "1,1,1,0,2,..." metnine çevir
function world.serializeLayer(name)
    local parts = {}
    for r = 1, world.rows do
        for c = 1, world.cols do
            parts[#parts + 1] = world.layers[name][r][c]
        end
    end
    return table.concat(parts, ",")
end

-- metinden katmanı doldur. map verilirse (eski id -> yeni id) çevirir.
-- srcCols: metnin yazıldığı haritanın sütun sayısı (verilmezse şimdiki harita).
-- Şimdiki haritanın dışına düşen hücreler atlanır.
function world.deserializeLayer(name, text, map, srcCols)
    if not world.layers[name] then
        return
    end
    srcCols = srcCols or world.cols
    local i = 0
    for number in string.gmatch(text, "%d+") do
        i = i + 1
        local r = math.floor((i - 1) / srcCols) + 1
        local c = (i - 1) % srcCols + 1
        if r > world.rows then
            break
        end
        if c <= world.cols then
            local id = tonumber(number)
            if map then
                id = map[id] or 0
            end
            if id ~= 0 and not blocks.list[id] then
                id = 0
            end
            world.layers[name][r][c] = id
        end
    end
end

-- save tablosuna yaz (version 2)
function world.export(data)
    data.version = 2
    data.cols = world.cols
    data.rows = world.rows
    data.world = nil
    data.blocks = {}
    for id, b in pairs(blocks.list) do
        data.blocks[tostring(id)] = b.name
    end
    data.layers = {}
    data.damage = {}
    for _, name in ipairs(blocks.syncLayers) do
        data.layers[name] = world.serializeLayer(name)
        data.damage[name] = {}
        for idx, d in pairs(world.damage[name]) do
            data.damage[name][tostring(idx)] = d
        end
    end
end

-- save tablosundan oku. world.load() daha önce çağrılmış olmalı.
-- Save başka boyutlu bir haritadan yazıldıysa hücreler sol üst köşeden itibaren yerleşir.
function world.import(data)
    local srcCols = data.cols or 25     -- boyut yazılmamış eski save'ler 25 sütunluydu

    if data.layers then
        -- kayıttaki id'leri isim üzerinden şimdiki id'lere çevir
        local map = nil
        if data.blocks then
            map = {}
            for savedId, name in pairs(data.blocks) do
                local b = blocks.byName[name]
                map[tonumber(savedId)] = b and b.id or 0
            end
        end
        for name, text in pairs(data.layers) do
            world.deserializeLayer(name, text, map, srcCols)
        end
    elseif data.world then
        -- eski format (version 1): "0100..." 1 = blok. Hepsini stone_wall yap.
        local map = { [0] = 0, [1] = blocks.byName["stone_wall"].id }
        local old = string.gsub(data.world, "(%d)", "%1,")
        world.deserializeLayer("elevation", old, map, 25)
    end

    -- hasar: sadece hâlâ dolu olan hücrelerdeki hasarı al
    if data.damage then
        for name, list in pairs(data.damage) do
            if world.damage[name] then
                for key, d in pairs(list) do
                    local idx = tonumber(key)
                    if idx and tonumber(d) then
                        local r = math.floor((idx - 1) / srcCols) + 1
                        local c = (idx - 1) % srcCols + 1
                        if world.inBounds(r, c) and world.layers[name][r][c] ~= 0 then
                            world.damage[name][(r - 1) * world.cols + c] = tonumber(d)
                        end
                    end
                end
            end
        end
    end
end

return world
