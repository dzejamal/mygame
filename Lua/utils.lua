local utils = {}

-- utils.locked = true iken (mod menüsü açık) hiçbir tuş basılı sayılmaz
utils.locked = false

function utils.key(k)
    if utils.locked then
        return 0
    end
    return love.keyboard.isDown(k) and 1 or 0
end

function utils.validName(name)
    return name ~= nil and string.match(name, "^[%w_]+$") ~= nil and #name <= 16
end

-- "a|b||c" -> { "a", "b", "", "c" } (boş parçaları da korur)
function utils.split(text, sep)
    local parts = {}
    local start = 1
    while true do
        local i = string.find(text, sep, start, true)
        if i == nil then
            parts[#parts + 1] = string.sub(text, start)
            break
        end
        parts[#parts + 1] = string.sub(text, start, i - 1)
        start = i + #sep
    end
    return parts
end

return utils
