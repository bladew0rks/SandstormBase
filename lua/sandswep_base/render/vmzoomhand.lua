if not CLIENT then return end

local MATH = SandSwep.Math
local Turn, Blend = MATH.TurnMatrix, MATH.BlendMatrix

local M = 1 / 0.0254
local REACH, RETURN, QUICK = 0.5, 0.5, 0.15
local LET_GO = 1.0
local ROUND_SIDE, ROUND_DROP = 0.15 * M, 0.03 * M
local HEIGHT_CAP, HEIGHT_MARGIN = 0.001 * M, 0.03 * M
local SAMPLES = 40

local REGRIP, LIFT = 0.45, 0.015 * M
local MIN_BACK = 25
local RING_SPEED, RING_ACCEL, MIN_SPEED, EASE_OUT = 240, 2400, 30, 12

local cvEnable = CreateClientConVar("cl_sandswep_zoomhand", "1", true, false, "Left hand turns the zoom ring of supported variable scopes", 0, 1)
local cvStrokes = CreateClientConVar("cl_sandswep_zoomhand_strokes", "1", false, false, "Zoom hand turns the ring in wrist strokes; the zoom only moves while the hand turns and stands still during a regrip (0 = whole range in one wrist turn)", 0, 1)

local upM, foreM, handM, sockM, vmM, tgtM, handNew, ringRel = Matrix(), Matrix(), Matrix(), Matrix(), Matrix(), Matrix(), Matrix(), Matrix()

local function Ease(x)
    x = math.Clamp(x, 0, 1)
    return x * x * (3 - 2 * x)
end

local function ZoomData(def)
    if not def then return end
    return def.ZoomHand or (SandSwep.ZoomHands and SandSwep.ZoomHands[def.Model])
end

local function SightData(sight)
    local id = sight and sight.AttId
    local data = id and ZoomData(SandSwep.Attachments[id])
    if data and sight.PIP and sight.PIP.Min and sight.PIP.Max then return data end
end

local function Prepare(data)
    if data._hand then return end
    local hand = Matrix()
    hand:SetTranslation(data.Hand[1])
    hand:SetAngles(data.Hand[2])
    local fingers = {}
    for name, entry in pairs(data.Fingers) do
        local m = Matrix()
        m:SetTranslation(entry[1])
        m:SetAngles(entry[2])
        fingers[name] = m
    end
    data._hand, data._fingers = hand, fingers
end

local function TOfMag(pip, mag)
    local lo, hi = 1 / pip.Min, 1 / pip.Max
    if math.abs(hi - lo) < 1e-6 then return 0 end
    return math.Clamp((1 / mag - lo) / (hi - lo), 0, 1)
end

local function MagAt(pip, t)
    return 1 / (1 / pip.Min + t * (1 / pip.Max - 1 / pip.Min))
end

local function KnobT(wep, sight)
    return TOfMag(sight.PIP, wep:GetSightMagnification(sight))
end

local function Zoom(wep, st)
    wep:GetSightMagnification(st.sight)
    return wep._varZoom and wep._varZoom[st.sightName]
end

local function Strokes(data)
    return cvStrokes:GetBool() and data.Ring and math.abs(data.Ring.Rate) > 1 and data.TwistMax - data.TwistMin > 5
end

local function StartStroke(wep, st)
    st.strokeT, st.strokeHand = KnobT(wep, st.sight), st.twist or 0
    st.ringT, st.ringV = st.strokeT, 0
end

local function ArrivalTwist(data, dir)
    if dir == 0 then return math.Clamp(0, data.TwistMin, data.TwistMax) end
    local handMoves = dir * data.Ring.Rate
    return handMoves < 0 and data.TwistMax or data.TwistMin
end

local function Dir(m, v)
    return m:GetForward() * v.x - m:GetRight() * v.y + m:GetUp() * v.z
end

local function Rod(vec, axis, cos, sin)
    return vec * cos + axis:Cross(vec) * sin + axis * (axis:Dot(vec) * (1 - cos))
end

function SWEP:ZoomHandState()
    local st = self._zoomHand
    if not st then
        st = { phase = "idle", w = 0, pending = 0, lastInput = 0 }
        self._zoomHand = st
    end
    return st
end

function SWEP:ZoomHandStep(sight, dir)
    if self._zoomHandApply or not cvEnable:GetBool() then return false end
    local data = SightData(sight)
    if not data then return false end

    local st = self:ZoomHandState()
    st.lastInput = RealTime()
    if st.phase == "hold" and st.sightName == sight.Name then
        local zoom = st.goal and Zoom(self, st)
        if zoom then
            zoom.target = st.goal
            self._zoomSoundAt = RealTime()
        end
        return false
    end
    if self:IsReloading() then return true end

    st.data, st.sight, st.sightName, st.slot = data, sight, sight.Name, sight.AttSlot
    st.pending = math.Clamp(st.pending + dir, -8, 8)
    if st.phase ~= "reach" then
        st.phase, st.quick, st.regrip, st.goal, st.wrote, st.ringT, st.notch = "reach", nil, nil, nil, nil, nil, nil
        st.strokes = Strokes(data)
        if st.strokes then st.twist = ArrivalTwist(data, st.pending > 0 and 1 or -1) end
    end
    return true
end

local function ApplyPending(wep, st)
    local n = st.pending
    st.pending = 0
    if st.strokes then
        StartStroke(wep, st)
        wep._zoomSoundAt = RealTime()
    end
    if n == 0 then return end
    wep._zoomHandApply = true
    for _ = 1, math.abs(n) do wep:StepSightZoom(st.sight, n > 0 and 1 or -1) end
    wep._zoomHandApply = nil
end

local function LetGo(wep, st, quick)
    local zoom = st.goal and wep._varZoom and wep._varZoom[st.sightName]
    if zoom then zoom.target = st.goal end
    st.phase, st.quick, st.pending, st.regrip, st.goal, st.wrote, st.ringT, st.notch = "return", quick, 0, nil, nil, nil, nil, nil
end

local function Settled(wep, st)
    local zoom = wep._varZoom and wep._varZoom[st.sightName]
    return not zoom or math.abs(zoom.cur / (st.goal or zoom.target) - 1) < 0.01
end

local function HoldStrokes(wep, st, dt)
    local data, zoom = st.data, Zoom(wep, st)
    if not zoom then return end
    if st.wrote == nil or zoom.target ~= st.wrote then st.goal = zoom.target end

    local pip = st.sight.PIP
    local total = data.Ring.Rate
    local span = math.abs(total)
    st.ringT = st.ringT or TOfMag(pip, zoom.cur)

    if st.regrip then
        st.regrip = st.regrip + dt / REGRIP
        st.twist = Lerp(Ease(st.regrip), st.regripFrom, st.regripTo)
        if st.regrip >= 1 then
            st.regrip, st.twist = nil, st.regripTo
            st.strokeT, st.strokeHand, st.ringV = st.ringT, st.twist, 0
        end
    else
        local a = st.strokeT + (data.TwistMin - st.strokeHand) / total
        local b = st.strokeT + (data.TwistMax - st.strokeHand) / total
        local goalT = TOfMag(pip, st.goal)
        local heldT = math.Clamp(goalT, math.min(a, b), math.max(a, b))
        local left = (heldT - st.ringT) * span
        local dist = math.abs(left)

        if dist < 0.2 then
            st.ringT, st.ringV = heldT, 0
            local beyond = (goalT - heldT) * span
            if math.abs(beyond) > 0.5 then
                local back = math.Clamp(math.abs(beyond) + 10, MIN_BACK, data.TwistMax - data.TwistMin)
                st.twist = st.strokeHand + (st.ringT - st.strokeT) * total
                local up = (goalT - heldT) * total > 0
                st.regripFrom = st.twist
                st.regripTo = math.Clamp(up and st.twist - back or st.twist + back, data.TwistMin, data.TwistMax)
                st.regrip = 0
            end
        else
            local want = math.Clamp(dist * EASE_OUT, MIN_SPEED, RING_SPEED)
            local v = st.ringV or 0
            v = want > v and math.min(want, v + RING_ACCEL * dt) or want
            st.ringV = v
            local move = math.min(dist, v * dt)
            st.ringT = st.ringT + (left > 0 and move or -move) / span
        end
        if not st.regrip then st.twist = st.strokeHand + (st.ringT - st.strokeT) * total end
    end

    local mag = MagAt(pip, st.ringT)
    zoom.cur, zoom.target, st.wrote = mag, mag, mag

    local notch = math.floor(math.log(mag / pip.Min) / math.log(pip.Step or 1.25) + 0.5)
    local was = st.notch
    st.notch = notch
    if was and was ~= notch then
        local now = RealTime()
        if now - (st.soundAt or 0) > 0.06 then
            st.soundAt = now
            local snd = pip.Sound or (notch > was and wep.VariableZoomSoundIn or wep.VariableZoomSoundOut)
            if snd then wep:EmitSound(snd, 50, 100, 0.5) end
        end
    end
end

local function Step(wep, st)
    local now = RealTime()
    local dt = math.Clamp(now - (st.at or now), 0, 0.1)
    st.at = now
    if st.phase == "idle" then return end

    local active = wep:GetActiveSight()
    local busy = wep:IsReloading() or (wep.GetSprinting and wep:GetSprinting())
    local onSight = active and active.Name == st.sightName and wep:GetAiming()

    if st.phase == "reach" then
        if busy then return LetGo(wep, st, true) end
        if not onSight then return LetGo(wep, st) end
        st.w = math.min(1, st.w + dt / REACH)
        if st.w >= 1 then
            st.phase, st.shot = "hold", wep:GetNextPrimaryFire()
            st.lastInput = now
            ApplyPending(wep, st)
            if st.strokes then HoldStrokes(wep, st, 0) end
        end
    elseif st.phase == "hold" then
        if busy then return LetGo(wep, st, true) end
        if not onSight then return LetGo(wep, st) end
        if wep:GetNextPrimaryFire() > (st.shot or 0) + 1e-3 then return LetGo(wep, st) end
        if st.strokes then HoldStrokes(wep, st, dt) end
        if not st.regrip and now - st.lastInput > LET_GO and Settled(wep, st) then return LetGo(wep, st) end
    elseif st.phase == "return" then
        if busy then st.quick = true end
        st.w = math.max(0, st.w - dt / (st.quick and QUICK or RETURN))
        if st.w <= 0 then st.phase, st.quick = "idle", nil end
    end
end

local pts, samples, lengths = {}, {}, {}

local function Knot(a, b)
    return math.max(1e-3, math.sqrt(a:Distance(b)))
end

local function Mix(a, b, ta, tb, t)
    if tb - ta < 1e-6 then return a end
    return a * ((tb - t) / (tb - ta)) + b * ((t - ta) / (tb - ta))
end

local function CatmullRom(p0, p1, p2, p3, u)
    local t1 = Knot(p0, p1)
    local t2 = t1 + Knot(p1, p2)
    local t3 = t2 + Knot(p2, p3)
    local t = Lerp(u, t1, t2)
    local a1, a2, a3 = Mix(p0, p1, 0, t1, t), Mix(p1, p2, t1, t2, t), Mix(p2, p3, t2, t3, t)
    local b1, b2 = Mix(a1, a2, 0, t2, t), Mix(a2, a3, t1, t3, t)
    return Mix(b1, b2, t1, t2, t)
end

local function Smoother(x)
    x = math.Clamp(x, 0, 1)
    return x * x * x * (x * (x * 6 - 15) + 10)
end

local function HandPath(grip, via, goal, t, origin, up, out)
    local sideAt = math.max(ROUND_SIDE, (grip - origin):Dot(out), (via - origin):Dot(out))
    local under = grip - up * ROUND_DROP
    local sideLow = under + out * (sideAt - (grip - origin):Dot(out))
    local sideHigh = via + out * (sideAt - (via - origin):Dot(out))
    pts[1], pts[2], pts[3], pts[4], pts[5], pts[6], pts[7], pts[8] = grip + (grip - under), grip, under, sideLow, sideHigh, via, goal, goal + (goal - via)

    local segs = 5
    local per = SAMPLES / segs
    local count = per * segs
    samples[0], lengths[0] = grip, 0
    for i = 1, count do
        local seg = math.min(segs - 1, math.floor((i - 1) / per))
        local u = (i - seg * per) / per
        samples[i] = CatmullRom(pts[seg + 1], pts[seg + 2], pts[seg + 3], pts[seg + 4], u)
        lengths[i] = lengths[i - 1] + samples[i - 1]:Distance(samples[i])
    end

    local total = lengths[count]
    if total < 1e-4 then return LerpVector(t, grip, goal) end
    local want = math.Clamp(t, 0, 1) * total
    for i = 1, count do
        if lengths[i] >= want then
            local span = lengths[i] - lengths[i - 1]
            if span < 1e-6 then return samples[i] end
            return LerpVector((want - lengths[i - 1]) / span, samples[i - 1], samples[i])
        end
    end
    return goal
end

function SWEP:VMZoomHand(vm)
    local st = self._zoomHand
    if not st or st.phase == "idle" then return end

    local frame = FrameNumber()
    if st.frame ~= frame then
        st.frame = frame
        Step(self, st)
    end
    if st.w <= 0 or not st.data then return end

    local IK = SandSwep.HandIK
    if not IK then return end
    local data = st.data
    Prepare(data)

    local bones = IK.Bones(vm)
    if not (bones.up and bones.fore and bones.hand) then return end
    local up, fore, hand = IK.Grab(vm, bones.up, upM), IK.Grab(vm, bones.fore, foreM), IK.Grab(vm, bones.hand, handM)
    if not (up and fore and hand) then return end

    vmM:SetTranslation(vm.SandSwepBonePos or vm:GetPos())
    vmM:SetAngles(vm.SandSwepBoneAng or vm:GetAngles())
    local sock = IK.SocketWorld(self, vm, st.slot, sockM, 0)
    if sock then
        st.sockLocal = st.sockLocal or Matrix()
        st.sockLocal:Set(vmM:GetInverseTR() * sock)
    elseif st.sockLocal then
        sockM:Set(vmM * st.sockLocal)
        sock = sockM
    else
        return IK.Dbg(self, "zoom hand: no scope socket")
    end

    local e = st.w
    local twist
    if st.strokes then
        twist = st.twist or 0
    else
        twist = data.GripFrom + KnobT(self, st.sight) * data.GripRate
    end
    if st.phase ~= "hold" then twist = twist * Smoother((e - 0.45) / 0.5) end
    twist = math.Clamp(twist, data.TwistMin, data.TwistMax)

    local axis = Dir(sock, data.Axis):GetNormalized()
    local centre = sock * data.Centre
    local rad = math.rad(twist)
    local cos, sin = math.cos(rad), math.sin(rad)
    tgtM:Set(sock * data._hand)
    Turn(tgtM, axis, cos, sin, centre)
    local approach = Rod(Dir(sock, data.Approach), axis, cos, sin)
    local upW, outW = Dir(sock, data.Up):GetNormalized(), Dir(sock, data.Side):GetNormalized()

    local endPos = tgtM:GetTranslation()
    if st.regrip then endPos = endPos + approach:GetNormalized() * (LIFT * math.sin(math.pi * math.Clamp(st.regrip, 0, 1))) end
    local via = endPos + approach
    local basePos = hand:GetTranslation()
    local p = Smoother(e)
    local pos
    if e < 1 then
        local muzzle = bones.muzzle
        if muzzle == nil then
            muzzle = vm:LookupBone("s_muzzle") or vm:LookupBone("b_wpn") or false
            bones.muzzle = muzzle
        end
        local origin = muzzle and IK.Grab(vm, muzzle, ringRel)
        origin = origin and origin:GetTranslation() or (centre - upW * 2)
        origin = origin + axis * (centre - origin):Dot(axis)
        pos = HandPath(basePos, via, endPos, p, origin, upW, outW)
        local h = (pos - origin):Dot(upW)
        local limit = math.max(HEIGHT_CAP, (endPos - origin):Dot(upW) + HEIGHT_MARGIN)
        if h > limit then pos = pos - upW * (h - limit) end
    else
        pos = endPos
    end

    Blend(hand, tgtM, Smoother(e * 1.25), handNew)
    handNew:SetTranslation(pos)

    IK.ApplyFingers(vm, bones, hand, handNew, data._fingers, Smoother((e - 0.35) / 0.65))
    IK.SolveArm(vm, bones, up, fore, hand, handNew)
    IK.Dbg(self, string.format("zoom hand %s%s: weight %.2f, twist %.1f", st.phase, st.regrip and " (regrip)" or "", e, twist))
end

function SWEP:PoseZoomRing(ent)
    local def = ent.SandSwepDef
    local data = ZoomData(def)
    local ring = data and data.Ring
    local sight = ring and def.Sights and def.Sights[1]
    if not (sight and sight.PIP and sight.PIP.Min and sight.PIP.Max) then return end

    local bone = ent._zoomRingBone
    if bone == nil then
        bone = ent:LookupBone(ring.Bone) or false
        ent._zoomRingBone = bone
    end
    if not bone then return end

    local angle = ring.From + KnobT(self, sight) * ring.Rate
    if ent._zoomRingAngle ~= angle then
        ent._zoomRingAngle = angle
        ent:ManipulateBoneAngles(bone, Angle(0, 0, angle))
    end
end
