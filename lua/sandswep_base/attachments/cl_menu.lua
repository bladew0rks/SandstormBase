local Internal = SandSwep.AttInternal
local COL_TEXT, COL_DIM, COL_RED, COL_LINE = Internal.COL_TEXT, Internal.COL_DIM, Internal.COL_RED, Internal.COL_LINE
local Fonts, DrawSpaced, Ring, Line, MenuButton = Internal.Fonts, Internal.DrawSpaced, Internal.Ring, Internal.Line, Internal.MenuButton
local RemovePreview, AnchorPos = Internal.RemovePreview, Internal.AnchorPos
local RebuildSlots, OpenPresets = Internal.RebuildSlots, Internal.OpenPresets
local Leaf, StoreRect, Place = Internal.Leaf, Internal.StoreRect, Internal.Place
local L = rtxlib.layout

local UPDATE_INTERVAL = 1 / 60
local MENU_LAYOUTS = { [1] = "classic", [2] = "bar" }
local cvMenuToggle = CreateClientConVar("cl_sandswep_customize_toggle", "0", true, false, "Press the context menu key to open and close the customization menu", 0, 1)
local cvMenuLayout = CreateClientConVar("cl_sandswep_customize_menu", "0", true, false, "Customization menu: 0 automatic, 1 classic, 2 strip", 0, 2)
local GUN_SPAN, GUN_ALIGN = 0.64, 0.56
local MENU_GUN_LENGTH = 34

local menu
local MAT_GRADIENT = Material("gui/center_gradient")

local function ActiveSandSwep()
    local ply = LocalPlayer()
    if not IsValid(ply) or ply:InVehicle() then return end

    local wep = ply:GetActiveWeapon()
    if IsValid(wep) and wep.IsSandSwep and wep.GetAttachmentSlots then
        for _, slot in pairs(wep:GetAttachmentSlots()) do
            if not slot.Hidden then return wep end
        end
    end
end

local function CustomizeBlocked(wep)
    if wep:ActionBlocks("customize") then return true end

    local vm = IsValid(LocalPlayer()) and LocalPlayer():GetViewModel()
    local entry = wep.GetAnimEntry and wep:GetAnimEntry("ready")
    if not IsValid(vm) or not entry then return false end
    if vm:GetCycle() >= 0.98 then return false end

    local cur = vm:GetSequenceName(vm:GetSequence())
    local seqs = istable(entry.Seq) and entry.Seq or { entry.Seq }
    for _, name in ipairs(seqs) do
        if name == cur then return true end
    end

    return false
end

function SandSwep.CloseAttachMenu()
    if IsValid(menu) then menu:Remove() end
    menu = nil
end

local BAND_SIDES = { "top", "bottom" }
local STACK_UNDER = { ammo = "magazine" }
local GUN_BAND = 0.38

local function ByOrder(a, b)
    if a.order ~= b.order then return a.order < b.order end
    return a.key < b.key
end

local function GroupItems(frame)
    local items, byKey = {}, {}
    for key, group in pairs(frame.groups) do
        local item = { key = key, id = "group:" .. key, group = group, side = group.side, order = group.order, keep = group.keep, far = group.far }
        byKey[key] = item
        items[#items + 1] = item
    end
    table.sort(items, ByOrder)

    for key, under in pairs(STACK_UNDER) do
        local item, parent = byKey[key], byKey[under]
        if item and parent and item.side ~= "fixed" and parent.side ~= "fixed" then
            parent.stack = item
            item.side = "stacked"
        end
    end

    return items
end

local function ItemWidth(item)
    local w = item.group:GetWide()
    return item.stack and math.max(w, item.stack.group:GetWide()) or w
end

local function ArrangeGroups(st, availW, gap)
    local rows = st.rows
    for _, list in pairs(rows) do
        for i = #list, 1, -1 do list[i] = nil end
    end

    for _, item in ipairs(st.items) do
        local list = rows[item.side]
        if list then list[#list + 1] = item end
    end

    local right = rows.right
    for _, side in ipairs(BAND_SIDES) do
        local list = rows[side]

        local used = -gap
        for _, item in ipairs(list) do used = used + ItemWidth(item) + gap end

        local at = #right + 1
        for i = #list, 2, -1 do
            if used <= availW then break end

            local item = list[i]
            if not item.keep then
                used = used - ItemWidth(item) - gap
                table.remove(list, i)
                table.insert(right, at, item)
            end
        end
    end
end

local function LayoutItem(item, gap)
    local group, stack = item.group, item.stack
    if not stack then
        Leaf({ id = item.id, w = group:GetWide(), h = group:GetTall() })
        return
    end

    L.Open({ direction = "column", gap = gap })
        Leaf({ id = item.id, w = group:GetWide(), h = group:GetTall() })
        Leaf({ id = stack.id, w = stack.group:GetWide(), h = stack.group:GetTall() })
    L.Close()
end

local function LayoutBand(list, alignY, gap)
    L.Open({ w = L.Grow(), h = L.Percent((1 - GUN_BAND) * 0.5), alignY = alignY, clip = true, gap = gap })
        for _, item in ipairs(list) do
            if not item.far then LayoutItem(item, gap) end
        end

        Leaf({ w = L.Grow() })
        for i = #list, 1, -1 do
            if list[i].far then LayoutItem(list[i], gap) end
        end
    L.Close()
end

local function LayoutFixed(item, w, h)
    local group, pos = item.group, item.group.menuPos
    local gw, gt = group:GetWide(), group:GetTall()

    Leaf({ id = item.id, w = gw, h = gt, floating = {
        anchor = "root", x = math.Clamp(w * pos[1], 0, w - gw), y = math.Clamp(h * pos[2], 0, h - gt),
    } })
end

local SPIN_RATE, SPIN_PITCH, SPIN_SMOOTH, SPIN_TAP = 0.35, 65, 14, 4

local function SpinRelease(self)
    local spin = self.spin
    if not spin or not spin.drag then return end

    spin.drag = nil
    self:MouseCapture(false)
    self:SetCursor("arrow")
    if spin.moved < SPIN_TAP then spin.tyaw, spin.tpitch = 0, 0 end
end

local function SpinUpdate(self)
    local spin = self.spin
    if not spin then return 0, 0 end

    if spin.drag then
        if not input.IsMouseDown(MOUSE_RIGHT) then
            SpinRelease(self)
        else
            local mx, my = gui.MousePos()
            local dx, dy = mx - spin.mx, my - spin.my
            spin.mx, spin.my = mx, my
            spin.moved = spin.moved + math.abs(dx) + math.abs(dy)
            spin.tyaw = spin.tyaw - dx * SPIN_RATE
            spin.tpitch = math.Clamp(spin.tpitch + dy * SPIN_RATE, -SPIN_PITCH, SPIN_PITCH)
        end
    end

    local k = 1 - math.exp(-SPIN_SMOOTH * RealFrameTime())
    spin.yaw = spin.yaw + (spin.tyaw - spin.yaw) * k
    spin.pitch = spin.pitch + (spin.tpitch - spin.pitch) * k
    if math.abs(spin.tyaw - spin.yaw) < 0.01 then spin.yaw = spin.tyaw end
    if math.abs(spin.tpitch - spin.pitch) < 0.01 then spin.pitch = spin.tpitch end

    return spin.yaw, spin.pitch
end

local function InstallGunSpin(frame)
    frame.spin = { yaw = 0, pitch = 0, tyaw = 0, tpitch = 0, moved = 0 }

    frame.OnMousePressed = function(self, code)
        if code ~= MOUSE_RIGHT then return end

        local hit = self.gunHit
        local mx, my = self:CursorPos()
        if not hit or math.abs(mx - hit.x) > hit.rx or my < hit.y0 or my > hit.y1 then return end

        local spin = self.spin
        spin.drag, spin.moved = true, 0
        spin.mx, spin.my = gui.MousePos()
        spin.tyaw, spin.tpitch = spin.yaw, spin.pitch
        self:MouseCapture(true)
        self:SetCursor("sizeall")
    end

    frame.OnMouseReleased = function(self, code)
        if code == MOUSE_RIGHT then SpinRelease(self) end
    end

    local spinRemove = frame.OnRemove
    frame.OnRemove = function(self)
        if self.spin and self.spin.drag then self:MouseCapture(false) end
        if spinRemove then spinRemove(self) end
    end
end

local function DrawPreviewParts(preview, gun)
    gun:SetupBones()
    gun:DrawModel()
    for _, ent in pairs(preview.atts) do
        if not IsValid(ent) then continue end

        if ent.SandSwepDynParent then
            if SandSwep.PlaceDynamic(ent) then ent:DrawModel() end
            continue
        end

        if not ent.SandSwepOffset then
            local parent = ent:GetParent()
            if IsValid(parent) and parent ~= gun then parent:SetupBones() end
            ent:SetupBones()
            ent:DrawModel()
            continue
        end

        local attOffset = ent.SandSwepOffset
        local framePos, frameAng = SandSwep.OffsetFrame(gun, attOffset)
        if not framePos then continue end

        local attPos, attAng = LocalToWorld(attOffset.Pos or vector_origin, attOffset.Ang or angle_zero, framePos, frameAng)
        ent:SetPos(attPos)
        ent:SetAngles(attAng)
        ent:SetupBones()
        ent:DrawModel()
    end
end
Internal.DrawPreviewParts = DrawPreviewParts

local function DrawPreviewGun(self, preview, wep, rect, w, h, fit)
    local gun = preview.gun
    if not IsValid(gun) or not rect then return end

    local spinYaw, spinPitch = SpinUpdate(self)

    local cfg = IsValid(wep) and wep.MenuCamera or {}
    local fov = cfg.FOV or 30
    local up = Vector(0, 0, 1)
    local fwd = preview.fwd
    if cfg.Yaw then
        fwd = Vector(fwd.x, fwd.y, 0)
        fwd:Rotate(Angle(0, cfg.Yaw, 0))
    end

    local camFwd = fwd:Cross(up)
    local aspectMul = (w / h) / (4 / 3)
    local halfTan = math.tan(math.rad(fov * 0.5)) * aspectMul
    local gunLen = cfg.Length or math.max(MENU_GUN_LENGTH, (fit and fit.len or preview.length or MENU_GUN_LENGTH) * 0.8)
    local dist = gunLen / (2 * halfTan * GUN_SPAN * rect.w / w) * (cfg.Dist or 1)
    local visW = 2 * dist * halfTan
    local camRight = camFwd:Cross(up)
    local gunX, gunY = (rect.x + rect.w * (fit and 0.5 or GUN_ALIGN)) / w, (rect.y + rect.h * 0.5) / h

    local offset = not fit and cfg.Offset or vector_origin
    local focus = preview.center + fwd * offset.x + camRight * offset.y + up * offset.z
    if fit then focus = focus + preview.fwd * fit.along + up * fit.up end
    local target = focus - camRight * (visW * (gunX - 0.5)) - up * (visW * (h / w) * (0.5 - gunY))
    local camPos = target - camFwd * dist
    local ang = camFwd:Angle()

    local pivot = preview.center
    if fit then pivot = pivot + preview.fwd * fit.along + up * fit.up end
    if spinYaw ~= 0 or spinPitch ~= 0 then
        local spunAng = Angle(math.Clamp(ang.p + spinPitch, -89, 89), ang.y + spinYaw, ang.r)
        local rel = WorldToLocal(camPos, angle_zero, pivot, ang)
        camPos = LocalToWorld(rel, angle_zero, pivot, spunAng)
        ang = spunAng
        camFwd, camRight, up = ang:Forward(), ang:Right(), ang:Up()
    end

    cam.Start3D(camPos, ang, fov, 0, 0, w, h, 4, 4096)
        render.SuppressEngineLighting(true)
        render.ResetModelLighting(0.32, 0.32, 0.34)
        render.SetModelLighting(BOX_TOP, 0.6, 0.6, 0.58)

        local keyDir = (camFwd - up * 0.8 + camRight * 0.6):GetNormalized()
        local fillDir = (camFwd - up * 0.2 - camRight * 0.9):GetNormalized()
        local rimDir = (-camFwd - up * 0.4 - camRight * 0.5):GetNormalized()
        render.SetLocalModelLights({
            { type = MATERIAL_LIGHT_DIRECTIONAL, color = Vector(2.6, 2.45, 2.25), dir = keyDir },
            { type = MATERIAL_LIGHT_DIRECTIONAL, color = Vector(0.55, 0.6, 0.7), dir = fillDir },
            { type = MATERIAL_LIGHT_DIRECTIONAL, color = Vector(1.2, 1.25, 1.4), dir = rimDir },
        })
        render.SetColorModulation(1, 1, 1)
        render.SetBlend(1)

        DrawPreviewParts(preview, gun)

        render.SetLocalModelLights({})
        render.SuppressEngineLighting(false)

        local pivotScreen = pivot:ToScreen()
        local padY = rect.h * 0.1
        self.gunHit = { x = self:ScreenToLocal(pivotScreen.x, pivotScreen.y), rx = GUN_SPAN * rect.w * 0.6,
            y0 = rect.y - padY, y1 = rect.y + rect.h + padY }

        for name, group in pairs(self.groups) do
            local anchorPos = AnchorPos(preview, group.anchorSlot or name, group.slot)
            if anchorPos then
                local screen = anchorPos:ToScreen()
                local lx, ly = self:ScreenToLocal(screen.x, screen.y)
                self.anchors[name] = { x = lx, y = ly }
            end
        end

        for name, slot in pairs(self.anchorSlots or {}) do
            local anchorPos = AnchorPos(preview, name, slot)
            if anchorPos then
                local screen = anchorPos:ToScreen()
                local lx, ly = self:ScreenToLocal(screen.x, screen.y)
                self.anchors[name] = { x = lx, y = ly }
            else
                self.anchors[name] = nil
            end
        end
    cam.End3D()
end
Internal.DrawPreviewGun = DrawPreviewGun

local function DrawMenuBackground(self, w, h)
    Derma_DrawBackgroundBlur(self, self.startTime)
    surface.SetDrawColor(10, 10, 10, 170)
    surface.DrawRect(0, 0, w, h)
    surface.SetMaterial(MAT_GRADIENT)
    surface.SetDrawColor(120, 110, 90, 40)
    surface.DrawTexturedRect(0, 0, w, h)
end
Internal.DrawMenuBackground = DrawMenuBackground

local function DrawAnchorLines(self, scale)
    for name, group in pairs(self.groups) do
        local anchor = self.anchors[name]
        if anchor and IsValid(group) then
            local gx, gy = group:GetPos()
            local radius, foot = 7 * scale, gy + group:GetTall() + 9 * scale
            local tx, ty = gx + 10 * scale, gy + 13 * scale

            if anchor.y > foot then
                tx, ty = gx + group.rowX + group.rowW * 0.5, foot
            end
            Line(anchor.x, anchor.y, tx, ty, 1, COL_LINE)
            Ring(anchor.x, anchor.y, radius, COL_LINE)
            Ring(tx, ty, radius, COL_LINE)
        end
    end
end

local BUTTON_ORDER = { "presets", "shuffle", "reset" }

local function SummaryRows(wep)
    local rows = {}
    for name, slot in pairs(wep:GetAttachmentSlots()) do
        if not slot.Hidden then rows[#rows + 1] = { name = name, id = "row:" .. name } end
    end
    table.sort(rows, function(a, b) return a.name < b.name end)

    return rows
end

local function LayoutSummary(st)
    local scale, rows = st.scale, st.summary
    local listPad = { math.Round(12 * scale), math.Round(10 * scale), math.Round(12 * scale), math.Round(6 * scale) }

    L.Open({ w = L.Grow(), direction = "column" })
        Leaf({ id = "title", w = L.Grow(), h = math.Round(62 * scale) })
        Leaf({ id = "bar", w = L.Grow(), h = math.Round(36 * scale) })

        L.Open({ id = "list", w = L.Grow(), direction = "column", padding = listPad })
            for _, row in ipairs(rows) do
                Leaf({ id = row.id, w = L.Grow(), h = math.Round(26 * scale) })
            end
        L.Close()

        L.Open({ w = L.Grow(), padding = { 0, math.Round(8 * scale), 0, 0 }, gap = st.btnGap })
            for _, id in ipairs(BUTTON_ORDER) do
                Leaf({ id = id, w = L.Grow(), h = st.btnH })
            end
        L.Close()
    L.Close()
end

local function StoreSummary(st)
    local rects = st.rects
    StoreRect(rects, "title")
    StoreRect(rects, "bar")
    StoreRect(rects, "list")
    for _, row in ipairs(st.summary) do StoreRect(rects, row.id) end

    for id, btn in pairs(st.buttons) do Place(btn, id) end
end

local function SolveLayout(st)
    local frame, scale, rows = st.frame, st.scale, st.rows
    local w, h = frame:GetSize()
    local gap = math.Round(24 * scale)
    local padL, padR, padY = math.Round(w * 0.03), math.Round(w * 0.035), math.Round(h * 0.03)
    local rightW = math.Round(w * 0.33)

    ArrangeGroups(st, w - padL - padR - rightW - gap, gap)

    L.Begin(w, h)
    L.Open({ w = w, h = h, padding = { padL, padY, padR, padY }, gap = gap })
        L.Open({ w = L.Grow(), h = L.Grow(), direction = "column" })
            LayoutBand(rows.top, "bottom", gap)
            Leaf({ id = "gun", w = L.Grow(), h = L.Percent(GUN_BAND) })
            LayoutBand(rows.bottom, "top", gap)
        L.Close()

        L.Open({ id = "side", w = rightW, h = L.Grow(), direction = "column", gap = gap })
            L.Open({ w = L.Grow(), h = L.Grow(), wrap = true, clip = true, alignY = "bottom", gap = gap })
                for _, item in ipairs(rows.right) do LayoutItem(item, gap) end
            L.Close()
            LayoutSummary(st)
        L.Close()

        for _, item in ipairs(rows.fixed) do LayoutFixed(item, w, h) end
    L.Close()
    L.End()

    StoreSummary(st)
    StoreRect(st.rects, "gun")
    StoreRect(st.rects, "side")
    for _, item in ipairs(st.items) do
        local x, y = L.Get(item.id)
        item.group:SetPos(math.Round(x), math.Round(y))
    end
end

local function DrawSummary(st)
    local wep, scale, rects = st.wep, st.scale, st.rects
    local title, bar, list = rects.title, rects.bar, rects.list
    if not IsValid(wep) or not title then return end

    DrawSpaced("ATTACHMENTS", "SandAtt_Big", title.x, title.y, COL_TEXT, 1)

    surface.SetDrawColor(COL_RED.r, COL_RED.g, COL_RED.b, COL_RED.a)
    surface.DrawRect(bar.x, bar.y, bar.w, bar.h)
    DrawSpaced(string.upper(wep:GetPrintName() or ""), "SandAtt_Bar", bar.x + 10 * scale, bar.y + 4 * scale, COL_TEXT, 1)

    surface.SetDrawColor(20, 20, 20, 200)
    surface.DrawRect(list.x, list.y, list.w, list.h)

    local slots = wep:GetAttachmentSlots()
    for _, row in ipairs(st.summary) do
        local slot, rect = slots[row.name], rects[row.id]
        if not (slot and rect) then continue end
        local id = wep:GetSlotAttachment(row.name)
        local def = id and SandSwep.Attachments[id]
        local fallback = slot.Fallback and SandSwep.Attachments[slot.Fallback]
        local value = def and def.Name or slot.NoneName or (fallback and fallback.Name) or "None"
        DrawSpaced(string.upper(slot.Name or row.name), "SandAtt_Small", rect.x, rect.y, COL_DIM, 2)
        DrawSpaced(string.upper(value), "SandAtt_Small", rect.x + rect.w, rect.y, def and COL_TEXT or COL_DIM, 2, true)
    end
end

local function AddMenuButtons(st)
    local frame, scale = st.frame, st.scale

    st.buttons = {
        presets = MenuButton(scale, frame, "PRESETS", function() OpenPresets(st) end, function() return IsValid(st.presetPanel) end),
        shuffle = MenuButton(scale, frame, "SHUFFLE", function()
            RunConsoleCommand("sandswep_shuffle")
            SandSwep.UISound("ui_attach")
        end),
        reset = MenuButton(scale, frame, "RESET", function()
            RunConsoleCommand("sandswep_resetatts")
            SandSwep.UISound("ui_remove")
        end),
    }
end

function SandSwep.OpenAttachMenu(wep)
    SandSwep.CloseAttachMenu()
    if CustomizeBlocked(wep) then return end

    LocalPlayer().SandSwepMenuOpen = true
    RunConsoleCommand("sandswep_menu", "1")
    local scale = Fonts()

    local frame = vgui.Create("DPanel")
    menu = frame
    frame:SetPos(0, 0)
    frame:SetSize(ScrW(), ScrH())
    frame:MakePopup()
    frame:SetKeyboardInputEnabled(false)   -- so releasing C still closes it
    frame.startTime = SysTime()
    frame.lastUpdate, frame.tick = 0, 0
    frame.pv = { atts = {} }
    frame.groups = {}
    frame.anchors = {}

    local preview = frame.pv
    frame.OnRemove = function()
        RemovePreview(preview)
        LocalPlayer().SandSwepMenuOpen = nil
        RunConsoleCommand("sandswep_menu", "0")
    end

    local st = { frame = frame, wep = wep, preview = preview, scale = scale, rects = {} }
    st.btnH, st.btnGap = math.Round(30 * scale), math.Round(6 * scale)
    st.ShouldClose = function() return ActiveSandSwep() ~= wep or CustomizeBlocked(wep) end

    local menuRemove = frame.OnRemove
    frame.OnRemove = function(self)
        if IsValid(st.presetPanel) then st.presetPanel:Remove() end
        if menuRemove then menuRemove(self) end
    end
    InstallGunSpin(frame)

    local layout = MENU_LAYOUTS[cvMenuLayout:GetInt()] or wep.CustomizeMenu
    if layout == "bar" then
        Internal.BuildBarMenu(st)
        return
    end

    st.rows = { top = {}, bottom = {}, right = {}, fixed = {} }

    local function Rebuild()
        RebuildSlots(st)
        st.items = GroupItems(frame)
    end
    frame.Rebuild = Rebuild
    Rebuild()

    st.summary = SummaryRows(wep)

    AddMenuButtons(st)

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

        SolveLayout(st)
    end

    frame.Paint = function(self, w, h)
        DrawMenuBackground(self, w, h)
        DrawPreviewGun(self, preview, wep, st.rects.gun, w, h)
        DrawAnchorLines(self, scale)
        DrawSummary(st)
    end
end

hook.Add("ContextMenuOpen", "SandSwep_AttachMenu", function()
    local wep = ActiveSandSwep()
    if not wep then return end
    if cvMenuToggle:GetBool() and IsValid(menu) then
        SandSwep.CloseAttachMenu()
        return false
    end
    if CustomizeBlocked(wep) then return false end

    SandSwep.OpenAttachMenu(wep)
    return false
end)

hook.Add("OnContextMenuClose", "SandSwep_AttachMenu", function()
    if cvMenuToggle:GetBool() then return end
    if IsValid(menu) and menu.pinned then return end
    SandSwep.CloseAttachMenu()
end)

concommand.Add("sandswep_attachments", function()
    if IsValid(menu) then
        SandSwep.CloseAttachMenu()
        return
    end

    local wep = ActiveSandSwep()
    if wep then
        if not CustomizeBlocked(wep) then SandSwep.OpenAttachMenu(wep) end
        return
    end

    local ply = LocalPlayer()
    if not IsValid(ply) or ply:InVehicle() then return end

    local held = ply:GetActiveWeapon()
    if IsValid(held) and held.IsSandSwep then
        print("[sandswep] " .. held:GetClass() .. " has no SWEP.AttachmentSlots, so there is nothing to attach."
            .. " If you have two files for this weapon, check which one is loading.")
    else
        print("[sandswep] Hold a sandswep weapon first.")
    end
end)
