local network = {}
local enet = require "enet"
local game = require "game"
local world = require "world"
local utils = require "utils"
local key = utils.key

local net = nil
local peer = nil
local myName = nil
local nameByConn = {}
local peerByName = {}
local lastMining = nil   -- client: hosta en son bildirdiğim kırma durumu

function network.load(role, nickname, extra)
    myName = nickname
    if role == "host" then
        net = enet.host_create("localhost:6789")
        print("host started")
    else
        net = enet.host_create()
        peer = net:connect("localhost:6789")
        print("connecting")
    end
end

function network.isClient()
    return peer ~= nil
end

-- yalnız host çağırır: bir xananın dəyişməsini hamıya yay
function network.sendBlock(layer, r, c, id)
    net:broadcast("block," .. layer .. ":" .. r .. ":" .. c .. ":" .. id)
end

-- yalnız host çağırır: bir bloğun hasarı değişti (tam sayı)
function network.sendDamage(layer, r, c, amount)
    net:broadcast("dmg," .. layer .. ":" .. r .. ":" .. c .. ":" .. amount)
end

-- yerdeki eşya mesajı: "id:x:y:eşya:sayı"
local function dropText(drop)
    return string.format("%d:%d:%d:%s:%d", drop.id, math.floor(drop.x), math.floor(drop.y), drop.item, drop.count)
end

-- yalnız host çağırır: yerdeki bir eşya oluştu ya da değişti
function network.sendDrop(drop)
    net:broadcast("drop," .. dropText(drop))
end

-- yalnız host çağırır: yerdeki eşya toplandı
function network.sendPick(id)
    net:broadcast("pick," .. id)
end

-- client çağırır: a slotunu b slotuna taşı
function network.sendMove(a, b)
    peer:send("move," .. a .. ":" .. b)
end

-- client çağırır: seçtiğim slot
function network.sendSelect(n)
    peer:send("select," .. n)
end

-- host çağırır: o oyuncuya kendi alet durumunu gönder
function network.sendInventory(name)
    local p = game.players[name]
    local target = peerByName[name]
    if p and target then
        target:send("inv," .. game.inventoryText(name))
    end
end

-- client çağırır: output'u station'da ("hand" ya da istasyon ismi) yapmaya başla / yapılanı iptal et
function network.sendCraft(output, station)
    peer:send("craft," .. output .. ":" .. station)
end

function network.sendCancel()
    peer:send("cancel,1")
end

-- host çağırır: o oyuncuya craft işini bildir ("çıkanEşya:süre" ya da "none")
function network.sendJob(name)
    local target = peerByName[name]
    if target then
        target:send("job," .. game.jobText(name))
    end
end

-- host çağırır: bir oyuncunun can durumunu herkese yay
function network.sendVitals(name)
    local text = game.vitalsText(name)
    if text and net then
        net:broadcast("vital," .. name .. ":" .. text)
    end
end

-- yalnız client çağırır: (debug) kendime hasar ver
function network.sendHurt()
    peer:send("hurt,1")
end

-- yalnız client çağırır: hosta "bu xanaya klik etdim" de
function network.sendClick(r, c, button)
    peer:send("click," .. r .. ":" .. c .. ":" .. button)
end

-- yalnız client çağırır: hangi hücreyi kırıyorum (r = nil: bıraktım).
-- Her karede çağrılır ama sadece durum değişince mesaj gider.
function network.setMining(r, c)
    if peer:state() ~= "connected" then
        return
    end
    local state = "stop"
    if r then
        state = r .. ":" .. c
    end
    if state ~= lastMining then
        lastMining = state
        peer:send("mine," .. state)
    end
end

function network.quit()
    if peer then
        peer:disconnect()
        net:flush()
    end
end

function network.update()

    local event = net:service(0)

    --client sends
    if peer and peer:state() == "connected" then
        peer:send("keys," .. key("w") .. "," .. key("s") .. "," .. key("a") .. "," .. key("d"))
    end

    --host sends
    if not peer then
        local parts = {}
        for name, p in pairs(game.players) do
            if game.online[name] then
                parts[#parts + 1] = name .. ":" .. math.floor(p.x) .. ":" .. math.floor(p.y)
            end
        end
        net:broadcast("pos," .. table.concat(parts, ","))
    end

    --event loop
    while event do

        --client
        if peer then

            if event.type == "connect" then
                peer:send("join" .. "," .. myName)
            end

            if event.type == "receive" then
                local kind, rest = string.match(event.data, "^(%a+),(.*)$")

                if kind == "pos" then
                    game.players = {}
                    game.online = {}
                    for entry in string.gmatch(rest, "[^,]+") do
                        local name, x, y = string.match(entry, "^([%w_]+):(%-?%d+):(%-?%d+)$")
                        if name and x and y then
                            game.players[name] = { x = tonumber(x), y = tonumber(y) }
                            game.online[name] = true
                        end
                    end
                end

                if kind == "block" then
                    local layer, r, c, id = string.match(rest, "^([%w_]+):(%d+):(%d+):(%d+)$")
                    if layer then
                        world.set(layer, tonumber(r), tonumber(c), tonumber(id))
                    end
                end

                if kind == "dmg" then
                    local layer, r, c, amount = string.match(rest, "^([%w_]+):(%d+):(%d+):(%d+)$")
                    if layer then
                        world.setDamage(layer, tonumber(r), tonumber(c), tonumber(amount))
                    end
                end

                if kind == "drop" then
                    local id, x, y, item, count = string.match(rest, "^(%d+):(%d+):(%d+):([%w_]+):(%d+)$")
                    if id then
                        game.setDrop(tonumber(id), tonumber(x), tonumber(y), item, tonumber(count))
                    end
                end

                if kind == "pick" then
                    game.removeDrop(tonumber(rest))
                end

                if kind == "world" then
                    local layer, csv = string.match(rest, "^([%w_]+):(.*)$")
                    if layer then
                        world.deserializeLayer(layer, csv)
                    end
                end

                if kind == "damages" then
                    local layer, list = string.match(rest, "^([%w_]+):(.*)$")
                    if layer then
                        world.deserializeDamage(layer, list)
                    end
                end

                if kind == "denied" then
                    print("Server rejected: " .. rest)
                    love.event.quit()
                end

                if kind == "inv" then
                    game.readInventoryText(rest)
                end

                if kind == "job" then
                    local output, total = string.match(rest, "^([%w_]+):([%d%.]+)$")
                    if output then
                        game.setJob(output, tonumber(total))
                    else
                        game.setJob(nil)
                    end
                end

                if kind == "vital" then
                    local name, hp, dead = string.match(rest, "^([%w_]+):(%d+):([01])$")
                    if name then
                        game.setVitals(name, tonumber(hp), dead == "1")
                    end
                end

            end
        end

        --host
        if not peer then

            if event.type == "receive" then
                local kind, rest = string.match(event.data, "^(%a+),(.*)$")

                if kind == "join" then
                    if not utils.validName(rest) then
                        event.peer:send("denied,bad name")
                        event.peer:disconnect_later()
                    elseif game.online[rest] then
                        event.peer:send("denied,name already in use")
                        event.peer:disconnect_later()
                    else
                        nameByConn[event.peer:index()] = rest
                        peerByName[rest] = event.peer
                        game.online[rest] = true
                        for _, layer in ipairs({ "ground", "elevation" }) do
                            event.peer:send("world," .. layer .. ":" .. world.serializeLayer(layer))
                            event.peer:send("damages," .. layer .. ":" .. world.serializeDamage(layer))
                        end
                        for _, drop in pairs(game.drops) do
                            event.peer:send("drop," .. dropText(drop))
                        end
                        if game.ensurePlayer(rest) then
                            print("new player: " .. rest)
                        else
                            print("known player: " .. rest)
                        end
                        network.sendInventory(rest)
                        network.sendJob(rest)
                        for other in pairs(game.vitals) do
                            event.peer:send("vital," .. other .. ":" .. game.vitalsText(other))
                        end
                    end
                end

                if kind == "keys" then
                    local name = nameByConn[event.peer:index()]
                    if name then
                        local w, s, a, d = string.match(rest, "(%d),(%d),(%d),(%d)")
                        game.keys[name] = { w = tonumber(w), s = tonumber(s), a = tonumber(a), d = tonumber(d) }
                    end
                end

                if kind == "click" then
                    local name = nameByConn[event.peer:index()]
                    local r, c, b = string.match(rest, "^(%d+):(%d+):(%d)$")
                    if name and r and c and b then
                        if tonumber(b) == 2 then
                            game.place(name, tonumber(r), tonumber(c))
                        end
                    end
                end

                if kind == "mine" then
                    local name = nameByConn[event.peer:index()]
                    if name then
                        if rest == "stop" then
                            game.setMining(name, nil)
                        else
                            local r, c = string.match(rest, "^(%d+):(%d+)$")
                            if r and c then
                                r, c = tonumber(r), tonumber(c)
                                if world.inBounds(r, c) then
                                    game.setMining(name, r, c)
                                end
                            end
                        end
                    end
                end

                if kind == "move" then
                    local name = nameByConn[event.peer:index()]
                    local a, b = string.match(rest, "^(%d+):(%d+)$")
                    if name and a and b then
                        game.moveSlot(name, tonumber(a), tonumber(b))
                    end
                end

                if kind == "craft" then
                    local name = nameByConn[event.peer:index()]
                    local output, station = string.match(rest, "^([%w_]+):([%w_]+)$")
                    if name and output and station then
                        game.startCraft(name, output, station)
                    end
                end

                if kind == "cancel" then
                    local name = nameByConn[event.peer:index()]
                    if name then
                        game.cancelCraft(name)
                    end
                end

                if kind == "hurt" then
                    local name = nameByConn[event.peer:index()]
                    if name and game.debug then
                        game.damagePlayer(name, game.debugDamage)
                    end
                end

                if kind == "select" then
                    local name = nameByConn[event.peer:index()]
                    local n = tonumber(rest)
                    if name and n and game.select(name, n) then
                        network.sendInventory(name)
                    end
                end

            end

            if event.type == "disconnect" then
                local name = nameByConn[event.peer:index()]
                print("left: " .. tostring(name))
                if name then
                    game.keys[name] = nil
                    game.mining[name] = nil
                    game.online[name] = nil
                    peerByName[name] = nil
                end
                nameByConn[event.peer:index()] = nil
            end

        end

        event = net:service(0)

    end

end

return network
