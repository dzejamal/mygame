-- Assets klasörü mygame/Assets'te durur; Lua/Assets bir kısayol (symlink) olarak ona bağlanır. LÖVE'de kısayol izni gerekir.
if love.filesystem.setSymlinksEnabled then
    love.filesystem.setSymlinksEnabled(true)
end

local game = require "game"
local registry = require "registry"
local network = require "network"
local save = require "save"
local utils = require "utils"
local world = require "world"
local ui = require "ui"
local camera = require "camera"
local menu = require "menu"
local modmenu = require "modmenu"

-- true: yeni haritaya rastgele ağaç / taş / maden damarı / göl konur. Şimdilik kapalı (harita: her yer su, ortada 30x20 çimen).
local AUTO_GENERATE = false

local data = nil
local mapName = nil

local playing = false      -- false: ana menü açık
local leaving = false      -- menüye dönüş başladı (bir kez)

local saveTimer = 0
local saveEvery = 30   -- saniyə

local function saveGame()
    data.players = game.players
    data.drops = game.exportDrops()
    data.crops = game.exportCrops()
    data.chests = game.exportChests()
    data.graves = game.exportGraves()
    data.time = { clock = game.clock, nights = game.nights }
    data.regrow = game.exportRegrow()
    data.furnaces = game.exportFurnaces()
    world.export(data)
    save.write(mapName, data)
end

-- Oyundan ana menüye dön (bağlantı koptu, reddedildi, kurulamadı ...). Mesaj menüde görünür.
-- love.event.quit("restart") oyunu yeniden başlatır; love.quit host'ta haritayı kaydeder.
local function returnToMenu(message)
    if leaving then
        return
    end
    leaving = true
    menu.writeMessage(message)
    love.event.quit("restart")
end

-- Oyunu başlat. Başarılıysa true; olmadıysa false, açıklama (menüde gösterilir).
local function startGame(role, nickname, third)
    if role == "host" then
        third = third or "world"
    end
    -- önce ağ: port dolu / adres bozuksa dünyayı yüklemeden vazgeç
    local ok, err = network.load(role, nickname, third)
    if not ok then
        return false, err
    end
    network.onFail = returnToMenu
    pcall(function()
        if love.keyboard and love.keyboard.setKeyRepeat then
            love.keyboard.setKeyRepeat(false)
        end
    end)

    game.me = nickname    -- kamera hangi oyuncuyu takip edeceğini buradan bilir
    if role == "host" then
        data = save.load(third)
        mapName = third
        print("map: " .. third)
        game.players = data.players
    end
    world.startGround = "waterpool"     -- yeni harita: her yer su, ortada 30x20 çimen (eski save kendi zeminini üstüne yazar)
    world.startLand = "grass"
    world.startLandSize = { cols = 30, rows = 20 }
    world.load()
    if data then
        if AUTO_GENERATE then
            world.generate()             -- yeni/genişleyen alanları doldur, save üstüne yazar
        end
        world.import(data)
        if AUTO_GENERATE and not data.veins then           -- maden damarları bu haritaya bir kez eklenir
            world.placeVeins()
            data.veins = true
        end
        if AUTO_GENERATE and not data.lakes then           -- göller de bir kez
            world.placeLakes(8)
            data.lakes = true
        end
        game.importDrops(data.drops)
        if data.time and type(data.time.clock) == "number" and type(data.time.nights) == "number" then
            game.setTime(data.time.clock, data.time.nights)
        end
        game.importChests(data.chests)
        game.importGraves(data.graves)
        game.importRegrow(data.regrow)
        game.importCrops(data.crops)
        game.importFurnaces(data.furnaces)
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
    game.onTime = network.sendTime
    game.onZombies = network.sendZombies
    game.onShot = network.sendShot
    game.onCrop = network.sendCrop
    game.onNeeds = network.sendNeeds
    game.onSettings = network.sendSettings
    game.onChest = network.sendChest
    game.onFurnace = network.sendFurnace
    playing = true
    world.fxEnabled = true      -- ağaç devrilme efekti oyun başlayınca açılır
    return true
end

function love.load(args)
    math.randomseed(os.time())
    args = args or {}
    -- oyundan menüye dönüş mesajı varsa (ya da argüman yoksa) menü açılır
    local message = menu.takeMessage()
    if message == nil and (args[1] == "host" or args[1] == "client") then
        if utils.validName(args[2]) then
            local ok, err = startGame(args[1], args[2], args[3])
            if ok then
                return
            end
            message = err
        else
            message = "usage: love . host <nickname> <map>  |  love . client <nickname> <ip>"
        end
    end
    menu.load(message)
end

-- hostun furnace içini bana göndermesi için: furnace menüsü açıldı / kapandı diye haber ver
local watching = nil
local function syncFurnaceWatch()
    local key = nil
    if ui.station and registry.processors[ui.station] and ui.cell then
        key = ui.cell[1] .. "," .. ui.cell[2]
    end
    if key == watching then
        return
    end
    if watching then
        if network.isClient() then
            network.sendFurnaceClose()
        else
            game.unwatchFurnace(game.me)
        end
    end
    if key then
        if network.isClient() then
            network.sendFurnaceOpen(ui.cell[1], ui.cell[2])
        else
            game.watchFurnace(game.me, ui.cell[1], ui.cell[2])
        end
    end
    watching = key
end

-- sandık menüsü için aynı şey: açılınca hosta "izliyorum" de, içerik bana gelsin
local watchingChest = nil
local function syncChestWatch()
    local key = nil
    if ui.station == "chest" and ui.cell then
        key = ui.cell[1] .. "," .. ui.cell[2]
    end
    if key == watchingChest then
        return
    end
    if watchingChest then
        if network.isClient() then
            network.sendChestClose()
        else
            game.unwatchChest(game.me)
        end
    end
    if key then
        if network.isClient() then
            network.sendChestOpen(ui.cell[1], ui.cell[2])
        else
            game.watchChest(game.me, ui.cell[1], ui.cell[2])
        end
    end
    watchingChest = key
end

-- menüden başlat: role döndüyse oyunu başlat, hata varsa menüde göster
local function menuStart(role, nick, third)
    if role == "quit" then
        love.event.quit()
        return
    end
    if role then
        local ok, err = startGame(role, nick, third)
        if not ok then
            menu.message = err
        end
    end
end

function love.update(dt)
    if not playing then
        menu.update(dt)
        return
    end
    world.updateFx(dt)
    -- sol tık basılıysa (ve arayüzün üstünde değilse) mouse'un altındaki hücreyi kır
    local mx, my = love.mouse.getPosition()
    local mining = love.mouse.isDown(1) and not ui.overUi(mx, my) and not modmenu.open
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
    if network.isClient() then
        game.clientUpdate(dt)
        game.updateShots(dt)
    end
    network.update(dt)
    if network.isClient() then
        local ping = network.ping()
        ui.info = ping and ("ping " .. math.floor(ping + 0.5) .. " ms") or ""
    else
        local n = 0
        for _ in pairs(game.online) do n = n + 1 end
        ui.info = "HOST | players: " .. n
    end

    -- istasyon menüsü açıkken istasyondan uzaklaşılırsa (ya da istasyon kırılırsa) menü kapanır
    if ui.station and ui.cell then
        local near = game.nearCell(game.players[game.me], ui.cell[1], ui.cell[2])
        if not near or game.stationAtCell(ui.cell[1], ui.cell[2]) ~= ui.station then
            ui.closeAll()
        end
    end
    syncFurnaceWatch()
    syncChestWatch()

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
    if not playing then
        menuStart(menu.mousepressed(mx, my, button))
        return
    end
    if modmenu.mousepressed(mx, my, button) then
        return
    end
    if ui.overUi(mx, my) then
        if ui.furnaceMode() then
            -- furnace menüsü: envanter slotuna tıkla = içeri koy (sağ tık: 1 tane), furnace slotuna tıkla = hepsini al
            local act, a, b = ui.furnaceClick(mx, my, button)
            local r, c = ui.cell[1], ui.cell[2]
            if act == "put" then
                if network.isClient() then
                    network.sendFurnacePut(r, c, a, b)
                else
                    game.furnacePut(game.me, r, c, a, b)
                end
            elseif act == "take" then
                if network.isClient() then
                    network.sendFurnaceTake(r, c, a)
                else
                    game.furnaceTake(game.me, r, c, a)
                end
            end
            return
        end
        if ui.chestMode() then
            local act, a, b = ui.chestClick(mx, my, button)
            local r, c = ui.cell[1], ui.cell[2]
            if act == "put" then
                if network.isClient() then
                    network.sendChestPut(r, c, a, b)
                else
                    game.chestPut(game.me, r, c, a, b)
                end
            elseif act == "take" then
                if network.isClient() then
                    network.sendChestTake(r, c, a, b)
                else
                    game.chestTake(game.me, r, c, a, b)
                end
            end
            return
        end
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
        game.interact(game.me, r, c)  -- kapı / kürek / tohum / yemek / zırh / blok koy
    end
end

-- fare tekerleği: craft listesini kaydır
function love.wheelmoved(x, y)
    if not playing then
        return
    end
    if modmenu.open then
        modmenu.wheel(y)
        return
    end
    local mx, my = love.mouse.getPosition()
    ui.wheel(y, mx, my)
end

function love.textinput(text)
    if not playing then
        menu.textinput(text)
    else
        modmenu.textinput(text)
    end
end

function love.keypressed(key)
    if not playing then
        menuStart(menu.keypressed(key))
        return
    end
    if key == "f1" and game.modMenu then
        modmenu.toggle()
        return
    end
    if modmenu.open then
        modmenu.keypressed(key)
        return
    end
    -- bağlanırken ESC: vazgeç, menüye dön
    if key == "escape" and not network.isReady() then
        returnToMenu("Connection cancelled")
        return
    end
    -- F10: ana menüye dön (host isen harita kaydedilir)
    if key == "f10" then
        returnToMenu(nil)
        return
    end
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
            local name, r, c = game.nearestStation(game.players[game.me])
            if name then
                ui.openStation(name, r, c)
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
    if not playing then
        menu.draw()
        return
    end
    camera.start()
    local ox, oy = camera.origin()
    local sw, sh = love.graphics.getWidth(), love.graphics.getHeight()
    world.draw(ox, oy, sw, sh)
    game.drawDrops()
    game.drawLife(ox, oy, sw, sh)
    game.draw()
    world.drawTops(ox, oy, sw, sh)
    game.draw("air")           -- zıplayan oyuncular duvar / masa tepelerinin üstünde görünür
    game.drawNight(ox, oy, sw, sh)
    camera.stop()
    ui.draw()
    modmenu.draw()
    if not network.isReady() then
        local w, h = love.graphics.getWidth(), love.graphics.getHeight()
        love.graphics.setColor(0, 0, 0, 0.8)
        love.graphics.rectangle("fill", 0, 0, w, h)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf("Connecting to " .. tostring(network.target()) .. " ...\nEsc: cancel", 0, h / 2 - 20, w, "center")
    end
end

function love.quit()
    if playing then
        network.quit()
        if not network.isClient() then
            saveGame()
        end
    end
end
