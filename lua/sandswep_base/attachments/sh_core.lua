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

    function SandSwep.ApplyAttRounds(ent, def, count)
        if not def or not def.RoundsBodygroup or not IsValid(ent) then return end

        local id = ent.SandSwepRoundsId
        if id == nil then
            id = ent:FindBodygroupByName(def.RoundsBodygroup) or -1
            ent.SandSwepRoundsId = id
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
end

function SandSwep.GetAttachmentDef(id)
    return id and SandSwep.Attachments[id]
end
