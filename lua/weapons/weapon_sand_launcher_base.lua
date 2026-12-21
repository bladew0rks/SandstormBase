AddCSLuaFile()
DEFINE_BASECLASS("weapon_sand_base")

SWEP.Base           = "weapon_sand_base"
SWEP.PrintName      = "Sandstorm Launcher Base"
SWEP.Category       = "Sandstorm SWEPs"
SWEP.SubCategory    = "Launchers"
SWEP.Spawnable      = false
SWEP.Launcher       = true

SWEP.WorldModel     = "models/weapons/w_rocket_launcher.mdl"
SWEP.UseHands       = true
SWEP.ViewModelFOV   = 75
SWEP.HoldType       = "rpg"
SWEP.Slot           = 4

SWEP.Primary.ClipSize       = 1
SWEP.Primary.DefaultClip    = 1
SWEP.Primary.Ammo           = "RPG_Round"
SWEP.Primary.Damage         = 0
SWEP.Primary.NumShots       = 1
SWEP.Primary.Spread         = 0.006
SWEP.Primary.RPM            = 60
SWEP.Primary.Recoil         = 3
SWEP.Primary.DryFireSound   = "SandSwep.Dry.Launcher"

SWEP.ChamberRound           = false
SWEP.ShellModel             = ""
SWEP.FireModes              = { "safe", "semi" }
SWEP.DefaultFireMode        = "semi"
SWEP.AimTime                = 0.5
SWEP.AimMoveSpeed           = 0.6
SWEP.ReloadSpeed            = 1

SWEP.Rocket = {
    Damage = 400,
    Radius = 350,
    ArmDistance = 262,
    DudDamage = 90,
    LaunchSpeed = 2400,
    MaxSpeed = 5800,
    Gravity = 320,
    BackBlast = { Range = 160, Damage = 45 },
}

SWEP.RoundBodygroup = nil
SWEP.TubeModel      = nil
SWEP.TubeLifetime   = 30
SWEP.Disposable     = false
SWEP.TossDelay      = 1.4
SWEP.ReloadCasing   = nil

function SWEP:ShootBullet()
    return BaseClass.ShootProjectile(self)
end

function SWEP:ShootProjectile()
    return self:ShootBullet()
end
