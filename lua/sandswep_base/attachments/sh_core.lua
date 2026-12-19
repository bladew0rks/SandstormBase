SandSwep = SandSwep or {}
SandSwep.Attachments = SandSwep.Attachments or {}

SandSwep.BoneId = rtxlib.bone.Id

local attIds = {}
function SandSwep.AttachmentId(ent, name)
    local model = ent:GetModel()
    if not model then
        local id = ent:LookupAttachment(name)
        return id and id > 0 and id or nil
    end

    local ids = attIds[model]
    if not ids then
        ids = {}
        attIds[model] = ids
    end

    local id = ids[name]
    if id == nil then
        local found = ent:LookupAttachment(name)
        id = (found and found > 0) and found or false
        ids[name] = id
    end

    return id or nil
end

local poseIds = {}
function SandSwep.PoseParamId(ent, name)
    local model = ent:GetModel()
    if not model then
        local id = ent:LookupPoseParameter(name)
        return id and id >= 0 and id or nil
    end

    local ids = poseIds[model]
    if not ids then
        ids = {}
        poseIds[model] = ids
    end

    local id = ids[name]
    if id == nil then
        local found = ent:LookupPoseParameter(name)
        id = (found and found >= 0) and found or false
        ids[name] = id
    end

    return id or nil
end

SandSwep.SequenceName = rtxlib.anim.SequenceName

local traceIn = {}
function SandSwep.TraceLine(start, endpos, filter, mask, out)
    traceIn.start = start
    traceIn.endpos = endpos
    traceIn.filter = filter
    traceIn.mask = mask
    traceIn.output = out

    local tr = util.TraceLine(traceIn)
    traceIn.filter, traceIn.output = nil, nil

    return out or tr
end

function SandSwep.RegisterAttachment(id, def)
    def.ID = id
    SandSwep.Attachments[id] = def
    SandSwep.AttRev = (SandSwep.AttRev or 0) + 1

    if def.Model then util.PrecacheModel(def.Model) end

    return def
end

if CLIENT then
    local offsetMat = Matrix()

    function SandSwep.OffsetFrame(ent, offset)
        if offset.Attachment then
            local id = SandSwep.AttachmentId(ent, offset.Attachment)
            local att = id and ent:GetAttachment(id)
            if att then return att.Pos, att.Ang end
        end

        local bone = SandSwep.BoneId and SandSwep.BoneId(ent, offset.Bone or "") or ent:LookupBone(offset.Bone or "")
        local matrix = bone and SandSwep.Math.CopyBone(ent, bone, offsetMat)
        if matrix then return matrix:GetTranslation(), matrix:GetAngles() end
    end

    function SandSwep.ApplyAttFold(wep, ent, def)
        if not def or not def.FoldBodygroup or not IsValid(ent) then return end
        local id = ent:FindBodygroupByName(def.FoldBodygroup)
        if id and id >= 0 then ent:SetBodygroup(id, wep:IsAttFolded(def) and 1 or 0) end
    end

    function SandSwep.AttRoundsGroup(wep, def)
        if not def then return end
        local map = IsValid(wep) and wep.AttRoundsBodygroup
        return (map and def.ID and map[def.ID]) or def.RoundsBodygroup
    end

    function SandSwep.ApplyAttRounds(ent, def, count, wep)
        if not def or not def.RoundsBodygroup or not IsValid(ent) then return end

        local group = SandSwep.AttRoundsGroup(wep, def)
        local id = ent.SandSwepRoundsId
        if id == nil or ent.SandSwepRoundsGroup ~= group then
            id = ent:FindBodygroupByName(group) or -1
            if id < 0 and group ~= def.RoundsBodygroup then id = ent:FindBodygroupByName(def.RoundsBodygroup) or -1 end
            ent.SandSwepRoundsId = id
            ent.SandSwepRoundsGroup = group
        end
        if id < 0 then return end

        local max = def.RoundsMax or ent:GetBodygroupCount(id) - 1
        local value = math.Clamp(count or max, 0, max)
        if ent:GetBodygroup(id) ~= value then ent:SetBodygroup(id, value) end
    end

    function SandSwep.ApplyAttScale(ent, def)
        if not def or not def.Scale or def.Scale == 1 then return end

        local scale = Matrix()
        scale:Scale(Vector(def.Scale, def.Scale, def.Scale))
        ent:EnableMatrix("RenderMultiply", scale)
    end

    local socketMats = setmetatable({}, { __mode = "k" })
    local dynMat = Matrix()
    local rootInv = {}
    local parentMat = Matrix()

    local function RootInverse(ent)
        local model = ent:GetModel() or ""
        local inv = rootInv[model]
        if inv then return inv end

        ent:SetPos(vector_origin)
        ent:SetAngles(angle_zero)
        ent:InvalidateBoneCache()
        ent:SetupBones()
        local b = ent:GetBoneMatrix(0)
        if not b then return end
        inv = b:GetInverseTR()
        rootInv[model] = inv
        return inv
    end

    function SandSwep.SocketMatrix(s)
        local m = socketMats[s]
        if m then return m end

        m = Matrix({ { s[1], s[2], s[3], s[4] }, { s[5], s[6], s[7], s[8] }, { s[9], s[10], s[11], s[12] }, { 0, 0, 0, 1 } })
        socketMats[s] = m
        return m
    end

    function SandSwep.DynamicSocketWorld(parent, slot, out, depth)
        if not IsValid(parent) or not slot then return end
        depth = depth or 0
        if parent.SandSwepDynParent and not SandSwep.PlaceDynamic(parent, depth + 1) then return end

        local merged = parent:IsEffectActive(EF_BONEMERGE)
        if slot.SocketBone and not merged then parent:SetupBones() end
        local bone = slot.SocketBone and parent:LookupBone(slot.SocketBone)
        local m = bone and parent:GetBoneMatrix(bone)
        if m then
            out:Set(m)
            return out
        end

        m = nil
        local base = parent:GetParent()
        if IsValid(base) and merged then
            local name = parent:GetBoneName(0)
            local bi = name and base:LookupBone(name)
            if bi then m = base:GetBoneMatrix(bi) end
        elseif parent.SandSwepDynParent then
            m = parentMat
            m:Identity()
            m:SetTranslation(parent:GetPos())
            m:SetAngles(parent:GetAngles())
            local inv = RootInverse(parent)
            if inv then m = m * inv:GetInverseTR() end
        end
        m = m or parent:GetBoneMatrix(0)
        if not m or not slot.Socket then return end
        out:Set(m * SandSwep.SocketMatrix(slot.Socket))
        return out
    end

    function SandSwep.PlaceDynamic(ent, depth)
        depth = depth or 0
        if depth > 12 then return false end

        local m = SandSwep.DynamicSocketWorld(ent.SandSwepDynParent, ent.SandSwepDynSlot, dynMat, depth)
        if not m then return false end
        local inv = RootInverse(ent)
        if inv then m = m * inv end

        ent:SetPos(m:GetTranslation())
        ent:SetAngles(m:GetAngles())
        ent:InvalidateBoneCache()
        ent:SetupBones()
        return true
    end

    function SandSwep.LinkAttachmentChild(ent, parent, slot)
        if not (IsValid(ent) and IsValid(parent)) then return false end

        if slot and slot.Dynamic then
            ent.SandSwepDynParent, ent.SandSwepDynSlot = parent, slot
            return true
        end

        ent:SetPos(parent:GetPos())
        ent:SetAngles(parent:GetAngles())
        ent:SetParent(parent)
        ent:AddEffects(EF_BONEMERGE)
        return true
    end
end

function SandSwep.GetAttachmentDef(id)
    return id and SandSwep.Attachments[id]
end
