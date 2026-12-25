local cvHud = GetConVar("cl_sandswep_hud")
local cvScale = GetConVar("cl_sandswep_hud_scale")

local ICON_RESUPPLY = Material("sandswep/hud/supply_resupply.png", "smooth mips")
local ICON_LOADOUT = Material("sandswep/hud/supply_loadout.png", "smooth mips")

local FADE_SPEED = 8
local ROW_Y = 0.6

local alpha = 0
local heldSince, lastEnt

local function LookedAtSupply(ply)
    local tr = ply:GetEyeTrace()
    local ent = tr.Entity
    if not IsValid(ent) or not ent.IsSandSwepSupply then return end
    if tr.HitPos:DistToSqr(ply:EyePos()) > SandSwep.SupplyReach ^ 2 then return end

    return ent
end

local function DrawRow(icon, text, y, scale)
    local size, gap = math.Round(34 * scale), math.Round(10 * scale)

    surface.SetFont("SandHUD_Small")
    local w, h = surface.GetTextSize(text)
    local x = math.Round((ScrW() - w - size - gap) / 2)

    surface.SetMaterial(icon)
    surface.SetDrawColor(255, 255, 255, 245 * alpha)
    surface.DrawTexturedRect(x, y, size, size)

    local tx, ty = x + size + gap, math.Round(y + (size - h) / 2)
    surface.SetTextColor(0, 0, 0, 120 * alpha)
    surface.SetTextPos(tx + 1, ty + 1)
    surface.DrawText(text)
    surface.SetTextColor(255, 255, 255, 255 * alpha)
    surface.SetTextPos(tx, ty)
    surface.DrawText(text)

    return y + size
end

local function HoldProgress(ply)
    if not ply:KeyDown(IN_USE) then
        heldSince = nil
        return 0
    end

    heldSince = heldSince or CurTime()

    return math.Clamp((CurTime() - heldSince - SandSwep.SupplyTapTime) / SandSwep.SupplyHoldTime, 0, 1)
end

local function DrawHoldBar(progress, y, scale)
    if progress <= 0 or progress >= 1 then return end

    local w, h = math.Round(220 * scale), math.max(2, math.Round(3 * scale))
    local x = math.Round((ScrW() - w) / 2)

    surface.SetDrawColor(0, 0, 0, 140 * alpha)
    surface.DrawRect(x, y, w, h)
    surface.SetDrawColor(255, 255, 255, 245 * alpha)
    surface.DrawRect(x, y, math.Round(w * progress), h)
end

hook.Add("HUDPaint", "SandSwep_Supply", function()
    if not cvHud:GetBool() then return end

    local ply = LocalPlayer()
    if not IsValid(ply) or not ply:Alive() then return end

    local ent = LookedAtSupply(ply)
    alpha = math.Approach(alpha, ent and 1 or 0, FrameTime() * FADE_SPEED)
    if ent then lastEnt = ent end
    if not ent then heldSince = nil end
    if alpha <= 0 or not IsValid(lastEnt) then return end

    local scale = ScrH() / 1080 * cvScale:GetFloat()
    local key = string.upper(input.LookupBinding("+use") or "E")
    local y = DrawRow(ICON_RESUPPLY, key .. "  RESUPPLY", math.Round(ScrH() * ROW_Y), scale)

    if not lastEnt.HasLoadouts or not SandSwep.CanResetLoadouts() then return end

    y = DrawRow(ICON_LOADOUT, "HOLD " .. key .. "  RESET LOADOUT", y + math.Round(8 * scale), scale)
    DrawHoldBar(ent and HoldProgress(ply) or 0, y + math.Round(8 * scale), scale)
end)
