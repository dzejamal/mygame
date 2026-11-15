-- Kamera: oyuncuyu yumuşak takip eder, harita kenarlarında durur.
-- Ekran koordinatı (fare) <-> dünya koordinatı (piksel) çevirisi de buradan yapılır.
local camera = {}

local world = require "world"

camera.x = 0         -- görüşün merkezi (dünya pikseli)
camera.y = 0
camera.smooth = 6    -- büyük sayı = daha sıkı takip, küçük sayı = daha yumuşak/gecikmeli

local ready = false  -- ilk hedefte kamera oraya sıçrar (haritanın solundan kayarak gelmesin)

-- merkezi, görüş dünyanın dışına taşmayacak şekilde sınırla
local function clamp(cx, cy)
    local w, h = love.graphics.getWidth(), love.graphics.getHeight()
    local worldW, worldH = world.cols * world.size, world.rows * world.size
    if worldW <= w then
        cx = worldW / 2
    else
        cx = math.max(w / 2, math.min(worldW - w / 2, cx))
    end
    if worldH <= h then
        cy = worldH / 2
    else
        cy = math.max(h / 2, math.min(worldH - h / 2, cy))
    end
    return cx, cy
end

-- hedefin (oyuncunun) merkezi: (tx, ty). Hedef yoksa (nil) kamera yerinde kalır.
function camera.update(dt, tx, ty)
    if tx == nil then
        return
    end
    if not ready then
        camera.x, camera.y = tx, ty
        ready = true
    else
        -- kare hızından bağımsız yumuşatma: 1 - e^(-k*dt)
        local f = 1 - math.exp(-camera.smooth * dt)
        camera.x = camera.x + (tx - camera.x) * f
        camera.y = camera.y + (ty - camera.y) * f
    end
    camera.x, camera.y = clamp(camera.x, camera.y)
end

-- bir sonraki güncellemede kamera hedefe yumuşatmadan sıçrasın (ışınlanma, yeniden doğma)
function camera.snap()
    ready = false
end

-- ekranın sol üst köşesinin dünya koordinatı (tam piksel: karolar arasında çizgi oluşmasın)
function camera.origin()
    local w, h = love.graphics.getWidth(), love.graphics.getHeight()
    return math.floor(camera.x - w / 2 + 0.5), math.floor(camera.y - h / 2 + 0.5)
end

-- ekran koordinatını (fare) dünya koordinatına çevir
function camera.toWorld(sx, sy)
    local ox, oy = camera.origin()
    return sx + ox, sy + oy
end

-- dünyayı çizmeden önce çağır, sonra camera.stop()
function camera.start()
    local ox, oy = camera.origin()
    love.graphics.push()
    love.graphics.translate(-ox, -oy)
end

function camera.stop()
    love.graphics.pop()
end

return camera
