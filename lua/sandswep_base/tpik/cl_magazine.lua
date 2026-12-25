SANDTPIK = SANDTPIK or {}

SANDTPIK.PouchOffset = Vector(5, 7, 3)
SANDTPIK.PouchIn = 0.15
SANDTPIK.PouchOut = 0.22

local copyBone = SandSwep.Math.CopyBone
local smooth = SandSwep.Math.Smoothstep
local mathClamp, mathMax = math.Clamp, math.max

local boneMat = Matrix()

local function findSwap(wep, name)
    local swaps = wep.TPIKMagSwap
    if not istable(swaps) then return false end
    if swaps[name] then return swaps[name] end

    for pattern, swap in pairs(swaps) do
        if string.find(name, pattern) then return swap end
    end

    return false
end

local function currentSwap(wep, tpik, state)
    local seq, keys = tpik:GetSequence(), wep.TPIKMagSwap
    if state.swapSeq ~= seq or state.swapKeys ~= keys then
        local name = string.lower(tpik:GetSequenceName(seq) or "")
        local data = SandSwep.GetSequenceData(wep.ViewModel, name)

        state.swapSeq, state.swapKeys = seq, keys
        state.swap = data and data.len > 0 and findSwap(wep, name) or false
        state.swapLen = data and data.len or 0
        state.swapLast = data and mathMax(data.frames - 1, 1) or 1
    end

    return state.swap
end

function SANDTPIK.UpdateMagSwap(wep, tpik, state)
    state.magHidden, state.pouchWeight = false, 0

    local swap = currentSwap(wep, tpik, state)
    if not swap then return end

    local frame = tpik:GetCycle() * state.swapLast
    state.magHidden = frame >= swap.From and frame < swap.To
    state.magCarried = frame >= swap.To or swap.Stow == true
    if not swap.Pouch then return end

    local toTime = state.swapLen / state.swapLast
    local before, after = (swap.From - frame) * toTime, (frame - swap.To) * toTime
    state.pouchWeight = smooth(mathClamp(1 - mathMax(before / SANDTPIK.PouchIn, after / SANDTPIK.PouchOut), 0, 1))
end

local function moveBone(ent, bone, shift)
    local mat = copyBone(ent, bone, boneMat)
    if not mat then return end

    mat:SetTranslation(mat:GetTranslation() + shift)
    ent:SetBoneMatrix(bone, mat)
end

function SANDTPIK.ApplyMagSwap(ent, state, bones)
    local weight = state.pouchWeight or 0
    if weight <= 0 or not state.pouch then return end

    local ply = ent.SandTPIK_Weapon:GetOwner()
    local hand = SANDTPIK.GetBone(ent, SANDTPIK.LeftHandBones[1])
    local mat = hand and copyBone(ent, hand, boneMat)
    if not IsValid(ply) or not mat then return end

    local pouch = LocalToWorld(state.pouch, angle_zero, ply:GetPos(), ply:GetRenderAngles())
    local shift = (pouch - mat:GetTranslation()) * weight

    for _, name in ipairs(SANDTPIK.LeftHandBones) do
        local bone = SANDTPIK.GetBone(ent, name)
        if bone then moveBone(ent, bone, shift) end
    end

    if not state.magCarried then return end
    for _, bone in ipairs(bones) do
        if bone.mag then moveBone(ent, bone.index, shift) end
    end
end

function SANDTPIK.StorePouch(ply, state)
    local pelvis = SANDTPIK.GetBone(ply, "ValveBiped.Bip01_Pelvis")
    if not pelvis or not copyBone(ply, pelvis, boneMat) then return end

    state.pouch = WorldToLocal(boneMat:GetTranslation(), angle_zero, ply:GetPos(), ply:GetRenderAngles()) + SANDTPIK.PouchOffset
end
