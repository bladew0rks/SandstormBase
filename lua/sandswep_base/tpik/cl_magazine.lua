SANDTPIK = SANDTPIK or {}

SANDTPIK.MagSeated = 1.5
SANDTPIK.MagLoose = 6
SANDTPIK.MagReach = 5
SANDTPIK.MagSlide = 20
SANDTPIK.MagSettle = 0.08
SANDTPIK.MagInsertBefore = 0.35
SANDTPIK.MagInsertAfter = 0.15
SANDTPIK.HandJump = 250
SANDTPIK.HandJumpFade = 0.06

local copyBone = SandSwep.Math.CopyBone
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
            mag = { index = root, parent = tpik:GetBoneParent(root), hidden = false }
            byIndex[root] = mag
            mags[#mags + 1] = mag
        end
        bone.mag = mag
    end

    return mags
end

local function localPos(tpik, mag)
    if mag.parent < 0 or not copyBone(tpik, mag.parent, parentMat) or not copyBone(tpik, mag.index, magMat) then return end

    parentMat:InvertTR()
    return parentMat * magMat:GetTranslation()
end

local function seatDistance(mags, mag, pos)
    local best = mathHuge
    for _, other in ipairs(mags) do
        if other.rest and other.parent == mag.parent then best = mathMin(best, pos:Distance(other.rest)) end
    end

    return best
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

local function showMags(track)
    track.time, track.hand = nil, nil
    for _, mag in ipairs(track.mags) do mag.hidden, mag.settled, mag.grip = false, nil, nil end
end

local function updateHand(tpik, track, dt, rate)
    gunMat:SetTranslation(tpik:GetPos())
    gunMat:SetAngles(tpik:GetAngles())
    gunMat:InvertTR()

    local hand = gunMat * handMat:GetTranslation()
    local shift = track.shift

    if shift then
        shift:Mul(mathExp(-dt / SANDTPIK.HandJumpFade))
        if shift:LengthSqr() < 0.01 then shift = nil end
    end

    if track.hand and dt > 0 and hand:Distance(track.hand) / dt > SANDTPIK.HandJump * mathMax(rate, 1) then
        shift = (shift or Vector()) + track.hand - hand
    end

    track.hand, track.shift = hand, shift
end

local function updateMag(tpik, track, mag, dt, now, swapping)
    local pos = localPos(tpik, mag)
    if not pos or not mag.rest then return end

    local off = seatDistance(track.mags, mag, pos)
    local world = magMat:GetTranslation()
    local grip = handMat * world
    local slide = mag.grip and dt > 0 and grip:Distance(mag.grip) / dt or 0
    mag.grip = grip

    if off < SANDTPIK.MagSeated then
        mag.hidden, mag.settled = false, nil
        return
    end

    local held = handDistance(tpik, world) < SANDTPIK.MagReach
    if mag.hidden then
        if swapping or not held or slide >= SANDTPIK.MagSlide or (track.shift and track.shift:LengthSqr() > 4) then
            mag.settled = nil
            return
        end

        mag.settled = mag.settled or now
        if now - mag.settled >= SANDTPIK.MagSettle then mag.hidden, mag.settled = false, nil end
    elseif off > SANDTPIK.MagLoose then
        mag.hidden = swapping or not held or slide >= SANDTPIK.MagSlide * 2
    end
end

function SANDTPIK.UpdateMagazine(wep, tpik, state, bones)
    local track = state.magTrack
    if not track or track.bones ~= bones then
        track = { bones = bones, mags = collectMags(tpik, bones), seqs = {} }
        state.magTrack = track
    end

    if #track.mags == 0 then return end

    local seq = tpik:GetSequence()
    local info = sequenceInfo(wep, tpik, track, seq)

    if not info.reload then
        if track.time then showMags(track) end
        track.shift = nil

        if info.idle and not track.rested and not state.blend then
            for _, mag in ipairs(track.mags) do mag.rest = localPos(tpik, mag) end
            track.rested = true
        end
        return
    end

    local left = SANDTPIK.GetBone(tpik, SANDTPIK.LeftHandBones[1])
    if not track.rested or not left or not copyBone(tpik, left, handMat) then return end

    local now = RealTime()
    local dt = track.time and now - track.time or 0
    if track.seq ~= seq or dt > 0.1 then
        showMags(track)
        track.shift = nil
        dt = 0
    end
    track.seq, track.time = seq, now

    local _, _, _, rate = SANDTPIK.GetAnimState(wep)
    local time = tpik:GetCycle() * info.len
    local swapping = info.insert and time > info.insert - SANDTPIK.MagInsertBefore and time < info.insert + SANDTPIK.MagInsertAfter

    updateHand(tpik, track, dt, rate or 1)
    handMat:InvertTR()
    for _, mag in ipairs(track.mags) do updateMag(tpik, track, mag, dt, now, swapping) end
end

function SANDTPIK.GetHandShift(tpik, state)
    local track = state.magTrack
    if not track or not track.shift then return end

    local shift = Vector(track.shift)
    shift:Rotate(tpik:GetAngles())
    return shift
end
