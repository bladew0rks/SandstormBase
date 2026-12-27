local Internal = SandSwep.AttInternal

local function RemovePreview(preview)
    if not preview then return end

    if IsValid(preview.gun) then preview.gun:Remove() end
    for _, ent in pairs(preview.atts or {}) do
        if IsValid(ent) then ent:Remove() end
    end

    preview.gun, preview.atts = nil, {}
end

local HIDDEN = Vector(0, 0, 0)

local function MatchesAny(name, patterns)
    for _, pattern in ipairs(patterns or {}) do
        if string.find(name, pattern) then return true end
    end
    return false
end

local function FindHiddenBones(wep, gun)
    local hidden = {}
    local pose = gun:GetSequenceName(gun:GetSequence()) or ""
    for _, part in ipairs(wep.ParkedBones or {}) do
        local bone = gun:LookupBone(part.Bone)
        local wrongPose = (part.Show and not MatchesAny(pose, part.Show)) or MatchesAny(pose, part.Hide)
        local wrongCount = part.Rounds and part.Rounds ~= wep:Clip1()
        if bone and (wrongPose or wrongCount) then hidden[bone] = true end
    end

    local roundLoaded = wep.GetGLConfig and wep:GetGLConfig() and wep:GetGLLoaded()
    for bone = 0, gun:GetBoneCount() - 1 do
        local name = gun:GetBoneName(bone) or ""
        if name == "b_wpn_gl_round" and not roundLoaded then hidden[bone] = true end
        if MatchesAny(name, wep.PreviewHideBones) then hidden[bone] = true end
    end
    return hidden
end

local function HidePreviewBones(preview, gun)
    if not preview.hiddenChecked then
        preview.hiddenChecked = true
        for bone in pairs(FindHiddenBones(preview.wep, gun)) do preview.hidden[bone] = true end
    end

    for bone in pairs(preview.hidden) do gun:ManipulateBoneScale(bone, HIDDEN) end
    gun:InvalidateBoneCache()
end

local function CreatePreviewGun(wep)
    local mdl = wep.ViewModel
    if not mdl or mdl == "" then return end

    local gun = ClientsideModel(mdl, RENDERGROUP_OPAQUE)
    if not IsValid(gun) then return end

    gun:SetNoDraw(true)
    gun:SetPos(vector_origin)
    gun:SetAngles(angle_zero)

    local idle = wep.GetAnimEntry and wep:GetAnimEntry("idle")
    local seqName = istable(idle) and (idle.Seq or idle[1]) or idle
    local seq = seqName and gun:LookupSequence(istable(seqName) and seqName[1] or seqName) or -1
    if seq and seq >= 0 then
        gun:ResetSequence(seq)
        gun:SetCycle(0)
        gun:SetPlaybackRate(0)
    end

    for name, value in pairs(wep.GetDesiredBodygroups and wep:GetDesiredBodygroups() or {}) do
        local id = gun:FindBodygroupByName(name)
        if id and id >= 0 then gun:SetBodygroup(id, value) end
    end
    gun:SetSkin(wep.GetDesiredSkin and wep:GetDesiredSkin() or 0)

    local hidden = FindHiddenBones(wep, gun)
    for bone in pairs(hidden) do gun:ManipulateBoneScale(bone, HIDDEN) end

    gun:SetupBones()

    return gun, hidden
end

local function AddPreviewAttachments(preview, wep, gun)
    local slots = wep:GetAttachmentSlots()
    for slotName, id in wep:IterAttachments() do
        local mount = slots[slotName] and slots[slotName].Mount
        if mount and mount.Except and mount.Except[id] then mount = nil end

        local ent = mount and wep.GetMountOffset and ClientsideModel(mount.Model, RENDERGROUP_OPAQUE)
        if not IsValid(ent) then continue end

        ent:SetNoDraw(true)
        if mount.Rail then
            ent.SandSwepOffset = wep:GetMountOffset(slots[slotName])
        else
            ent:SetPos(vector_origin)
            ent:SetAngles(angle_zero)
            ent:SetParent(gun)
            ent:AddEffects(EF_BONEMERGE)
        end
        preview.atts[slotName .. "#mount"] = ent
    end

    local children = {}
    for slotName, id, def in wep:IterAttachments() do
        if not def.Model then continue end

        local ent = ClientsideModel(def.Model, RENDERGROUP_OPAQUE)
        if not IsValid(ent) then continue end

        ent:SetNoDraw(true)
        ent.SandSwepDef = def
        ent.SandSwepOffset = wep.GetAttachmentOffset and wep:GetAttachmentOffset(slotName, id, def)
        if wep.GetAttachmentSkin then ent:SetSkin(wep:GetAttachmentSkin(slotName, def)) end
        SandSwep.ApplyAttScale(ent, def)
        SandSwep.ApplyAttFold(wep, ent, def)
        SandSwep.ApplyAttRounds(ent, def, nil, wep)

        local parentSlot = slots[slotName] and slots[slotName].Parent
        if parentSlot and not ent.SandSwepOffset then
            children[#children + 1] = { ent, parentSlot, slotName }
        elseif not ent.SandSwepOffset then
            ent:SetPos(vector_origin)
            ent:SetAngles(angle_zero)
            ent:SetParent(gun)
            ent:AddEffects(EF_BONEMERGE)
        end

        if def.FlipSequence then
            local flipSeq = ent:LookupSequence(def.FlipSequence)
            if flipSeq and flipSeq >= 0 then
                ent:ResetSequence(flipSeq)
                ent:SetPlaybackRate(0)
                ent:SetCycle(wep.GetSightFlip and wep:GetSightFlip(slotName, def.FlipTime) or 0)
            end
        end

        preview.atts[slotName] = ent
    end

    for _, pair in ipairs(children) do
        local ent, parent = pair[1], preview.atts[pair[2]]
        if SandSwep.LinkAttachmentChild(ent, parent, slots[pair[3]]) then
            if ent.SandSwepDynParent then SandSwep.PlaceDynamic(ent) end
        else
            preview.atts[pair[3]] = nil
            ent:Remove()
        end
    end
end

local BARREL_REACH = 1.15
local BARREL_RADIUS = 0.25

local function IsAlongBarrel(pos, origin, muzzle)
    if not origin or not muzzle then return false end

    local barrel = muzzle - origin
    local length = barrel:Length()
    if length < 4 then return false end

    local along = math.Clamp((pos - origin):Dot(barrel) / (length * length), 0, BARREL_REACH)
    return pos:Distance(origin + barrel * along) < length * BARREL_RADIUS
end

local function FramePreview(preview, gun)
    local points = {}
    for bone = 0, gun:GetBoneCount() - 1 do
        local name = gun:GetBoneName(bone) or ""
        if (string.StartWith(name, "b_wpn") or string.StartWith(name, "a_") or string.StartWith(name, "tag_"))
            and not preview.hidden[bone] then
            local matrix = gun:GetBoneMatrix(bone)
            if matrix then points[#points + 1] = { bone = bone, pos = matrix:GetTranslation() } end
        end
    end

    local rootBone = gun:LookupBone("b_wpn") or gun:LookupBone("J_Gun")
    local rootMatrix = rootBone and gun:GetBoneMatrix(rootBone)
    local refPos = rootMatrix and rootMatrix:GetTranslation()
    if not refPos and #points > 0 then
        refPos = Vector(0, 0, 0)
        for _, point in ipairs(points) do refPos = refPos + point.pos end
        refPos = refPos / #points
    end

    local dists = {}
    for _, point in ipairs(points) do
        point.dist = point.pos:Distance(refPos)
        dists[#dists + 1] = point.dist
    end
    table.sort(dists)

    local muzzleId = gun:LookupAttachment("muzzle")
    local muzzleAtt = muzzleId and muzzleId > 0 and gun:GetAttachment(muzzleId)
    local muzzlePos = muzzleAtt and muzzleAtt.Pos

    local limit = math.max((dists[math.ceil(#dists * 0.75)] or 20) * 2.2, 12)
    local mins, maxs = Vector(1e9, 1e9, 1e9), Vector(-1e9, -1e9, -1e9)
    for _, point in ipairs(points) do
        if point.dist > limit then
            if not IsAlongBarrel(point.pos, refPos, muzzlePos) then
                gun:ManipulateBoneScale(point.bone, HIDDEN)
                preview.hidden[point.bone] = true
            end
        else
            local pos = point.pos
            mins.x, mins.y, mins.z = math.min(mins.x, pos.x), math.min(mins.y, pos.y), math.min(mins.z, pos.z)
            maxs.x, maxs.y, maxs.z = math.max(maxs.x, pos.x), math.max(maxs.y, pos.y), math.max(maxs.z, pos.z)
        end
    end
    if mins.x > maxs.x then mins, maxs = gun:GetRenderBounds() end

    preview.center = (mins + maxs) * 0.5

    local fwd
    if muzzleAtt then
        fwd = muzzleAtt.Pos - preview.center
        fwd.z = 0
        if fwd:LengthSqr() < 1 then fwd = nil else fwd:Normalize() end
    end
    preview.fwd = fwd or Vector(1, 0, 0)

    local origin = refPos or preview.center
    local front = muzzleAtt and muzzleAtt.Pos or (origin + preview.fwd * 20)
    local frontLen = math.max((front - origin):Dot(preview.fwd), 4)
    local backT = -0.6 * frontLen
    for _, point in ipairs(points) do
        local along = (point.pos - origin):Dot(preview.fwd)
        if along < backT and along > -1.2 * frontLen then
            local side = (point.pos - origin) - preview.fwd * along
            if side:Length() < frontLen * 0.5 then backT = along end
        end
    end

    local back = origin + preview.fwd * backT
    preview.center = (front + back) * 0.5
    preview.length = (front - back):Length() * 1.05
end

local function BuildPreview(preview, wep)
    RemovePreview(preview)

    local gun, hidden = CreatePreviewGun(wep)
    if not gun then return end
    preview.gun, preview.wep = gun, wep
    preview.hidden, preview.hiddenChecked = hidden, false

    AddPreviewAttachments(preview, wep, gun)
    FramePreview(preview, gun)
    preview.version = (preview.version or 0) + 1
end

Internal.RemovePreview = RemovePreview
Internal.BuildPreview = BuildPreview
Internal.HidePreviewBones = HidePreviewBones
