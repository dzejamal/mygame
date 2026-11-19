local game = require "game"
local network = require "network"
local save = require "save"
local utils = require "utils"
local world = require "world"
local ui = require "ui"
local camera = require "camera"

local data = nil
local mapName = nil

local saveTimer = 0
local saveEvery = 30   -- saniyə

local function saveGame()
    data.players = game.players
    data.drops = game.exportDrops()
    world.export(data)
    save.write(mapName, data)
end

function love.load(args)
    math.randomseed(os.time())
    local role = args[1]
    local nickname = args[2]
    local third = args[3]
    if not utils.validName(nickname) then
        print("usage: love . host <nickname> <map>  |  love . client <nickname> <ip>")
        love.event.quit()
        return
    end

    game.me = nickname    -- kamera hangi oyuncuyu takip edeceğini buradan bilir
    if role == "host" then
        data = save.load(third)
        mapName = third
        print("map: " .. third)
        game.players = data.players
    end
    network.load(role, nickname, third)
    world.load()
    if data then
        world.generate()                 -- yeni/genişleyen alanları doldur, save üstüne yazar
        world.import(data)
        game.importDrops(data.drops)
        game.ensurePlayer(nickname)      -- (dünya hazırken: doğma noktası haritanın ortası)
        game.online[nickname] = true
    end

    -- bir blok kırılınca hostun tüm oyunculara haber vermesi için
    game.onChange = network.sendBlock
    game.onDamage = network.sendDamage
    game.onInventory = network.sendInventory
    game.onDropChange = network.sendDrop
    game.onDropRemove = network.sendPick
    game.onVitals = network.sendVitals
    game.onJob = network.sendJob
end

function love.update(dt)
    -- sol tık basılıysa (ve arayüzün üstünde değilse) mouse'un altındaki hücreyi kır
    local mx, my = love.mouse.getPosition()
    local mining = love.mouse.isDown(1) and not ui.overUi(mx, my)
    local r, c = nil, nil
    if mining then
        r, c = world.cell(camera.toWorld(mx, my))
    end

    if network.isClient() then
        network.setMining(r, c)    -- client: hosta bildir (r = nil: bıraktım)
    else
        game.setMining(game.me, r, c)
        game.update(dt)
    end
    network.update()

    -- istasyon menüsü açıkken istasyondan uzaklaşılırsa (ya da istasyon kırılırsa) menü kapanır
    if ui.station and game.nearestStation(game.players[game.me], ui.station) == nil then
        ui.closeAll()
    end

    -- kamera kendi oyuncumu yumuşak takip eder
    local me = game.players[game.me]
    if me then
        camera.update(dt, me.x + 16, me.y + 16)
    end

    if not network.isClient() then
        saveTimer = saveTimer + dt
        if saveTimer >= saveEvery then
            saveTimer = 0
            saveGame()
            print("autosaved")
        end
    end
end

function love.mousepressed(mx, my, button)
    if ui.overUi(mx, my) then
        if button == 2 then
            ui.cancel()
            return
        end
        -- craft paneli: soldaki liste, malzemeler, CRAFT / CANCEL düğmeleri
        local action, output, station = ui.craftClick(mx, my)
        if action == "craft" then
            if network.isClient() then
                network.sendCraft(output, station)
            else
                game.startCraft(game.me, output, station)
            end
            return
        elseif action == "cancel" then
            if network.isClient() then
                network.sendCancel()
            else
                game.cancelCraft(game.me)
            end
            return
        end
        local slot = ui.slotAt(mx, my)
        if slot then
            local act, a, b = ui.click(slot)
            if act == "select" then
                if network.isClient() then
                    network.sendSelect(a)
                else
                    game.select(game.me, a)
                end
            elseif act == "move" then
                if network.isClient() then
                    network.sendMove(a, b)
                else
                    game.moveSlot(game.me, a, b)
                end
            end
        end
        return
    end
    local r, c = world.cell(camera.toWorld(mx, my))
    if r == nil then
        return
    end

    if network.isClient() then
        network.sendClick(r, c, button)
    elseif button == 2 then
        game.place(game.me, r, c)     -- seçili slottaki eşyayı koy
    end
end

-- fare tekerleği: craft listesini kaydır
function love.wheelmoved(x, y)
    local mx, my = love.mouse.getPosition()
    ui.wheel(y, mx, my)
end

function love.keypressed(key)
    -- TAB: envanter (+ elle craft listesi). E: yakındaki istasyonu aç / kapat. ESC: menüleri kapat.
    if key == "tab" then
        ui.toggle()
        return
    end
    if key == "escape" then
        ui.closeAll()
        return
    end
    if key == "e" then
        if ui.station then
            ui.closeAll()
        else
            local name = game.nearestStation(game.players[game.me])
            if name then
                ui.openStation(name)
            end
        end
        return
    end
    if key == "k" and game.debug then
        if network.isClient() then
            network.sendHurt()
        else
            game.damagePlayer(game.me, game.debugDamage)
        end
        return
    end
    local n = tonumber(key)
    if n and n >= 1 and n <= game.hotbarSize then
        if network.isClient() then
            network.sendSelect(n)
        else
            game.select(game.me, n)
        end
    end
end

function love.draw()
    camera.start()
    local ox, oy = camera.origin()
    world.draw(ox, oy, love.graphics.getWidth(), love.graphics.getHeight())
    game.drawDrops()
    game.draw()
    camera.stop()
    ui.draw()
end

function love.quit()
    network.quit()
    if not network.isClient() then
        saveGame()
    end
end
