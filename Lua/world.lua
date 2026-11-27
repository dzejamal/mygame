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
    world.damage = { ground = {}, elevation = {} }
    for r = 1, world.rows do
        for c = 1, world.cols do
            world.layers.base[r][c] = blocks.byName["dirt"].id
            if world.startGround then
                world.layers.ground[r][c] = blocks.byName[world.startGround].id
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

-- göller: boş elevation hücrelerine rastgele yürüyüşle 15-40 hücrelik su kütleleri
function world.placeLakes(count)
    local lake = blocks.byName["lake"].id
    local sr, sc = world.spawnCell()
    for _ = 1, count do
        for _ = 1, 60 do
            local r, c = math.random(1, world.rows), math.random(1, world.cols)
            if math.sqrt((r - sr) ^ 2 + (c - sc) ^ 2) >= 12 and world.layers.elevation[r][c] == 0 then
                local rr, cc = r, c
                for _ = 1, math.random(15, 40) do
                    if world.inBounds(rr, cc) and world.layers.elevation[rr][cc] == 0
                        and math.sqrt((rr - sr) ^ 2 + (cc - sc) ^ 2) >= 8 then
                        world.layers.elevation[rr][cc] = lake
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

function world.set(layer, r, c, id)
    if world.layers[layer] and world.inBounds(r, c) then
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
    for r = r1, r2 do
        for c = c1, c2 do
            local id = layer[r][c]
            if id ~= 0 then
                local block = blocks.list[id]
                local picture = block.topSprite and autotile.picture(block.topSprite)
                if picture then
                    local scale = world.size / 16
                    local x = (c - 1) * world.size - (picture.w / 16 - 1) / 2 * world.size
                    local y = (r - 1) * world.size - (picture.h / 16 - 1) * world.size
                    love.graphics.draw(picture.image, x, y, 0, scale, scale)
                end
            end
        end
    end
end

-- gölgeler: tüm katmanlardan SONRA çizilir (zemine ve kütüğün üstüne düşer); karakterler ve yapraklar bunun üstüne gelir.
-- Yumuşak kenar: merkezi koyu, kenarı tamamen saydam bir daire Mesh'i (köşe alfa değerleri arasında GPU geçiş yapar),
-- birim yarıçaplı bir kez kurulur, her gölge için elips olarak ölçeklenir.
local shadowMesh
local function getShadowMesh()
    if shadowMesh == nil then
        shadowMesh = false
        pcall(function()
            if love.graphics and love.graphics.newMesh then
                local segments = 32
                -- halkalar: (yarıçap, alfa). Yumuşak, çan eğrisine yakın düşüş
                local rings = { { 0, 1.0 }, { 0.35, 0.9 }, { 0.6, 0.62 }, { 0.8, 0.28 }, { 1.0, 0 } }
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
                    local cx = (c - 0.5) * world.size
                    local cy = (r - 0.5 + sh.dy) * world.size
                    local rx, ry = sh.width * world.size / 2, sh.height * world.size / 2
                    if mesh then
                        love.graphics.setColor(1, 1, 1, sh.alpha)
                        love.graphics.draw(mesh, cx, cy, 0, rx, ry)
                    else
                        love.graphics.setColor(0, 0, 0, sh.alpha * 0.6)
                        love.graphics.ellipse("fill", cx, cy, rx, ry)
                    end
                end
            end
        end
    end
end

function world.draw(left, top, width, height)
    local c1, c2, r1, r2 = 1, world.cols, 1, world.rows
    if left then
        c1 = math.max(1, math.floor(left / world.size) + 1)
        c2 = math.min(world.cols, math.floor((left + width) / world.size) + 1)
        r1 = math.max(1, math.floor(top / world.size) + 1)
        r2 = math.min(world.rows, math.floor((top + height) / world.size) + 1)
    end

    for _, name in ipairs(blocks.layers) do
        local layer = world.layers[name]
        local dmg = world.damage[name]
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
                    local picture = block.sprite and autotile.picture(block.sprite)
                    if picture then
                        love.graphics.setColor(shade, shade, shade)
                        local scale = world.size / picture.w
                        love.graphics.draw(picture.image, (c - 1) * world.size, (r - 1) * world.size, 0, scale, scale)
                    elseif sheet then
                        local same = function(rr, cc)
                            return not world.inBounds(rr, cc) or layer[rr][cc] == id
                        end
                        love.graphics.setColor(shade, shade, shade)
                        autotile.draw(sheet, autotile.tileFor(same, r, c), (c - 1) * world.size, (r - 1) * world.size, world.size)
                    else
                        love.graphics.setColor(color[1] * shade, color[2] * shade, color[3] * shade)
                        love.graphics.rectangle("fill", (c - 1) * world.size, (r - 1) * world.size, world.size, world.size)
                    end
                    -- craft istasyonlarının üstüne kısa etiket (hangisi olduğu görünsün)
                    if block.station or block.vein or block.door or block.light or block.grave then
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
function world.isBlocked(x, y, w, h)
    local c1 = math.floor(x / world.size) + 1
    local c2 = math.floor((x + w - 1) / world.size) + 1
    local r1 = math.floor(y / world.size) + 1
    local r2 = math.floor((y + h - 1) / world.size) + 1

    for r = r1, r2 do
        for c = c1, c2 do
            if not world.inBounds(r, c) then
                return true
            end
            local id = world.layers.elevation[r][c]
            if id ~= 0 and blocks.list[id].solid then
                return true
            end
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
