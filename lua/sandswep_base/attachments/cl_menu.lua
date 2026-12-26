local Internal = SandSwep.AttInternal
local Fonts = Internal.Fonts
local RemovePreview = Internal.RemovePreview

local cvMenuToggle = GetConVar("cl_sandswep_customize_toggle")
local GUN_SPAN = 0.64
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
    if not wep:CanCustomize() then return true end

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
    Internal.HidePreviewBones(preview, gun)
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

local FRAME_FILL = 0.9
local FRAME_RT_WIDTH = 512
local FRAME_MEASURE_PASSES = 2
local FRAME_WARMUP = 2
local FRAME_PULL_TRIES = 4
local FRAME_GROW = 1.02
local FRAME_EASE = 10
local FRAME_BACKGROUND_TOLERANCE = 40
local frameTarget

local function FrameTarget()
    frameTarget = frameTarget or GetRenderTargetEx("sandswep_menu_framing", FRAME_RT_WIDTH, FRAME_RT_WIDTH, RT_SIZE_LITERAL,
        MATERIAL_RT_DEPTH_SEPARATE, 0, 0, IMAGE_FORMAT_RGBA8888)
    return frameTarget
end

local function ScanBounds(viewWidth, viewHeight)
    render.CapturePixels()

    local left, top, right, bottom = math.huge, math.huge, -1, -1
    for y = 0, viewHeight - 1, 2 do
        for x = 0, viewWidth - 1, 2 do
            local r, g, b = render.ReadPixel(x, y)
            if math.abs(r - 255) > FRAME_BACKGROUND_TOLERANCE or g > FRAME_BACKGROUND_TOLERANCE or math.abs(b - 255) > FRAME_BACKGROUND_TOLERANCE then
                left, right = math.min(left, x), math.max(right, x)
                top, bottom = math.min(top, y), math.max(bottom, y)
            end
        end
    end

    if right < 0 then return end
    return { left = left, top = top, right = right + 1, bottom = bottom + 1 }
end

local function PixelBounds(camPos, ang, fov, viewWidth, viewHeight, draw)
    render.PushRenderTarget(FrameTarget())
    render.Clear(255, 0, 255, 255, true, true)
    cam.Start3D(camPos, ang, fov, 0, 0, viewWidth, viewHeight, 4, 4096)
        render.SuppressEngineLighting(true)
        render.ResetModelLighting(1, 1, 1)
        render.SetColorModulation(1, 1, 1)
        render.SetBlend(1)
        draw()
        render.SuppressEngineLighting(false)
    cam.End3D()

    local ok, bounds = pcall(ScanBounds, viewWidth, viewHeight)
    render.PopRenderTarget()

    return ok and bounds or nil
end

local function FramingKey(wep)
    return wep:GetClass() .. "|" .. (wep.GetAttData and wep:GetAttData() or "")
end

local function TouchesEdge(bounds, viewWidth, viewHeight)
    return bounds.left <= 0 or bounds.top <= 0 or bounds.right >= viewWidth - 1 or bounds.bottom >= viewHeight - 1
end

local function BuildBounds(preview, gun, camera, viewWidth, viewHeight)
    for _ = 1, FRAME_PULL_TRIES do
        local build = PixelBounds(camera.pos, camera.ang, camera.fov, viewWidth, viewHeight, function() DrawPreviewParts(preview, gun) end)
        if not build or not TouchesEdge(build, viewWidth, viewHeight) then return build end

        camera.pos = camera.focus + (camera.pos - camera.focus) * 2
        camera.visibleWidth = camera.visibleWidth * 2
    end
end

local function MeasureFraming(framing, preview, gun, camera)
    local viewWidth = FRAME_RT_WIDTH
    local viewHeight = math.floor(FRAME_RT_WIDTH * camera.screenH / camera.screenW)

    local build = BuildBounds(preview, gun, camera, viewWidth, viewHeight)
    if not build then return end

    local unitsPerPixel = camera.visibleWidth / viewWidth
    local anchorX, anchorY = camera.anchorX * viewWidth, camera.anchorY * viewHeight

    if framing.anchored then
        local halfWidth = math.max(anchorX - build.left, build.right - anchorX) * unitsPerPixel
        local halfHeight = math.max(anchorY - build.top, build.bottom - anchorY) * unitsPerPixel
        if halfWidth > framing.halfWidth * FRAME_GROW then framing.halfWidth = halfWidth end
        if halfHeight > framing.halfHeight * FRAME_GROW then framing.halfHeight = halfHeight end
        return
    end

    local receiver = PixelBounds(camera.pos, camera.ang, camera.fov, viewWidth, viewHeight, function() gun:DrawModel() end)
    if not receiver then return end

    local receiverX, receiverY = (receiver.left + receiver.right) * 0.5, (receiver.top + receiver.bottom) * 0.5
    framing.shift = camera.shift + camera.right * ((receiverX - anchorX) * unitsPerPixel) - camera.up * ((receiverY - anchorY) * unitsPerPixel)
    framing.halfWidth = math.max(receiverX - build.left, build.right - receiverX) * unitsPerPixel
    framing.halfHeight = math.max(receiverY - build.top, build.bottom - receiverY) * unitsPerPixel
end

local function UpdateFraming(framing, preview, gun, camera)
    MeasureFraming(framing, preview, gun, camera)
    framing.passes = framing.passes + 1
    if framing.passes < FRAME_MEASURE_PASSES then return end

    framing.ready = true
    if not framing.anchored and framing.halfWidth then
        framing.anchored = true
        framing.focus = preview.center + framing.shift
        framing.fwd = Vector(preview.fwd)
    end
end

local function FramingFor(self, wep)
    local key = FramingKey(wep)
    local framing = self.framing
    if not framing then
        framing = { key = key, born = FrameNumber(), passes = 0, shift = Vector() }
        self.framing = framing
    elseif framing.key ~= key then
        framing.key, framing.born = key, FrameNumber()
        framing.passes = framing.anchored and FRAME_MEASURE_PASSES - 1 or 0
    end
    return framing
end

local function DrawPreviewGun(self, preview, wep, rect, w, h)
    local gun = preview.gun
    if not IsValid(gun) or not IsValid(wep) or not rect then return end

    local framing = FramingFor(self, wep)
    local spinYaw, spinPitch = SpinUpdate(self)

    local cfg = wep.MenuCamera or {}
    local fov = cfg.FOV or 30
    local up = Vector(0, 0, 1)
    local fwd = framing.fwd or preview.fwd
    if cfg.Yaw then
        fwd = Vector(fwd.x, fwd.y, 0)
        fwd:Rotate(Angle(0, cfg.Yaw, 0))
    end

    local camFwd = fwd:Cross(up)
    local aspectMul = (w / h) / (4 / 3)
    local halfTan = math.tan(math.rad(fov * 0.5))
    local lengthTan = halfTan * aspectMul
    local dist
    if framing.halfWidth and not cfg.Length then
        local distForWidth = framing.halfWidth * 2 / (2 * halfTan * FRAME_FILL * rect.w / w)
        local distForHeight = framing.halfHeight * 2 / (2 * halfTan * FRAME_FILL * rect.h / w)
        local minDist = MENU_GUN_LENGTH / (2 * lengthTan * rect.w / w)
        dist = math.max(distForWidth, distForHeight, minDist) * (cfg.Dist or 1)
        if framing.anchored and framing.dist and framing.rectW == rect.w and framing.rectH == rect.h then
            dist = framing.dist + (dist - framing.dist) * (1 - math.exp(-FRAME_EASE * RealFrameTime()))
        end
        framing.dist, framing.rectW, framing.rectH = dist, rect.w, rect.h
    else
        local gunLen = cfg.Length or math.max(MENU_GUN_LENGTH, (preview.length or MENU_GUN_LENGTH) * 0.8)
        dist = gunLen / (2 * lengthTan * GUN_SPAN * rect.w / w) * (cfg.Dist or 1)
    end
    local visW = 2 * dist * halfTan
    local camRight = camFwd:Cross(up)
    local gunX, gunY = (rect.x + rect.w * 0.5) / w, (rect.y + rect.h * 0.5) / h

    local focus = framing.focus or (preview.center + framing.shift)
    local target = focus - camRight * (visW * (gunX - 0.5)) - up * (visW * (h / w) * (0.5 - gunY))
    local camPos = target - camFwd * dist
    local ang = camFwd:Angle()

    local spinning = spinYaw ~= 0 or spinPitch ~= 0
    if not spinning and framing.passes < FRAME_MEASURE_PASSES and FrameNumber() - framing.born >= FRAME_WARMUP then
        UpdateFraming(framing, preview, gun, { pos = camPos, ang = ang, fov = fov, screenW = w, screenH = h, visibleWidth = visW,
            anchorX = gunX, anchorY = gunY, focus = focus, shift = framing.shift, right = camRight:GetNormalized(), up = up })
    end
    if not framing.ready then return end

    if spinning then
        local spunAng = Angle(math.Clamp(ang.p + spinPitch, -89, 89), ang.y + spinYaw, ang.r)
        local rel = WorldToLocal(camPos, angle_zero, focus, ang)
        camPos = LocalToWorld(rel, angle_zero, focus, spunAng)
        ang = spunAng
        camFwd, camRight, up = ang:Forward(), ang:Right(), ang:Up()
    end

    cam.Start3D(camPos, ang, fov, 0, 0, w, h, 4, 4096)
        render.SuppressEngineLighting(true)
        local light = preview.light or 1
        render.ResetModelLighting(0.32 * light, 0.32 * light, 0.34 * light)
        render.SetModelLighting(BOX_TOP, 0.6 * light, 0.6 * light, 0.58 * light)

        local keyDir = (camFwd - up * 0.8 + camRight * 0.6):GetNormalized()
        local fillDir = (camFwd - up * 0.2 - camRight * 0.9):GetNormalized()
        local rimDir = (-camFwd - up * 0.4 - camRight * 0.5):GetNormalized()
        render.SetLocalModelLights({
            { type = MATERIAL_LIGHT_DIRECTIONAL, color = Vector(2.6, 2.45, 2.25) * light, dir = keyDir },
            { type = MATERIAL_LIGHT_DIRECTIONAL, color = Vector(0.55, 0.6, 0.7) * light, dir = fillDir },
            { type = MATERIAL_LIGHT_DIRECTIONAL, color = Vector(1.2, 1.25, 1.4) * light, dir = rimDir },
        })
        render.SetColorModulation(1, 1, 1)
        render.SetBlend(1)

        DrawPreviewParts(preview, gun)

        render.SetLocalModelLights({})
        render.SuppressEngineLighting(false)

        local pivotScreen = focus:ToScreen()
        local padY = rect.h * 0.1
        self.gunHit = { x = self:ScreenToLocal(pivotScreen.x, pivotScreen.y), rx = GUN_SPAN * rect.w * 0.6,
            y0 = rect.y - padY, y1 = rect.y + rect.h + padY }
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

    local style = SandSwep.GetUIStyle(wep)
    local build = style and style.BuildMenu or Internal.BuildBarMenu
    build(st, Internal)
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
