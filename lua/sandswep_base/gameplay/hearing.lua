local METER = 39.37
local INNER, OUTER = 3 * METER, 10 * METER
local INNER_TIME, OUTER_TIME = 3, 1

local cvHearing = GetConVar("sv_sandswep_hearing_loss")

function SWEP:UpdateHearingLoss()
    local loss = self.HearingLoss
    if CLIENT or not loss or not cvHearing:GetBool() or self:GetBipodDeployed() then return end

    local ct = CurTime()
    local inRow = ct - (self._loudShotAt or 0) <= loss.Reset
    self._loudShots = inRow and self._loudShots + 1 or 1
    self._loudShotAt = ct
    if self._loudShots < loss.Shots then return end

    local pos = self:GetPos()
    for _, ply in ipairs(player.GetHumans()) do
        local dist = ply:GetPos():Distance(pos)
        if ply:Alive() and dist <= OUTER then
            net.Start("sandswep_deafen")
            net.WriteFloat(math.Remap(math.max(dist, INNER), INNER, OUTER, INNER_TIME, OUTER_TIME))
            net.Send(ply)
        end
    end
end

if SERVER then
    util.AddNetworkString("sandswep_deafen")
    return
end

local RING = "sound/sandstorm/shared/ear_ringing.ogg"
local RING_VOLUME = 0.5
local RING_FADE = 12
local MUFFLE_DSP, MUFFLE_TIME = 32, 1.6

local state = SandSwep.HearingLoss or {}
SandSwep.HearingLoss = state

local function StopRinging()
    if IsValid(state.channel) then state.channel:Stop() end
    if state.active then LocalPlayer():SetDSP(0) end
    state.channel, state.active, state.muffleAt = nil, false, nil
end

local function StartRinging()
    if state.loading or IsValid(state.channel) then return end

    state.loading = true
    sound.PlayFile(RING, "noplay noblock", function(channel)
        state.loading = false
        if not IsValid(channel) then return end

        if not state.active then
            channel:Stop()
            return
        end

        channel:EnableLooping(true)
        channel:SetVolume(RING_VOLUME)
        channel:Play()
        state.channel = channel
    end)
end

net.Receive("sandswep_deafen", function()
    local time = net.ReadFloat()
    local ct = CurTime()
    state.active = true
    state.ends = math.max(state.ends or 0, ct + time)
    state.muffleAt = time > MUFFLE_TIME and state.ends - MUFFLE_TIME or nil

    LocalPlayer():SetDSP(MUFFLE_DSP)
    StartRinging()
end)

hook.Add("Think", "SandSwepHearingLoss", function()
    if not state.active then return end

    local ply = LocalPlayer()
    local ct = CurTime()
    if not ply:Alive() or ct > state.ends + RING_FADE then
        StopRinging()
        return
    end

    if state.muffleAt and ct >= state.muffleAt then
        state.muffleAt = nil
        ply:SetDSP(MUFFLE_DSP)
    end

    if not IsValid(state.channel) then return end

    local fade = math.Clamp((ct - state.ends) / RING_FADE, 0, 1)
    state.channel:SetVolume(RING_VOLUME * math.cos(fade * math.pi / 2))
end)
