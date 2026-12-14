if not CLIENT then return end

local MATH = SandSwep.Math
local CopyBone, Turn, Blend = MATH.CopyBone, MATH.TurnMatrix, MATH.BlendMatrix

local FULL, NONE = 0.6, 2.0
local ARM_UP, ARM_FORE, ARM_HAND = "ValveBiped.Bip01_L_UpperArm", "ValveBiped.Bip01_L_Forearm", "ValveBiped.Bip01_L_Hand"

local upM, foreM, handM, wpnM, sockM, vmM, tgtM = Matrix(), Matrix(), Matrix(), Matrix(), Matrix(), Matrix(), Matrix()
local relA, relB, parentM = Matrix(), Matrix(), Matrix()
local handNew, fingerM, fingerRel, blendRel = Matrix(), Matrix(), Matrix(), Matrix()

local cvDebug = CreateClientConVar("cl_sandswep_handtarget_debug", "0", false, false, "Show hand target IK state", 0, 1)

local function Dbg(wep, msg)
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

    local bone = vm:LookupBone("s_" .. slotName)
    if bone then return CopyBone(vm, bone, out) end

    local slot = wep:GetAttachmentSlots()[slotName]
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
        for slotName, _, def in wep:IterAttachments() do
            if def.HandPose then
                found = { def.HandPose, slotName }
                break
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

    set = { model = model, up = vm:LookupBone(ARM_UP), fore = vm:LookupBone(ARM_FORE), hand = vm:LookupBone(ARM_HAND), wpn = vm:LookupBone("b_wpn"), fingers = {} }
    vm.SandSwepHandTargetBones = set
    return set
end

function SWEP:VMHandTarget(vm)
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
    local wristLocal = WorldToLocal(wrist, angle_zero, vmM:GetTranslation(), vmM:GetAngles())
    if string.find(SandSwep.SequenceName(vm), "idle", 1, true) then vm.SandSwepHandHold = wristLocal end

    local hold = vm.SandSwepHandHold
    if not hold then return Dbg(self, "no idle hold yet (seq " .. SandSwep.SequenceName(vm) .. ")") end

    local full = pose.FadeFull or FULL
    local none = math.max(pose.FadeNone or NONE, full + 0.01)
    local raw = Smooth(1 - math.Clamp((wristLocal:Distance(hold) - full) / (none - full), 0, 1))
    local frame = FrameNumber()
    if vm.SandSwepHandWFrame ~= frame then
        vm.SandSwepHandWFrame = frame
        local w = vm.SandSwepHandW or raw
        vm.SandSwepHandW = w + (raw - w) * (1 - math.exp(-(pose.FadeRate or RATE) * FrameTime()))
    end
    local weight = vm.SandSwepHandW * (pose.Weight or 1)

    local cache = vm.SandSwepHandTargetCache
    local sock = Grab(vm, bones.wpn, wpnM) and SocketWorld(self, vm, slotName, sockM, 0)
    if sock then
        cache = cache or { local_ = Matrix() }
        vm.SandSwepHandTargetCache = cache
        cache.local_:Set(vmM:GetInverseTR() * (sock * target))
        cache.pose = pose
        tgtM:Set(sock * target)
    elseif cache and cache.pose == pose then
        tgtM:Set(vmM * cache.local_)
    else
        return Dbg(self, "no target yet")
    end
    if weight <= 0 then return Dbg(self, "faded out") end

    Blend(hand, tgtM, weight, handNew)

    for name, rel in pairs(pose._rel) do
        local id = bones.fingers[name]
        if id == nil then
            id = vm:LookupBone(name) or false
            bones.fingers[name] = id
        end
        local cur = id and Grab(vm, id, fingerM)
        if cur then
            fingerRel:Set(hand:GetInverseTR() * cur)
            Blend(fingerRel, rel, weight, blendRel)
            vm:SetBoneMatrix(id, handNew * blendRel)
        end
    end

    local shoulder, elbow, goal = up:GetTranslation(), fore:GetTranslation(), handNew:GetTranslation()
    local upperLen, lowerLen = (elbow - shoulder):Length(), (wrist - elbow):Length()
    local toGoal = goal - shoulder
    local reach = math.Clamp(toGoal:Length(), math.abs(upperLen - lowerLen) + 0.01, upperLen + lowerLen - 0.01)
    local dir = toGoal:GetNormalized()
    local cosA = math.Clamp((upperLen * upperLen + reach * reach - lowerLen * lowerLen) / (2 * upperLen * reach), -1, 1)

    local pole = (elbow - shoulder) - dir * (elbow - shoulder):Dot(dir)
    if pole:LengthSqr() > 1e-8 then
        pole:Normalize()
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
    self._handTargetPos = handNew:GetTranslation()
    Dbg(self, string.format("active: weight %.2f, hand moved %.2f", weight, wrist:Distance(goal)))
end
