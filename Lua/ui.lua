-- Hotbar, envanter paneli ve craft paneli çizimi.
--   Slotlar: 1-8 hotbar (altta), 9-24 TAB ile açılan envanter paneli (hotbar'ın üstünde, 2 sıra).
--   TAB: envanter + soldaki "elle craft" listesi.   E: yakındaki istasyonun kendi craft menüsü.
--   Craft paneli solda: tarif listesi, seçilen tarifin malzemeleri, CRAFT / CANCEL düğmeleri.
local ui = {}

local game = require "game"
local items = require "items"
local registry = require "registry"

ui.open = false        -- envanter paneli (TAB)
ui.picked = nil        -- taşımak için seçilen slot (yoksa nil)
ui.station = nil       -- açık istasyon menüsü: blok ismi ("crafttable" ...), yoksa nil
ui.selected = nil      -- craft listesinde seçili tarif (çıkan eşyanın ismi)
ui.scroll = 0          -- craft listesi kaç satır kaydırıldı
ui.cell = nil          -- açık istasyon menüsünün hücresi { r, c }

local SLOT = 48
local GAP = 4
local COLS = 8

-- ---------------------------------------------------------------- menü durumu

-- TAB: envanteri aç/kapat. İstasyon menüsü açıksa onu kapatıp envanteri açar.
function ui.toggle()
    if ui.station then
        ui.station = nil
        ui.cell = nil
        ui.open = true
    else
        ui.open = not ui.open
    end
    ui.picked = nil
end

-- E: istasyon menüsünü aç (envanter kapanır, ikisi karışmaz). r, c = istasyonun hücresi
function ui.openStation(name, r, c)
    ui.station = name
    ui.cell = r and { r, c } or nil
    ui.open = false
    ui.picked = nil
end

function ui.closeAll()
    ui.station = nil
    ui.cell = nil
    ui.open = false
    ui.picked = nil
end

function ui.cancel()
    ui.picked = nil
end

local function craftVisible()
    return ui.open or ui.station ~= nil
end

-- furnace menüsü: craft listesi yerine furnace'ın slotları; envanter de yanında açık durur
local function furnaceMode()
    return ui.station ~= nil and registry.processors[ui.station] ~= nil and ui.cell ~= nil
end
ui.furnaceMode = furnaceMode

-- sandık menüsü: 18 slot, envanter yanında açık
local function chestMode()
    return ui.station == "chest" and ui.cell ~= nil
end
ui.chestMode = chestMode

local function showInventory()
    return ui.open or furnaceMode() or chestMode()
end

-- açık menünün tarif listesi (envanter: "hand", istasyon: o istasyonun tarifleri)
local listCache, listKey = {}, nil
local function recipeList()
    local key = ui.station or (ui.open and "hand") or nil
    if key == nil then
        return listCache
    end
    if listKey ~= key then
        listKey = key
        listCache = registry.recipesFor(key)
        ui.scroll = 0
        ui.selected = listCache[1] and listCache[1].output or nil
    end
    return listCache
end

local function prettyName(name)
    return (name:gsub("_", " "))
end

-- ---------------------------------------------------------------- yerleşim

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

-- craft paneli: solda, envanter panelinin üstünde (iki panel üst üste binmez)
local function craftRect()
    local _, invTop = panelRect()
    local x, y = 8, 66
    return x, y, 420, math.max(220, invTop - 8 - y)
end

local ROW = 24

-- liste: sol sütun. Dönüş: x, y, genişlik, görünen satır sayısı
local function listRect()
    local px, py, pw, ph = craftRect()
    return px + 8, py + 34, 188, math.floor((ph - 44) / ROW)
end

-- detay: sağ sütun (x, y, genişlik, yükseklik)
local function detailRect()
    local px, py, pw, ph = craftRect()
    return px + 204, py + 34, pw - 212, ph - 42
end

local function buttonRects()
    local dx, dy, dw, dh = detailRect()
    local by = dy + dh - 30
    return { dx, by, 110, 28 }, { dx + 118, by, 84, 28 }      -- CRAFT, CANCEL
end

local function inside(x, y, rx, ry, rw, rh)
    return x >= rx and x < rx + rw and y >= ry and y < ry + rh
end

-- mouse (x, y) hangi slotun üstünde? (yoksa nil)
function ui.slotAt(x, y)
    local count = showInventory() and game.slotCount or game.hotbarSize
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
    if showInventory() then
        local px, py, pw, ph = panelRect()
        if inside(x, y, px, py, pw, ph) then
            return true
        end
    end
    if craftVisible() then
        local px, py, pw, ph = craftRect()
        if inside(x, y, px, py, pw, ph) then
            return true
        end
    end
    local hx, hy = hotbarOrigin()
    local width = COLS * SLOT + (COLS - 1) * GAP
    return x >= hx and x < hx + width and y >= hy and y < hy + SLOT
end

-- ---------------------------------------------------------------- tıklama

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

-- seçili tarif şu an yapılabilir mi? (iş yoksa, malzeme varsa, çıkan eşya sığıyorsa)
local function selectedState()
    local r = ui.selected and registry.recipes[ui.selected]
    if r == nil then
        return nil
    end
    if game.hud.job then
        return r, false, "busy"
    end
    local ok, why = game.canCraft(game.hud.slots, r)
    return r, ok, why
end

-- Craft panelinde sol tık. Yapılacak işi döndürür:
--   "craft", çıkanEşya, istasyon   -> CRAFT'a basıldı (istasyon: "hand" ya da blok ismi)
--   "cancel"                       -> CANCEL'a basıldı
--   nil                            -> liste seçimi değişti ya da boş yere tıklandı
function ui.craftClick(x, y)
    if not craftVisible() or furnaceMode() or chestMode() then
        return nil
    end
    local list = recipeList()
    local px, py, pw, ph = craftRect()
    if not inside(x, y, px, py, pw, ph) then
        return nil
    end

    local lx, ly, lw, rows = listRect()
    if inside(x, y, lx, ly, lw, rows * ROW) then
        local i = ui.scroll + math.floor((y - ly) / ROW) + 1
        if list[i] then
            ui.selected = list[i].output
        end
        return nil
    end

    local craftBtn, cancelBtn = buttonRects()
    if inside(x, y, craftBtn[1], craftBtn[2], craftBtn[3], craftBtn[4]) then
        local r, ok = selectedState()
        if r and ok then
            return "craft", r.output, ui.station or "hand"
        end
    elseif inside(x, y, cancelBtn[1], cancelBtn[2], cancelBtn[3], cancelBtn[4]) and game.hud.job then
        return "cancel"
    end
    return nil
end

-- fare tekerleği: craft listesini kaydır
function ui.wheel(dy, x, y)
    if not craftVisible() or furnaceMode() or chestMode() then
        return
    end
    local list = recipeList()
    local lx, ly, lw, rows = listRect()
    if inside(x, y, lx, ly, lw, rows * ROW) then
        local maxScroll = math.max(0, #list - rows)
        ui.scroll = math.max(0, math.min(maxScroll, ui.scroll - (dy > 0 and 3 or -3)))
    end
end

-- ---------------------------------------------------------------- çizim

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
    local maxHp = v and v.max or game.maxHpOf(game.me)
    local hp = v and (v.dead and 0 or math.ceil(v.hp - 0.001)) or maxHp
    local fraction = math.max(0, math.min(1, hp / maxHp))
    local x, y, w, h = 12, 12, 200, 18
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", x - 2, y - 2, w + 4, h + 4)
    love.graphics.setColor(1 - fraction * 0.8, 0.15 + fraction * 0.7, 0.15)
    love.graphics.rectangle("fill", x, y, w * fraction, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("HP " .. hp .. "/" .. maxHp, x + 6, y + 2)
    -- açlık (turuncu) ve susuzluk (mavi) çubukları
    local food, water = game.hud.food or 100, game.hud.water or 100
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", x - 2, y + 22, w + 4, 22)
    love.graphics.setColor(0.9, 0.55, 0.15)
    love.graphics.rectangle("fill", x, y + 24, w * food / 100, 8)
    love.graphics.setColor(0.3, 0.55, 1)
    love.graphics.rectangle("fill", x, y + 34, w * water / 100, 8)
    love.graphics.setColor(1, 1, 1, 0.85)
    local armor = game.hud.armor and (" | " .. game.hud.armor) or ""
    love.graphics.print(game.timeText() .. armor .. (game.hud.sleeping and "  Zzz..." or ""), x + 6, y + 48)
    if food <= 0 or water <= 0 then
        love.graphics.setColor(1, 0.3, 0.3)
        love.graphics.print(food <= 0 and "STARVING!" or "DEHYDRATED!", x + 6, y + 64)
    end
    if v and v.dead then
        love.graphics.setColor(0.6, 0, 0, 0.35)
        love.graphics.rectangle("fill", 0, 0, love.graphics.getWidth(), love.graphics.getHeight())
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf("You died - respawning...\nYour items are in a grave where you died (left click it to get them back).", 0, love.graphics.getHeight() / 2 - 16,
            love.graphics.getWidth(), "center")
    end
end

-- craft sürerken can çubuğunun altında küçük ilerleme çubuğu (menü kapalıyken de görünür)
local function drawJobHud()
    local output, fraction = game.jobProgress()
    if output == nil then
        return
    end
    local x, y, w = 12, 36, 200
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", x - 2, y - 2, w + 4, 22)
    love.graphics.setColor(0.3, 0.7, 1)
    love.graphics.rectangle("fill", x, y + 10, w * fraction, 8)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Crafting " .. prettyName(output), x + 2, y - 1)
end

-- eşyanın kısa özelliği (listede seçilince altında görünür)
local function statsLine(item)
    if item.attack then
        return string.format("Damage %d   Range %.1f cells", item.attack.damage, item.attack.range / 32)
    elseif item.ranged then
        return string.format("Damage %d   Range %d cells", item.ranged.damage, math.floor(item.ranged.range / 32))
    elseif item.strength and item.durability then
        return string.format("Strength %d   Durability %d", item.strength, item.durability)
    elseif item.bonus then
        return "+" .. item.bonus .. " max HP"
    elseif item.heal then
        return "Heals " .. item.heal .. " HP"
    elseif item.places and registry.stations[item.places] then
        return "Craft station (place it, press E)"
    elseif item.places then
        return "Placeable block"
    end
    return ""
end

local function drawButton(rect, label, enabled)
    love.graphics.setColor(enabled and 0.2 or 0.15, enabled and 0.55 or 0.15, enabled and 0.25 or 0.15, 0.9)
    love.graphics.rectangle("fill", rect[1], rect[2], rect[3], rect[4])
    love.graphics.setColor(1, 1, 1, enabled and 1 or 0.35)
    love.graphics.rectangle("line", rect[1], rect[2], rect[3], rect[4])
    love.graphics.printf(label, rect[1], rect[2] + 7, rect[3], "center")
end

local function drawCraftPanel()
    local list = recipeList()
    local px, py, pw, ph = craftRect()
    love.graphics.setColor(0, 0, 0, 0.55)
    love.graphics.rectangle("fill", px, py, pw, ph)
    love.graphics.setColor(1, 1, 1)
    local title = ui.station and registry.stations[ui.station] and registry.stations[ui.station].title or "Crafting (hands)"
    love.graphics.print(title, px + 8, py + 8)
    love.graphics.setColor(1, 1, 1, 0.35)
    love.graphics.print(ui.station and "E / ESC: close" or "E near a station: its menu", px + pw - 150, py + 8)

    -- liste
    local mx, my = -1, -1
    if love.mouse then
        mx, my = love.mouse.getPosition()
    end
    local lx, ly, lw, rows = listRect()
    for row = 1, rows do
        local recipe = list[ui.scroll + row]
        if recipe == nil then
            break
        end
        local item = items.list[recipe.output]
        local ry = ly + (row - 1) * ROW
        local can = game.canCraft(game.hud.slots, recipe)
        if recipe.output == ui.selected then
            love.graphics.setColor(1, 1, 0, 0.25)
            love.graphics.rectangle("fill", lx, ry, lw, ROW - 2)
        elseif inside(mx, my, lx, ry, lw, ROW - 2) then
            love.graphics.setColor(1, 1, 1, 0.12)
            love.graphics.rectangle("fill", lx, ry, lw, ROW - 2)
        end
        love.graphics.setColor(item.color[1], item.color[2], item.color[3], can and 1 or 0.4)
        love.graphics.rectangle("fill", lx + 3, ry + 4, 14, 14)
        love.graphics.setColor(1, 1, 1, can and 1 or 0.45)
        love.graphics.print(prettyName(recipe.output), lx + 24, ry + 4)
    end
    if #list > rows then
        local top = ly + (ui.scroll / #list) * rows * ROW
        love.graphics.setColor(1, 1, 1, 0.3)
        love.graphics.rectangle("fill", lx + lw + 2, top, 3, rows / #list * rows * ROW)
    end

    -- seçilen tarifin ayrıntısı
    local dx, dy, dw, dh = detailRect()
    local r, ok, why = selectedState()
    if r == nil then
        love.graphics.setColor(1, 1, 1, 0.5)
        love.graphics.print("No recipe here", dx, dy)
        return
    end
    local item = items.list[r.output]
    love.graphics.setColor(item.color)
    love.graphics.rectangle("fill", dx, dy, 22, 22)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print(prettyName(r.output), dx + 30, dy + 4)
    love.graphics.setColor(1, 1, 1, 0.6)
    love.graphics.print(statsLine(item), dx, dy + 28)
    love.graphics.print(string.format("Makes x%d   Time %s s", r.yield, tostring(r.time)), dx, dy + 46)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Needs:", dx, dy + 68)
    for i, input in ipairs(r.inputs) do
        local have = game.countItem(game.hud.slots, input.item)
        if have >= input.count then
            love.graphics.setColor(0.5, 1, 0.5)
        else
            love.graphics.setColor(1, 0.45, 0.45)
        end
        love.graphics.print(string.format("%s   %d / %d", prettyName(input.item), have, input.count), dx + 8, dy + 68 + i * 17)
    end

    -- ilerleme + düğmeler
    local craftBtn, cancelBtn = buttonRects()
    local output, fraction = game.jobProgress()
    if output then
        love.graphics.setColor(0, 0, 0, 0.6)
        love.graphics.rectangle("fill", dx, craftBtn[2] - 26, dw, 14)
        love.graphics.setColor(0.3, 0.7, 1)
        love.graphics.rectangle("fill", dx, craftBtn[2] - 26, dw * fraction, 14)
        love.graphics.setColor(1, 1, 1)
        love.graphics.print("Crafting " .. prettyName(output), dx + 4, craftBtn[2] - 26)
    elseif why == "yer yok" then
        love.graphics.setColor(1, 0.45, 0.45)
        love.graphics.print("Inventory full", dx, craftBtn[2] - 22)
    end
    drawButton(craftBtn, "CRAFT", ok)
    if output then
        drawButton(cancelBtn, "CANCEL", true)
    end
end

-- ---------------------------------------------------------------- furnace paneli

-- giriş, yakıt, çıkış kutuları (x, y, genişlik, yükseklik)
local BOX = 64
local function furnaceBoxes()
    local px, py = craftRect()
    local proc = registry.processors[ui.station or ""]
    local boxes = {
        input = { px + 30, py + 56, BOX, BOX },
        output = { px + 326, py + 108, BOX, BOX },
    }
    if proc and proc.fuel then
        boxes.fuel = { px + 30, py + 160, BOX, BOX }
    end
    return boxes
end

-- açık furnace'ın ekrandaki durumu (host: doğrudan, client: hostun yolladığı)
local function furnaceData()
    local f = game.hud.furnace
    if f and ui.cell and f.r == ui.cell[1] and f.c == ui.cell[2] then
        return f
    end
    return { progress = 0, input = { count = 0 }, fuel = { count = 0 }, output = { count = 0 } }
end

-- Furnace menüsünde tıklama. Yapılacak işi döndürür:
--   "put", slot, miktar   -> envanter slotundaki eşyayı furnace'a koy (miktar 1: sağ tık, 0: yığının tamamı)
--   "take", parça         -> furnace slotundakini envantere al ("input" | "fuel" | "output")
--   nil
function ui.furnaceClick(x, y, button)
    if not furnaceMode() then
        return nil
    end
    for part, b in pairs(furnaceBoxes()) do
        if inside(x, y, b[1], b[2], b[3], b[4]) then
            if button == 1 then
                return "take", part
            end
            return nil
        end
    end
    local slot = ui.slotAt(x, y)
    local s = slot and game.hud.slots[slot]
    if s and s.item then
        return "put", slot, button == 2 and 1 or 0
    end
    return nil
end

-- ---------------------------------------------------------------- sandık paneli
local CB = 56
local function chestBoxes()
    local px, py = craftRect()
    local boxes = {}
    for i = 1, 18 do
        local col, row = (i - 1) % 6, math.floor((i - 1) / 6)
        boxes[i] = { px + 20 + col * (CB + 8), py + 40 + row * (CB + 8), CB, CB }
    end
    return boxes
end

local function chestData()
    local ch = game.hud.chest
    if ch and ui.cell and ch.r == ui.cell[1] and ch.c == ui.cell[2] then
        return ch
    end
    local slots = {}
    for i = 1, 18 do
        slots[i] = { count = 0 }
    end
    return { slots = slots }
end

-- Sandık menüsünde tıklama:
--   "take", index, miktar  -> sandık slotunu envantere al (sol: hepsi, sağ: 1 tane)
--   "put", slot, miktar    -> envanter slotunu sandığa koy (sol: hepsi, sağ: 1 tane)
function ui.chestClick(x, y, button)
    if not chestMode() then
        return nil
    end
    local data = chestData()
    for i, b in ipairs(chestBoxes()) do
        if inside(x, y, b[1], b[2], b[3], b[4]) then
            if data.slots[i].item then
                return "take", i, button == 2 and 1 or 0
            end
            return nil
        end
    end
    local slot = ui.slotAt(x, y)
    local s = slot and game.hud.slots[slot]
    if s and s.item then
        return "put", slot, button == 2 and 1 or 0
    end
    return nil
end

local function drawChestPanel()
    local px, py, pw, ph = craftRect()
    local data = chestData()
    love.graphics.setColor(0, 0, 0, 0.55)
    love.graphics.rectangle("fill", px, py, pw, ph)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Chest", px + 8, py + 8)
    love.graphics.setColor(1, 1, 1, 0.35)
    love.graphics.print("E / ESC: close", px + pw - 100, py + 8)
    for i, b in ipairs(chestBoxes()) do
        local slot = data.slots[i]
        love.graphics.setColor(0, 0, 0, 0.6)
        love.graphics.rectangle("fill", b[1], b[2], b[3], b[4])
        love.graphics.setColor(1, 1, 1, 0.5)
        love.graphics.rectangle("line", b[1], b[2], b[3], b[4])
        local item = slot.item and items.list[slot.item]
        if item then
            love.graphics.setColor(item.color)
            love.graphics.rectangle("fill", b[1] + 12, b[2] + 6, 32, 32)
            love.graphics.setColor(1, 1, 1)
            love.graphics.print(item.label, b[1] + 4, b[2] + 40)
            local text = tostring(slot.count)
            love.graphics.print(text, b[1] + b[3] - 4 - 7 * #text, b[2] + 40)
        end
    end
    love.graphics.setColor(1, 1, 1, 0.55)
    love.graphics.printf("Click an inventory item: put it in (right click: 1).\nClick a chest slot: take it (right click: 1).\nAnyone can open it.",
        px + 8, py + 240, pw - 16, "left")
end

local function drawBox(b, label, slot)
    love.graphics.setColor(1, 1, 1, 0.8)
    love.graphics.print(label, b[1], b[2] - 18)
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", b[1], b[2], b[3], b[4])
    love.graphics.setColor(1, 1, 1, 0.6)
    love.graphics.rectangle("line", b[1], b[2], b[3], b[4])
    local item = slot.item and items.list[slot.item]
    if item then
        love.graphics.setColor(item.color)
        love.graphics.rectangle("fill", b[1] + 16, b[2] + 8, 32, 32)
        love.graphics.setColor(1, 1, 1)
        love.graphics.print(item.label, b[1] + 4, b[2] + 44)
        local text = tostring(slot.count)
        love.graphics.print(text, b[1] + b[3] - 4 - 7 * #text, b[2] + 44)
    end
end

local function drawFurnacePanel()
    local px, py, pw, ph = craftRect()
    local f = furnaceData()
    local st = ui.station
    local proc = registry.processors[st]
    local rules = registry.processing[st] or {}
    love.graphics.setColor(0, 0, 0, 0.55)
    love.graphics.rectangle("fill", px, py, pw, ph)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print(registry.stations[st].title, px + 8, py + 8)
    love.graphics.setColor(1, 1, 1, 0.35)
    love.graphics.print("E / ESC: close", px + pw - 100, py + 8)

    local boxes = furnaceBoxes()
    drawBox(boxes.input, "Input", f.input)
    if boxes.fuel then
        drawBox(boxes.fuel, "Fuel (" .. prettyName(proc.fuel) .. ")", f.fuel)
    end
    drawBox(boxes.output, "Output", f.output)

    -- ilerleme çubuğu ve durum
    local rule = f.input.item and rules[f.input.item]
    local bx, by, bw = px + 120, py + 116, 190
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", bx, by, bw, 14)
    love.graphics.setColor(1, 0.6, 0.15)
    love.graphics.rectangle("fill", bx, by, bw * f.progress, 14)
    love.graphics.setColor(1, 1, 1, 0.6)
    love.graphics.rectangle("line", bx, by, bw, 14)

    local status, color = "Put something in the Input slot", { 1, 1, 1, 0.6 }
    if rule then
        status = rule.inCount .. "x " .. prettyName(f.input.item) .. " -> " .. rule.yield .. "x " .. prettyName(rule.output)
        color = { 1, 1, 1, 0.9 }
        if (f.input.count or 0) < rule.inCount then
            status, color = "Needs " .. rule.inCount .. " " .. prettyName(f.input.item), { 1, 0.45, 0.45 }
        elseif proc.fuel and (f.fuel.item ~= proc.fuel or f.fuel.count < rule.fuel) then
            status, color = "Needs " .. rule.fuel .. " " .. prettyName(proc.fuel) .. " per batch", { 1, 0.45, 0.45 }
        elseif f.output.item and (f.output.item ~= rule.output or f.output.count + rule.yield > items.list[rule.output].stack) then
            status, color = "Output is full: take it out", { 1, 0.45, 0.45 }
        end
    elseif f.input.item then
        status, color = "Cannot process this", { 1, 0.45, 0.45 }
    end
    love.graphics.setColor(color)
    love.graphics.printf(status, bx - 10, by - 24, bw + 20, "center")

    -- yardım ve işlenebilenler
    local lines = {}
    for input, rl in pairs(rules) do
        lines[#lines + 1] = rl.inCount .. " " .. input .. " -> " .. rl.output
    end
    table.sort(lines)
    love.graphics.setColor(1, 1, 1, 0.55)
    love.graphics.printf("Click an item in your inventory: put it in (right click: just 1).\n"
        .. "Click Input / Fuel / Output: take everything out.\n"
        .. "It keeps working while you are away, and anyone can take from it.\n\n"
        .. "Recipes: " .. table.concat(lines, ",  "), px + 8, py + 236, pw - 16, "left")
end

-- yakında istasyon varsa ve menü kapalıysa küçük ipucu
local function drawStationHint()
    if craftVisible() then
        return
    end
    local name = game.nearestStation(game.players[game.me])
    if name and registry.stations[name] then
        love.graphics.setColor(1, 1, 1, 0.85)
        love.graphics.printf("[E] " .. registry.stations[name].title, 0,
            love.graphics.getHeight() - SLOT - 36, love.graphics.getWidth(), "center")
    end
end

ui.info = nil      -- sağ üst köşe bilgisi (ping / oyuncu sayısı), main.lua yazar

function ui.draw()
    drawHealth()
    if ui.info and ui.info ~= "" then
        love.graphics.setColor(1, 1, 1, 0.6)
        love.graphics.printf(ui.info, 0, 6, love.graphics.getWidth() - 10, "right")
    end
    drawJobHud()
    local mx, my = -1, -1
    if love.mouse then
        mx, my = love.mouse.getPosition()
    end
    local hovered = ui.slotAt(mx, my)

    if furnaceMode() then
        drawFurnacePanel()
    elseif chestMode() then
        drawChestPanel()
    elseif craftVisible() then
        drawCraftPanel()
    end
    if showInventory() then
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
    drawStationHint()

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
