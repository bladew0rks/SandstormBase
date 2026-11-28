local NET = rtxlib.net
local floor, sqrt, abs = math.floor, math.sqrt, math.abs
local band, lshift = bit.band, bit.lshift
local writeUInt, readUInt = net.WriteUInt, net.ReadUInt

local function Steps(bits)
    return lshift(1, bits) - 1
end

function NET.WriteFixed(value, maxValue, bits)
    local steps = Steps(bits)
    local q = floor(value / maxValue * steps + 0.5)
    writeUInt(q < 0 and 0 or (q > steps and steps or q), bits)
end

function NET.ReadFixed(maxValue, bits)
    return readUInt(bits) / Steps(bits) * maxValue
end

function NET.WriteRange(value, minValue, maxValue, bits)
    NET.WriteFixed(value - minValue, maxValue - minValue, bits)
end

function NET.ReadRange(minValue, maxValue, bits)
    return minValue + NET.ReadFixed(maxValue - minValue, bits)
end

function NET.WriteFlags(bits, ...)
    local value = 0
    for i = 1, bits do
        if select(i, ...) then value = value + lshift(1, i - 1) end
    end
    writeUInt(value, bits)
end

local function Unpack(value, i, bits)
    if i > bits then return end
    return band(value, lshift(1, i - 1)) ~= 0, Unpack(value, i + 1, bits)
end

function NET.ReadFlags(bits)
    return Unpack(readUInt(bits), 1, bits)
end

local function OctWrap(a, b)
    return (1 - abs(b)) * (a >= 0 and 1 or -1), (1 - abs(a)) * (b >= 0 and 1 or -1)
end

function NET.WriteNormal(dir, bits)
    bits = bits or 12
    local x, y, z = dir.x, dir.y, dir.z
    local l1 = abs(x) + abs(y) + abs(z)
    if l1 < 1e-9 then x, y, z, l1 = 0, 0, 1, 1 end

    local u, v = x / l1, y / l1
    if z < 0 then u, v = OctWrap(u, v) end

    NET.WriteRange(u, -1, 1, bits)
    NET.WriteRange(v, -1, 1, bits)
end

function NET.ReadNormal(bits, out)
    bits = bits or 12
    local u, v = NET.ReadRange(-1, 1, bits), NET.ReadRange(-1, 1, bits)
    local z = 1 - abs(u) - abs(v)
    if z < 0 then u, v = OctWrap(u, v) end

    local len = sqrt(u * u + v * v + z * z)
    out = out or Vector()
    out:SetUnpacked(u / len, v / len, z / len)
    return out
end

local WORLD_HALF = 32768

function NET.WritePosition(pos, bits)
    bits = bits or 20
    NET.WriteRange(pos.x, -WORLD_HALF, WORLD_HALF, bits)
    NET.WriteRange(pos.y, -WORLD_HALF, WORLD_HALF, bits)
    NET.WriteRange(pos.z, -WORLD_HALF, WORLD_HALF, bits)
end

function NET.ReadPosition(bits, out)
    bits = bits or 20
    out = out or Vector()
    out:SetUnpacked(NET.ReadRange(-WORLD_HALF, WORLD_HALF, bits), NET.ReadRange(-WORLD_HALF, WORLD_HALF, bits), NET.ReadRange(-WORLD_HALF, WORLD_HALF, bits))
    return out
end
