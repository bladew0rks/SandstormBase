SandSwep = SandSwep or {}

local cvDamage = CreateConVar("sv_sandswep_vehicle_damage", "1", bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY),
    "Multiplies launcher damage to vehicles and helicopters", 0, 10)

if CLIENT then return end

local MAX_PARENTS = 4
local GLIDE_TANK = 5
local GLIDE_FORCE = 30000

local SCALE = {
    lvs = { rocket = 2, grenade = 1 },
    simfphys = { rocket = 1, grenade = 1 },
    glide = { rocket = 1, grenade = 1 },
    glide_tank = { rocket = 1.7, grenade = 1 },
}
local HELICOPTER_HITS = { rocket = 5, grenade = 20 }

local function Kind(ent)
    if ent.LVS and ent.GetHP then return "lvs" end
    if ent.IsSimfphyscar then return "simfphys" end
    if ent.IsGlideVehicle then return ent.VehicleType == GLIDE_TANK and "glide_tank" or "glide" end

    local class = ent:GetClass()
    if class == "npc_helicopter" then return "helicopter" end
    if class == "npc_combinegunship" then return "gunship" end
end

local function Owner(ent)
    local get = ent.GetBaseEnt or ent.GetBase
    local owner = isfunction(get) and get(ent)
    if isentity(owner) and IsValid(owner) then return owner end

    return ent:GetParent()
end

function SandSwep.GetVehicle(ent)
    for _ = 1, MAX_PARENTS do
        if not IsValid(ent) then return end

        local kind = Kind(ent)
        if kind then return ent, kind end
        ent = Owner(ent)
    end
end

local function PassesDamageOn(part, vehicle, kind)
    if kind == "lvs" then return string.StartWith(part:GetClass(), "lvs_") end
    return kind == "simfphys" and isfunction(vehicle.GetBulletProofTires) and vehicle:GetBulletProofTires()
end

local function Damage(vehicle, projectile, attacker, amount, pos, force)
    local dmg = DamageInfo()
    dmg:SetDamage(amount)
    dmg:SetDamageType(DMG_BLAST)
    dmg:SetAttacker(attacker)
    dmg:SetInflictor(projectile)
    dmg:SetDamagePosition(pos)
    dmg:SetDamageForce(force)
    vehicle:TakeDamageInfo(dmg)
end

function SandSwep.HitVehicle(projectile, ent, attacker, pos, force)
    local vehicle = SandSwep.GetVehicle(ent)
    if not vehicle then return false end

    Damage(vehicle, projectile, attacker, projectile.Damage, pos, force)
    return true
end

hook.Add("EntityTakeDamage", "SandSwep_Vehicles", function(ent, dmg)
    local projectile = dmg:GetInflictor()
    local round = IsValid(projectile) and projectile.AntiVehicle
    if not round or not dmg:IsDamageType(DMG_BLAST) then return end

    local vehicle, kind = SandSwep.GetVehicle(ent)
    if not vehicle then return end

    local hits = projectile.VehicleHits or {}
    projectile.VehicleHits = hits

    if ent ~= vehicle then
        if not PassesDamageOn(ent, vehicle, kind) then return end
        if not hits[vehicle] then
            Damage(vehicle, projectile, dmg:GetAttacker(), dmg:GetDamage(), dmg:GetDamagePosition(), dmg:GetDamageForce())
        end
        return true
    end

    if hits[vehicle] then return true end
    hits[vehicle] = true

    if kind == "gunship" then return end

    if kind == "helicopter" then
        local share = math.min(dmg:GetDamage() / projectile.Damage, 1)
        dmg:SetDamageType(bit.bor(dmg:GetDamageType(), DMG_AIRBOAT))
        dmg:SetDamage((vehicle:GetMaxHealth() / HELICOPTER_HITS[round] + 1) * share * cvDamage:GetFloat())
        return
    end

    dmg:SetDamageType(DMG_BLAST)
    dmg:ScaleDamage(SCALE[kind][round] * cvDamage:GetFloat())

    if ent.IsGlideVehicle then
        local force = dmg:GetDamageForce()
        if force:Length() > GLIDE_FORCE then dmg:SetDamageForce(force:GetNormalized() * GLIDE_FORCE) end
    end
end)
