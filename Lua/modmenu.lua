-- MOD MENÜSÜ (F1): bütün eşyaları listeler; tıkla = seçili miktar kadar envantere al.
--   Sol tık: seçili miktar (üstteki 1 / 10 / 64 / 500 düğmeleri).  Sağ tık: sadece 1.
--   Yazarak ara (isim). Fare tekerleği: kaydır. F1 ya da Esc: kapat.
-- Client'ta istek hosta gider (game.modMenu = false ise host reddeder).
local items = require "items"
local game = require "game"
local utils = require "utils"
local network = require "network"

local modmenu = { open = false, search = "", amount = 10, scroll = 0, tab = "items" }
local AMOUNTS = { 1, 10, 64, 500 }
local COLS, CELL_H, HEADER = 4, 26, 74
local AM_X = 210                -- miktar düğmelerinin başladığı x (sekmelerin sağı)

-- ayarlar sekmesi: { anahtar, başlık, açıklama }. Açık = normal oyun, kapalı = o özellik devre dışı.
local SETTINGS = {
    { "zombies", "Zombie spawn", "Off: no zombies appear (existing ones vanish)" },
    { "animals", "Animal spawn", "Off: no chickens / sheep / pigs appear" },
    { "night", "Day / night cycle", "Off: it is always day" },
    { "hunger", "Hunger & thirst", "Off: food and water never drop" },
    { "death", "Can die", "Off: you take no damage (immortal)" },
}

local names                    -- bütün eşya isimleri (sıralı), bir kez kurulur
local function allNames()
    if names == nil then
        names = {}
        for name in pairs(items.list) do
            names[#names + 1] = name
        end
        table.sort(names)
    end
    return names
end

local shown, shownFor = {}, nil   -- aramaya göre süzülmüş liste (arama değişince yenilenir)
local function filtered()
    if shownFor ~= modmenu.search then
        shownFor = modmenu.search
        shown = {}
        local q = modmenu.search:lower()
        for _, name in ipairs(allNames()) do
            if q == "" or name:find(q, 1, true) then
                shown[#shown + 1] = name
            end
        end
    end
    return shown
end

local function layout()
    local sw, sh = love.graphics.getWidth(), love.graphics.getHeight()
    local w, h = math.min(940, sw - 40), math.min(680, sh - 60)
    local x, y = (sw - w) / 2, (sh - h) / 2
    local cellW = (w - 24) / COLS
    local rows = math.floor((h - HEADER - 12) / CELL_H)
    return x, y, w, h, cellW, rows
end

local function inside(px, py, rx, ry, rw, rh)
    return px >= rx and px < rx + rw and py >= ry and py < ry + rh
end

local function clampScroll()
    local _, _, _, _, _, rows = layout()
    local totalRows = math.ceil(#filtered() / COLS)
    modmenu.scroll = math.max(0, math.min(math.max(0, totalRows - rows), modmenu.scroll))
end

function modmenu.toggle()
    modmenu.open = not modmenu.open
    utils.locked = modmenu.open          -- menü açıkken karakter yürümez / zıplamaz
    pcall(function()
        if love.keyboard and love.keyboard.setKeyRepeat then
            love.keyboard.setKeyRepeat(modmenu.open)
        end
    end)
end

local function give(name, count)
    if network.isClient() then
        network.sendGive(name, count)
    else
        game.giveOrDrop(game.me, name, count)
    end
end

-- true: tıklama menü tarafından tüketildi (açıkken dünyaya tıklanmaz)
function modmenu.mousepressed(mx, my, button)
    if not modmenu.open then
        return false
    end
    local x, y, w, h, cellW, rows = layout()
    -- sekmeler
    for i, tab in ipairs({ "items", "settings" }) do
        if inside(mx, my, x + 12 + (i - 1) * 96, y + 40, 90, 26) then
            modmenu.tab = tab
            return true
        end
    end
    if modmenu.tab == "settings" then
        for i, s in ipairs(SETTINGS) do
            if inside(mx, my, x + 12, y + HEADER + (i - 1) * 40, w - 24, 36) then
                local value = not game.settings[s[1]]
                if network.isClient() then
                    network.sendSetting(s[1], value)
                else
                    game.setSetting(s[1], value)
                end
                return true
            end
        end
        return true
    end
    -- miktar düğmeleri
    for i, a in ipairs(AMOUNTS) do
        if inside(mx, my, x + AM_X + (i - 1) * 64, y + 40, 58, 26) then
            modmenu.amount = a
            return true
        end
    end
    local list = filtered()
    for row = 0, rows - 1 do
        for col = 0, COLS - 1 do
            local i = (modmenu.scroll + row) * COLS + col + 1
            local name = list[i]
            if name and inside(mx, my, x + 12 + col * cellW, y + HEADER + row * CELL_H, cellW - 4, CELL_H - 2) then
                give(name, button == 2 and 1 or modmenu.amount)
                return true
            end
        end
    end
    return true
end

function modmenu.wheel(dy)
    if modmenu.open and modmenu.tab == "items" then
        modmenu.scroll = modmenu.scroll - (dy > 0 and 3 or -3)
        clampScroll()
    end
end

function modmenu.textinput(t)
    if modmenu.open and modmenu.tab == "items" and t and t ~= "" and #modmenu.search < 24 and t:match("^[%w_ ]+$") then
        modmenu.search = modmenu.search .. t:gsub(" ", "_")
        modmenu.scroll = 0
    end
end

function modmenu.keypressed(key)
    if key == "escape" then
        modmenu.toggle()
    elseif key == "backspace" then
        modmenu.search = modmenu.search:sub(1, -2)
        modmenu.scroll = 0
    end
end

function modmenu.draw()
    if not modmenu.open then
        return
    end
    local g = love.graphics
    local x, y, w, h, cellW, rows = layout()
    g.setColor(0, 0, 0, 0.82)
    g.rectangle("fill", x, y, w, h)
    g.setColor(1, 1, 1, 0.6)
    g.rectangle("line", x, y, w, h)
    g.setColor(1, 1, 1)
    g.print("MOD MENU  (F1 / Esc: close)   Left click: take " .. modmenu.amount .. "   Right click: take 1   Wheel: scroll", x + 12, y + 10)
    for i, tab in ipairs({ "items", "settings" }) do
        local bx = x + 12 + (i - 1) * 96
        local on = modmenu.tab == tab
        g.setColor(on and 0.25 or 0.12, on and 0.45 or 0.14, on and 0.6 or 0.16, 1)
        g.rectangle("fill", bx, y + 40, 90, 26)
        g.setColor(1, 1, 1, on and 1 or 0.6)
        g.rectangle("line", bx, y + 40, 90, 26)
        g.printf(tab == "items" and "Items" or "Settings", bx, y + 46, 90, "center")
    end
    if modmenu.tab == "settings" then
        for i, s in ipairs(SETTINGS) do
            local ry = y + HEADER + (i - 1) * 40
            local on = game.settings[s[1]]
            g.setColor(0, 0, 0, 0.5)
            g.rectangle("fill", x + 12, ry, w - 24, 36)
            g.setColor(1, 1, 1, 0.35)
            g.rectangle("line", x + 12, ry, w - 24, 36)
            g.setColor(1, 1, 1)
            g.print(s[2], x + 24, ry + 5)
            g.setColor(1, 1, 1, 0.5)
            g.print(s[3], x + 24, ry + 20)
            g.setColor(on and 0.3 or 0.8, on and 0.8 or 0.3, 0.3)
            g.rectangle("fill", x + w - 100, ry + 6, 64, 24)
            g.setColor(0, 0, 0)
            g.printf(on and "ON" or "OFF", x + w - 100, ry + 11, 64, "center")
        end
        g.setColor(1, 1, 1)
        return
    end
    for i, a in ipairs(AMOUNTS) do
        local bx = x + AM_X + (i - 1) * 64
        g.setColor(modmenu.amount == a and 0.25 or 0.12, modmenu.amount == a and 0.55 or 0.14, modmenu.amount == a and 0.3 or 0.16, 1)
        g.rectangle("fill", bx, y + 40, 58, 26)
        g.setColor(1, 1, 1, modmenu.amount == a and 1 or 0.6)
        g.rectangle("line", bx, y + 40, 58, 26)
        g.printf(tostring(a), bx, y + 46, 58, "center")
    end
    local blink = math.floor(love.timer.getTime() * 2) % 2 == 0
    g.setColor(1, 1, 1, 0.8)
    g.print("Search: " .. modmenu.search .. (blink and "|" or ""), x + AM_X + 4 * 64 + 16, y + 46)

    local list = filtered()
    clampScroll()
    local mx, my = love.mouse.getPosition()
    for row = 0, rows - 1 do
        for col = 0, COLS - 1 do
            local name = list[(modmenu.scroll + row) * COLS + col + 1]
            if name then
                local cx, cy = x + 12 + col * cellW, y + HEADER + row * CELL_H
                if inside(mx, my, cx, cy, cellW - 4, CELL_H - 2) then
                    g.setColor(1, 1, 1, 0.18)
                    g.rectangle("fill", cx, cy, cellW - 4, CELL_H - 2)
                end
                local item = items.list[name]
                g.setColor(item.color[1], item.color[2], item.color[3])
                g.rectangle("fill", cx + 3, cy + 5, 14, 14)
                g.setColor(1, 1, 1)
                g.print(name, cx + 22, cy + 5)
            end
        end
    end
    g.setColor(1, 1, 1, 0.5)
    g.print(#list .. " items", x + w - 90, y + 10)
    g.setColor(1, 1, 1)
end

return modmenu
