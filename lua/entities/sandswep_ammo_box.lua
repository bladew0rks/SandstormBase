AddCSLuaFile()

ENT.Type         = "anim"
ENT.Base         = "base_anim"
ENT.PrintName    = "Ammo Box"
ENT.Category     = "Sandstorm"
ENT.Spawnable    = true
ENT.IconOverride = "entities/sandswep_ammo_box.png"
ENT.Model        = "models/sandswep/supply/ammo_box.mdl"

ENT.IsSandSwepSupply = true

if CLIENT then return end

local cvUses = GetConVar("sv_sandswep_ammobox_uses")

function ENT:Initialize()
    self:SetModel(self.Model)
    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_VPHYSICS)
    self:SetUseType(SIMPLE_USE)

    local phys = self:GetPhysicsObject()
    if IsValid(phys) then phys:Wake() end
end

function ENT:OnTakeDamage(dmg)
    self:TakePhysicsDamage(dmg)
end

function ENT:Resupply(ply)
    if not SandSwep.ResupplyWeapon(ply) then
        ply:EmitSound("WallHealth.Deny")
        return false
    end

    ply:EmitSound("SandSwep.Resupply")

    return true
end

function ENT:Use(ply)
    if self.Empty or not IsValid(ply) or not ply:IsPlayer() then return end
    if not self:Resupply(ply) then return end

    self.TimesUsed = (self.TimesUsed or 0) + 1
    if self.TimesUsed < cvUses:GetInt() then return end

    self.Empty = true
    self:Remove()
end
