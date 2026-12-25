local cvStyles = GetConVar("cl_sandswep_pack_styles")

SandSwep.UIStyles = SandSwep.UIStyles or {}

function SandSwep.RegisterUIStyle(name, style)
    SandSwep.UIStyles[name] = style
end

function SandSwep.GetUIStyle(wep)
    if not wep.UIStyle or not cvStyles:GetBool() then return end
    return SandSwep.UIStyles[wep.UIStyle]
end
