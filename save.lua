local json = require "json"
local save = {}

-- xəritə adından fayl adı düzəldir
local function path(name)
    return name..".json"
end

function save.load(name)
    if love.filesystem.getInfo(path(name)) == nil then
        return { version = 1, players = {}}
    else
        return json.decode(love.filesystem.read(path(name)))
    end
end

function save.write(name, data)
    love.filesystem.write(path(name), json.encode(data))
end

return save

