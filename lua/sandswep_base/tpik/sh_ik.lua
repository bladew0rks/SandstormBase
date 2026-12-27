SANDTPIK = SANDTPIK or {}

local SOFT_STRETCH_START = 0.92
local POLE_MIN_LENGTH = 0.25
local BODY_MIN_WEIGHT = 0.05
local WRIST_FREE = math.cos(math.rad(70))
local WRIST_FULL = math.cos(math.rad(130))
local WRIST_PULL = 4

local normalize = SandSwep.Math.Unit
local smooth = SandSwep.Math.Smoothstep01

local function perpendicular(px, py, pz, dx, dy, dz)
    local dot = px * dx + py * dy + pz * dz
    return normalize(px - dx * dot, py - dy * dot, pz - dz * dot)
end

function SANDTPIK.SolvePoleIK(rootPos, targetPos, poleDir, dropDir, dropWeight, upperLen, lowerLen, outElbow, outHand, handDir, swing, weight)
    local rx, ry, rz = rootPos.x, rootPos.y, rootPos.z
    local dx, dy, dz, reach = normalize(targetPos.x - rx, targetPos.y - ry, targetPos.z - rz)
    if reach < 0.001 then dx, dy, dz, reach = 0, 0, -1, 0.001 end

    local span = upperLen + lowerLen
    local maxScale = SANDTPIK.ArmStretch or 1.35
    local range = maxScale - SOFT_STRETCH_START

    if span > 0 and range > 0 then
        local stretch = 1 + (maxScale - 1) * math.Clamp((reach / span - SOFT_STRETCH_START) / range, 0, 1)
        upperLen, lowerLen, span = upperLen * stretch, lowerLen * stretch, span * stretch
    end

    if reach >= span then
        local ex, ey, ez = rx + dx * upperLen, ry + dy * upperLen, rz + dz * upperLen
        local hx, hy, hz = rx + dx * span, ry + dy * span, rz + dz * span
        if outElbow then outElbow:SetUnpacked(ex, ey, ez) else outElbow = Vector(ex, ey, ez) end
        if outHand then outHand:SetUnpacked(hx, hy, hz) else outHand = Vector(hx, hy, hz) end
        return outElbow, outHand
    end

    local px, py, pz = normalize(poleDir.x, poleDir.y, poleDir.z)
    local dot = px * dx + py * dy + pz * dz
    px, py, pz = px - dx * dot, py - dy * dot, pz - dz * dot

    local poleScale = (1 - dropWeight) / math.max(math.sqrt(px * px + py * py + pz * pz), POLE_MIN_LENGTH)
    local bodyScale = math.max(dropWeight, BODY_MIN_WEIGHT)
    local fx, fy, fz = perpendicular(dropDir.x, dropDir.y, dropDir.z, dx, dy, dz)
    local bx, by, bz, bend = normalize(px * poleScale + fx * bodyScale, py * poleScale + fy * bodyScale, pz * poleScale + fz * bodyScale)
    if bend == 0 then bx, by, bz, bend = perpendicular(0, 0, -1, dx, dy, dz) end
    if bend == 0 then bx, by, bz = perpendicular(1, 0, 0, dx, dy, dz) end

    local cosShoulder = math.Clamp((upperLen * upperLen + reach * reach - lowerLen * lowerLen) / (2 * upperLen * reach), -1, 1)
    local along = upperLen * cosShoulder
    local out = upperLen * math.sqrt(1 - cosShoulder * cosShoulder)

    if handDir then
        local hx, hy, hz = normalize(handDir.x, handDir.y, handDir.z)
        local fold = hx * dx + hy * dy + hz * dz
        hx, hy, hz = hx - dx * fold, hy - dy * fold, hz - dz * fold
        local wrist = (fold * (reach - along) - (bx * hx + by * hy + bz * hz) * out) / lowerLen
        local bent = math.Clamp((WRIST_FREE - wrist) / (WRIST_FREE - WRIST_FULL), 0, 1)
        local free = math.Clamp(0.9 - (hx * dropDir.x + hy * dropDir.y + hz * dropDir.z), 0.2, 1)
        local pull, drop = WRIST_PULL * smooth(bent) * free, 0.4 * bent
        bx, by, bz = normalize(bx - hx * pull + fx * drop, by - hy * pull + fy * drop, bz - hz * pull + fz * drop)
    end

    if swing then
        local lx, ly, lz, len = perpendicular(swing.x, swing.y, swing.z, dx, dy, dz)
        if weight < 1 and len > 0 then
            local cx, cy, cz = dy * lz - dz * ly, dz * lx - dx * lz, dx * ly - dy * lx
            local turn = math.atan2(bx * cx + by * cy + bz * cz, bx * lx + by * ly + bz * lz) * weight
            local cos, sin = math.cos(turn), math.sin(turn)
            bx, by, bz = lx * cos + cx * sin, ly * cos + cy * sin, lz * cos + cz * sin
        end
        swing:SetUnpacked(bx, by, bz)
    end

    local ex, ey, ez = rx + dx * along + bx * out, ry + dy * along + by * out, rz + dz * along + bz * out
    local hx, hy, hz = rx + dx * reach, ry + dy * reach, rz + dz * reach
    if outElbow then outElbow:SetUnpacked(ex, ey, ez) else outElbow = Vector(ex, ey, ez) end
    if outHand then outHand:SetUnpacked(hx, hy, hz) else outHand = Vector(hx, hy, hz) end

    return outElbow, outHand
end
