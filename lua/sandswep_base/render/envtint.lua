if not CLIENT then return end

local cvScale = CreateClientConVar("cl_sandswep_envtint", "1", true, false, "Strength of weapon reflections (they also follow the light level around you)", 0, 4)

local FLOOR, GAIN, RATE = 0.1, 2.5, 6
local frame, level = -1, 1

local function Level()
    local now = FrameNumber()
    if now ~= frame then
        frame = now
        local light = render.GetLightColor(EyePos())
        local lum = light.x * 0.2126 + light.y * 0.7152 + light.z * 0.0722
        local want = math.Clamp(lum * GAIN, FLOOR, 1)
        level = level + (want - level) * math.min(1, FrameTime() * RATE)
    end
    return level
end

matproxy.Add({
    name = "SandSwepEnvTint",
    init = function(self, mat, values)
        local text = string.gsub(tostring(values.color or "1 1 1"), "[%[%]]", "")
        self.Color = Vector(text)
        self.Result = values.resultvar or "$envmaptint"
    end,
    bind = function(self, mat)
        mat:SetVector(self.Result, self.Color * (Level() * cvScale:GetFloat()))
    end,
})
