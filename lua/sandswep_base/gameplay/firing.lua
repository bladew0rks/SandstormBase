-- Firing

local MALF_MISFIRE = SandSwep.BaseShared.MALF_MISFIRE

local cvRecoilMult = GetConVar("sv_sandswep_recoil_mult")
local cvCrouchRecoil = GetConVar("sv_sandswep_crouch_recoil")
local cvDamageMult = GetConVar("sv_sandswep_damage_mult")

local UNITS_PER_METER = 39.37

function SWEP:GetDamageMult()
    return cvDamageMult:GetFloat()
end

function SWEP:GetAmmoDef()
    local cache = self:AttCache()

    if cache.ammoDef == nil then
        cache.ammoDef = false
        for _, _, def in self:IterAttachments() do
            if def.AmmoType then cache.ammoDef = def end
        end
    end

    return cache.ammoDef or nil
end

function SWEP:GetAmmoReference()
    local id = self.AmmoReference
    return id and SandSwep.Attachments[id] or nil
end

function SWEP:GetAmmoScale(key)
    local ammo = self:GetAmmoDef()
    local value = ammo and ammo[key]
    if not value then return 1 end

    local ref = self:GetAmmoReference()
    local base = ref and ref[key]
    if not base or base <= 0 then return 1 end

    return value / base
end

function SWEP:GetTracerInterval(ammo)
    if ammo and ammo.Tracer then return ammo.Tracer end
    if self.TracerAmmo and not (ammo and ammo.TracerRounds) then return 0 end

    return 1
end

function SWEP:GetPelletCount()
    local baseCount = self.Primary.NumShots or 1
    local ammo = self:GetAmmoDef()

    if not ammo then return baseCount end
    if ammo.Pellets then return ammo.Pellets end

    return math.max(1, math.Round(baseCount * (ammo.PelletMult or 1)))
end

local function AmmoHit(wep, ammo, attacker, tr, dmg)
    local falloff = ammo.Falloff
    if falloff then
        local dist = tr.HitPos:Distance(tr.StartPos)
        local range = math.max(falloff.End - falloff.Start, 1)
        local frac = math.Clamp((dist - falloff.Start) / range, 0, 1)
        dmg:ScaleDamage(Lerp(frac, 1, falloff.Min or 0))
    end

    if not SERVER then return end

    if ammo.ImpactParticle then ParticleEffect(ammo.ImpactParticle, tr.HitPos, tr.HitNormal:Angle()) end

    local ent = tr.Entity
    if ammo.Ignite and IsValid(ent) and (ent:IsPlayer() or ent:IsNPC() or ent:GetClass() == "prop_physics") then
        ent:Ignite(ammo.Ignite)
    end

    local explosion = ammo.Explode
    if not explosion then return end

    local pos = tr.HitPos + tr.HitNormal * 2

    if explosion.Particle then
        ParticleEffect(explosion.Particle, tr.HitPos, tr.HitNormal:Angle())
    else
        local fx = EffectData()
        fx:SetOrigin(pos)
        fx:SetNormal(tr.HitNormal)
        fx:SetMagnitude(explosion.Magnitude or 1)
        fx:SetScale(explosion.Scale or 1)
        fx:SetRadius(explosion.Radius)
        util.Effect(explosion.Effect or "HelicopterMegaBomb", fx, true, true)
    end

    local pitch = explosion.SoundPitch or { 110, 125 }
    sound.Play(explosion.Sound or "BaseExplosionEffect.Sound", pos, explosion.SoundLevel or 85, math.random(pitch[1], pitch[2]), explosion.SoundVolume or 0.7)

    local inflictor = IsValid(wep) and wep or attacker
    util.BlastDamage(inflictor, attacker, pos, explosion.Radius, explosion.Damage * wep:GetDamageMult())
    util.Decal("SmallScorch", tr.HitPos + tr.HitNormal, tr.HitPos - tr.HitNormal)
end

function SWEP:GetCalibre()
    local ballistics = SandSwep.Ballistics
    if not ballistics then return nil end

    local ammo = self:GetAmmoDef()
    local ref = self:GetAmmoReference()
    local name = ammo and ammo.Calibre or ref and ref.Calibre or self.Calibre or ballistics.AmmoCalibres[self.Primary.Ammo] or "556x45"

    return ballistics.Calibres[name] or ballistics.Calibres["556x45"]
end

function SWEP:GetMuzzleVelocity()
    local def = self:GetCalibre()
    local ammo = self:GetAmmoDef()
    local speed = self.MuzzleVelocity or def.Velocity

    return speed * (ammo and ammo.VelocityMult or 1) * self:GetAmmoScale("MuzzleVelocity") * self:GetStatMult("Velocity")
end

function SWEP:UsesBallistics(numBullets)
    local ballistics = SandSwep.Ballistics
    if not ballistics or not ballistics.Enabled() then return false end
    if numBullets ~= 1 or (self.Primary.NumShots or 1) > 1 or self.Hitscan then return false end

    local ammo = self:GetAmmoDef()
    return not (ammo and ammo.Hitscan)
end

local breachTraceOut = {}
local breachEndScratch = Vector()

function SWEP:TryBreach(src, dir, force)
    if not SERVER or not SandSwep.BreachDoor or not SandSwep.ShotgunBreachEnabled() then return end
    if not force and self:GetPelletCount() <= 1 and not self.CanBreach then return end

    local owner = self:GetOwner()
    local range = SandSwep.BreachShotgunRange
    breachEndScratch:SetUnpacked(src.x + dir.x * range, src.y + dir.y * range, src.z + dir.z * range)
    local tr = SandSwep.TraceLine(src, breachEndScratch, owner, MASK_SHOT, breachTraceOut)

    SandSwep.BreachDoor(tr.Entity, dir, 420, owner)
end

function SWEP:GetRecoilScale()
    local scale = cvRecoilMult:GetFloat()
    local owner = self:GetOwner()

    if IsValid(owner) and owner:IsPlayer() and owner:Crouching() then
        scale = scale * cvCrouchRecoil:GetFloat()
    end

    return scale
end

function SWEP:PrimaryAttack()
    if self:GetGLMode() then
        if self:IsGLReloading() or self:GetSprintProgress() > 0 then return end
        if self:GetTriggerHeld() then return end

        self:SetTriggerHeld(true)
        self:FireGL()
        return
    end

    if self:IsReloading() or self:IsSafe() then return end
    if self:GetSprintProgress() > 0 then return end

    if self:IsBoltAction() and self:GetNeedsCycle() and self:Clip1() > 0 then
        self:SetTriggerHeld(true)
        return
    end

    if self:GetBurstLeft() > 0 then return end

    local mode = self:GetFireMode()
    if mode ~= "auto" and self:GetTriggerHeld() then return end
    self:SetTriggerHeld(true)

    if mode == "burst" and self:IsChambered() then
        self:SetBurstLeft(self.BurstCount)
    end

    self:FireShot()
end

function SWEP:FireShot()
    local owner = self:GetOwner()
    if self.Launcher and self:LauncherBlocksFire() then return end

    if self:IsMalfunctioning() then
        self:SetBurstLeft(0)
        if self:GetDryClicked() then return end

        self:SetDryClicked(true)
        self:MalfunctionClick(false)
        return
    end

    if not self:IsChambered() then
        self:SetBurstLeft(0)
        if self:GetDryClicked() then return end

        self:SetDryClicked(true)
        self:EmitSound(self.Primary.DryFireSound)

        local aimed = self:GetAimProgress() > 0.5
        self:PlayAnim(aimed and self:HasAnim("iron_dryfire") and "iron_dryfire" or "dryfire")
        self:SetNextPrimaryFire(CurTime() + 0.3)
        return
    end

    local malf = self:RollMalfunction()
    if malf == MALF_MISFIRE then
        self:SetMalfunctionState(malf)
        self:SetDryClicked(true)
        self:MalfunctionClick(true)
        return
    end

    local delay = 60 / self:GetRPM()
    local burstLeft = self:GetBurstLeft()
    if burstLeft > 0 then
        burstLeft = burstLeft - 1
        self:SetBurstLeft(burstLeft)
        if burstLeft == 0 then delay = delay + self.BurstDelay end
    end

    self:SetNextPrimaryFire(CurTime() + delay)
    self:PlayFireSounds(self:Clip1() - 1)
    self:ArmBurstTail(60 / self:GetRPM())
    self:UpdateHearingLoss()
    self:SetVMPlaybackRate(1)
    if self.Launcher then
        self:ShootProjectile()
    else
        self:ShootBullet(self.Primary.Damage, self:GetPelletCount(), self:GetCurrentSpread(), self.Primary.Ammo)
    end
    self:SetClip1(self:Clip1() - 1)

    if not self:IsBoltAction() then self:EjectCasing() end
    if self:Clip1() <= 0 then
        if self.EmptySound then self:EmitSound(self.EmptySound) end
        self:EjectLiveRound("EmptyEjects")
    end

    self:ApplyShotWear()
    if malf > 0 and self:Clip1() > 0 then self:SetMalfunctionState(malf) end

    if owner:IsPlayer() then
        self:ApplyRecoil(owner)
    end
end

function SWEP:ApplyRecoil(owner)
    local recoil = self.Primary.Recoil
        * Lerp(self:GetAimProgress(), 1, self.AimRecoilMult)
        * self:GetStatMult("Recoil")
        * self:GetRecoilScale()

    if self:GetBipodDeployed() then
        recoil = recoil * (self.Bipod.RecoilMult or 0.1)
    end

    local lateral = recoil * self:GetStatMult("RecoilLateral")
    local vmr = self.VMRecoil
    if vmr and (vmr.Model == "spring" or SandSwep.VMRecoilModels[vmr.Model or ""]) then
        local punch = vmr.ViewPunchScale or 0
        if punch > 0 then
            owner:ViewPunch(Angle(-recoil * punch, util.SharedRandom("sandswep_recoil", -lateral, lateral) * 0.25 * punch, 0))
        end
        return
    end

    owner:ViewPunch(Angle(-recoil, util.SharedRandom("sandswep_recoil", -lateral, lateral) * 0.5, 0))

    if (game.SinglePlayer() and SERVER) or (CLIENT and IsFirstTimePredicted()) then
        local ang = owner:EyeAngles()
        ang.p = ang.p - recoil * 0.5
        ang.y = ang.y + util.SharedRandom("sandswep_recoil_y", -lateral, lateral) * 0.25
        owner:SetEyeAngles(ang)
    end
end

function SWEP:GetAimDirection()
    local owner = self:GetOwner()

    if not IsValid(owner) then return self:GetForward() end
    if not owner:IsPlayer() then return owner:GetAimVector() end

    local ang = owner:EyeAngles() + owner:GetViewPunchAngles()
    return ang:Forward()
end

SWEP.BarrelZero = 100

local BARREL_MAX_DIST = 60
local BARREL_MIN_DOT = math.cos(math.rad(80))
local BARREL_STALE = 0.5
local BARREL_ADS_OFFSET = 0.45

local cvBarrel = GetConVar("sv_sandswep_barrelbullets")

local function SetDirection(out, dir)
    out:Set(dir)
    out:Normalize()
    if out.x < BARREL_MIN_DOT then out:SetUnpacked(1, 0, 0) end
end

function SWEP:SetBarrelData(pos, dir, sight, tilt)
    local barrel = self._barrel
    if not barrel then
        barrel = { pos = Vector(), dir = Vector(), sight = Vector() }
        self._barrel = barrel
    end

    barrel.pos:Set(pos)
    if barrel.pos:LengthSqr() > BARREL_MAX_DIST * BARREL_MAX_DIST then
        barrel.pos:Normalize()
        barrel.pos:Mul(BARREL_MAX_DIST)
    end

    SetDirection(barrel.dir, dir)
    SetDirection(barrel.sight, sight)

    barrel.time = CurTime()
    barrel.tilt = math.Clamp(tilt or 0, 0, 90)
end

function SWEP:GetBarrelDirection()
    local owner = self:GetOwner()
    local barrel = self._barrel
    if not barrel or CurTime() - barrel.time > BARREL_STALE then return end
    if not IsValid(owner) or not owner:IsPlayer() then return end

    local dir = LocalToWorld(barrel.dir, angle_zero, vector_origin, owner:EyeAngles() + owner:GetViewPunchAngles())
    dir:Normalize()

    return dir
end

local barrelTrace, sightTrace = {}, {}
local barrelPosScratch = Vector()

function SWEP:GetBarrelShot()
    local owner = self:GetOwner()
    local shootPos = self:GetBulletSource()
    local aimDir = self:GetAimDirection()
    local barrel = self._barrel

    local usable = cvBarrel:GetBool()
        and IsValid(owner) and owner:IsPlayer()
        and barrel and CurTime() - barrel.time <= BARREL_STALE
        and not (CLIENT and owner:ShouldDrawLocalPlayer())

    if not usable then
        return shootPos, aimDir, shootPos, false
    end

    local blend = SandSwep.Math.Smoothstep01(self:GetAimProgress())
    blend = blend * (1 - math.Clamp(barrel.tilt / 5, 0, 1))

    local localPos = barrel.pos
    if blend > 0 then
        local target = Lerp(self:GetPointAimProgress(), BARREL_ADS_OFFSET, 1)
        local scale = Lerp(blend, 1, target)
        barrelPosScratch:SetUnpacked(localPos.x, localPos.y * scale, localPos.z * scale)
        localPos = barrelPosScratch
    end

    local aimAng = owner:EyeAngles() + owner:GetViewPunchAngles()
    local muzzle = LocalToWorld(localPos, angle_zero, shootPos, aimAng)
    local barrelDir = LocalToWorld(barrel.dir, angle_zero, vector_origin, aimAng)
    barrelDir:Normalize()

    local dir = barrelDir
    if blend > 0 then
        local sightDir = LocalToWorld(barrel.sight, angle_zero, vector_origin, aimAng)
        local maxDist = (self.BarrelZero or 100) * UNITS_PER_METER
        local seen = SandSwep.TraceLine(shootPos, shootPos + sightDir * maxDist, owner, MASK_SHOT, sightTrace)
        local zeroDist = math.max(seen.Fraction * maxDist, localPos.x + UNITS_PER_METER)
        local zeroDir = shootPos + sightDir * zeroDist - muzzle
        if self:UsesBallistics(self:GetPelletCount()) then
            local def = self:GetCalibre()
            local speed = self:GetMuzzleVelocity() * UNITS_PER_METER
            zeroDir.z = zeroDir.z + SandSwep.Ballistics.DropAt(def, SandSwep.Ballistics.TimeAtSpeed(def, speed), zeroDist)
        end
        zeroDir:Normalize()

        dir = LerpVector(blend, barrelDir, zeroDir)
        dir:Normalize()
    end

    local src = muzzle
    local tr = SandSwep.TraceLine(shootPos, muzzle, owner, MASK_SHOT, barrelTrace)
    if tr.Hit then
        src = tr.HitPos - (muzzle - shootPos):GetNormalized()
    end

    return src, dir, muzzle, true
end

if SERVER then
    util.AddNetworkString("sandswep_muzzle")

    local muzzleT = setmetatable({}, { __mode = "k" })
    local muzzlePosScratch, muzzleDirScratch, muzzleSightScratch = Vector(), Vector(), Vector()
    local MUZZLE_POS_INV = BARREL_MAX_DIST / 2047

    local function ReadDirection(out)
        local y, z = net.ReadInt(16) / 32767, net.ReadInt(16) / 32767
        out:SetUnpacked(math.sqrt(math.max(0, 1 - y * y - z * z)), y, z)
        return out
    end

    net.Receive("sandswep_muzzle", function(_, ply)
        if not IsValid(ply) then return end

        local now = SysTime()
        if now - (muzzleT[ply] or 0) < 1 / 100 then return end
        muzzleT[ply] = now

        muzzlePosScratch:SetUnpacked(
            net.ReadInt(12) * MUZZLE_POS_INV,
            net.ReadInt(12) * MUZZLE_POS_INV,
            net.ReadInt(12) * MUZZLE_POS_INV)
        local dir, sight = ReadDirection(muzzleDirScratch), ReadDirection(muzzleSightScratch)
        local tilt = net.ReadUInt(7)

        local wep = ply:GetActiveWeapon()
        if IsValid(wep) and wep.IsSandSwep and wep.SetBarrelData then
            wep:SetBarrelData(muzzlePosScratch, dir, sight, tilt)
        end
    end)
end

local bulletScratch = {}
local spreadScratch = Vector()

function SWEP:ShootBullet(damage, numBullets, aimcone, ammoType, force, tracer)
    local owner = self:GetOwner()
    local src, dir = self:GetBarrelShot()
    local ammo = self:GetAmmoDef()

    spreadScratch:SetUnpacked(aimcone, aimcone, 0)
    local bullet = bulletScratch
    bullet.Num = numBullets
    bullet.Src = src
    bullet.Dir = dir
    bullet.Spread = spreadScratch
    bullet.Tracer = tracer or 5
    bullet.TracerName = nil
    bullet.Force = force or 1
    bullet.Damage = damage * self:GetDamageMult() * self:GetStatMult("Damage") * self:GetAmmoScale("Damage")
    bullet.AmmoType = ammoType or self.Primary.Ammo
    bullet.Callback = nil

    if ammo then
        if ammo.TracerName then bullet.TracerName = ammo.TracerName end
        if ammo.Tracer then bullet.Tracer = ammo.Tracer end
        if ammo.Force then bullet.Force = bullet.Force * ammo.Force end

        if ammo.Falloff or ammo.Ignite or ammo.Explode then
            local wep = self
            bullet.Callback = function(attacker, tr, dmg)
                AmmoHit(wep, ammo, attacker, tr, dmg)
            end
        end
    end

    if self.TracerAmmo then bullet.Tracer = self:GetTracerInterval(ammo) end

    hook.Run("SandSwep_PreFireBullets", self, bullet)

    if self:UsesBallistics(bullet.Num) then
        self:FireBallistic(owner, bullet, ammo)
    else
        owner:FireBullets(bullet)
        if SERVER then
            SandSwep.Ballistics.SendCrack(owner, self:GetCalibre(), bullet.Src, bullet.Dir, self:GetMuzzleVelocity() * UNITS_PER_METER)
        end
    end
    self:TryBreach(src, dir)
    self:ShootEffects()
end

local fireDirScratch = Vector()
local ballisticOpts = {}

function SWEP:FireBallistic(owner, bullet, ammo)
    fireDirScratch:Set(bullet.Dir)
    local dir = fireDirScratch
    local spread = bullet.Spread or vector_origin
    local seed = self:GetShotCount()

    if spread.x > 0 or spread.y > 0 then
        local ang = dir:Angle()
        local right, up = ang:Right(), ang:Up()
        local x = (util.SharedRandom("SandSwepSpreadX1", -0.5, 0.5, seed) + util.SharedRandom("SandSwepSpreadX2", -0.5, 0.5, seed)) * spread.x
        local y = (util.SharedRandom("SandSwepSpreadY1", -0.5, 0.5, seed) + util.SharedRandom("SandSwepSpreadY2", -0.5, 0.5, seed)) * spread.y

        dir:SetUnpacked(
            dir.x + right.x * x + up.x * y,
            dir.y + right.y * x + up.y * y,
            dir.z + right.z * x + up.z * y)
        dir:Normalize()
    end

    local every = self:GetTracerInterval(ammo)
    ballisticOpts.Def = self:GetCalibre()
    ballisticOpts.Speed = self:GetMuzzleVelocity() * UNITS_PER_METER
    ballisticOpts.PenMult = (ammo and ammo.PenMult or 1) * self:GetAmmoScale("Penetration") * (self.PenetrationMult or 1)
    ballisticOpts.MinDamage = self.Primary.MinDamage
    ballisticOpts.Seed = seed
    ballisticOpts.Tracer = every > 0 and seed % every == 0

    SandSwep.Ballistics.Fire(owner, self, bullet.Src, dir, bullet, ballisticOpts)
end

function SWEP:ShootEffects()
    local owner = self:GetOwner()
    local aimed = self:GetAimProgress() > 0.5
    local baseAnim = (aimed and self:HasAnim("iron_fire")) and "iron_fire" or "fire"
    local spare = self.Tubes and self:GetOtherTube() or 0
    local manual = self:IsBoltAction()
    local fed = manual and self:GetFedShots() + 1 or 0
    local needsCycle = manual and self:Clip1() + spare > 1 and fed >= self:GetShotsPerCycle()
    if manual then self:SetFedShots((needsCycle or self:Clip1() + spare <= 1) and 0 or fed) end

    local anim = baseAnim
    if self:Clip1() + spare <= 1 and self:HasAnim(baseAnim .. "_last") then
        anim = baseAnim .. "_last"
    elseif needsCycle then
        anim = self:GetBoltAnim("fire")
    end

    self:PlayAnim(anim)
    if needsCycle then self:HoldBoltCycle(anim, CurTime()) end

    if IsValid(owner) then
        owner:SetAnimation(PLAYER_ATTACK1)
    end

    self:SetShotCount((self:GetShotCount() + 1) % 256)

    if SERVER and game.SinglePlayer() then
        self:CallOnClient("PlayMuzzleFX")
    elseif CLIENT and IsFirstTimePredicted() then
        self:PlayMuzzleFX()
    end
end

function SWEP:PlayMuzzleFX()
    if not CLIENT or not SandSwepFX then return end

    local owner = self:GetOwner()
    if not IsValid(owner) or owner ~= LocalPlayer() then return end

    SandSwepFX.WeaponShot(self, owner:ShouldDrawLocalPlayer())
    self._fovKickT = RealTime()
end

function SWEP:SecondaryAttack() end
