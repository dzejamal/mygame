-- Ana menü: terminalden argüman verilmeden açılınca görünür. Host ya da Join seç, takma adını yaz, başla.
-- Son girdiğin değerler hatırlanır (menu.txt). Bağlantı koparsa / reddedilirse bu menüye mesajla dönülür.
local utils = require "utils"
local menu = {}

menu.mode = "host"        -- "host" | "join"
menu.nick = ""
menu.map = "world"
menu.ip = ""
menu.focus = 1            -- 1: takma ad, 2: harita (host) ya da IP (join)
menu.message = nil
menu.messageIsError = true
local blink = 0

local PREFS = "menu.txt"
local MESSAGE_FILE = "menu_msg.txt"

local function fs()
    return love.filesystem
end

-- ---- hatırlama / mesaj dosyaları ----------------------------------------------------------------------
local function readPrefs()
    pcall(function()
        if fs() and fs().getInfo(PREFS) then
            local text = fs().read(PREFS)
            if type(text) == "string" then
                local lines = utils.split(text, "\n")
                if lines[1] == "host" or lines[1] == "join" then
                    menu.mode = lines[1]
                end
                menu.nick = (lines[2] or ""):sub(1, 16)
                if (lines[3] or "") ~= "" then
                    menu.map = lines[3]:sub(1, 16)
                end
                menu.ip = (lines[4] or ""):sub(1, 40)
            end
        end
    end)
end

local function writePrefs()
    pcall(function()
        if fs() then
            fs().write(PREFS, menu.mode .. "\n" .. menu.nick .. "\n" .. menu.map .. "\n" .. menu.ip)
        end
    end)
end

-- Oyundan menüye dönüş için: mesajı dosyaya yaz (love.event.quit("restart") sonrası menü okur).
function menu.writeMessage(text)
    pcall(function()
        if fs() then
            fs().write(MESSAGE_FILE, (text or "") .. "\n")
        end
    end)
end

-- Varsa mesajı okuyup siler. Dosya yoksa nil; boş mesajlı dosya varsa "" döner (menüyü zorla aç).
function menu.takeMessage()
    local result = nil
    pcall(function()
        if fs() and fs().getInfo(MESSAGE_FILE) then
            result = (fs().read(MESSAGE_FILE) or ""):gsub("%s+$", "")
            if fs().remove then
                fs().remove(MESSAGE_FILE)
            else
                fs().write(MESSAGE_FILE, "")
            end
        end
    end)
    return result
end

function menu.load(message)
    readPrefs()
    menu.message = (message ~= nil and message ~= "") and message or nil
    menu.messageIsError = true
    menu.focus = (menu.nick == "") and 1 or 2
    pcall(function()
        if love.keyboard and love.keyboard.setKeyRepeat then
            love.keyboard.setKeyRepeat(true)
        end
    end)
end

function menu.update(dt)
    blink = (blink + dt) % 1
end

-- ---- yerleşim ---------------------------------------------------------------------------------------------
local function layout()
    local w = love.graphics.getWidth()
    local cx = w / 2
    local boxW = 360
    local x = cx - boxW / 2
    return {
        x = x, w = boxW,
        hostBtn = { x, 170, boxW / 2 - 6, 44 },
        joinBtn = { cx + 6, 170, boxW / 2 - 6, 44 },
        nick = { x, 262, boxW, 40 },
        second = { x, 342, boxW, 40 },
        start = { x, 420, boxW, 50 },
    }
end

local function inside(px, py, r)
    return px >= r[1] and px <= r[1] + r[3] and py >= r[2] and py <= r[2] + r[4]
end

-- ---- giriş ---------------------------------------------------------------------------------------------------
local function activeField()
    if menu.focus == 1 then
        return "nick"
    end
    return menu.mode == "host" and "map" or "ip"
end

function menu.textinput(t)
    if t == nil or t == "" then
        return
    end
    local field = activeField()
    for ch in t:gmatch(".") do
        local value = menu[field]
        if field == "ip" then
            if ch:match("[%w%.%-:]") and #value < 40 then
                menu.ip = value .. ch
            end
        elseif ch:match("[%w_]") and #value < 16 then
            menu[field] = value .. ch
        end
    end
    menu.message = nil
end

-- Başlat: geçerliyse role, takma ad, üçüncü değer (harita / IP) döner. Geçersizse mesaj koyar, nil döner.
function menu.submit()
    if not utils.validName(menu.nick) then
        menu.message = "Nickname: 1-16 characters, letters / digits / underscore only"
        menu.focus = 1
        return nil
    end
    local role, third
    if menu.mode == "host" then
        if not utils.validName(menu.map) then
            menu.message = "Map name: 1-16 characters, letters / digits / underscore only"
            menu.focus = 2
            return nil
        end
        role, third = "host", menu.map
    else
        local network = require "network"
        local host, port = network.parseAddress(menu.ip)
        if host == nil or menu.ip == "" then
            menu.message = menu.ip == "" and "Enter the host's IP address (for example its Tailscale IP: 100.x.y.z)" or port
            menu.focus = 2
            return nil
        end
        role, third = "client", menu.ip
    end
    writePrefs()
    menu.message = nil
    return role, menu.nick, third
end

function menu.keypressed(key)
    if key == "escape" then
        return "quit"
    elseif key == "tab" or key == "down" or key == "up" then
        menu.focus = menu.focus == 1 and 2 or 1
    elseif key == "left" or key == "right" then
        menu.mode = menu.mode == "host" and "join" or "host"
    elseif key == "backspace" then
        local field = activeField()
        menu[field] = menu[field]:sub(1, -2)
        menu.message = nil
    elseif key == "return" or key == "kpenter" then
        if menu.focus == 1 then
            menu.focus = 2
            if menu.nick ~= "" and ((menu.mode == "host" and menu.map ~= "") or (menu.mode == "join" and menu.ip ~= "")) then
                return menu.submit()
            end
            return nil
        end
        return menu.submit()
    end
    return nil
end

function menu.mousepressed(x, y, button)
    if button ~= 1 then
        return nil
    end
    local l = layout()
    if inside(x, y, l.hostBtn) then
        menu.mode = "host"
    elseif inside(x, y, l.joinBtn) then
        menu.mode = "join"
    elseif inside(x, y, l.nick) then
        menu.focus = 1
    elseif inside(x, y, l.second) then
        menu.focus = 2
    elseif inside(x, y, l.start) then
        return menu.submit()
    end
    return nil
end

-- ---- çizim ---------------------------------------------------------------------------------------------------
local function button(r, text, active)
    love.graphics.setColor(active and 0.25 or 0.12, active and 0.5 or 0.14, active and 0.3 or 0.16, 1)
    love.graphics.rectangle("fill", r[1], r[2], r[3], r[4])
    love.graphics.setColor(1, 1, 1, active and 1 or 0.5)
    love.graphics.rectangle("line", r[1], r[2], r[3], r[4])
    love.graphics.print(text, r[1] + 14, r[2] + r[4] / 2 - 7)
end

local function field(r, label, value, focused)
    love.graphics.setColor(1, 1, 1, 0.7)
    love.graphics.print(label, r[1], r[2] - 20)
    love.graphics.setColor(0, 0, 0, 0.6)
    love.graphics.rectangle("fill", r[1], r[2], r[3], r[4])
    love.graphics.setColor(1, 1, 1, focused and 1 or 0.35)
    love.graphics.rectangle("line", r[1], r[2], r[3], r[4])
    local shown = value .. ((focused and blink < 0.5) and "|" or "")
    love.graphics.setColor(1, 1, 1)
    love.graphics.print(shown, r[1] + 10, r[2] + r[4] / 2 - 7)
end

function menu.draw()
    local w, h = love.graphics.getWidth(), love.graphics.getHeight()
    local l = layout()
    love.graphics.setColor(0.07, 0.1, 0.09, 1)
    love.graphics.rectangle("fill", 0, 0, w, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("MY GAME", w / 2 - 70, 70, 0, 2.2, 2.2)
    love.graphics.setColor(1, 1, 1, 0.5)
    love.graphics.print("co-op survival", w / 2 - 38, 120)

    button(l.hostBtn, "HOST (create / continue)", menu.mode == "host")
    button(l.joinBtn, "JOIN (friend's game)", menu.mode == "join")
    field(l.nick, "Nickname", menu.nick, menu.focus == 1)
    if menu.mode == "host" then
        field(l.second, "Map name (saved on this computer)", menu.map, menu.focus == 2)
    else
        field(l.second, "Host IP address (e.g. 100.64.0.5)", menu.ip, menu.focus == 2)
    end

    love.graphics.setColor(0.25, 0.55, 0.3, 1)
    love.graphics.rectangle("fill", l.start[1], l.start[2], l.start[3], l.start[4])
    love.graphics.setColor(1, 1, 1)
    love.graphics.print(menu.mode == "host" and "START HOSTING" or "CONNECT", l.start[1] + l.start[3] / 2 - 44, l.start[2] + 17)

    if menu.message then
        love.graphics.setColor(1, 0.45, 0.35)
        love.graphics.printf(menu.message, l.x - 60, 490, l.w + 120, "center")
    end
    love.graphics.setColor(1, 1, 1, 0.4)
    local hint = menu.mode == "host"
        and "Friends join with your IP (Tailscale: run  tailscale ip -4 ).  UDP port 6789 must be open."
        or "Ask the host for their IP. Tailscale IPs look like 100.x.y.z."
    love.graphics.printf(hint, l.x - 100, 540, l.w + 200, "center")
    love.graphics.printf("Tab: next field   Left/Right: Host/Join   Enter: start   Esc: quit", l.x - 100, 565, l.w + 200, "center")
    love.graphics.setColor(1, 1, 1)
end

return menu
