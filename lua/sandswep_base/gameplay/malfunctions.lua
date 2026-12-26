local Shared = SandSwep.BaseShared
local RegisterAction = Shared.RegisterAction

local cvChance = GetConVar("sv_sandswep_malfunctions")
local cvWear = GetConVar("sv_sandswep_durability_wear")
local cvStart = GetConVar("sv_sandswep_durability_start")

local MALF_NONE, MALF_MISFIRE, MALF_FEED = Shared.MALF_NONE, Shared.MALF_MISFIRE, 2
local MALF_KEYS = { "misfire", "feed", "shell", "softslide", "hardslide" }
local MALF_LABELS = { "Misfire", "Failure to feed", "Failure to eject", "Soft slide", "Hard slide" }
local LOSES_ROUND = { [MALF_MISFIRE] = true, [MALF_FEED] = true }

Shared.MALF_KEYS = MALF_KEYS
SandSwep.MalfunctionLabels = MALF_LABELS

local DEFAULTS = {
    Chance = 0.0015,
    Weights = { misfire = 30, feed = 25, shell = 25, softslide = 12, hardslide = 8 },
    FixChance = { hardslide = 0.6 },
    HeatPerShot = 0.012,
    HeatCool = 0.06,
    HeatStart = 0.3,
    HeatMult = 4,
    Wear = 0.03,
    CheckSpeed = 1,
}

local DURABILITY_SCALE = 1000
local HEAT_SCALE = 1000

local function Config(wep, key)
    local cfg = wep.Malfunctions
    if not istable(cfg) or cfg[key] == nil then return DEFAULTS[key] end

    return cfg[key]
end

local function Tick()
    return math.floor(CurTime() / engine.TickInterval() + 0.5)
end

function SWEP:UsesMalfunctions()
    return istable(self.Malfunctions)
end

function SWEP:GetMalfunctionKey()
    return MALF_KEYS[self:GetMalfunction()]
end

function SWEP:GetMalfunctionLabel()
    return MALF_LABELS[self:GetMalfunction()]
end

function SWEP:IsMalfunctioning()
    return self:GetMalfunction() ~= MALF_NONE
end

function SWEP:GetDurabilityPercent()
    return self:GetDurability() / DURABILITY_SCALE
end

function SWEP:InitDurability()
    if CLIENT or not self:UsesMalfunctions() then return end
    self:SetDurability(math.Round(cvStart:GetFloat() * DURABILITY_SCALE))
end

function SWEP:GetHeat()
    local elapsed = (Tick() - self:GetHeatTick()) * engine.TickInterval()
    return math.max(self:GetHeatMilli() / HEAT_SCALE - elapsed * Config(self, "HeatCool"), 0)
end

function SWEP:AddHeat(amount)
    local heat = math.min(self:GetHeat() + amount, 1)
    self:SetHeatMilli(math.Round(heat * HEAT_SCALE))
    self:SetHeatTick(Tick())
end

function SWEP:GetMalfunctionChance()
    local mult = cvChance:GetFloat()
    if mult <= 0 then return 0 end

    local wear = 1 - math.Clamp(self:GetDurabilityPercent() / 100, 0, 1)
    local start = Config(self, "HeatStart")
    local heat = math.max(self:GetHeat() - start, 0) / math.max(1 - start, 0.01)

    return Config(self, "Chance") * self:GetStatMult("MalfunctionChance") * mult * (0.1 + 3 * wear * wear) * (1 + Config(self, "HeatMult") * heat)
end

function SWEP:CanFixMalfunction(kind)
    return self:HasAnim("malf_fix_" .. MALF_KEYS[kind])
end

function SWEP:GetMalfunctionPool()
    local weights, total, pool = Config(self, "Weights"), 0, {}
    for kind, key in ipairs(MALF_KEYS) do
        local weight = weights[key] or 0
        if weight > 0 and self:CanFixMalfunction(kind) then
            total = total + weight
            pool[#pool + 1] = { kind, total }
        end
    end

    return pool, total
end

function SWEP:RollMalfunction()
    if not self:UsesMalfunctions() then return MALF_NONE end

    local chance = self:GetMalfunctionChance()
    if chance <= 0 then return MALF_NONE end

    local seed = self:GetShotCount()
    if util.SharedRandom("sandswep_malf", 0, 1, seed) >= chance then return MALF_NONE end

    local pool, total = self:GetMalfunctionPool()
    if total <= 0 then return MALF_NONE end

    local pick = util.SharedRandom("sandswep_malf_kind", 0, total, seed)
    for _, entry in ipairs(pool) do
        if pick < entry[2] then return entry[1] end
    end

    return pool[#pool][1]
end

function SWEP:SetMalfunctionState(kind)
    self:SetMalfunction(kind)
    self:SetMalfKnown(false)
    self:SetBurstLeft(0)
end

function SWEP:ApplyShotWear()
    if not self:UsesMalfunctions() then return end

    local wear = Config(self, "Wear") * self:GetStatMult("Wear") * cvWear:GetFloat() * DURABILITY_SCALE
    if wear > 0 then
        self:SetDurability(math.max(self:GetDurability() - math.max(math.Round(wear), 1), 0))
    end

    self:AddHeat(Config(self, "HeatPerShot"))
end

function SWEP:MalfunctionClick(misfire)
    local snd = misfire and Config(self, "MisfireSound") or self.Primary.DryFireSound
    if snd then self:EmitSound(snd) end

    if misfire then
        local aimed = self:GetAimProgress() > 0.5
        self:PlayAnim(aimed and self:HasAnim("iron_dryfire") and "iron_dryfire" or "dryfire")
    end

    self:SetNextPrimaryFire(CurTime() + 0.3)
end

function SWEP:GetMalfunctionBodygroups()
    local groups = self.MalfunctionBodygroups
    if not groups then return end

    local key = self:GetMalfunctionKey()
    local out = {}
    for name, values in pairs(groups) do
        out[name] = key and (values[key] or values.default) or 0
    end

    return out
end

function SWEP:GetMalfunctionIdleAnim()
    local key = self:GetMalfunctionKey()
    if not key then return end

    local name = "malf_idle_" .. key
    if self:HasAnim(name) then return name end
end

function SWEP:FinishMalfunctionFix()
    local kind = self:GetMalfunction()
    if kind == MALF_NONE then return end

    local chance = (Config(self, "FixChance") or {})[MALF_KEYS[kind]] or 1
    if chance < 1 and util.SharedRandom("sandswep_malf_fix", 0, 1, self:GetShotCount() + Tick()) >= chance then return end

    if LOSES_ROUND[kind] and self:Clip1() > 0 then
        self:SetClip1(self:Clip1() - 1)
        self:EjectLiveRound()
    end

    self:SetMalfunction(MALF_NONE)
    self:SetMalfKnown(false)
end

local CHECK_BLOCKS = {
    aim = true,
    reload = true,
    gl = true,
    bipod = true,
    sprint = true,
    fidget = true,
    melee = true,
    magcheck = true,
    firemode = true,
    inspect = true,
    chambercheck = true,
    firemodecheck = true,
    malfcheck = true,
    malffix = true,
}

local function CanCheck(wep)
    local current = wep:GetCurrentAction()
    if current and current.Name ~= "fidget" then return false, current.Name .. " is running" end
    if wep:IsReloading() then return false, "reloading" end
    if wep:GetGLMode() or wep:IsGLReloading() then return false, "launcher" end
    if wep:GetSprinting() then return false, "sprinting" end

    return true
end

local function PlayCheck(wep, anim)
    if not anim or not wep:HasAnim(anim) then return end

    local rate = math.max(Config(wep, "CheckSpeed"), 0.01)
    local len = wep:GetAnimLength(anim) / rate
    wep:SetBurstLeft(0)
    wep:PlayAnim(anim, rate)
    wep:SetNextPrimaryFire(CurTime() + len)
    if anim ~= "fidget" then wep:StartSoundSet(anim, len) end

    return len, rate
end

local function InspectAnim(wep)
    if wep:HasAnim("inspect") then return "inspect" end
    if not wep:IsBoltLocked() and wep:HasAnim("fidget") then return "fidget" end
end

RegisterAction("inspect", {
    Blocks = CHECK_BLOCKS,
    CanStart = CanCheck,
    Start = function(wep)
        local anim = InspectAnim(wep)
        local len = PlayCheck(wep, anim)
        if len and anim == "fidget" and wep.SoundEvents and wep.SoundEvents.fidget then wep:StartSoundSet("fidget", len) end

        return len
    end,
})

RegisterAction("chambercheck", {
    Blocks = CHECK_BLOCKS,
    CanStart = CanCheck,
    Start = function(wep) return PlayCheck(wep, "checkchamber") end,
})

RegisterAction("firemodecheck", {
    Blocks = CHECK_BLOCKS,
    CanStart = CanCheck,
    Start = function(wep) return PlayCheck(wep, "checkfiremode") end,
})

RegisterAction("malfcheck", {
    Blocks = CHECK_BLOCKS,
    CanStart = CanCheck,
    Start = function(wep)
        local key = wep:GetMalfunctionKey()
        local anim = key and "malf_check_" .. key
        return PlayCheck(wep, (anim and wep:HasAnim(anim)) and anim or "malf_check")
    end,
    Finish = function(wep) wep:SetMalfKnown(true) end,
})

RegisterAction("malffix", {
    Blocks = CHECK_BLOCKS,
    CanStart = CanCheck,
    Start = function(wep)
        local key = wep:GetMalfunctionKey()
        if not key then return end

        return PlayCheck(wep, "malf_fix_" .. key)
    end,
    Finish = function(wep) wep:FinishMalfunctionFix() end,
    Stop = function(wep) wep:StopSoundSet() end,
})

function SWEP:StartMalfunctionAction()
    if not self:IsMalfunctioning() then return false end

    if not self:GetMalfKnown() and self:HasAnim("malf_check") then
        return self:StartAction("malfcheck")
    end

    return self:StartAction("malffix")
end

function SWEP:StartInspect()
    if self:IsMalfunctioning() then return self:StartMalfunctionAction() end
    return self:StartAction("inspect")
end

function SWEP:StartChamberCheck()
    return self:StartAction("chambercheck")
end

function SWEP:StartFireModeCheck()
    return self:StartAction("firemodecheck")
end

if SERVER then
    local function Cheat(ply)
        return IsValid(ply) and (ply:IsAdmin() or GetConVar("sv_cheats"):GetBool())
    end

    concommand.Add("sandswep_repair", function(ply)
        if not Cheat(ply) then return end

        local wep = ply:GetActiveWeapon()
        if not IsValid(wep) or not wep.UsesMalfunctions or not wep:UsesMalfunctions() then return end

        wep:InitDurability()
        wep:SetMalfunction(MALF_NONE)
        wep:SetMalfKnown(false)
        wep:SetHeatMilli(0)
        wep:PlayIdleAnim()
    end)

    concommand.Add("sandswep_malfunction", function(ply, _, args)
        if not Cheat(ply) then return end

        local wep = ply:GetActiveWeapon()
        if not IsValid(wep) or not wep.UsesMalfunctions or not wep:UsesMalfunctions() then return end

        local kind = table.KeyFromValue(MALF_KEYS, string.lower(args[1] or ""))
        if not kind then
            local pool = wep:GetMalfunctionPool()
            if #pool == 0 then
                ply:ChatPrint("[sandswep] this weapon has no malfunctions")
                return
            end

            kind = pool[math.random(#pool)][1]
        end

        if not wep:CanFixMalfunction(kind) then
            ply:ChatPrint("[sandswep] this weapon has no " .. MALF_KEYS[kind] .. " animation")
            return
        end

        wep:SetMalfunctionState(kind)
        wep:PlayIdleAnim()
    end, nil, "Jam the held weapon: misfire, feed, shell, softslide, hardslide (random if omitted)")
end
