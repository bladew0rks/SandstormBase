SWEP.TubeLifetime   = 30
SWEP.TossDelay      = 1.4

local function SpreadDirection(dir, spread, seed)
    if spread <= 0 then return dir end

    local ang = dir:Angle()
    return (dir + ang:Right() * util.SharedRandom(seed .. "_x", -spread, spread)
        + ang:Up() * util.SharedRandom(seed .. "_y", -spread, spread)):GetNormalized()
end

local function TossProp(owner, model, pos, ang, clearance, vel, spin)
    local tr = util.TraceLine({
        start = owner:EyePos(),
        endpos = pos,
        filter = owner,
        mask = MASK_SOLID,
    })
    if tr.Hit then pos = tr.HitPos + tr.HitNormal * clearance end

    local prop = ents.Create("prop_physics")
    if not IsValid(prop) then return end

    prop:SetModel(model)
    prop:SetPos(pos)
    prop:SetAngles(ang)
    prop:Spawn()
    prop:SetCollisionGroup(COLLISION_GROUP_DEBRIS)

    local phys = prop:GetPhysicsObject()
    if IsValid(phys) then
        phys:SetVelocity(owner:GetVelocity() + vel)
        phys:AddAngleVelocity(VectorRand() * spin)
    end

    return prop
end

local CASING_SURFACE = {
    [MAT_DIRT] = "dirt", [MAT_GRASS] = "dirt", [MAT_FOLIAGE] = "dirt", [MAT_SAND] = "dirt",
    [MAT_SNOW] = "dirt", [MAT_SLOSH] = "dirt", [MAT_WOOD] = "wood", [MAT_METAL] = "metal",
    [MAT_GRATE] = "metal", [MAT_VENT] = "metal", [MAT_COMPUTER] = "metal", [MAT_PLASTIC] = "carpet",
}
local TUBE_SURFACE = {
    [MAT_DIRT] = "dirt", [MAT_GRASS] = "grass", [MAT_FOLIAGE] = "grass", [MAT_SAND] = "sand",
    [MAT_SNOW] = "snow", [MAT_SLOSH] = "mud", [MAT_WOOD] = "wood", [MAT_METAL] = "solidmetal",
    [MAT_GRATE] = "metalvent", [MAT_VENT] = "metalvent", [MAT_COMPUTER] = "solidmetal", [MAT_PLASTIC] = "carpet",
}
local TUBE_IMPACT = {
    Path = "sandstorm/shared/tubedrop/launcher_%02d.ogg",
    Count = 6,
    Volume = 0.7,
    Pitch = { 96, 104 },
    SurfacePath = "sandstorm/shared/magdrop/surface_%s_%02d.ogg",
    SurfaceCount = 6,
    SurfaceVolume = 1,
}
local IMPACT_MIN_SPEED = 50
local IMPACT_MAX_HITS = 4
local IMPACT_HIT_GAP = 0.12

local function SurfaceName(pos, filter, names, default)
    if bit.band(util.PointContents(pos), CONTENTS_WATER) ~= 0 then return "water" end

    local tr = util.TraceLine({
        start = pos + Vector(0, 0, 4),
        endpos = pos - Vector(0, 0, 12),
        filter = filter,
        mask = MASK_SOLID,
    })
    return tr.Hit and names[tr.MatType] or default
end

local function AddImpactSounds(prop, play)
    local phys = prop:GetPhysicsObject()
    if IsValid(phys) then phys:SetMaterial("gmod_silent") end

    local hits, nextHit = 0, 0
    prop:AddCallback("PhysicsCollide", function(ent, data)
        local now = CurTime()
        if data.Speed < IMPACT_MIN_SPEED or hits >= IMPACT_MAX_HITS or now < nextHit then return end

        local strength = math.Clamp(data.Speed / 250, 0.2, 1) * (hits == 0 and 1 or 0.6)
        hits, nextHit = hits + 1, now + IMPACT_HIT_GAP
        play(ent, data.HitPos, strength)
    end)
end

local function AddCasingImpact(prop, impact)
    AddImpactSounds(prop, function(ent, pos, strength)
        local surf = SurfaceName(pos, ent, CASING_SURFACE, "concrete")
        local volume = impact.Volume * (impact.Gain and impact.Gain[surf] or 1) * strength

        ent:EmitSound(string.format(impact.Path, surf, math.random(impact.Count)), impact.Level or 70,
            math.random(impact.Pitch[1], impact.Pitch[2]), volume)
    end)
end

local function AddTubeImpact(prop, impact)
    AddImpactSounds(prop, function(ent, pos, strength)
        local surf = SurfaceName(pos, ent, TUBE_SURFACE, "gravel")
        local pitch = math.random(impact.Pitch[1], impact.Pitch[2])

        ent:EmitSound(string.format(impact.Path, math.random(impact.Count)), 70, pitch, impact.Volume * strength)
        ent:EmitSound(string.format(impact.SurfacePath, surf, math.random(impact.SurfaceCount)), 70, pitch,
            impact.SurfaceVolume * strength)
    end)
end

function SWEP:LauncherBlocksFire()
    if self:Clip1() > 0 and not self:IsChambered() then
        if not self:IsReloading() and not self:IsActionBusy() then self:ResumeStagedReload() end
        return true
    end
    return false
end

function SWEP:ShootProjectile()
    local owner = self:GetOwner()
    self:ShootEffects()
    if self.Disposable then self._tossAt = CurTime() + self.TossDelay end

    if not SERVER or not IsValid(owner) then return end
    if self.Grenade then return self:ShootGrenade(owner) end

    local cfg = self.Rocket
    local shootPos = self:GetBulletSource()
    local aim = SpreadDirection(self:GetAimDirection(), self:GetCurrentSpread(), "sandswep_rocket")

    local target = util.TraceLine({
        start = shootPos,
        endpos = shootPos + aim * 16384,
        filter = owner,
        mask = MASK_SHOT,
    }).HitPos

    local eyeAng = owner:EyeAngles()
    local launchPos = shootPos + aim * 30 + eyeAng:Right() * 3 - eyeAng:Up() * 2
    local tr = util.TraceLine({
        start = shootPos,
        endpos = launchPos,
        filter = owner,
        mask = MASK_SHOT,
    })
    local start = tr.Hit and (tr.HitPos - aim * 2) or launchPos

    local dir = (target - start):GetNormalized()
    if dir:Dot(aim) < 0.95 then dir = aim end

    local rocket = ents.Create("sandswep_rpg7_rocket")
    if IsValid(rocket) then
        if cfg.Model then rocket.Model = cfg.Model end
        rocket:SetPos(start)
        rocket:SetAngles(dir:Angle())
        rocket:SetOwner(owner)

        rocket.Attacker = owner
        rocket.Damage, rocket.Radius = cfg.Damage, cfg.Radius
        rocket.ArmDistance, rocket.DudDamage = cfg.ArmDistance, cfg.DudDamage
        rocket.LaunchSpeed, rocket.MaxSpeed = cfg.LaunchSpeed, cfg.MaxSpeed
        rocket.Gravity = cfg.Gravity or rocket.Gravity
        rocket.StartPos = shootPos

        rocket:Launch(dir, owner:GetVelocity() * 0.3)
        rocket:Spawn()
    end

    self:BackBlast(shootPos, aim)
end

local ARC_RANGE = 16384
local ARC_MIN_SPEED = 700

local function ArcSpeed(gravity, far, height, slope)
    local drop = far * slope - height
    if drop <= 0 then return math.huge end

    return math.sqrt(gravity * far * far * (1 + slope * slope) / (2 * drop))
end

local function ArcSlope(gravity, far, height, speed)
    local square = speed * speed
    local root = square * square - gravity * (gravity * far * far + 2 * height * square)
    if root < 0 then return end

    return (square - math.sqrt(root)) / (gravity * far)
end

function SWEP:GetGrenadeStart(owner)
    local eyeAng = owner:EyeAngles()
    return owner:GetShootPos() + self:GetAimDirection() * 18 - eyeAng:Up() * 3 + eyeAng:Right() * 2
end

function SWEP:GetGrenadeShot(owner, cfg)
    local aim = self:GetAimDirection()
    local barrel = cfg.AlongBarrel and self:GetBarrelDirection()
    if not barrel then return aim, cfg.Velocity end
    if self:GetAimProgress() <= 0.5 then return barrel, cfg.Velocity end

    local eye = owner:GetShootPos()
    local tr = util.TraceLine({ start = eye, endpos = eye + aim * ARC_RANGE, filter = owner, mask = MASK_SHOT })
    local way = tr.HitPos - self:GetGrenadeStart(owner)
    local far, height = way:Length2D(), way.z
    local gravity = physenv.GetGravity():Length()
    if not tr.Hit or tr.HitSky or far < 1 or gravity < 1 then return barrel, cfg.Velocity end

    local slope = barrel.z / math.max(barrel:Length2D(), 0.01)
    local wanted = ArcSpeed(gravity, far, height, slope)
    local speed = math.Clamp(wanted, math.min(ARC_MIN_SPEED, cfg.Velocity), cfg.Velocity)
    if speed ~= wanted then
        slope = ArcSlope(gravity, far, height, speed)
        if not slope then return barrel, cfg.Velocity end
    end

    local dir = Vector(way.x / far, way.y / far, slope)
    dir:Normalize()

    return dir, speed
end

function SWEP:ShootGrenade(owner)
    local dir, speed = self:GetGrenadeShot(owner, self.Grenade)
    self:LaunchGrenade(owner, self.Grenade, SpreadDirection(dir, self:GetCurrentSpread(), "sandswep_gl"), speed)
end

function SWEP:LaunchGrenade(owner, cfg, dir, speed)
    local start, launchPos = owner:GetShootPos(), self:GetGrenadeStart(owner)
    local tr = util.TraceLine({
        start = start,
        endpos = launchPos,
        filter = owner,
        mask = MASK_SHOT,
    })

    local nade = ents.Create("sandswep_40mm")
    if not IsValid(nade) then return end
    if cfg.Model then nade.Model = cfg.Model end

    nade:SetPos(tr.Hit and (tr.HitPos - dir * 2) or launchPos)
    nade:SetAngles(dir:Angle())
    nade:SetOwner(owner)

    nade.Attacker = owner
    nade.Damage, nade.Radius = cfg.Damage, cfg.Radius
    nade.ArmDistance, nade.DudDamage = cfg.ArmDistance, cfg.DudDamage

    nade:Spawn()
    nade.StartPos = start
    nade:Launch(dir * (speed or cfg.Velocity) + owner:GetVelocity() * 0.5)
end

function SWEP:BackBlast(shootPos, aim)
    local owner = self:GetOwner()
    local blast = self.Rocket.BackBlast
    local rear = shootPos - aim * 30

    local fx = EffectData()
    fx:SetOrigin(rear)
    fx:SetNormal(-aim)
    fx:SetScale(2)
    fx:SetMagnitude(2)
    fx:SetRadius(40)
    util.Effect("ThumperDust", fx, true, true)

    if not blast or blast.Range <= 0 then return end

    for _, ent in ipairs(ents.FindInSphere(rear - aim * blast.Range * 0.5, blast.Range * 0.6)) do
        local isTarget = ent ~= owner and (ent:IsPlayer() or ent:IsNPC())
        local behind = isTarget and (ent:WorldSpaceCenter() - shootPos):GetNormalized():Dot(-aim) > 0.6
        local blocked = behind and util.TraceLine({
            start = shootPos,
            endpos = ent:WorldSpaceCenter(),
            filter = { owner, self, ent },
            mask = MASK_SOLID,
        }).Hit

        if behind and not blocked then
            local dmg = DamageInfo()
            dmg:SetDamage(blast.Damage)
            dmg:SetDamageType(DMG_BURN)
            dmg:SetAttacker(owner)
            dmg:SetInflictor(self)
            dmg:SetDamageForce(-aim * 3000)
            ent:TakeDamageInfo(dmg)
        end
    end
end

function SWEP:IsRoundShown()
    local roundBg = self.RoundBodygroup
    if not roundBg then return true end
    if roundBg.OnlyReloading then return self:IsReloading() end
    if self:Clip1() > 0 then return true end

    if self:IsReloading() then
        local entry = self:GetCurrentReloadEntry()
        return istable(entry) and entry.InsertAt ~= nil and self:GetReloadAnimTime() >= entry.InsertAt
    end

    return false
end

function SWEP:ThrowTube()
    if not SERVER or not self.TubeModel then return end

    local owner = self:GetOwner()
    if not IsValid(owner) then return end

    local eyeAng = owner:EyeAngles()
    local fwd, right = Angle(0, eyeAng.y, 0):Forward(), Angle(0, eyeAng.y, 0):Right()
    local pos = owner:EyePos() + right * 14 - Vector(0, 0, 18) + fwd * 6

    local ang = Angle(math.Rand(-15, 15), eyeAng.y + 90 + math.Rand(-20, 20), math.Rand(-20, 20))
    local prop = TossProp(owner, self.TubeModel, pos, ang, 6, right * 110 + fwd * 30 + Vector(0, 0, 40), 180)
    if not prop then return end

    AddTubeImpact(prop, self.TubeImpact or TUBE_IMPACT)
    SafeRemoveEntityDelayed(prop, self.TubeLifetime)
end

function SWEP:IsResumedReload()
    return self:GetReloadState() == SandSwep.BaseShared.RELOAD_RESUME
end

function SWEP:UpdateTubeToss()
    if not self.TubeModel then return end

    local key
    if self:IsReloading() then
        local entry = self:GetCurrentReloadEntry()
        local magOut = istable(entry) and entry.MagOut
            and not self:IsResumedReload()
            and self:GetReloadAnimTime() >= entry.MagOut

        if magOut then
            key = self:GetActionStart()
        end
    elseif self._lastTossAt and CurTime() >= self._lastTossAt then
        key = self._lastTossAt
    end

    if key and self._tubeKey ~= key then
        self._tubeKey = key
        self:ThrowTube()
    end
end

function SWEP:DropReloadCasing()
    local casing = self.ReloadCasing
    local owner = self:GetOwner()
    if not SERVER or not casing or not IsValid(owner) then return end

    local eyeAng = owner:EyeAngles()
    local fwd, right = Angle(0, eyeAng.y, 0):Forward(), Angle(0, eyeAng.y, 0):Right()
    local pos = owner:EyePos() - fwd * 14 + right * 8 - Vector(0, 0, 10)

    local ang = Angle(math.Rand(-20, 20), eyeAng.y + 90 + math.Rand(-30, 30), math.Rand(-20, 20))
    local prop = TossProp(owner, casing.Model, pos, ang, 4, fwd * -50 + right * 40 - Vector(0, 0, 20), 120)
    if not prop then return end

    if casing.Impact then
        AddCasingImpact(prop, casing.Impact)
    elseif casing.Sound then
        prop:EmitSound(casing.Sound, 65)
    end
    SafeRemoveEntityDelayed(prop, casing.Lifetime or 30)
end

function SWEP:UpdateReloadCasing()
    local casing = self.ReloadCasing
    if not casing or not self:IsReloading() or self:IsResumedReload() then return end
    if self:GetReloadAnimTime() < casing.Time then return end

    local key = self:GetActionStart()
    if self._casingKey ~= key then
        self._casingKey = key
        self:DropReloadCasing()
    end
end

function SWEP:UpdateDisposable()
    if not self.Disposable or not self._tossAt or CurTime() < self._tossAt then return end
    if self:Clip1() > 0 or self:IsReloading() or self:GetSprinting() or self:IsHolstering() then return end

    self._tossAt = nil

    if #self:GetMags() > 0 then
        self:StartReload()
        return
    end

    local len = self:GetAnimLength("toss")
    if len and len > 0 and self:PlayAnim("toss") then
        local entry = self:GetAnimEntry("toss")
        self._lastTossAt = CurTime() + ((istable(entry) and entry.MagOut) or len)
        self:BeginAction("ready", len)
        self:SetNextPrimaryFire(CurTime() + len)
        self._stripAt = CurTime() + len
    else
        self._stripAt = CurTime()
    end
end

function SWEP:UpdateLauncher()
    self:UpdateDisposable()
    self:UpdateTubeToss()
    self:UpdateReloadCasing()

    if SERVER and self._stripAt and CurTime() >= self._stripAt then
        self._stripAt = nil
        local owner = self:GetOwner()
        if IsValid(owner) and owner:IsPlayer() and self:Clip1() <= 0 and #self:GetMags() == 0 then
            owner:StripWeapon(self:GetClass())
            return true
        end
    end

    return false
end

function SWEP:LauncherDeploy()
    if self.Disposable and self:Clip1() <= 0 then
        self._tossAt = CurTime() + math.max(self:GetAnimLength("draw") or 0, self.DeployTime or 0.4)
    end
end
