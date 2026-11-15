while event do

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

        end
    end

    if not peer then
        
        if event.type == "receive" then
            local kind, rest = string.match(event.data, "^(%a+),(.*)$")

            if kind == "join" then
                if utils.validName(rest) then
                    nameByConn[event.peer:index()] = rest
                    game.online[rest] = true
                    if game.players[rest] == nil then
                        game.players[rest] = { x = 100, y = 100 }
                        print("new player: " .. rest)
                    else
                        print("known player: " .. rest)
                    end
                else
                    print("bad name rejected")
                end
            end

            if kind == "keys" then
                local name = nameByConn[event.peer:index()]
                if name then
                    local w, s, a, d = string.match(rest, "(%d),(%d),(%d),(%d)")
                    game.keys[name] = { w = tonumber(w), s = tonumber(s), a = tonumber(a), d = tonumber(d) }
                end
            end

        end

        if event.type == "disconnect" then
            local name = nameByConn[event.peer:index()]
            print("left: " .. tostring(name))
            if name then
                game.keys[name] = nil
                game.online[name] = nil
            end
            nameByConn[event.peer:index()] = nil
        end

    end

    event = net:service(0)

end
