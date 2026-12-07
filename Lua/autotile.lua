-- 16'lı autotile (4 komşulu): bir hücrenin yukarı/sağ/aşağı/sol komşusu aynı bloksa tile ona göre seçilir.
-- Sayfa 4x4, her tile 16x16, soldan sağa / yukarıdan aşağı 1..16 numaralı:
--     1  2  3  4        sol sütun (1, 5, 9) = dikey "I": üst uç, orta, alt uç
--     5  6  7  8        2-4 / 6-8 / 10-12   = 3x3 gövde (köşeler, kenarlar, orta)
--     9 10 11 12        14-16 (alt satır)   = yatay "I": sol uç, orta, sağ uç
--    13 14 15 16        13                  = tek başına
local autotile = {}

local N, E, S, W = 1, 2, 4, 8      -- komşu bitleri

-- maske (hangi komşular aynı blok) -> sayfadaki tile numarası
autotile.maskToTile = {
    [0] = 13,                       -- hiç komşu yok: tek tile
    [S] = 1, [N + S] = 5, [N] = 9,  -- dikey: üst uç, orta, alt uç
    [E] = 14, [E + W] = 15, [W] = 16, -- yatay: sol uç, orta, sağ uç
    [S + E] = 2, [E + S + W] = 3, [S + W] = 4,
    [N + E + S] = 6, [N + E + S + W] = 7, [N + S + W] = 8,
    [N + E] = 10, [N + E + W] = 11, [N + W] = 12,
}

-- (r, c) hücresinin komşu maskesi. same(r, c) komşunun "aynı blok" olup olmadığını söyler.
function autotile.mask(same, r, c)
    local m = 0
    if same(r - 1, c) then m = m + N end
    if same(r, c + 1) then m = m + E end
    if same(r + 1, c) then m = m + S end
    if same(r, c - 1) then m = m + W end
    return m
end

function autotile.tileFor(same, r, c)
    return autotile.maskToTile[autotile.mask(same, r, c)]
end

-- ---- resim yükleme (bir kez; dosya yoksa ya da çizim yoksa false: düz renkle çizilir) ----------
local sheets = {}

function autotile.sheet(path)
    local cached = sheets[path]
    if cached ~= nil then
        return cached or nil
    end
    sheets[path] = false
    pcall(function()
        if love.graphics and love.graphics.newImage and love.graphics.newQuad
            and love.filesystem.getInfo(path) then
            local image = love.graphics.newImage(path)
            image:setFilter("nearest", "nearest")
            local iw, ih = image:getDimensions()
            local ts = math.floor(iw / 4)
            local quads = {}
            for id = 1, 16 do
                local row, col = math.floor((id - 1) / 4), (id - 1) % 4
                quads[id] = love.graphics.newQuad(col * ts, row * ts, ts, ts, iw, ih)
            end
            sheets[path] = { image = image, quads = quads, tile = ts }
        end
    end)
    return sheets[path] or nil
end

-- tek resim (ağaç gibi): autotile.picture(yol) -> { image, w, h } ya da nil (dosya yok / çizim yok)
local pictures = {}

function autotile.picture(path)
    local cached = pictures[path]
    if cached ~= nil then
        return cached or nil
    end
    pictures[path] = false
    pcall(function()
        if love.graphics and love.graphics.newImage and love.filesystem.getInfo(path) then
            local image = love.graphics.newImage(path)
            image:setFilter("nearest", "nearest")
            local w, h = image:getDimensions()
            pictures[path] = { image = image, w = w, h = h }
        end
    end)
    return pictures[path] or nil
end

function autotile.draw(sheet, tileId, x, y, size)
    local scale = size / sheet.tile
    love.graphics.draw(sheet.image, sheet.quads[tileId], x, y, 0, scale, scale)
end

-- ---- duvar resmi (StoneWall.png): soldan sağa 4 parça, hepsi aynı boyda, parça = 1 tile genişlik x (1 + üst taşma) yükseklik ----
--   1 = tek blok, 2 = soldan uç (sağında komşu var), 3 = ortadaki, 4 = sağdan uç (solunda komşu var)
-- Her parçanın ALT kare kısmı bloğun kendi hücresine oturur; geri kalanı (üst) yukarıdaki hücreye taşar.
local wallSheets = {}

function autotile.wallSheet(path)
    local cached = wallSheets[path]
    if cached ~= nil then
        return cached or nil
    end
    wallSheets[path] = false
    pcall(function()
        if love.graphics and love.graphics.newImage and love.graphics.newQuad
            and love.filesystem.getInfo(path) then
            local image = love.graphics.newImage(path)
            image:setFilter("nearest", "nearest")
            local iw, ih = image:getDimensions()
            local fw = math.floor(iw / 4)           -- parça genişliği = tile genişliği (piksel)
            local topH = ih - fw                    -- yukarı taşan kısmın yüksekliği
            local bottom, top = {}, {}
            for i = 1, 4 do
                bottom[i] = love.graphics.newQuad((i - 1) * fw, topH, fw, fw, iw, ih)
                if topH > 0 then
                    top[i] = love.graphics.newQuad((i - 1) * fw, 0, fw, topH, iw, ih)
                end
            end
            wallSheets[path] = { image = image, bottom = bottom, top = top, fw = fw, topH = topH }
        end
    end)
    return wallSheets[path] or nil
end

-- soldaki / sağdaki komşuya göre parça numarası (1..4)
function autotile.wallPiece(hasLeft, hasRight)
    if hasLeft and hasRight then
        return 3
    elseif hasRight then
        return 2
    elseif hasLeft then
        return 4
    end
    return 1
end

-- tek parça boy resim (CraftTable.png gibi): genişlik = tile genişliği, geri kalan yükseklik yukarı taşar.
-- Alt kare hücreye oturur, üst kısım yukarıdaki hücreye taşar (karakter arkasına geçer).
local tallSheets = {}

function autotile.tallSheet(path)
    local cached = tallSheets[path]
    if cached ~= nil then
        return cached or nil
    end
    tallSheets[path] = false
    pcall(function()
        if love.graphics and love.graphics.newImage and love.graphics.newQuad
            and love.filesystem.getInfo(path) then
            local image = love.graphics.newImage(path)
            image:setFilter("nearest", "nearest")
            local iw, ih = image:getDimensions()
            local topH = ih - iw
            tallSheets[path] = {
                image = image, fw = iw, topH = topH,
                bottom = love.graphics.newQuad(0, topH, iw, iw, iw, ih),
                top = topH > 0 and love.graphics.newQuad(0, 0, iw, topH, iw, ih) or nil,
            }
        end
    end)
    return tallSheets[path] or nil
end

return autotile
