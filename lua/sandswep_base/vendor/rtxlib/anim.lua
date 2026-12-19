local ANIM = rtxlib.anim

function ANIM.SequenceName(ent, seq)
    local model = ent:GetModel()
    local count = ent:GetSequenceCount()
    local cache = ent.RTXLibSeqNames
    if not cache or cache.model ~= model or cache.count ~= count then
        cache = { model = model, count = count }
        ent.RTXLibSeqNames = cache
    end

    seq = seq or ent:GetSequence()
    local name = cache[seq]
    if not name then
        name = string.lower(ent:GetSequenceName(seq) or "")
        if name ~= "" and name ~= "unknown" then cache[seq] = name end
    end

    return name
end
