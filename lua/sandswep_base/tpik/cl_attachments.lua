SANDTPIK = SANDTPIK or {}

local placeMat = Matrix()

local function boneId(ent, name)
    if not isstring(name) or name == "" then return end

    return SandSwep.BoneId(ent, name)
end

function SANDTPIK.ClearAttachments(state)
    if not state or not state.attEnts then return end

    for _, ent in pairs(state.attEnts) do
        if IsValid(ent) then ent:Remove() end
    end

    state.attEnts, state.attList, state.attData, state.attSkins, state.attModel = nil, nil, nil, nil, nil
end

local function allValid(list)
    for i = 1, #list do
        if not IsValid(list[i]) then return false end
    end

    return true
end

local function newModel(path)
    local ent = ClientsideModel(path, RENDERGROUP_OPAQUE)
    if not IsValid(ent) then return end

    ent:SetNoDraw(true)
    ent:DrawShadow(false)
    return ent
end

local function build(wep, tpik, state)
    local ents = {}
    local slots = wep:GetAttachmentSlots()

    for slotName in wep:IterAttachments() do
        local mount = slots[slotName] and slots[slotName].Mount
        local ent = mount and mount.Model and newModel(mount.Model)

        if not ent then continue end

        ent.SandTPIK_Slot = slotName
        ent.SandTPIK_Offset = wep:GetMountOffset(slots[slotName])
        ents[slotName .. "#mount"] = ent
    end

    local children = {}
    for slotName, id, def in wep:IterAttachments() do
        local ent = def.Model and newModel(def.Model)

        if ent then
            ent.SandTPIK_Def = def
            ent.SandTPIK_Slot = slotName
            ent.SandTPIK_Offset = wep:GetAttachmentOffset(slotName, id, def)
            ent:SetSkin(wep:GetAttachmentSkin(slotName, def) or 0)
            if SandSwep.ApplyAttScale then SandSwep.ApplyAttScale(ent, def) end
            if SandSwep.ApplyAttFold then SandSwep.ApplyAttFold(wep, ent, def) end
            if SandSwep.ApplyAttRounds then SandSwep.ApplyAttRounds(ent, def) end

            local parentSlot = slots[slotName] and slots[slotName].Parent
            if parentSlot and not ent.SandTPIK_Offset then
                children[#children + 1] = { ent, parentSlot }
            elseif not ent.SandTPIK_Offset then
                ent:SetPos(tpik:GetPos())
                ent:SetAngles(tpik:GetAngles())
                ent:SetParent(tpik)
                ent:AddEffects(EF_BONEMERGE)
            end

            ents[slotName] = ent
        end
    end

    for _, pair in ipairs(children) do
        local ent, parent = pair[1], ents[pair[2]]
        if IsValid(parent) then
            ent:SetPos(parent:GetPos())
            ent:SetAngles(parent:GetAngles())
            ent:SetParent(parent)
            ent:AddEffects(EF_BONEMERGE)
        end
    end

    local list = {}
    for _, ent in pairs(ents) do list[#list + 1] = ent end
    state.attEnts, state.attList = ents, list
end

function SANDTPIK.SyncAttachments(wep, tpik, state)
    if not wep.GetAttachmentSlots or not wep.IterAttachments then return end

    local data, skins, model = wep:GetAttData(), wep:GetAttSkins(), tpik.SandTPIK_Path

    local unchanged = state.attList
        and state.attData == data and state.attSkins == skins and state.attModel == model
        and allValid(state.attList)

    if unchanged then return end

    local ok, slots = pcall(wep.GetAttachmentSlots, wep)
    if not ok or not istable(slots) or not next(slots) then
        SANDTPIK.ClearAttachments(state)
        state.attEnts, state.attList, state.attData, state.attSkins, state.attModel = {}, {}, data, skins, model
        return
    end

    SANDTPIK.ClearAttachments(state)

    local built = pcall(build, wep, tpik, state)
    if not built then
        SANDTPIK.ClearAttachments(state)
        return
    end

    state.attData, state.attSkins, state.attModel = data, skins, model
end

local function poseFlip(wep, ent, def)
    if not def or not def.FlipSequence or not wep.GetSightFlip then return end

    if ent.SandTPIK_FlipSeq == nil then
        ent.SandTPIK_FlipSeq = ent:LookupSequence(def.FlipSequence)
    end

    local seq = ent.SandTPIK_FlipSeq
    if not seq or seq < 0 then return end

    if ent:GetSequence() ~= seq then ent:ResetSequence(seq) end
    ent:SetPlaybackRate(0)

    local ok, cycle = pcall(wep.GetSightFlip, wep, ent.SandTPIK_Slot, def.FlipTime)
    if ok and isnumber(cycle) then ent:SetCycle(cycle) end
end

function SANDTPIK.DrawAttachments(wep, tpik, state, flags)
    local list = state.attList
    if not list or #list == 0 then return end

    local frame = FrameNumber()
    local fresh = state.attFrame ~= frame
    state.attFrame = frame

    for i = 1, #list do
        local ent = list[i]
        if not IsValid(ent) then continue end

        poseFlip(wep, ent, ent.SandTPIK_Def)

        local offset = ent.SandTPIK_Offset

        if not offset then
            if fresh then
                ent:SetRenderOrigin(tpik:GetPos())
                ent:SetRenderAngles(tpik:GetAngles())
                ent:SetupBones()
            end

            ent:DrawModel(flags)
            continue
        end

        local bone = ent.SandTPIK_BoneId
        if bone == nil then
            bone = boneId(tpik, offset.Bone or "") or false
            ent.SandTPIK_BoneId = bone
        end

        if fresh then
            local framePos, frameAng
            if offset.Attachment and SandSwep.OffsetFrame then
                framePos, frameAng = SandSwep.OffsetFrame(tpik, offset)
            else
                local mat = bone and SandSwep.Math.CopyBone(tpik, bone, placeMat)
                if mat then framePos, frameAng = mat:GetTranslation(), mat:GetAngles() end
            end

            ent.SandTPIK_Placed = framePos ~= nil

            if framePos then
                local pos, ang = LocalToWorld(offset.Pos or vector_origin, offset.Ang or angle_zero, framePos, frameAng)
                ent:SetPos(pos)
                ent:SetAngles(ang)
                ent:SetupBones()
            end
        end

        if ent.SandTPIK_Placed then ent:DrawModel(flags) end
    end
end
