local Internal = SandSwep.AttInternal
local COL_TEXT, COL_DIM, COL_ROW, COL_ROW_HI = Internal.COL_TEXT, Internal.COL_DIM, Internal.COL_ROW, Internal.COL_ROW_HI
local COL_ROW_OFF, COL_OFF, COL_RED = Internal.COL_ROW_OFF, Internal.COL_OFF, Internal.COL_RED
local SpacedWidth, DrawSpaced, Truncate = Internal.SpacedWidth, Internal.DrawSpaced, Internal.Truncate
local MenuButton = Internal.MenuButton
local Leaf, StoreRect, Place = Internal.Leaf, Internal.StoreRect, Internal.Place
local L = rtxlib.layout

local UPDATE_INTERVAL = 1 / 60
local COL_HOVER = Color(COL_RED.r, COL_RED.g, COL_RED.b, 80)
local THUMB_FOV = 28
local THUMB_FILL = 0.85
local BUTTON_ORDER = { "presets", "shuffle", "reset" }

local thumbs = {}

local MEASURE_W, MEASURE_H = 128, 64
local MEASURE_FILL = 0.8
local THUMB_MARGIN = 1.08
local geometry = {}
local measureRT

local function ViewTans(w, h)
    local tanV = math.tan(math.rad(THUMB_FOV * 0.5)) * 0.75
    return tanV * w / h, tanV
end

local function MaskBounds(ent, center, ang, dist)
    measureRT = measureRT or GetRenderTargetEx("sandswep_thumb_measure", MEASURE_W, MEASURE_H, RT_SIZE_LITERAL,
        MATERIAL_RT_DEPTH_SEPARATE, 0, 0, IMAGE_FORMAT_RGBA8888)

    render.PushRenderTarget(measureRT)
    render.Clear(255, 0, 255, 255, true, true)
    cam.Start3D(center - ang:Forward() * dist, ang, THUMB_FOV, 0, 0, MEASURE_W, MEASURE_H, 0.5, 8192)
        render.SuppressEngineLighting(true)
        render.ResetModelLighting(1, 1, 1)
        render.SetColorModulation(1, 1, 1)
        render.SetBlend(1)
        ent:DrawModel()
        render.SuppressEngineLighting(false)
    cam.End3D()

    render.CapturePixels()
    local x0, y0, x1, y1 = math.huge, math.huge, -1, -1
    for y = 0, MEASURE_H - 1, 2 do
        for x = 0, MEASURE_W - 1, 2 do
            local r, g, bl = render.ReadPixel(x, y)
            if r ~= 255 or g ~= 0 or bl ~= 255 then
                x0, x1 = math.min(x0, x), math.max(x1, x)
                y0, y1 = math.min(y0, y), math.max(y1, y)
            end
        end
    end
    render.PopRenderTarget()

    if x1 < 0 then return end
    return x0 - 1, y0 - 1, x1 + 2, y1 + 2
end

local function FitMask(ent, center, ang, dist)
    local x0, y0, x1, y1 = MaskBounds(ent, center, ang, dist)
    if not x0 then return end

    local tanH, tanV = ViewTans(MEASURE_W, MEASURE_H)
    local r0, r1 = (x0 / MEASURE_W * 2 - 1) * dist * tanH, (x1 / MEASURE_W * 2 - 1) * dist * tanH
    local u0, u1 = (1 - y1 / MEASURE_H * 2) * dist * tanV, (1 - y0 / MEASURE_H * 2) * dist * tanV
    local fit = center + ang:Right() * ((r0 + r1) * 0.5) + ang:Up() * ((u0 + u1) * 0.5)

    return fit, math.max(r1 - r0, 0.1), math.max(u1 - u0, 0.1)
end

local function Measure(st, ent, ang)
    local preview = st.preview
    local tanH, tanV = ViewTans(MEASURE_W, MEASURE_H)
    local center = preview.center or vector_origin
    local length = math.max(preview.length or 30, 20)

    local fit, sw, sh = FitMask(ent, center, ang, length * 0.75 / tanH)
    if not fit then return end

    local dist = math.max(sw * 0.5 / (tanH * MEASURE_FILL), sh * 0.5 / (tanV * MEASURE_FILL))
    local fit2, sw2, sh2 = FitMask(ent, fit, ang, dist)
    if fit2 then fit, sw, sh = fit2, sw2, sh2 end

    return fit, sw * THUMB_MARGIN, sh * THUMB_MARGIN
end

local function RootMatrix(ent)
    local m = ent:GetBoneMatrix(0)
    if m then return m end

    m = Matrix()
    m:SetTranslation(ent:GetPos())
    m:SetAngles(ent:GetAngles())
    return m
end

local function ThumbFor(st, slotName, id)
    local key = slotName .. "|" .. id
    local thumb = thumbs[key]
    if thumb ~= nil then return thumb or nil end

    local frame = FrameNumber()
    if st.thumbFrame == frame then return end

    local def = SandSwep.Attachments[id]
    if not def or not def.Model then
        thumbs[key] = false
        return
    end

    st.thumbFrame = frame
    local ent = ClientsideModel(def.Model, RENDERGROUP_OPAQUE)
    if not IsValid(ent) then
        thumbs[key] = false
        return
    end

    ent:SetNoDraw(true)
    ent:SetPos(vector_origin)
    ent:SetAngles(angle_zero)

    local preview, wep = st.preview, st.wep
    local gun = preview.gun
    if IsValid(gun) then
        if SandSwep.ApplyAttScale then SandSwep.ApplyAttScale(ent, def) end
        local offset = wep.GetAttachmentOffset and wep:GetAttachmentOffset(slotName, id, def)
        local framePos, frameAng = offset and SandSwep.OffsetFrame(gun, offset)
        if framePos then
            local pos, ang = LocalToWorld(offset.Pos or vector_origin, offset.Ang or angle_zero, framePos, frameAng)
            ent:SetPos(pos)
            ent:SetAngles(ang)
        elseif not offset then
            ent:SetParent(gun)
            ent:AddEffects(EF_BONEMERGE)
        end
        gun:SetupBones()
    end
    ent:SetupBones()

    local camFwd = (preview.fwd or Vector(1, 0, 0)):Cross(Vector(0, 0, 1))
    local camAng = camFwd:Angle()
    local root = RootMatrix(ent)

    local geoKey = wep:GetClass() .. "|" .. key
    local geo = geometry[geoKey]
    if not geo then
        local center, sw, sh = Measure(st, ent, camAng)
        if not center then
            ent:Remove()
            thumbs[key] = false
            return
        end
        geo = { local_center = root:GetInverseTR() * center, sw = sw, sh = sh }
        geometry[geoKey] = geo
    end

    thumb = { ent = ent, ang = camAng, view = camFwd * -1, center = root * geo.local_center, sw = geo.sw, sh = geo.sh, depth = 0 }
    thumbs[key] = thumb

    return thumb
end

local function ClearThumbs()
    for key, thumb in pairs(thumbs) do
        if thumb and IsValid(thumb.ent) then thumb.ent:Remove() end
        thumbs[key] = nil
    end
end

local function DrawThumb(st, pnl, slotName, id, skin, x, y, w, h, clip)
    if not id then return false end

    local thumb = ThumbFor(st, slotName, id)
    if not thumb then return false end

    local sx, sy = pnl:LocalToScreen(x, y)
    local ent, ang = thumb.ent, thumb.ang
    local tanH, tanV = ViewTans(w, math.max(h, 1))
    local dist = math.max(thumb.sw * 0.5 / (tanH * THUMB_FILL), thumb.sh * 0.5 / (tanV * THUMB_FILL)) + thumb.depth * 0.5
    local fwd, right, up = ang:Forward(), ang:Right(), ang:Up()
    ent:SetSkin(skin or 0)

    if clip then render.SetScissorRect(clip.x, clip.y, clip.x + clip.w, clip.y + clip.h, true) end
    render.ClearDepth()
    cam.Start3D(thumb.center + thumb.view * dist, ang, THUMB_FOV, sx, sy, w, h, 0.5, 4096)
        render.SuppressEngineLighting(true)
        render.ResetModelLighting(0.3, 0.3, 0.32)
        render.SetLocalModelLights({
            { type = MATERIAL_LIGHT_DIRECTIONAL, color = Vector(2.4, 2.3, 2.1), dir = (fwd - up * 0.7 + right * 0.5):GetNormalized() },
            { type = MATERIAL_LIGHT_DIRECTIONAL, color = Vector(0.6, 0.65, 0.75), dir = (fwd - up * 0.2 - right * 0.9):GetNormalized() },
        })
        render.SetColorModulation(1, 1, 1)
        render.SetBlend(1)
        ent:DrawModel()
        render.SetLocalModelLights({})
        render.SuppressEngineLighting(false)
    cam.End3D()
    if clip then render.SetScissorRect(0, 0, 0, 0, false) end

    return true
end

local function DrawWrapped(text, font, cx, cy, maxW, col, spacing, maxLines)
    local lines, cur = {}, nil
    for word in string.gmatch(text, "%S+") do
        local test = cur and (cur .. " " .. word) or word
        if cur and SpacedWidth(test, font, spacing) > maxW then
            lines[#lines + 1] = cur
            cur = word
        else
            cur = test
        end
    end
    if cur then lines[#lines + 1] = cur end

    while #lines > maxLines do table.remove(lines) end
    local lineH = draw.GetFontHeight(font)
    local y = cy - #lines * lineH * 0.5
    for i, line in ipairs(lines) do
        line = Truncate(line, font, spacing, maxW)
        DrawSpaced(line, font, cx - SpacedWidth(line, font, spacing) * 0.5, y + (i - 1) * lineH, col, spacing)
    end
end

local function DrawPlus(cx, cy, size, col)
    local t = math.max(1, math.Round(size * 0.12))
    surface.SetDrawColor(col.r, col.g, col.b, col.a)
    surface.DrawRect(math.Round(cx - size * 0.5), math.Round(cy - t * 0.5), math.Round(size), t)
    surface.DrawRect(math.Round(cx - t * 0.5), math.Round(cy - size * 0.5), t, math.Round(size))
end

local function Strip(parent, gap, step)
    local strip = vgui.Create("DPanel", parent)
    strip:SetPaintBackground(false)
    strip.offset, strip.items, strip.gap, strip.step = 0, {}, gap, step

    strip.AddItem = function(self, pnl)
        pnl:SetParent(self)
        self.items[#self.items + 1] = pnl
    end
    strip.ClearItems = function(self)
        for _, item in ipairs(self.items) do
            if IsValid(item) then item:Remove() end
        end
        self.items = {}
    end
    strip.Clip = function(self)
        local x, y = self:LocalToScreen(0, 0)
        return { x = x, y = y, w = self:GetWide(), h = self:GetTall() }
    end
    strip.OnMouseWheeled = function(self, delta)
        self.offset = self.offset - delta * self.step
        self:InvalidateLayout(true)
        return true
    end
    strip.PerformLayout = function(self, w, h)
        local total = -self.gap
        for _, item in ipairs(self.items) do total = total + item:GetWide() + self.gap end
        total = math.max(total, 0)
        self.offset = math.Clamp(self.offset, 0, math.max(total - w, 0))

        local x = -self.offset
        for _, item in ipairs(self.items) do
            item:SetPos(math.Round(x), 0)
            item:SetTall(h)
            x = x + item:GetWide() + self.gap
        end
    end

    return strip
end

local function SlotList(wep)
    local slots, list = wep:GetAttachmentSlots(), {}
    for name, slot in pairs(slots) do
        if not slot.Hidden and not (slot.RequiresSlot and not wep:GetSlotAttachment(slot.RequiresSlot)) then
            list[#list + 1] = name
        end
    end

    table.sort(list, function(a, b)
        local sa, sb = slots[a], slots[b]
        local oa, ob = sa.MenuOrder or 50, sb.MenuOrder or 50
        if oa ~= ob then return oa < ob end

        local ga, gb = sa.Group or a, sb.Group or b
        if ga ~= gb then return ga < gb end

        local ka, kb = sa.GroupOrder or 0, sb.GroupOrder or 0
        if ka ~= kb then return ka < kb end

        return a < b
    end)

    return list
end

local function Fitted(wep, slotName)
    local id = IsValid(wep) and wep:GetSlotAttachment(slotName)
    return id, id and SandSwep.Attachments[id]
end

local function SlotSkin(wep, slotName)
    return wep.GetSlotSkin and wep:GetSlotSkin(slotName) or 0
end

local function NoneName(slot)
    local fallback = slot.Fallback and SandSwep.Attachments[slot.Fallback]
    return string.upper(slot.NoneName or (fallback and fallback.Name) or "None")
end

local function TilePaint(st, self, w, h, slotName, id, skin, label, state, empty)
    local def = id and SandSwep.Attachments[id]
    local scale = st.scale
    local labelH = math.Round(24 * scale)
    local hovered = self:IsHovered()

    surface.SetDrawColor(state == "blocked" and COL_ROW_OFF or COL_ROW)
    surface.DrawRect(0, 0, w, h)
    if hovered and state ~= "blocked" then
        surface.SetDrawColor(COL_HOVER)
        surface.DrawRect(0, 0, w, h)
    end

    local pad = math.Round(6 * scale)
    local areaH = h - labelH
    if not DrawThumb(st, self, slotName, id, skin, pad, pad, w - pad * 2, areaH - pad, st.strip:Clip()) then
        if empty then
            DrawPlus(w * 0.5, areaH * 0.5 + pad * 0.5, math.Round(22 * scale), COL_DIM)
        elseif def then
            DrawWrapped(string.upper(def.Name or ""), "SandAtt_Small", w * 0.5, areaH * 0.5 + pad * 0.5, w - pad * 2,
                state == "blocked" and COL_OFF or COL_DIM, 1, 3)
        end
    end

    local spacing = math.Round(3 * scale)
    local text = Truncate(label, "SandAtt_Item", spacing, w - pad * 2)
    DrawSpaced(text, "SandAtt_Item", pad, h - labelH + (labelH - draw.GetFontHeight("SandAtt_Item")) * 0.5,
        state == "blocked" and COL_OFF or ((state == "on" or hovered) and COL_TEXT or COL_DIM), spacing)

    if state == "on" then
        local bar = math.max(2, math.Round(4 * scale))
        surface.SetDrawColor(COL_RED.r, COL_RED.g, COL_RED.b, COL_RED.a)
        surface.DrawRect(0, h - bar, w, bar)
    end
end

local function ClearSlot(st, slotName)
    if not st.wep:GetSlotAttachment(slotName) then return end
    RunConsoleCommand("sandswep_attach", slotName, "none")
    SandSwep.UISound("ui_remove")
end

local function SelectSlot(st, slotName)
    if not st.selected then st.slotOffset = st.strip.offset end
    st.selected = st.selected ~= slotName and slotName or nil
    st.RebuildStrip()
    SandSwep.UISound("ui_navigate")
end

local function AddSlotTile(st, slotName)
    local wep, slot = st.wep, st.slots[slotName]
    local tile = vgui.Create("DButton")
    tile:SetText("")
    tile:SetWide(st.tileW)
    tile:SetTooltip(slot.Name or slotName)
    tile.Paint = function(self, w, h)
        local id = wep:GetSlotAttachment(slotName)
        TilePaint(st, self, w, h, slotName, id, SlotSkin(wep, slotName), string.upper(slot.Name or slotName), id and "on", not id)
    end
    tile.DoClick = function() SelectSlot(st, slotName) end
    tile.DoRightClick = function() ClearSlot(st, slotName) end
    st.strip:AddItem(tile)
end

local function AddBackTile(st)
    local tile = vgui.Create("DButton")
    tile:SetText("")
    tile:SetWide(st.tileW)
    tile.Paint = function(self, w, h)
        TilePaint(st, self, w, h, nil, nil, 0, "BACK", nil, false)

        local scale = st.scale
        local size = math.Round(14 * scale)
        local cx, cy = w * 0.5 - size * 0.25, (h - math.Round(24 * scale)) * 0.5 + math.Round(3 * scale)
        local col = self:IsHovered() and COL_TEXT or COL_DIM
        local width = math.max(2, math.Round(3 * scale))
        SandSwep.UI.Line(cx + size * 0.5, cy - size, cx - size * 0.5, cy, width, col)
        SandSwep.UI.Line(cx - size * 0.5, cy, cx + size * 0.5, cy + size, width, col)
    end
    tile.DoClick = function() SelectSlot(st, st.selected) end
    st.strip:AddItem(tile)
end

local function AddSkinSwatches(st, tile, slotName, id, def)
    local skins = def.Skins
    if not skins or #skins < 2 then return {} end

    local size = math.Round(16 * st.scale)
    local list = {}
    for i, skin in ipairs(skins) do
        local swatch = vgui.Create("DButton", tile)
        swatch:SetText("")
        swatch:SetTooltip(skin.Name)
        swatch:SetSize(size, size)
        swatch.Paint = function(self, w, h)
            if st.wep:GetSlotAttachment(slotName) ~= id then return end

            surface.SetDrawColor(self:IsHovered() and COL_ROW_HI or COL_ROW)
            surface.DrawRect(0, 0, w, h)
            local inset = math.Round(w * 0.22)
            surface.SetDrawColor(skin.Color or color_white)
            surface.DrawRect(inset, inset, w - inset * 2, h - inset * 2)

            if SlotSkin(st.wep, slotName) == i - 1 then
                surface.SetDrawColor(COL_RED.r, COL_RED.g, COL_RED.b, COL_RED.a)
                surface.DrawOutlinedRect(0, 0, w, h, math.max(1, math.Round(2 * st.scale)))
            end
        end
        swatch.DoClick = function()
            if st.wep:GetSlotAttachment(slotName) ~= id then return end
            RunConsoleCommand("sandswep_attachskin", slotName, tostring(i - 1))
            SandSwep.UISound("ui_select")
        end
        list[i] = swatch
    end

    return list
end

local function AddOptionTile(st, slotName, id)
    local wep, frame = st.wep, st.frame
    local def = SandSwep.Attachments[id]

    local tile = vgui.Create("DButton")
    tile:SetText("")
    tile:SetWide(st.tileW)

    local function Blocked()
        if not wep.GetAttachBlock or wep:GetSlotAttachment(slotName) == id then return nil end
        return wep:GetAttachBlock(slotName, id)
    end

    tile.Think = function(self)
        if self.tick == frame.tick then return end
        self.tick = frame.tick

        local reason = Blocked()
        if reason ~= self.blockReason then
            self.blockReason = reason
            self:SetTooltip(reason or def.Name or false)
        end
    end
    tile.Paint = function(self, w, h)
        local on = wep:GetSlotAttachment(slotName) == id
        local state = on and "on" or (self.blockReason and "blocked")
        TilePaint(st, self, w, h, slotName, id, on and SlotSkin(wep, slotName) or 0, string.upper(def.Name or id), state, false)
    end
    tile.DoClick = function()
        if Blocked() then
            SandSwep.UISound("ui_remove")
            return
        end

        local fitted = wep:GetSlotAttachment(slotName) == id
        RunConsoleCommand("sandswep_attach", slotName, fitted and "none" or id)
        SandSwep.UISound(fitted and "ui_remove" or "ui_attach")
    end

    local size = math.Round(22 * st.scale)
    local remove = vgui.Create("DButton", tile)
    remove:SetText("")
    remove:SetSize(size, size)
    remove.Paint = function(self, w, h)
        if wep:GetSlotAttachment(slotName) ~= id then return end

        surface.SetDrawColor(self:IsHovered() and Color(225, 70, 52) or COL_RED)
        surface.DrawRect(0, 0, w, h)
        Internal.CrossIcon(w, h, COL_TEXT)
    end
    remove.DoClick = function()
        if wep:GetSlotAttachment(slotName) ~= id then return end
        RunConsoleCommand("sandswep_attach", slotName, "none")
        SandSwep.UISound("ui_remove")
    end

    local swatches = AddSkinSwatches(st, tile, slotName, id, def)
    tile.PerformLayout = function(self, w)
        local gap = math.Round(4 * st.scale)
        remove:SetPos(gap, gap)
        for i, swatch in ipairs(swatches) do
            swatch:SetPos(w - (swatch:GetWide() + gap) * (#swatches - i + 1), gap)
        end
    end

    st.strip:AddItem(tile)
end

local function AddHotspot(st, slotName)
    local wep, slot = st.wep, st.slots[slotName]
    local spot = vgui.Create("DButton", st.frame)
    spot:SetText("")
    spot:SetSize(st.spotSize, st.spotSize)
    spot:SetVisible(false)
    spot.Paint = function(self, w, h)
        local id, def = Fitted(wep, slotName)
        local hovered, on = self:IsHovered(), st.selected == slotName
        if hovered then st.hoverSlot = slotName end

        surface.SetDrawColor(on and COL_ROW_HI or COL_ROW)
        surface.DrawRect(0, 0, w, h)
        if hovered then
            surface.SetDrawColor(COL_HOVER)
            surface.DrawRect(0, 0, w, h)
        end

        local inset = math.Round(2 * st.scale)
        if not DrawThumb(st, self, slotName, id, SlotSkin(wep, slotName), inset, inset, w - inset * 2, h - inset * 2) then
            DrawPlus(w * 0.5, h * 0.5, w * 0.45, id and COL_TEXT or COL_DIM)
        end

        if on then
            surface.SetDrawColor(COL_RED.r, COL_RED.g, COL_RED.b, COL_RED.a)
            surface.DrawOutlinedRect(0, 0, w, h, math.max(1, math.Round(2 * st.scale)))
        end
    end
    spot.DoClick = function() SelectSlot(st, slotName) end
    spot.DoRightClick = function() ClearSlot(st, slotName) end
    st.spots[slotName] = spot
end

local function PlaceHotspots(st)
    local anchors, size = st.frame.anchors, st.spotSize
    local placed = {}
    for _, slotName in ipairs(st.slotList) do
        local spot, anchor = st.spots[slotName], anchors[slotName]
        if IsValid(spot) then
            if anchor then
                local x, y = anchor.x - size * 0.5, anchor.y - size * 0.5
                local moved = true
                while moved do
                    moved = false
                    for _, p in ipairs(placed) do
                        if math.abs(p.x - x) < size + 2 and math.abs(p.y - y) < size + 2 then
                            x = p.x + size + 2
                            moved = true
                        end
                    end
                end
                placed[#placed + 1] = { x = x, y = y }
                spot:SetPos(math.Round(x), math.Round(y))
                spot:SetVisible(true)
            else
                spot:SetVisible(false)
            end
        end
    end
end

local function SolveBarLayout(st)
    local frame, scale, rects = st.frame, st.scale, st.rects
    local w, h = frame:GetSize()
    local padX, padY = math.Round(w * 0.03), math.Round(h * 0.03)
    local gap = math.Round(10 * scale)

    L.Begin(w, h)
    L.Open({ w = w, h = h, direction = "column", padding = { padX, padY, padX, padY }, gap = gap })
        L.Open({ id = "top", w = L.Grow(), h = st.btnH, alignX = "right", gap = st.btnGap })
            for _, id in ipairs(BUTTON_ORDER) do Leaf({ id = id, w = math.Round(120 * scale), h = st.btnH }) end
        L.Close()
        Leaf({ id = "gun", w = L.Grow(), h = L.Grow() })
        if st.selected then Leaf({ id = "opthead", w = L.Grow(), h = math.Round(30 * scale) }) end
        Leaf({ id = "slots", w = L.Grow(), h = st.tileH })
    L.Close()
    L.End()

    StoreRect(rects, "top")
    StoreRect(rects, "gun")
    StoreRect(rects, "slots")
    for id, btn in pairs(st.buttons) do Place(btn, id) end
    Place(st.strip, "slots")
    if st.selected then StoreRect(rects, "opthead") end

    local side = rects.side or {}
    side.x, side.y = math.Round(w * 0.635), rects.top.y + rects.top.h + gap
    side.w, side.h = math.Round(w * 0.335), rects.slots.y - gap - side.y
    rects.side = side
end

local function DrawBarOverlay(st)
    local wep, scale, rects = st.wep, st.scale, st.rects
    local top = rects.top
    if not top then return end

    local name = string.upper(wep:GetPrintName() or "")
    local w = st.frame:GetWide()
    DrawSpaced(name, "SandAtt_Slot", (w - SpacedWidth(name, "SandAtt_Slot", 1)) * 0.5,
        top.y + (top.h - draw.GetFontHeight("SandAtt_Slot")) * 0.5, COL_TEXT, 1)

    local head = st.selected and rects.opthead
    if head then
        local slot = st.slots[st.selected]
        local title = string.upper(slot.Name or st.selected)
        DrawSpaced(title, "SandAtt_Slot", head.x, head.y, COL_TEXT, 1)

        local _, def = Fitted(wep, st.selected)
        local value = def and string.upper(def.Name or "") or NoneName(slot)
        DrawSpaced(value, "SandAtt_Small", head.x + SpacedWidth(title, "SandAtt_Slot", 1) + math.Round(14 * scale),
            head.y + math.Round(9 * scale), def and COL_TEXT or COL_DIM, 2)
    end

    local hover = st.hoverSlot and st.spots[st.hoverSlot]
    if IsValid(hover) and hover:IsVisible() and hover:IsHovered() then
        local x, y = hover:GetPos()
        local label = string.upper(st.slots[st.hoverSlot].Name or st.hoverSlot)
        local spacing = math.Round(2 * scale)
        local tw = SpacedWidth(label, "SandAtt_Small", spacing)
        local lx, ly = x + st.spotSize + math.Round(6 * scale), y + (st.spotSize - math.Round(20 * scale)) * 0.5
        surface.SetDrawColor(COL_ROW.r, COL_ROW.g, COL_ROW.b, 230)
        surface.DrawRect(lx, ly, tw + math.Round(12 * scale), math.Round(20 * scale))
        DrawSpaced(label, "SandAtt_Small", lx + math.Round(6 * scale), ly + (math.Round(20 * scale) - draw.GetFontHeight("SandAtt_Small")) * 0.5, COL_TEXT, spacing)
    end
end

function Internal.BuildBarMenu(st)
    local frame, wep, scale, preview = st.frame, st.wep, st.scale, st.preview

    st.tileW, st.tileH = math.Round(124 * scale), math.Round(96 * scale)
    st.spotSize = math.Round(26 * scale)
    st.spots = {}

    st.strip = Strip(frame, math.Round(4 * scale), st.tileW)
    st.slotOffset = 0

    st.buttons = {
        presets = MenuButton(scale, frame, "PRESETS", function() Internal.OpenPresets(st) end, function() return IsValid(st.presetPanel) end),
        shuffle = MenuButton(scale, frame, "SHUFFLE", function()
            RunConsoleCommand("sandswep_shuffle")
            SandSwep.UISound("ui_attach")
        end),
        reset = MenuButton(scale, frame, "RESET", function()
            RunConsoleCommand("sandswep_resetatts")
            SandSwep.UISound("ui_remove")
        end),
    }

    st.RebuildStrip = function(keepOffset)
        local strip = st.strip
        local offset = strip.offset
        strip:ClearItems()

        local slot = st.selected and st.slots[st.selected]
        if slot then
            AddBackTile(st)
            for _, id in ipairs(slot.Attachments or {}) do
                if SandSwep.Attachments[id] then AddOptionTile(st, st.selected, id) end
            end
            strip.offset = keepOffset and offset or 0
        else
            for _, slotName in ipairs(st.slotList) do AddSlotTile(st, slotName) end
            strip.offset = keepOffset and offset or st.slotOffset
        end
        strip:InvalidateLayout(true)
    end

    local function Rebuild()
        ClearThumbs()
        Internal.BuildPreview(preview, wep)
        st.slots = wep:GetAttachmentSlots()
        st.slotList = SlotList(wep)

        local keep = {}
        for _, slotName in ipairs(st.slotList) do keep[slotName] = true end
        if st.selected and not keep[st.selected] then st.selected = nil end

        st.RebuildStrip(true)

        for _, spot in pairs(st.spots) do
            if IsValid(spot) then spot:Remove() end
        end
        st.spots = {}
        frame.anchorSlots = {}
        for _, slotName in ipairs(st.slotList) do
            AddHotspot(st, slotName)
            frame.anchorSlots[slotName] = st.slots[slotName]
        end

        frame.lastKey = wep:GetAttData() .. "|" .. (wep.GetAttSkins and wep:GetAttSkins() or "")
    end
    frame.Rebuild = Rebuild
    Rebuild()

    local barRemove = frame.OnRemove
    frame.OnRemove = function(self)
        ClearThumbs()
        if barRemove then barRemove(self) end
    end

    frame.Think = function(self)
        local now = SysTime()
        if now - self.lastUpdate < UPDATE_INTERVAL then return end
        self.lastUpdate, self.tick = now, self.tick + 1

        if st.ShouldClose() then
            SandSwep.CloseAttachMenu()
            return
        end

        local attKey = wep:GetAttData() .. "|" .. (wep.GetAttSkins and wep:GetAttSkins() or "")
        if attKey ~= self.lastKey then Rebuild() end

        SolveBarLayout(st)
        PlaceHotspots(st)
    end

    frame.Paint = function(self, w, h)
        Internal.DrawMenuBackground(self, w, h)
        Internal.DrawPreviewGun(self, preview, wep, st.rects.gun, w, h)
        DrawBarOverlay(st)
    end

    SolveBarLayout(st)
end
