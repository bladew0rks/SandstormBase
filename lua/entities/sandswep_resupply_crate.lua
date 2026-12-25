AddCSLuaFile()

ENT.Type         = "anim"
ENT.Base         = "sandswep_ammo_box"
ENT.PrintName    = "Resupply Crate"
ENT.Category     = "Sandstorm"
ENT.Spawnable    = true
ENT.IconOverride = "entities/sandswep_resupply_crate.png"
ENT.Model        = "models/sandswep/supply/resupply_crate.mdl"

ENT.HasLoadouts           = true
ENT.OpenTime              = 4
ENT.AutomaticFrameAdvance = true

if CLIENT then return end

function ENT:SpawnFunction(ply, tr, class)
    if not tr.Hit then return end

    local ent = ents.Create(class)
    ent:SetPos(tr.HitPos + tr.HitNormal)
    ent:SetAngles(Angle(0, ply:EyeAngles().y + 180, 0))
    ent:Spawn()
    ent:Activate()

    return ent
end

function ENT:Initialize()
    self.BaseClass.Initialize(self)
    self.Holds = {}
    self.CloseAt = 0
    self:ResetSequence("idle")
end

function ENT:Open()
    self.CloseAt = CurTime() + self.OpenTime
    if self.IsOpen then return end

    self.IsOpen = true
    self:ResetSequence("open")
end

function ENT:Close()
    self.IsOpen = false
    self:ResetSequence("close")
end

function ENT:Use(ply)
    if not IsValid(ply) or not ply:IsPlayer() or self.Holds[ply] then return end

    self:Open()

    if not SandSwep.HasSavedLoadout(ply) then
        self:Resupply(ply)
        return
    end

    self.Holds[ply] = { Start = CurTime() }
end

function ENT:UpdateHold(ply, hold)
    if not SandSwep.CanReachSupply(ply, self) then return false end

    local held = CurTime() - hold.Start

    if not ply:KeyDown(IN_USE) then
        if held < SandSwep.SupplyTapTime then
            self:Resupply(ply)
        else
            self:StopSound("SandSwep.LoadoutStart")
        end
        return false
    end

    if held >= SandSwep.SupplyTapTime and not hold.Started then
        hold.Started = true
        self:EmitSound("SandSwep.LoadoutStart")
    end

    if held < SandSwep.SupplyTapTime + SandSwep.SupplyHoldTime then return true end

    if SandSwep.ResetLoadout(ply) then self:EmitSound("SandSwep.LoadoutEnd") end

    return false
end

function ENT:Think()
    for ply, hold in pairs(self.Holds) do
        self.CloseAt = CurTime() + self.OpenTime
        if not self:UpdateHold(ply, hold) then self.Holds[ply] = nil end
    end

    if self.IsOpen and CurTime() >= self.CloseAt then self:Close() end

    self:NextThink(CurTime())

    return true
end
