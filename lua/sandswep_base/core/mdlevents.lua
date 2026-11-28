SandSwep = SandSwep or {}

local EVENT_SOUND = 5004
local EVENT_MARK = 6000

local MDL = rtxlib.mdl
local cache = {}

local function Convert(model)
    local seqs = {}

    for key, seq in pairs(MDL.Sequences(model)) do
        local info = { len = seq.len, frames = seq.len > 0 and seq.frames or 0 }

        for _, ev in ipairs(seq.events) do
            if ev.event == EVENT_SOUND and ev.options ~= "" then
                info.sounds = info.sounds or {}
                info.sounds[#info.sounds + 1] = { cycle = ev.cycle, s = ev.options }
            elseif ev.event == EVENT_MARK and ev.options ~= "" then
                info.marks = info.marks or {}
                info.marks[string.lower(ev.options)] = ev.cycle
            end
        end

        seqs[key] = info
    end

    return seqs
end

local EMPTY_SEQS = {}

function SandSwep.GetModelSequences(model)
    if not isstring(model) or model == "" then return EMPTY_SEQS end

    local seqs = cache[model]
    if not seqs then
        seqs = Convert(model)
        cache[model] = seqs
    end

    return seqs
end

function SandSwep.GetSequenceData(model, seq)
    if not isstring(seq) then return end
    local seqs = SandSwep.GetModelSequences(model)
    return seqs[seq] or seqs[string.lower(seq)]
end
