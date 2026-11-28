local EASE = rtxlib.ease
local exp, min, max = math.exp, math.min, math.max

function EASE.Delta()
    if FrameTime() <= 0 then return 0 end
    return RealFrameTime() * game.GetTimeScale()
end

function EASE.Lerp(cur, target, time, dt)
    local step = (dt or EASE.Delta()) / max(time, 0.01)
    if cur < target then return min(cur + step, target) end
    return max(cur - step, target)
end

local function DampFactor(speed, dt)
    return 1 - exp(-speed * (dt or EASE.Delta()))
end
EASE.DampFactor = DampFactor

function EASE.Damp(cur, target, speed, dt)
    return cur + (target - cur) * DampFactor(speed, dt)
end
