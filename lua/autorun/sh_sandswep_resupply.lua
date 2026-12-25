AddCSLuaFile()

SandSwep = SandSwep or {}
SandSwep.SupplyReach = 100
SandSwep.SupplyTapTime = 0.3
SandSwep.SupplyHoldTime = 1.4

function SandSwep.CanResetLoadouts()
    local enabled = GetConVar("quickloadout_enable")
    return enabled ~= nil and enabled:GetBool()
end

if CLIENT then return end

local cvMags = GetConVar("sv_sandswep_resupply_mags")

local function GiveSpare(ply, ammoType, clip, mags)
    if ammoType < 0 then return 0 end
    return ply:GiveAmmo(math.max(clip, 1) * mags, ammoType)
end

local function GiveGrenades(ply, wep, mags)
    if not wep.GetGLConfig or not wep:GetGLConfig() then return 0 end
    return GiveSpare(ply, wep:GetGLAmmoType(), 1, mags)
end

function SandSwep.ResupplyWeapon(ply)
    local wep = ply:GetActiveWeapon()
    if not IsValid(wep) then return false end

    local mags = cvMags:GetInt()
    local ammoType, clip = wep:GetPrimaryAmmoType(), wep:GetMaxClip1()

    if wep.IsSandSwep and wep.AddSpareRounds and clip > 0 then
        if ammoType < 0 then return false end

        local rounds = wep:AddSpareRounds(math.max(wep:GetMagSize(), 1) * mags)
        return rounds + GiveGrenades(ply, wep, mags) > 0
    end

    local given = GiveSpare(ply, ammoType, clip, mags)
    return given + GiveSpare(ply, wep:GetSecondaryAmmoType(), wep:GetMaxClip2(), mags) > 0
end

function SandSwep.HasSavedLoadout(ply)
    return SandSwep.CanResetLoadouts() and istable(ply.quickloadout) and not table.IsEmpty(ply.quickloadout)
end

function SandSwep.ResetLoadout(ply)
    if not SandSwep.HasSavedLoadout(ply) then return false end

    hook.Run("PlayerLoadout", ply)

    return true
end

function SandSwep.CanReachSupply(ply, ent)
    if not IsValid(ply) or not ply:Alive() then return false end

    local eye = ply:EyePos()
    return ent:NearestPoint(eye):DistToSqr(eye) <= SandSwep.SupplyReach ^ 2
end
