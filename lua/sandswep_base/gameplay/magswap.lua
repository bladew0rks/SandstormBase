local Shared = SandSwep.BaseShared
local RELOAD_QUICK = Shared.RELOAD_QUICK

local NW_SWAP, NW_FROM, NW_ROUNDS = "SandSwepMagSwap", "SandSwepMagFrom", "SandSwepMagFromRounds"

function SWEP:GetReloadSwapTime()
    local entry = not self.InsertReload and self:GetCurrentReloadEntry()
    if not istable(entry) then return 0 end
    if entry.ShowMagAt then return entry.ShowMagAt end
    if entry.MagOut and entry.MagIn then return (entry.MagOut + entry.MagIn) * 0.5 end
    return 0
end

function SWEP:QueueMagSwap(fromId, fromRounds)
    if not SERVER or self:UsesInsertReload() then return end

    local owner = self:GetOwner()
    if not IsValid(owner) or not owner:IsPlayer() or owner:GetActiveWeapon() ~= self then return end

    self:SetNW2Bool(NW_SWAP, true)
    self:SetNW2String(NW_FROM, fromId or "")
    self:SetNW2Int(NW_ROUNDS, math.max(fromRounds or 0, 0))
end

function SWEP:ClearMagSwap()
    self._magSwapPassed = nil
    self:SetNW2Bool(NW_SWAP, false)
end

hook.Add("SandSwep_ReloadFinished", "SandSwep_MagSwap", function(wep)
    if wep.ClearMagSwap and wep:IsMagSwapPending() then wep:ClearMagSwap() end
end)

function SWEP:IsMagSwapPending()
    return self:GetNW2Bool(NW_SWAP, false)
end

function SWEP:MagSwapPassed()
    return self:IsReloading() and self:GetReloadAnimTime() >= self:GetReloadSwapTime()
end

function SWEP:GetMagSwapFrom()
    if not self:IsMagSwapPending() or self:MagSwapPassed() then return end

    local from = self:GetNW2String(NW_FROM, "")
    if from == "" or not SandSwep.Attachments[from] then return end
    return from, self:GetNW2Int(NW_ROUNDS, 0)
end

local function SetName(wep, def)
    if not def then return "base" end
    return (wep.AttAnimSets and def.ID and wep.AttAnimSets[def.ID]) or def.AnimSet or "base"
end

function SWEP:GetMagSwapSets()
    if not self:IsMagSwapPending() then return end

    local from = SandSwep.Attachments[self:GetNW2String(NW_FROM, "")]
    if not from then return end

    local to
    for _, _, def in self:IterAttachments() do
        if def.Slot == "magazine" then to = def break end
    end

    local fromSet, toSet = SetName(self, from), SetName(self, to)
    if fromSet == toSet then return end
    return fromSet, toSet, from
end

function SWEP:GetMagSwapReloadAnim(base)
    if base ~= "reload" and base ~= "reload_empty" then return end

    local fromSet, toSet = self:GetMagSwapSets()
    if not fromSet then return end

    local suffix = base == "reload_empty" and "reloadempty" or "reload"
    local seqs = SandSwep.GetModelSequences(self.ViewModel)
    if not seqs[toSet .. "_swap_" .. fromSet .. "_" .. suffix] then return end
    return "swap_" .. fromSet .. "_" .. suffix
end

function SWEP:HasMagSwapAnims()
    local fromSet, toSet = self:GetMagSwapSets()
    if not fromSet then return false end
    return SandSwep.GetModelSequences(self.ViewModel)[toSet .. "_swap_" .. fromSet .. "_reload"] ~= nil
end

function SWEP:GetMagSwapAnimDef()
    local fromSet, _, from = self:GetMagSwapSets()
    if not fromSet or self:HasMagSwapAnims() then return end
    return from
end

function SWEP:GetCurrentReloadAnimName()
    local empty = self:GetReloadEmpty()
    if self:GetReloadState() == RELOAD_QUICK then return empty and "reload_speed_empty" or "reload_speed" end
    return empty and "reload_empty" or "reload"
end

function SWEP:SpliceMagSwapReload()
    local before = self:GetMagSwapAnimDef()
    local oldAnim = before and self:GetAnimEntry(self:GetCurrentReloadAnimName())
    self:ClearMagSwap()

    local animName = self:GetCurrentReloadAnimName()
    local entry = self:GetAnimEntry(animName)
    if not before or not entry or entry == oldAnim then return end

    local speed = self:GetReloadSpeed()
    local commit, len = self:GetAnimCommit(animName)
    local swap = self:GetReloadSwapTime()
    local ct = CurTime()
    local start = ct - swap / speed
    local finish = math.max(start + commit / speed, ct + 0.1)

    self:SetActionStart(start)
    self:SetActionUntil(finish)
    self:SetNextPrimaryFire(finish)
    self:PlayAnim(animName, speed, math.Clamp(swap / math.max(len, 0.01), 0, 0.99))

    local quick = self:GetReloadState() == RELOAD_QUICK
    local empty = self:GetReloadEmpty()
    local soundSet = quick and (empty and "reload_quick_empty" or "reload_quick") or (empty and "reload_empty" or "reload")
    self:SwitchSoundSet(soundSet, len / speed)
    self:SetSoundSetStart(start)
    self:SetSoundSetLast(swap / speed)
end

function SWEP:ThinkMagSwap()
    if not self:IsMagSwapPending() then return end

    local owner = self:GetOwner()
    if not IsValid(owner) or not owner:IsPlayer() or owner:GetActiveWeapon() ~= self then
        self:ClearMagSwap()
        return
    end

    if self:IsReloading() then
        if self:MagSwapPassed() then
            if self:HasMagSwapAnims() then self._magSwapPassed = true else self:SpliceMagSwapReload() end
        end
        return
    end

    if self._magSwapPassed then
        self:ClearMagSwap()
        return
    end

    if owner.SandSwepMenuOpen or self:ActionBlocks("reload") then return end

    self:StartReload()
    if not self:IsReloading() then self:ClearMagSwap() end
end
