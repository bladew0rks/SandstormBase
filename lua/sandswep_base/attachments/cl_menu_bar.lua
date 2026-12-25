local Internal = SandSwep.AttInternal
local COL_TEXT, COL_DIM, COL_ROW, COL_ROW_HI = Internal.COL_TEXT, Internal.COL_DIM, Internal.COL_ROW, Internal.COL_ROW_HI
local COL_ROW_OFF, COL_OFF, COL_RED = Internal.COL_ROW_OFF, Internal.COL_OFF, Internal.COL_RED
local SpacedWidth, DrawSpaced, Truncate = Internal.SpacedWidth, Internal.DrawSpaced, Internal.Truncate
local MenuButton = Internal.MenuButton
local Leaf, StoreRect, Place = Internal.Leaf, Internal.StoreRect, Internal.Place
local L = rtxlib.layout

local UPDATE_INTERVAL = 1 / 60
local COL_HOVER = Color(COL_RED.r, COL_RED.g, COL_RED.b, 80)
local COL_BADGE = Color(230, 228, 220, 42)
local THUMB_FOV = 28
local THUMB_FILL = 0.85
local BUTTON_ORDER = { "presets", "shuffle", "reset" }

local thumbs = {}

local MEASURE_W, MEASURE_H = 128, 64
local MEASURE_FILL = 0.8
local MEASURE_LOOSE = 0.45
local THUMB_MARGIN = 1.08
local GEO_FILE, GEO_VERSION = "sandswep_icon_geometry.json", 3
local MEASURE_GAP = 0.05
local VIEW_STEPS, VIEW_SNAP = 8, 4
local geometry, views = {}, {}
local geometryDirty, lastMeasure = false, 0

do
    local stored = util.JSONToTable(file.Read(GEO_FILE, "DATA") or "")
    if stored and stored.version == GEO_VERSION and istable(stored.items) then
        geometry = stored.items
        views = istable(stored.views) and stored.views or views
    end
end

local function SaveGeometry()
    if not geometryDirty then return end
    geometryDirty = false

    local items = {}
    for key, geo in pairs(geometry) do
        if not geo.fallback then items[key] = geo end
    end
    file.Write(GEO_FILE, util.TableToJSON({ version = GEO_VERSION, items = items, views = views }))
end

local function ViewKey(st, ent)
    local ang = (st.preview.fwd or Vector(1, 0, 0)):Cross(Vector(0, 0, 1)):Angle()
    local fwd, up = ent:GetForward(), ent:GetUp()
    local parts = {}
    for i, axis in ipairs({ ang:Forward(), ang:Right(), ang:Up() }) do
        parts[i] = math.Round(fwd:Dot(axis) * VIEW_STEPS / VIEW_SNAP) * VIEW_SNAP + 0
        parts[i + 3] = math.Round(up:Dot(axis) * VIEW_STEPS / VIEW_SNAP) * VIEW_SNAP + 0
    end
    return table.concat(parts, ",")
end
local measureRT

local function ViewTans(w, h)
    local tanV = math.tan(math.rad(THUMB_FOV * 0.5)) * 0.75
    return tanV * w / h, tanV
end

local MASK_TOLERANCE = 24
local measureLog = {}

local function MeasureTarget()
    measureRT = measureRT or GetRenderTargetEx("sandswep_thumb_measure", MEASURE_W, MEASURE_H, RT_SIZE_LITERAL,
        MATERIAL_RT_DEPTH_SEPARATE, 0, 0, IMAGE_FORMAT_RGBA8888)
    return measureRT
end

local readback

local function ReadClear(r, g, b)
    render.Clear(r, g, b, 255, true, true)
    render.CapturePixels()
    return render.ReadPixel(5, 5)
end

local function ReadbackWorks()
    if readback ~= nil then return readback end

    render.PushRenderTarget(MeasureTarget())
    local greenOk, r1, g1 = pcall(ReadClear, 0, 255, 0)
    local magentaOk, r2, g2 = pcall(ReadClear, 255, 0, 255)
    render.PopRenderTarget()

    readback = greenOk and magentaOk and r1 ~= nil and r2 ~= nil and g1 > 200 and r1 < 60 and r2 > 200 and g2 < 60
    measureLog["(readback)"] = string.format("%s, green read %s,%s, magenta read %s,%s", readback and "ok" or "broken",
        tostring(r1), tostring(g1), tostring(r2), tostring(g2))

    return readback
end

local function MaskBounds(ent, center, ang, dist, step)
    render.PushRenderTarget(MeasureTarget())
    render.Clear(255, 0, 255, 255, true, true)
    render.CapturePixels()
    local br, bg, bb = render.ReadPixel(0, 0)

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
    for y = 0, MEASURE_H - 1, step do
        for x = 0, MEASURE_W - 1, step do
            local r, g, bl = render.ReadPixel(x, y)
            if math.abs(r - br) > MASK_TOLERANCE or math.abs(g - bg) > MASK_TOLERANCE or math.abs(bl - bb) > MASK_TOLERANCE then
                x0, x1 = math.min(x0, x), math.max(x1, x)
                y0, y1 = math.min(y0, y), math.max(y1, y)
            end
        end
    end
    render.PopRenderTarget()

    if x1 < 0 then return nil, "empty" end

    local touch = x0 <= step or y0 <= step or x1 >= MEASURE_W - 1 - step or y1 >= MEASURE_H - 1 - step
    return x0 - step * 0.5, y0 - step * 0.5, x1 + step * 0.5 + 1, y1 + step * 0.5 + 1, touch
end

local function FitMask(ent, center, ang, dist, step)
    local x0, y0, x1, y1, touch = MaskBounds(ent, center, ang, dist, step)
    if not x0 then return nil, y0 end

    local tanH, tanV = ViewTans(MEASURE_W, MEASURE_H)
    local r0, r1 = (x0 / MEASURE_W * 2 - 1) * dist * tanH, (x1 / MEASURE_W * 2 - 1) * dist * tanH
    local u0, u1 = (1 - y1 / MEASURE_H * 2) * dist * tanV, (1 - y0 / MEASURE_H * 2) * dist * tanV
    local fit = center + ang:Right() * ((r0 + r1) * 0.5) + ang:Up() * ((u0 + u1) * 0.5)

    return fit, math.max(r1 - r0, 0.1), math.max(u1 - u0, 0.1), string.format("%d,%d-%d,%d", x0, y0, x1, y1), touch
end

local function BoundsFit(ent)
    local mins, maxs = ent:GetModelRenderBounds()
    local size = math.max((maxs - mins):Length(), 0.5)

    return ent:LocalToWorld((mins + maxs) * 0.5), size, size * 0.5
end

local function Measure(st, ent, ang, name)
    local preview = st.preview
    local tanH, tanV = ViewTans(MEASURE_W, MEASURE_H)
    local center = preview.center or vector_origin
    local length = math.max(preview.length or 30, 20)

    local fit, sw, sh, box, touch
    if ReadbackWorks() then
        fit, sw, sh, box, touch = FitMask(ent, center, ang, length * 0.75 / tanH, 2)
        if fit and touch and sw > length and sh > length * 0.4 then fit, sw = nil, "full" end
    else
        sw = "no readback"
    end
    if not fit then
        local why = sw
        fit, sw, sh = BoundsFit(ent)
        measureLog[name] = string.format("bounds fallback (%s): %.1f x %.1f", why, sw, sh)
        return fit, sw, sh
    end

    local fill, note = MEASURE_LOOSE, box
    for _ = 1, 6 do
        local dist = math.max(sw * 0.5 / (tanH * fill), sh * 0.5 / (tanV * fill))
        local fit2, sw2, sh2, box2, touch2 = FitMask(ent, fit, ang, dist, 1)
        if fit2 and not touch2 then
            fit, sw, sh, note = fit2, sw2, sh2, note .. " > " .. box2
            if fill == MEASURE_FILL then break end
            fill = MEASURE_FILL
        elseif fill == MEASURE_FILL then
            note = note .. " > tight clipped"
            break
        else
            sw, sh, note = sw * 1.5, sh * 1.5, note .. " > out"
        end
    end

    measureLog[name] = string.format("%s: %.1f x %.1f", note, sw, sh)
    return fit, sw * THUMB_MARGIN, sh * THUMB_MARGIN
end

local MESH_SAMPLES = 6000

local function MeshFit(ent, model, ang, name)
    local meshes, binds = util.GetModelMeshes(model)
    if not meshes then return end

    local total = 0
    for _, part in ipairs(meshes) do total = total + #(part.verticies or part.triangles or {}) end
    if total == 0 then return end

    local step = math.max(1, math.floor(total / MESH_SAMPLES))
    local right, up, fwd = ang:Right(), ang:Up(), ang:Forward()
    local skin = {}
    local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
    local count = 0

    for _, part in ipairs(meshes) do
        local verts = part.verticies or part.triangles
        for i = 1, #verts, step do
            local vert = verts[i]
            local pos
            for _, weight in ipairs(vert.weights or {}) do
                local bone = weight.bone
                if skin[bone] == nil then
                    local matrix, bind = ent:GetBoneMatrix(bone), binds and binds[bone]
                    skin[bone] = matrix and bind and matrix * bind.matrix or false
                end
                if skin[bone] then pos = (pos or Vector(0, 0, 0)) + skin[bone] * vert.pos * weight.weight end
            end
            pos = pos or ent:LocalToWorld(vert.pos)

            local r, u, f = pos:Dot(right), pos:Dot(up), pos:Dot(fwd)
            lo[1], hi[1] = math.min(lo[1], r), math.max(hi[1], r)
            lo[2], hi[2] = math.min(lo[2], u), math.max(hi[2], u)
            lo[3], hi[3] = math.min(lo[3], f), math.max(hi[3], f)
            count = count + 1
        end
    end

    local sw, sh = math.max(hi[1] - lo[1], 0.1), math.max(hi[2] - lo[2], 0.1)
    measureLog[name] = string.format("mesh %d of %d verts: %.1f x %.1f", count, total, sw, sh)

    return right * ((lo[1] + hi[1]) * 0.5) + up * ((lo[2] + hi[2]) * 0.5) + fwd * ((lo[3] + hi[3]) * 0.5), sw * THUMB_MARGIN, sh * THUMB_MARGIN
end

concommand.Add("sandswep_iconinfo", function()
    for name, line in SortedPairs(measureLog) do print("[sandswep icon] " .. name .. ": " .. line) end
end)

local THUMB_WARMUP = 2

local function PlaceThumb(st, thumb)
    local ent, wep, gun = thumb.ent, st.wep, st.preview.gun
    if not IsValid(gun) then return end

    gun:SetupBones()
    local offset = wep.GetAttachmentOffset and wep:GetAttachmentOffset(thumb.slot, thumb.id, thumb.def)
    if offset then
        local framePos, frameAng = SandSwep.OffsetFrame(gun, offset)
        if not framePos then return end

        local pos, ang = LocalToWorld(offset.Pos or vector_origin, offset.Ang or angle_zero, framePos, frameAng)
        ent:SetPos(pos)
        ent:SetAngles(ang)
        return
    end

    local own = st.slots and st.slots[thumb.slot]
    local parentEnt = own and own.Dynamic and st.preview.atts and st.preview.atts[own.Parent]
    if IsValid(parentEnt) then
        ent.SandSwepDynParent, ent.SandSwepDynSlot = parentEnt, own
        SandSwep.PlaceDynamic(ent)
        ent.SandSwepDynParent, ent.SandSwepDynSlot = nil, nil
        return
    end

    ent:SetupBones()
    local source, slotName = gun, thumb.slot
    for _ = 1, 8 do
        for bone = 0, ent:GetBoneCount() - 1 do
            local srcBone = source:LookupBone(ent:GetBoneName(bone) or "")
            local own, target = ent:GetBoneMatrix(bone), srcBone and source:GetBoneMatrix(srcBone)
            if own and target and target:GetScale():LengthSqr() > 0.5 then
                local pose = target * own:GetInverse()
                ent:SetPos(pose:GetTranslation())
                ent:SetAngles(pose:GetAngles())
                return
            end
        end

        local slot = st.slots and st.slots[slotName]
        slotName = slot and slot.Parent
        source = slotName and st.preview.atts and st.preview.atts[slotName]
        if not IsValid(source) then return end
        source:SetupBones()
    end
end

local function SpawnThumb(slotName, id, def)
    local ent = ClientsideModel(def.Model, RENDERGROUP_OPAQUE)
    if not IsValid(ent) then return false end

    ent:SetNoDraw(true)
    ent:SetPos(vector_origin)
    ent:SetAngles(angle_zero)
    if SandSwep.ApplyAttScale then SandSwep.ApplyAttScale(ent, def) end

    return { ent = ent, born = FrameNumber(), slot = slotName, id = id, def = def }
end

local function FinishThumb(st, thumb, key)
    local preview, ent = st.preview, thumb.ent
    ent:SetupBones()

    local geoKey = thumb.id .. "|" .. thumb.view
    local model = thumb.def.Model
    local geo = geometry[geoKey]
    if not geo or geo.model ~= model then
        if SysTime() - lastMeasure < MEASURE_GAP then return end

        local camFwd = (preview.fwd or Vector(1, 0, 0)):Cross(Vector(0, 0, 1))
        local camAng = camFwd:Angle()
        local center, sw, sh = MeshFit(ent, model, camAng, geoKey)
        local fallback = not center
        if fallback then center, sw, sh = Measure(st, ent, camAng, geoKey) end

        local pos = ent:WorldToLocal(center)
        geo = { model = model, x = pos.x, y = pos.y, z = pos.z, sw = sw, sh = sh, fallback = fallback or nil }
        geometry[geoKey] = geo
        geometryDirty = not fallback or geometryDirty
        lastMeasure = SysTime()
    end

    thumb.center = ent:LocalToWorld(Vector(geo.x, geo.y, geo.z))
    thumb.sw, thumb.sh, thumb.depth = geo.sw, geo.sh, 0
    thumb.ready = true
end

local function ThumbFor(st, slotName, id)
    local key = slotName .. "|" .. id
    local thumb = thumbs[key]
    if thumb == false then return end
    if thumb and thumb.ready then return thumb end

    local frame = FrameNumber()
    if not thumb then
        if st.thumbFrame == frame then return end

        local def = SandSwep.Attachments[id]
        st.thumbFrame = frame
        thumbs[key] = def and def.Model and SpawnThumb(slotName, id, def) or false
        return
    end

    if frame - thumb.born < THUMB_WARMUP then return end

    if not thumb.placed then
        PlaceThumb(st, thumb)
        thumb.placed, thumb.born = true, frame
        thumb.view = ViewKey(st, thumb.ent)
        if views[key] ~= thumb.view then views[key], geometryDirty = thumb.view, true end
        return
    end

    if st.thumbFrame == frame then return end
    st.thumbFrame = frame
    FinishThumb(st, thumb, key)

    return thumb.ready and thumb or nil
end

local function ClearThumbs()
    for key, thumb in pairs(thumbs) do
        if thumb and IsValid(thumb.ent) then thumb.ent:Remove() end
        thumbs[key] = nil
    end
end

local ICON_SIZE, ICON_ASPECT, ICON_DIR, ICON_VERSION = 256, 1.7, "sandswep/icons", 2
local ICON_LOADS = 8
local icons = {}
local iconsBroken = false
local iconRT
local cvIcons = GetConVar("cl_sandswep_menu_iconcache")

local function IconPath(slotName, id, skin)
    local view = views[slotName .. "|" .. id]
    if not view then return end

    local def = SandSwep.Attachments[id]
    local model = def and def.Model or ""
    local key = table.concat({ id, skin, model, file.Time(model, "GAME") or 0, view, ICON_VERSION }, "|")
    return key, ICON_DIR .. "/" .. util.CRC(key) .. ".png"
end

local function IconFor(st, slotName, id, skin)
    if iconsBroken or not cvIcons:GetBool() then return end

    local key, path = IconPath(slotName, id, skin)
    if not key then return end

    local icon = icons[key]
    if icon ~= nil then return icon or nil, key, path end

    local frame = FrameNumber()
    if st.iconFrame ~= frame then st.iconFrame, st.iconLoads = frame, 0 end
    if st.iconLoads >= ICON_LOADS then return nil, key, path, true end
    st.iconLoads = st.iconLoads + 1

    icon = false
    if file.Exists(path, "DATA") then
        local mat = Material("data/" .. path, "smooth")
        if mat and not mat:IsError() then icon = mat end
    end
    icons[key] = icon

    return icon or nil, key, path
end

local function BakeIcon(st)
    local job = st.iconJob
    if not job then return end
    st.iconJob = nil

    local thumb, ent = job.thumb, job.thumb.ent
    if not IsValid(ent) or icons[job.key] then return end

    if not ReadbackWorks() then
        iconsBroken = true
        return
    end

    iconRT = iconRT or GetRenderTargetEx("sandswep_thumb_icon", ICON_SIZE, ICON_SIZE, RT_SIZE_LITERAL,
        MATERIAL_RT_DEPTH_SEPARATE, 0, 0, IMAGE_FORMAT_RGBA8888)

    local camFwd = (st.preview.fwd or Vector(1, 0, 0)):Cross(Vector(0, 0, 1))
    local ang = camFwd:Angle()
    local tan = ViewTans(1, 1)
    local dist = math.max(thumb.sw * 0.5 / (tan * THUMB_FILL), thumb.sh * 0.5 * ICON_ASPECT / (tan * THUMB_FILL)) + thumb.depth * 0.5
    local fwd, right, up = ang:Forward(), ang:Right(), ang:Up()
    ent:SetSkin(job.skin)

    render.PushRenderTarget(iconRT)
    render.Clear(40, 40, 40, 0, true, true)
    render.SetStencilEnable(true)
    render.SetStencilWriteMask(255)
    render.SetStencilTestMask(255)
    render.SetStencilReferenceValue(1)
    render.SetStencilCompareFunction(STENCIL_ALWAYS)
    render.SetStencilPassOperation(STENCIL_REPLACE)
    render.SetStencilFailOperation(STENCIL_KEEP)
    render.SetStencilZFailOperation(STENCIL_KEEP)
    cam.Start3D(thumb.center - camFwd * dist, ang, THUMB_FOV, 0, 0, ICON_SIZE, ICON_SIZE, 0.5, 4096)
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

    render.SetStencilCompareFunction(STENCIL_EQUAL)
    render.SetStencilPassOperation(STENCIL_KEEP)
    render.OverrideColorWriteEnable(true, false)
    render.OverrideAlphaWriteEnable(true, true)
    cam.Start2D()
        surface.SetDrawColor(255, 255, 255, 255)
        surface.DrawRect(0, 0, ICON_SIZE, ICON_SIZE)
    cam.End2D()
    render.OverrideColorWriteEnable(false, false)
    render.OverrideAlphaWriteEnable(false, false)
    render.SetStencilEnable(false)

    render.CapturePixels()
    local _, _, _, corner = render.ReadPixel(1, 1)
    local solid = false
    for y = math.floor(ICON_SIZE * 0.3), math.floor(ICON_SIZE * 0.7), 8 do
        for x = 8, ICON_SIZE - 8, 8 do
            local _, _, _, a = render.ReadPixel(x, y)
            if a == nil or a > 200 then solid = true break end
        end
        if solid then break end
    end
    local good = solid and (corner or 0) < 16
    local png = good and render.Capture({ format = "png", x = 0, y = 0, w = ICON_SIZE, h = ICON_SIZE, alpha = true })
    render.PopRenderTarget()

    if not png then
        iconsBroken = true
        measureLog["(icons)"] = string.format("bake failed on %s (corner alpha %s, solid %s), drawing live", job.key, tostring(corner), tostring(solid))
        return
    end

    file.CreateDir(ICON_DIR)
    file.Write(job.path, png)
    local mat = Material("data/" .. job.path, "smooth")
    if not mat or mat:IsError() then
        iconsBroken = true
        measureLog["(icons)"] = "could not load " .. job.path .. ", drawing live"
        return
    end

    icons[job.key] = mat
    measureLog["(icons)"] = "ok, last baked " .. job.key
    local thumbKey = thumb.slot .. "|" .. thumb.id
    if thumbs[thumbKey] == thumb then
        ent:Remove()
        thumbs[thumbKey] = nil
    end
end

concommand.Add("sandswep_icons_clear", function()
    for _, name in ipairs(file.Find(ICON_DIR .. "/*.png", "DATA") or {}) do file.Delete(ICON_DIR .. "/" .. name) end
    icons, iconsBroken = {}, false
    geometry, views = {}, {}
    file.Delete(GEO_FILE)
    print("[sandswep] cleared cached attachment icons")
end)

local function DrawThumb(st, pnl, slotName, id, skin, x, y, w, h, clip)
    if not id then return false end

    local icon, iconKey, iconPath, queued = IconFor(st, slotName, id, skin or 0)
    if queued then return true end
    if icon then
        local thumbKey = slotName .. "|" .. id
        local thumb = thumbs[thumbKey]
        if thumb then
            if IsValid(thumb.ent) then thumb.ent:Remove() end
            thumbs[thumbKey] = nil
        end

        surface.SetMaterial(icon)
        surface.SetDrawColor(255, 255, 255, 255)
        surface.DrawTexturedRect(x, y + math.Round((h - w) * 0.5), w, w)
        return true
    end

    local thumb = ThumbFor(st, slotName, id)
    if not thumb then return false end
    if iconKey and not st.iconJob then st.iconJob = { thumb = thumb, skin = skin or 0, key = iconKey, path = iconPath } end

    local sx, sy = pnl:LocalToScreen(x, y)
    local ent = thumb.ent
    local camFwd = (st.preview.fwd or Vector(1, 0, 0)):Cross(Vector(0, 0, 1))
    local ang = camFwd:Angle()
    if sx < 0 or sy < 0 or sx + w > ScrW() or sy + h > ScrH() then return true end
    if clip and (sx + w <= clip.x or sx >= clip.x + clip.w) then return true end
    local tanH, tanV = ViewTans(w, math.max(h, 1))
    local dist = math.max(thumb.sw * 0.5 / (tanH * THUMB_FILL), thumb.sh * 0.5 / (tanV * THUMB_FILL)) + thumb.depth * 0.5
    local fwd, right, up = ang:Forward(), ang:Right(), ang:Up()
    ent:SetSkin(skin or 0)

    if clip then render.SetScissorRect(clip.x, clip.y, clip.x + clip.w, clip.y + clip.h, true) end
    render.ClearDepth()
    cam.Start3D(thumb.center - camFwd * dist, ang, THUMB_FOV, sx, sy, w, h, 0.5, 4096)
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
    strip.GapBefore = function(self, i)
        local item, prev = self.items[i], self.items[i - 1]
        if not prev or item.tight or prev.tight then return 0 end
        return self.gap
    end
    strip.PerformLayout = function(self, w, h)
        local total = 0
        for i, item in ipairs(self.items) do total = total + self:GapBefore(i) + item:GetWide() end
        self.offset = math.Clamp(self.offset, 0, math.max(total - w, 0))

        local x = -self.offset
        for i, item in ipairs(self.items) do
            x = x + self:GapBefore(i)
            local inset = item.inset or 0
            item:SetPos(math.Round(x), inset)
            item:SetTall(h - inset)
            x = x + item:GetWide()
        end
    end

    return strip
end

local function SlotList(wep, filter)
    local slots, list = wep:GetAttachmentSlots(), {}
    for name, slot in pairs(slots) do
        if wep:SlotAvailable(name) and (not filter or filter(slot)) then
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

    local listed, kids = {}, {}
    for _, name in ipairs(list) do listed[name] = true end
    for _, name in ipairs(list) do
        local parent = slots[name].Parent
        if parent and listed[parent] then
            kids[parent] = kids[parent] or {}
            table.insert(kids[parent], name)
        end
    end

    local out, depth = {}, {}
    local function Emit(name, level)
        out[#out + 1] = name
        depth[name] = level
        for _, kid in ipairs(kids[name] or {}) do Emit(kid, level + 1) end
    end
    for _, name in ipairs(list) do
        local parent = slots[name].Parent
        if not (parent and listed[parent]) then Emit(name, 0) end
    end

    return out, depth
end

local function OpenedSlots(st, slotName, id)
    local out = {}
    for _, kid in ipairs(st.wep.DynamicChildSlots and st.wep:DynamicChildSlots(slotName, id) or {}) do
        local slot, count = kid[2], 0
        for _, other in ipairs(slot.Attachments or {}) do
            if SandSwep.Attachments[other] then count = count + 1 end
        end
        if count > 0 and not slot.Hidden then out[#out + 1] = { name = kid[1], label = slot.Name or slot.Key, order = slot.MenuOrder or 50, count = count } end
    end
    for name, slot in pairs(st.slots) do
        local fits = not slot.Dynamic and slot.Parent == slotName and not slot.Hidden and slot.ParentFilter and slot.ParentFilter[id]
        local count = fits and table.Count(fits) or 0
        if count > 0 then out[#out + 1] = { name = name, label = slot.Name or name, order = slot.MenuOrder or 50, count = count } end
    end
    table.sort(out, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.name < b.name
    end)
    return out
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
    local child = (st.slotDepth and st.slotDepth[slotName] or 0) > 0
    local inset = child and math.Round(10 * st.scale) or 0

    if child then
        local link = vgui.Create("DPanel")
        link:SetWide(math.Round(8 * st.scale))
        link.tight, link.inset = true, inset
        link.Paint = function(self, w, h)
            local bar = math.max(2, math.Round(2 * st.scale))
            surface.SetDrawColor(COL_RED.r, COL_RED.g, COL_RED.b, COL_RED.a)
            surface.DrawRect(0, math.Round(h * 0.5 - bar * 0.5), w, bar)
        end
        st.strip:AddItem(link)
    end

    local tile = vgui.Create("DButton")
    tile:SetText("")
    tile:SetWide(child and math.Round(st.tileW * 0.84) or st.tileW)
    tile.inset = inset
    local parentSlot = child and st.slots[slot.Parent]
    tile:SetTooltip(parentSlot and ((slot.Name or slotName) .. " (on the " .. string.lower(parentSlot.Name or slot.Parent) .. ")") or (slot.Name or slotName))
    tile.Paint = function(self, w, h)
        local id = wep:GetSlotAttachment(slotName)
        TilePaint(st, self, w, h, slotName, id, SlotSkin(wep, slotName), string.upper(slot.Name or slotName), id and "on", not id)
        if child then
            surface.SetDrawColor(COL_RED.r, COL_RED.g, COL_RED.b, COL_RED.a)
            surface.DrawRect(0, 0, w, math.max(2, math.Round(2 * st.scale)))
        end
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

    local opens = OpenedSlots(st, slotName, id)
    local badge, adds
    if #opens == 1 then
        badge = "+ " .. string.upper(opens[1].label)
    elseif #opens > 1 then
        badge = "+" .. #opens .. " SLOTS"
    end
    if badge then
        local parts = {}
        for _, o in ipairs(opens) do parts[#parts + 1] = o.label .. " (" .. o.count .. " fit)" end
        adds = "Adds: " .. table.concat(parts, ", ")
    end

    tile.Think = function(self)
        if self.tick == frame.tick then return end
        self.tick = frame.tick

        local reason = Blocked()
        if reason ~= self.blockReason then
            self.blockReason = reason
            self:SetTooltip(reason or (adds and ((def.Name or id) .. "\n" .. adds)) or def.Name or false)
        end
    end
    tile.Paint = function(self, w, h)
        local on = wep:GetSlotAttachment(slotName) == id
        local state = on and "on" or (self.blockReason and "blocked")
        TilePaint(st, self, w, h, slotName, id, on and SlotSkin(wep, slotName) or 0, string.upper(def.Name or id), state, false)
        if not badge then return end

        local filled = false
        if on then
            for _, o in ipairs(opens) do
                if wep:GetSlotAttachment(o.name) then filled = true break end
            end
        end
        local scale = st.scale
        local spacing, padX, tall = math.Round(2 * scale), math.Round(5 * scale), math.Round(18 * scale)
        local text = Truncate(badge, "SandAtt_Small", spacing, w * 0.7)
        local wide = SpacedWidth(text, "SandAtt_Small", spacing) + padX * 2
        if filled then
            surface.SetDrawColor(COL_RED.r, COL_RED.g, COL_RED.b, COL_RED.a)
        else
            surface.SetDrawColor(COL_BADGE)
        end
        local top = h - math.Round(24 * scale) - tall
        surface.DrawRect(0, top, wide, tall)
        DrawSpaced(text, "SandAtt_Small", padX, top + (tall - draw.GetFontHeight("SandAtt_Small")) * 0.5,
            state == "blocked" and COL_OFF or COL_TEXT, spacing)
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
        Leaf({ id = "opthead", w = L.Grow(), h = math.Round(30 * scale) })
        Leaf({ id = "slots", w = L.Grow(), h = st.tileH })
    L.Close()
    L.End()

    StoreRect(rects, "top")
    StoreRect(rects, "gun")
    StoreRect(rects, "slots")
    for id, btn in pairs(st.buttons) do Place(btn, id) end
    Place(st.strip, "slots")
    StoreRect(rects, "opthead")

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
end

Internal.SlotList, Internal.OpenedSlots, Internal.NoneName = SlotList, OpenedSlots, NoneName
Internal.DrawThumb, Internal.BakeIcon, Internal.DrawWrapped = DrawThumb, BakeIcon, DrawWrapped

function Internal.ReleaseThumbs()
    ClearThumbs()
    SaveGeometry()
end

function Internal.BuildBarMenu(st)
    local frame, wep, scale, preview = st.frame, st.wep, st.scale, st.preview

    st.tileW, st.tileH = math.Round(124 * scale), math.Round(96 * scale)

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
            local cur = st.wep:GetSlotAttachments()
            for _, id in ipairs(slot.Attachments or {}) do
                if SandSwep.Attachments[id] and st.wep:SlotParentOK(st.selected, id, cur) then AddOptionTile(st, st.selected, id) end
            end
            strip.offset = keepOffset and offset or 0
        else
            for _, slotName in ipairs(st.slotList) do AddSlotTile(st, slotName) end
            strip.offset = keepOffset and offset or st.slotOffset
        end
        strip:InvalidateLayout(true)
    end

    local function Rebuild()
        Internal.BuildPreview(preview, wep)
        st.slots = wep:GetAttachmentSlots()
        st.slotList, st.slotDepth = SlotList(wep, st.SlotFilter)

        local keep = {}
        for _, slotName in ipairs(st.slotList) do keep[slotName] = true end
        if st.selected and not keep[st.selected] then st.selected = nil end

        st.RebuildStrip(true)

        frame.lastKey = wep:GetAttData() .. "|" .. (wep.GetAttSkins and wep:GetAttSkins() or "")
    end
    frame.Rebuild = Rebuild
    Rebuild()

    local barRemove = frame.OnRemove
    frame.OnRemove = function(self)
        Internal.ReleaseThumbs()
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
    end

    frame.Paint = function(self, w, h)
        BakeIcon(st)
        Internal.DrawMenuBackground(self, w, h)
        Internal.DrawPreviewGun(self, preview, wep, st.rects.gun, w, h)
        DrawBarOverlay(st)
    end

    SolveBarLayout(st)
end
