SANDTPIK = SANDTPIK or {}

SANDTPIK.MagSeated = 1.5
SANDTPIK.MagLoose = 3
SANDTPIK.MagReach = 7
SANDTPIK.MagSwapBefore = 0.25
SANDTPIK.MagSwapAfter = 0.05
SANDTPIK.HandJump = 250
SANDTPIK.HandJumpFade = 0.06
SANDTPIK.PouchOffset = Vector(5, 7, 3)
SANDTPIK.PouchIn = 0.13
SANDTPIK.PouchOut = 0.22
SANDTPIK.PouchHold = 0.18
SANDTPIK.PouchHide = 0.7

local copyBone = SandSwep.Math.CopyBone
local smooth = SandSwep.Math.Smoothstep
local RealTime = RealTime
local mathExp, mathHuge, mathMax, mathMin = math.exp, math.huge, math.max, math.min
local stringFind, stringLower = string.find, string.lower

local gunMat, handMat, parentMat, magMat, fingerMat = Matrix(), Matrix(), Matrix(), Matrix(), Matrix()

local function collectMags(tpik, bones)
    local names = {}
    for _, bone in ipairs(bones) do
        if stringFind(stringLower(tpik:GetBoneName(bone.index)), "mag", 1, true) then names[bone.index] = true end
    end

    local mags, byIndex = {}, {}
    for _, bone in ipairs(bones) do
        if not names[bone.index] then continue end

        local root = bone.index
        while names[tpik:GetBoneParent(root)] do root = tpik:GetBoneParent(root) end

        local mag = byIndex[root]
        if not mag then
            mag = { index = root, parent = tpik:GetBoneParent(root), bones = {}, hidden = false }
            byIndex[root] = mag
            mags[#mags + 1] = mag
        end
        mag.bones[#mag.bones + 1] = bone.index
        bone.mag = mag
    end

    return mags
end

local function localPos(tpik, mag)
    if mag.parent < 0 or not copyBone(tpik, mag.parent, parentMat) or not copyBone(tpik, mag.index, magMat) then return end

    parentMat:InvertTR()
    return parentMat * magMat:GetTranslation()
end

local function captureSeats(tpik, track)
    local right = SANDTPIK.GetBone(tpik, SANDTPIK.RightHandBones[1])
    if not right or not copyBone(tpik, right, handMat) then return end

    local grip = handMat:GetTranslation()
    local nearest = {}
    for _, mag in ipairs(track.mags) do
        local pos = localPos(tpik, mag)
        local dist = pos and magMat:GetTranslation():Distance(grip)
        if pos and (not nearest[mag.parent] or dist < nearest[mag.parent]) then
            nearest[mag.parent] = dist
            track.seats[mag.parent] = pos
        end
    end

    track.rested = true
end

local function handDistance(tpik, pos)
    local best = mathHuge
    for _, name in ipairs(SANDTPIK.LeftHandBones) do
        local bone = SANDTPIK.GetBone(tpik, name)
        if bone and copyBone(tpik, bone, fingerMat) then best = mathMin(best, pos:Distance(fingerMat:GetTranslation())) end
    end

    return best
end

local function sequenceInfo(wep, tpik, track, seq)
    local info = track.seqs[seq]
    if info then return info end

    local name = stringLower(tpik:GetSequenceName(seq) or "")
    local data = SandSwep.GetSequenceData(wep.ViewModel, name)
    info = {
        idle = stringFind(name, "idle", 1, true) ~= nil,
        reload = stringFind(name, "reload", 1, true) ~= nil,
        insert = data and data.marks and data.marks.insert and data.marks.insert * data.len,
        len = data and data.len or 0,
    }
    track.seqs[seq] = info

    return info
end

local function resetTrack(track)
    track.time, track.hand, track.jump, track.fetch, track.shift = nil, nil, nil, nil, nil
    track.weight = 0
    for _, mag in ipairs(track.mags) do mag.hidden, mag.used, mag.held = false, false, false end
end

local function updateJump(tpik, track, dt, rate)
    gunMat:SetTranslation(tpik:GetPos())
    gunMat:SetAngles(tpik:GetAngles())
    gunMat:InvertTR()

    local hand = gunMat * handMat:GetTranslation()
    local jump = track.jump

    if jump then
        jump:Mul(mathExp(-dt / SANDTPIK.HandJumpFade))
        if jump:LengthSqr() < 0.01 then jump = nil end
    end

    local jumped = track.hand and dt > 0 and hand:Distance(track.hand) / dt > SANDTPIK.HandJump * mathMax(rate, 1)
    if jumped then jump = (jump or Vector()) + track.hand - hand end

    track.hand, track.jump = hand, jump

    return jumped
end

local function readMags(tpik, track)
    local seated, out = false, false
    for _, mag in ipairs(track.mags) do
        local pos, seat = localPos(tpik, mag), track.seats[mag.parent]
        mag.off = pos and seat and pos:Distance(seat) or 0
        mag.held = mag.off >= SANDTPIK.MagSeated and handDistance(tpik, magMat:GetTranslation()) < SANDTPIK.MagReach

        if mag.off < SANDTPIK.MagSeated then
            mag.used = true
            seated = true
        elseif mag.used and mag.off > SANDTPIK.MagLoose then
            out = true
        end
    end

    track.seated = seated

    return out and not seated
end

local function otherHeld(track, mag)
    for _, other in ipairs(track.mags) do
        if other ~= mag and other.held and not other.used then return true end
    end

    return false
end

local function updateFetch(track, info, time, dt, jumped, out)
    local swapping = info.insert and time > info.insert - SANDTPIK.MagSwapBefore and time < info.insert + SANDTPIK.MagSwapAfter

    if not out then
        track.fetch = nil
    elseif jumped and not track.fetch then
        track.fetch = SANDTPIK.PouchHold
    elseif track.fetch then
        track.fetch = track.fetch - dt
        if track.fetch <= 0 then track.fetch = nil end
    end

    for _, mag in ipairs(track.mags) do
        if otherHeld(track, mag) then return false end
    end

    return out and (swapping or track.fetch ~= nil)
end

local function updateMag(track, mag, fetching)
    if not mag.used or mag.off < SANDTPIK.MagSeated then
        mag.hidden = false
    elseif fetching then
        mag.hidden = mag.hidden or track.weight > SANDTPIK.PouchHide
    elseif mag.held then
        mag.hidden = mag.hidden and track.seated
    elseif mag.off > SANDTPIK.MagLoose then
        mag.hidden = true
    end
end

local function handShift(tpik, state, track)
    local shift
    if track.jump then
        shift = Vector(track.jump)
        shift:Rotate(tpik:GetAngles())
    end

    if track.weight > 0 and state.pouch then
        local ply = tpik.SandTPIK_Weapon:GetOwner()
        if IsValid(ply) then
            local pouch = LocalToWorld(state.pouch, angle_zero, ply:GetPos(), ply:GetRenderAngles())
            shift = shift or Vector()
            shift = shift + (pouch - handMat:GetTranslation() - shift) * smooth(track.weight)
        end
    end

    return shift
end

function SANDTPIK.UpdateMagazine(wep, tpik, state, bones)
    local track = state.magTrack
    if not track or track.bones ~= bones then
        track = { bones = bones, mags = collectMags(tpik, bones), seats = {}, seqs = {}, weight = 0 }
        state.magTrack = track
    end

    if #track.mags == 0 then return end

    local seq = tpik:GetSequence()
    local info = sequenceInfo(wep, tpik, track, seq)

    if not info.reload then
        if track.time then resetTrack(track) end
        if info.idle and not track.rested and not state.blend then captureSeats(tpik, track) end
        return
    end

    local left = SANDTPIK.GetBone(tpik, SANDTPIK.LeftHandBones[1])
    if not track.rested or not left or not copyBone(tpik, left, handMat) then return end

    local now = RealTime()
    local dt = track.time and now - track.time or 0
    if track.seq ~= seq or dt > 0.1 then
        resetTrack(track)
        dt = 0
    end
    track.seq, track.time = seq, now

    local _, _, _, rate = SANDTPIK.GetAnimState(wep)
    rate = rate or 1

    local jumped = updateJump(tpik, track, dt, rate)
    local out = readMags(tpik, track)
    local fetching = updateFetch(track, info, tpik:GetCycle() * info.len, dt, jumped, out)

    local step = fetching and dt / SANDTPIK.PouchIn or -dt / SANDTPIK.PouchOut
    track.weight = mathMin(mathMax(track.weight + step * mathMax(rate, 1), 0), 1)

    for _, mag in ipairs(track.mags) do updateMag(track, mag, fetching) end
    track.shift = handShift(tpik, state, track)
end

local function moveBone(ent, bone, shift)
    local mat = copyBone(ent, bone, fingerMat)
    if not mat then return end

    mat:SetTranslation(mat:GetTranslation() + shift)
    ent:SetBoneMatrix(bone, mat)
end

function SANDTPIK.ApplyHandShift(ent, state)
    local track = state.magTrack
    local shift = track and track.shift
    if not shift then return end

    for _, name in ipairs(SANDTPIK.LeftHandBones) do
        local bone = SANDTPIK.GetBone(ent, name)
        if bone then moveBone(ent, bone, shift) end
    end

    for _, mag in ipairs(track.mags) do
        if mag.held then
            for _, bone in ipairs(mag.bones) do moveBone(ent, bone, shift) end
        end
    end
end

function SANDTPIK.StorePouch(ply, state)
    local pelvis = SANDTPIK.GetBone(ply, "ValveBiped.Bip01_Pelvis")
    if not pelvis or not copyBone(ply, pelvis, magMat) then return end

    state.pouch = WorldToLocal(magMat:GetTranslation(), angle_zero, ply:GetPos(), ply:GetRenderAngles()) + SANDTPIK.PouchOffset
end
