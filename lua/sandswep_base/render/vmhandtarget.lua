if not CLIENT then return end

local MATH = SandSwep.Math
local CopyBone, Turn, Blend = MATH.CopyBone, MATH.TurnMatrix, MATH.BlendMatrix

local FULL, NONE = 0.6, 2.0
local ARM_UP, ARM_FORE, ARM_HAND = "ValveBiped.Bip01_L_UpperArm", "ValveBiped.Bip01_L_Forearm", "ValveBiped.Bip01_L_Hand"
local ARM_WRIST, ARM_ULNA = "ValveBiped.Bip01_L_Wrist", "ValveBiped.Bip01_L_Ulna"

local upM, foreM, handM, wpnM, sockM, vmM, tgtM = Matrix(), Matrix(), Matrix(), Matrix(), Matrix(), Matrix(), Matrix()
local relA, relB, parentM = Matrix(), Matrix(), Matrix()
local handNew, fingerM, fingerRel, blendRel = Matrix(), Matrix(), Matrix(), Matrix()
local twistM = Matrix()
local handInv, fingerOut = Matrix(), Matrix()

local MulInPlace = FindMetaTable("VMatrix").Mul
local function Mul(out, a, b)
    if MulInPlace then
        out:Set(a)
        MulInPlace(out, b)
    else
        out:Set(a * b)
    end
    return out
end

local cvDebug = CreateClientConVar("cl_sandswep_handtarget_debug", "0", false, false, "Show hand target IK state", 0, 1)
local cvFollow = CreateClientConVar("cl_sandswep_handtarget_elbow", "0", false, false, "How far the elbow swings to follow the hand target's direction", 0, 1)
local cvEnable = CreateClientConVar("cl_sandswep_handtarget", "1", false, false, "Move the left hand onto foregrips and handguards", 0, 1)

local function Dbg(wep, msg)
    if not cvDebug:GetBool() then return end
    local log = wep._handTargetLog or {}
    wep._handTargetLog = log
    local key = string.gsub(msg, "[%d%.%-]+", "#")
    local entry = log[key] or { n = 0 }
    entry.n, entry.msg, entry.t = entry.n + 1, msg, RealTime()
    log[key] = entry
end

local function Grab(ent, bone, out)
    local m = CopyBone(ent, bone, out)
    if m then return m end
    m = ent:GetBoneMatrix(bone)
    if m then out:Set(m) return out end
end

hook.Add("HUDPaint", "SandSwep_HandTargetDebug", function()
    if not cvDebug:GetBool() then return end
    local wep = LocalPlayer():GetActiveWeapon()
    if not IsValid(wep) or not wep.IsSandSwep then return end
    local y = ScrH() * 0.5
    draw.SimpleText("hand target:", "DermaDefault", 20, y, color_white)
    for key, e in SortedPairs(wep._handTargetLog or {}) do
        if RealTime() - e.t < 2 then
            y = y + 14
            draw.SimpleText(string.format("%5d  %s", e.n, e.msg), "DermaDefault", 20, y, color_white)
        end
    end
end)

local RATE = 12
local SWITCH = 0.15

local function EvalCurve(keys, x)
    local n = #keys
    if x <= keys[1][1] then return keys[1][2] end
    for i = 2, n do
        local b = keys[i]
        if x < b[1] then
            local a = keys[i - 1]
            local span = b[1] - a[1]
            if span <= 0 then return b[2] end
            return a[2] + (b[2] - a[2]) * (x - a[1]) / span
        end
    end
    return keys[n][2]
end

local function CurveWeight(vm, wep)
    local curves = SandSwep.GripCurves and SandSwep.GripCurves[string.lower(vm:GetModel() or "")]
    if not curves then return end
    local name = SandSwep.SequenceName(vm)
    local keys = curves[name]
    if not keys then
        if cvDebug:GetBool() and not string.find(name, "idle", 1, true) then Dbg(wep, "no curve for seq " .. name .. ", hand held") end
        return 1
    end
    return EvalCurve(keys, vm:GetCycle())
end

local function Smooth(x)
    return x * x * (3 - 2 * x)
end

local function Between(from, to)
    local fromLen, toLen = from:Length(), to:Length()
    if fromLen < 1e-6 or toLen < 1e-6 then return end

    local axis = from:Cross(to)
    local sin = axis:Length() / (fromLen * toLen)
    if sin < 1e-5 then return end

    return axis:GetNormalized(), math.Clamp(from:Dot(to) / (fromLen * toLen), -1, 1), sin
end

local function Rod(vec, axis, cos, sin)
    return vec * cos + axis:Cross(vec) * sin + axis * (axis:Dot(vec) * (1 - cos))
end

local function PoseMats(pose)
    if pose._mats then return pose._mats end

    local mats = {}
    for name, entry in pairs(pose.Bones or {}) do
        local m = Matrix()
        m:SetTranslation(entry[1])
        m:SetAngles(entry[2])
        mats[name] = m
    end

    local hand = mats[ARM_HAND]
    local rel = {}
    if hand then
        local inv = hand:GetInverseTR()
        for name, m in pairs(mats) do
            if name ~= ARM_HAND then rel[name] = inv * m end
        end
    end

    pose._mats, pose._rel = mats, rel
    return mats
end

local function SocketWorld(wep, vm, slotName, out, depth)
    if depth > 6 then return end

    local slot = wep:GetAttachmentSlots()[slotName]
    if slot and slot.Dynamic then
        local parentEnt = wep._vmAttEnts and wep._vmAttEnts[slot.Parent]
        return SandSwep.DynamicSocketWorld(parentEnt, slot, out)
    end

    local bone = vm:LookupBone("s_" .. slotName)
    if bone then return CopyBone(vm, bone, out) end

    local parent = slot and slot.Parent
    local ent = parent and wep._vmAttEnts and wep._vmAttEnts[parent]
    if not IsValid(ent) then return end

    local a, b = ent:LookupBone("s_" .. parent), ent:LookupBone("s_" .. slotName)
    local ma = a and Grab(ent, a, relA)
    local mb = b and Grab(ent, b, relB)
    if not (ma and mb) then return end

    local rel = ma:GetInverseTR() * mb
    if not SocketWorld(wep, vm, parent, parentM, depth + 1) then return end

    out:Set(parentM * rel)
    return out
end

local function HandPoseDef(wep)
    local cache = wep:AttCache()
    local found = cache.handTarget
    if found == nil then
        found = false
        for slotName, id, def, slot in wep:IterAttachments() do
            local pose = def.HandPose
            if pose and (not found or (pose.Priority or 0) > (found[1].Priority or 0)) then
                found = { pose, slotName }
            end
        end
        cache.handTarget = found
    end

    if found then return found[1], found[2] end
end

local function Bones(vm)
    local model = vm:GetModel()
    local set = vm.SandSwepHandTargetBones
    if set and set.model == model then return set end

    set = { model = model, up = vm:LookupBone(ARM_UP), fore = vm:LookupBone(ARM_FORE), hand = vm:LookupBone(ARM_HAND), wpn = vm:LookupBone("b_wpn"), fingers = {},
            wrist = vm:LookupBone(ARM_WRIST), ulna = vm:LookupBone(ARM_ULNA) }
    vm.SandSwepHandTargetBones = set
    return set
end

local function ApplyFingers(vm, bones, hand, handNew, rels, weight)
    handInv:Set(hand)
    handInv:InvertTR()
    for name, rel in pairs(rels) do
        local id = bones.fingers[name]
        if id == nil then
            id = vm:LookupBone(name) or false
            bones.fingers[name] = id
        end
        local cur = id and Grab(vm, id, fingerM)
        if cur then
            Mul(fingerRel, handInv, cur)
            Blend(fingerRel, rel, weight, blendRel)
            vm:SetBoneMatrix(id, Mul(fingerOut, handNew, blendRel))
        end
    end
end

local function SolveArm(vm, bones, up, fore, hand, handNew, follow)
    local wrist = hand:GetTranslation()
    local shoulder, elbow, goal = up:GetTranslation(), fore:GetTranslation(), handNew:GetTranslation()
    local upperLen, lowerLen = (elbow - shoulder):Length(), (wrist - elbow):Length()
    local toGoal = goal - shoulder
    local reach = math.Clamp(toGoal:Length(), math.abs(upperLen - lowerLen) + 0.01, upperLen + lowerLen - 0.01)
    local dir = toGoal:GetNormalized()
    local cosA = math.Clamp((upperLen * upperLen + reach * reach - lowerLen * lowerLen) / (2 * upperLen * reach), -1, 1)

    local pole = (elbow - shoulder) - dir * (elbow - shoulder):Dot(dir)
    if pole:LengthSqr() > 1e-8 then
        pole:Normalize()
        if follow and follow > 0 then
            local want = (goal - handNew:GetForward() * lowerLen) - shoulder
            want = want - dir * want:Dot(dir)
            if want:LengthSqr() > 1e-8 then
                want:Normalize()
                local mixed = pole * (1 - follow) + want * follow
                if mixed:LengthSqr() > 1e-6 then
                    mixed:Normalize()
                    pole = mixed
                end
            end
        end
        local newElbow = shoulder + (dir * cosA + pole * math.sqrt(1 - cosA * cosA)) * upperLen

        local axis, cos, sin = Between(elbow - shoulder, newElbow - shoulder)
        local turnedWrist = wrist
        if axis then
            Turn(up, axis, cos, sin, shoulder)
            Turn(fore, axis, cos, sin, shoulder)
            turnedWrist = Rod(wrist - shoulder, axis, cos, sin) + shoulder
        end

        axis, cos, sin = Between(turnedWrist - newElbow, goal - newElbow)
        if axis then Turn(fore, axis, cos, sin, newElbow) end

        vm:SetBoneMatrix(bones.up, up)
        vm:SetBoneMatrix(bones.fore, fore)
    end

    vm:SetBoneMatrix(bones.hand, handNew)
    if bones.wrist then
        local x = fore:GetForward()
        local zh = handNew:GetForward() * 0.106 - handNew:GetRight() * 0.994 - handNew:GetUp() * 0.002
        local z = zh - x * zh:Dot(x)
        if z:LengthSqr() > 1e-8 then
            z:Normalize()
            local function Put(id, zAxis, pos)
                twistM:Identity()
                twistM:SetForward(x)
                twistM:SetRight(-zAxis:Cross(x))
                twistM:SetUp(zAxis)
                twistM:SetTranslation(pos)
                vm:SetBoneMatrix(id, twistM)
            end
            Put(bones.wrist, z, handNew:GetTranslation())
            if bones.ulna then
                local fz = fore:GetUp()
                local half = fz + z
                if half:LengthSqr() > 1e-6 then
                    half = half - x * half:Dot(x)
                    half:Normalize()
                    Put(bones.ulna, half, (fore:GetTranslation() + handNew:GetTranslation()) * 0.5)
                end
            end
        end
    end
end

SandSwep.HandIK = { Grab = Grab, Bones = Bones, SocketWorld = SocketWorld, ApplyFingers = ApplyFingers, SolveArm = SolveArm, Dbg = Dbg }

local function BlendedWeight(vm, baked, now)
    local since = now - (vm.SandSwepHandSwitch or -1e9)
    if since >= SWITCH or since < 0 then return baked, "exact" end
    return baked + ((vm.SandSwepHandFrom or baked) - baked) * (1 - Smooth(since / SWITCH)), "blend"
end

function SWEP:TrackHandTarget(vm)
    if self._seqStep then return end
    local baked = CurveWeight(vm, self)
    if not baked then
        vm.SandSwepHandTrackSeq = nil
        return
    end

    local seq, now = vm:GetSequence(), RealTime()
    if vm.SandSwepHandTrackSeq ~= seq then
        if vm.SandSwepHandTrackSeq then Dbg(self, "sequence switch -> " .. SandSwep.SequenceName(vm)) end
        vm.SandSwepHandFrom = vm.SandSwepHandLast or baked
        vm.SandSwepHandTrackSeq, vm.SandSwepHandSwitch = seq, now
    end
    vm.SandSwepHandLast = BlendedWeight(vm, baked, now)
end

function SWEP:VMHandTarget(vm)
    vm.SandSwepHandCurve = nil
    if not cvEnable:GetBool() then
        vm.SandSwepHandW, vm.SandSwepHandSeq = nil, nil
        return Dbg(self, "disabled (cl_sandswep_handtarget 0)")
    end
    local pose, slotName = HandPoseDef(self)
    if not pose then return Dbg(self, "no attachment with HandPose") end

    local bones = Bones(vm)
    if not (bones.up and bones.fore and bones.hand and bones.wpn) then return Dbg(self, "missing arm bones on viewmodel") end

    local up, fore, hand = Grab(vm, bones.up, upM), Grab(vm, bones.fore, foreM), Grab(vm, bones.hand, handM)
    if not (up and fore and hand) then return Dbg(self, "arm bone matrices unavailable") end

    local mats = PoseMats(pose)
    local target = mats[ARM_HAND]
    if not target then return Dbg(self, "HandPose has no hand bone") end

    vmM:SetTranslation(vm.SandSwepBonePos or vm:GetPos())
    vmM:SetAngles(vm.SandSwepBoneAng or vm:GetAngles())

    local wrist = hand:GetTranslation()
    local frame = FrameNumber()
    local baked = CurveWeight(vm, self)
    vm.SandSwepHandCurve = baked
    if baked and self._seqStep then
        vm.SandSwepHandWFrame, vm.SandSwepHandW, vm.SandSwepHandSeq = frame, baked, nil
        vm.SandSwepHandMode = "seq step"
    elseif baked then
        vm.SandSwepHandWFrame = frame
        vm.SandSwepHandW, vm.SandSwepHandMode = BlendedWeight(vm, baked, RealTime())
    else
        local wristLocal = WorldToLocal(wrist, angle_zero, vmM:GetTranslation(), vmM:GetAngles())
        if string.find(SandSwep.SequenceName(vm), "idle", 1, true) then vm.SandSwepHandHold = wristLocal end

        local hold = vm.SandSwepHandHold
        if not hold then return Dbg(self, "no idle hold yet (seq " .. SandSwep.SequenceName(vm) .. ")") end

        local full = pose.FadeFull or FULL
        local none = math.max(pose.FadeNone or NONE, full + 0.01)
        local raw = Smooth(1 - math.Clamp((wristLocal:Distance(hold) - full) / (none - full), 0, 1))
        if vm.SandSwepHandWFrame ~= frame then
            vm.SandSwepHandWFrame = frame
            local w = vm.SandSwepHandW or raw
            vm.SandSwepHandW = w + (raw - w) * (1 - math.exp(-(pose.FadeRate or RATE) * FrameTime()))
        end
        vm.SandSwepHandSeq = nil
    end
    local weight = vm.SandSwepHandW * (pose.Weight or 1)

    local cache = vm.SandSwepHandTargetCache
    local sock = Grab(vm, bones.wpn, wpnM) and SocketWorld(self, vm, slotName, sockM, 0)
    if sock then
        cache = cache or { local_ = Matrix() }
        vm.SandSwepHandTargetCache = cache
        Mul(tgtM, sock, target)
        handInv:Set(vmM)
        handInv:InvertTR()
        Mul(cache.local_, handInv, tgtM)
        cache.pose = pose
    elseif cache and cache.pose == pose then
        Mul(tgtM, vmM, cache.local_)
    else
        return Dbg(self, "no target yet")
    end
    if weight <= 0 then return Dbg(self, "faded out") end

    Blend(hand, tgtM, weight, handNew)
    ApplyFingers(vm, bones, hand, handNew, pose._rel, weight)
    SolveArm(vm, bones, up, fore, hand, handNew, (pose.ElbowFollow or cvFollow:GetFloat()) * weight)
    self._handTargetPos = handNew:GetTranslation()
    if cvDebug:GetBool() then Dbg(self, string.format("active (%s): weight %.2f, hand moved %.2f", baked and "baked curve" or "distance", weight, wrist:Distance(handNew:GetTranslation()))) end
end
