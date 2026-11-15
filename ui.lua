-- Hotbar ve envanter paneli çizimi (şimdilik sadece görünüm).
-- Slotlar: 1-8 hotbar (altta), 9-24 E ile açılan panel (hotbar'ın üstünde, 2 sıra).
local ui = {}

local game = require "game"
local items = require "items"

ui.open = false
ui.picked = nil    -- taşımak için seçilen slot (yoksa nil)

local SLOT = 48
local GAP = 4
local COLS = 8

function ui.toggle()
    ui.open = not ui.open
    ui.picked = nil
end

function ui.cancel()
    ui.picked = nil
end

-- Slota sol tık. Yapılacak işi döndürür:
--   "select", slot  -> hotbar slotunu seç (panel kapalıyken hotbar'a tıklandı)
--   "move", a, b    -> a slotunu b slotuna taşı (panel açıkken iki tıklama)
--   nil             -> sadece seçim durumu değişti
function ui.click(slot)
    if not ui.open then
        if slot <= COLS then
            return "select", slot
        end
        return nil
    end
    if ui.picked == nil then
        local s = game.hud.slots[slot]
        if s and s.item then
            ui.picked = slot
        end
        return nil
    end
    if ui.picked == slot then
        ui.picked = nil
        return nil
    end
    local from = ui.picked
    ui.picked = nil
    return "move", from, slot
end

local function hotbarOrigin()
    local width = COLS * SLOT + (COLS - 1) * GAP
    return (love.graphics.getWidth() - width) / 2, love.graphics.getHeight() - SLOT - 8
end

-- i. slotun sol üst köşesi
function ui.slotPosition(i)
    local hx, hy = hotbarOrigin()
    if i <= COLS then
        return hx + (i - 1) * (SLOT + GAP), hy
    end
    local k = i - COLS - 1
    local row = math.floor(k / COLS)       -- 0: hotbar'ın hemen üstü, 1: onun üstü
    local col = k % COLS
    return hx + col * (SLOT + GAP), hy - 10 - SLOT - row * (SLOT + GAP)
end

local function panelRect()
    local hx, hy = hotbarOrigin()
    local width = COLS * SLOT + (COLS - 1) * GAP
    local top = hy - 10 - SLOT - (SLOT + GAP) - 26
    return hx - 8, top, width + 16, (hy - 4) - top
end

-- mouse (x, y) hangi slotun üstünde? (yoksa nil)
function ui.slotAt(x, y)
    local count = ui.open and game.slotCount or game.hotbarSize
    for i = 1, count do
        local sx, sy = ui.slotPosition(i)
        if x >= sx and x < sx + SLOT and y >= sy and y < sy + SLOT then
            return i
        end
    end
    return nil
end

-- mouse arayüzün üstünde mi? (üstündeyse dünyaya tıklanmaz)
function ui.overUi(x, y)
    if ui.slotAt(x, y) then
        return true
    end
    if ui.open then
        local px, py, pw, ph = panelRect()
        if x >= px and x < px + pw and y >= py and y < py + ph then
            return true
        end
    end
    local hx, hy = hotbarOrigin()
    local width = COLS * SLOT + (COLS - 1) * GAP
    return x >= hx and x < hx + width and y >= hy and y < hy + SLOT
end

local function drawSlot(i, selected, hovered)
    local x, y = ui.slotPosition(i)
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", x, y, SLOT, SLOT)
    if hovered then
        love.graphics.setColor(1, 1, 1, 0.15)
        love.graphics.rectangle("fill", x, y, SLOT, SLOT)
    end
    if ui.picked == i then
        love.graphics.setColor(0.3, 0.9, 1)
    elseif selected then
        love.graphics.setColor(1, 1, 0)
    else
        love.graphics.setColor(1, 1, 1, 0.4)
    end
    love.graphics.rectangle("line", x, y, SLOT, SLOT)

    if i <= COLS then
        love.graphics.setColor(1, 1, 1, 0.5)
        love.graphics.print(tostring(i), x + SLOT - 10, y + 2)
    end

    local s = game.hud.slots[i]
    local item = s and s.item and items.list[s.item]
    if item then
        love.graphics.setColor(item.color)
        love.graphics.rectangle("fill", x + 10, y + 6, 24, 24)
        love.graphics.setColor(1, 1, 1)
        love.graphics.print(item.label, x + 3, y + 31)
        if s.count > 1 then
            local text = tostring(s.count)
            love.graphics.print(text, x + SLOT - 4 - 7 * #text, y + 31)
        end
        if item.durability then
            local fraction = math.min(1, (s.durability or 0) / item.durability)
            love.graphics.setColor(1 - fraction, fraction, 0.1)
            love.graphics.rectangle("fill", x + 4, y + SLOT - 5, (SLOT - 8) * fraction, 3)
        end
    end
end

-- sol üstte can çubuğu; ölünce ekran kızarır
local function drawHealth()
    local v = game.vitals[game.me]
    local hp = v and (v.dead and 0 or math.ceil(v.hp - 0.001)) or game.maxHealth
    local fraction = math.max(0, math.min(1, hp / game.maxHealth))
    local x, y, w, h = 12, 12, 200, 18
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", x - 2, y - 2, w + 4, h + 4)
    love.graphics.setColor(1 - fraction * 0.8, 0.15 + fraction * 0.7, 0.15)
    love.graphics.rectangle("fill", x, y, w * fraction, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("HP " .. hp .. "/" .. game.maxHealth, x + 6, y + 2)
    if v and v.dead then
        love.graphics.setColor(0.6, 0, 0, 0.35)
        love.graphics.rectangle("fill", 0, 0, love.graphics.getWidth(), love.graphics.getHeight())
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf("You died - respawning...", 0, love.graphics.getHeight() / 2 - 8,
            love.graphics.getWidth(), "center")
    end
end

function ui.draw()
    drawHealth()
    local mx, my = -1, -1
    if love.mouse then
        mx, my = love.mouse.getPosition()
    end
    local hovered = ui.slotAt(mx, my)

    if ui.open then
        local px, py, pw, ph = panelRect()
        love.graphics.setColor(0, 0, 0, 0.45)
        love.graphics.rectangle("fill", px, py, pw, ph)
        love.graphics.setColor(1, 1, 1)
        love.graphics.print("Inventory", px + 8, py + 6)
        for i = COLS + 1, game.slotCount do
            drawSlot(i, false, hovered == i)
        end
    end
    for i = 1, COLS do
        drawSlot(i, game.hud.selected == i, hovered == i)
    end

    -- taşınmak üzere seçilen eşya fareyi takip eder
    local s = ui.picked and game.hud.slots[ui.picked]
    local item = s and s.item and items.list[s.item]
    if item then
        love.graphics.setColor(item.color)
        love.graphics.rectangle("fill", mx + 8, my + 8, 20, 20)
        love.graphics.setColor(1, 1, 1)
        love.graphics.print(item.label, mx + 8, my + 28)
    end
    love.graphics.setColor(1, 1, 1)
end

return ui
