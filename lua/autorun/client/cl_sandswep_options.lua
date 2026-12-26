local CATEGORY = "SandSwep"
local PACK_SAMPLES = 8
local COL_WARNING = Color(200, 45, 35)

hook.Add("AddToolMenuCategories", "SandSwep_OptionsCategory", function()
    spawnmenu.AddToolCategory("Options", CATEGORY, "Sandstorm Base")
end)

local function ResetButton(panel, convars)
    local button = panel:Button("Reset")
    button.DoClick = function()
        for _, name in ipairs(convars) do
            local cv = GetConVar(name)
            if cv then RunConsoleCommand(name, cv:GetDefault()) end
        end
    end
end

local function Warning(panel, text)
    panel:Help(text):SetTextColor(COL_WARNING)
end

local function Binder(row, convar, emptyValue)
    local binder = vgui.Create("DBinder", row)
    local cv = GetConVar(convar)
    local current = cv and string.lower(string.Trim(cv:GetString())) or ""
    local code = (current ~= "" and current ~= "none") and input.GetKeyCode(current) or 0
    binder:SetValue(code > 0 and code or 0)

    function binder:OnChange(newCode)
        local name = newCode and newCode > 0 and input.GetKeyName(newCode)
        RunConsoleCommand(convar, name and string.lower(name) or emptyValue)
    end

    function binder:DoRightClick()
        self:SetValue(0)
    end

    return binder
end

local function KeyRow(panel, label, convar, emptyValue, convar2)
    local row = vgui.Create("DPanel", panel)
    row:SetTall(24)
    row:SetPaintBackground(false)

    local text = vgui.Create("DLabel", row)
    text:SetText(label)
    text:SetDark(true)
    text:Dock(LEFT)
    text:SetWide(150)

    local first = Binder(row, convar, emptyValue)
    if convar2 then
        local second = Binder(row, convar2, "")
        first:Dock(LEFT)
        second:Dock(FILL)
        second:DockMargin(4, 0, 0, 0)
        row.PerformLayout = function(self, w)
            first:SetWide(math.floor((w - 154) / 2))
        end
    else
        first:Dock(FILL)
    end

    panel:AddItem(row)
end

local function HasNVG() return SandSwep and SandSwep.NVG ~= nil end

local function SequenceStepper(panel)
    panel:Help("Sequence stepper (needs developer 1)")
    panel:CheckBox("Hold sequence frame", "cl_sandswep_debug_seqstep")
    local filter = panel:TextEntry("Filter")
    local combo = panel:ComboBox("Sequence")
    local slider = panel:NumSlider("Frame", "cl_sandswep_debug_frame", 0, 100, 1)

    local function ViewModel()
        local ply = LocalPlayer()
        return IsValid(ply) and ply:GetViewModel()
    end

    local function SetMax(name)
        local vm = ViewModel()
        if IsValid(vm) and SandSwep and SandSwep.SeqStepLastFrame then
            slider:SetMax(SandSwep.SeqStepLastFrame(vm, name))
        end
    end

    local function Fill()
        combo:Clear()

        local vm = ViewModel()
        if not IsValid(vm) then return end

        local want = string.lower(filter:GetValue() or "")
        local current = GetConVar("cl_sandswep_debug_seq"):GetString()

        for i = 0, vm:GetSequenceCount() - 1 do
            local name = vm:GetSequenceName(i)
            if want == "" or string.find(string.lower(name), want, 1, true) then
                combo:AddChoice(name, name)
            end
        end

        if current ~= "" then
            combo:SetValue(current)
            SetMax(current)
        end
    end

    filter:SetUpdateOnType(true)
    filter.OnValueChange = Fill

    function combo:OnSelect(_, value, data)
        local name = data or value
        RunConsoleCommand("cl_sandswep_debug_seq", name)
        RunConsoleCommand("cl_sandswep_debug_frame", "0")
        RunConsoleCommand("cl_sandswep_debug_seqstep", "1")
        SetMax(name)
    end

    panel:Button("Load sequences from viewmodel").DoClick = Fill
    panel:Button("Previous frame", "sandswep_seqstep", "-1")
    panel:Button("Next frame", "sandswep_seqstep", "1")
    Fill()
end

local function CanJam(swep)
    return istable(swep.Malfunctions) and (swep.Malfunctions.Chance or 1) > 0
end

local function HasSequence(swep, name)
    if swep.Anims and swep.Anims[name] then return true end
    return SandSwep.GetModelSequences(swep.ViewModel)["base_" .. name] ~= nil
end

local MECHANICS = {
    malfunctions = CanJam,
    chambercheck = function(swep) return HasSequence(swep, "checkchamber") end,
    firemodecheck = function(swep) return HasSequence(swep, "checkfiremode") end,
}

local function MechanicPacks()
    local found = {}
    for id in pairs(MECHANICS) do found[id] = {} end
    local checked = {}

    for _, stored in ipairs(weapons.GetList()) do
        local class = stored.ClassName
        if not class or not weapons.IsBasedOn(class, "weapon_sand_base") then continue end

        local swep = weapons.Get(class)
        if not swep.Spawnable then continue end

        local pack = swep.Category or "Other"
        checked[pack] = (checked[pack] or 0) + 1
        if checked[pack] > PACK_SAMPLES then continue end

        for id, supports in pairs(MECHANICS) do
            if not found[id][pack] and supports(swep) then found[id][pack] = true end
        end
    end

    return found
end

local function MechanicSection(panel, title, packs)
    local section = vgui.Create("DForm", panel)
    section:SetName(title)
    panel:AddItem(section)

    local names = table.GetKeys(packs)
    table.sort(names)
    if #names > 0 then
        section:Help("Packs with this: " .. table.concat(names, ", "))
    else
        Warning(section, "No installed pack supports this.")
    end

    return section
end

hook.Add("PopulateToolMenu", "SandSwep_Options", function()
    spawnmenu.AddToolMenuOption("Options", CATEGORY, "sandswep_aiming", "Aiming", "", "", function(panel)
        panel:ClearControls()
        panel:CheckBox("Toggle aim", "cl_sandswep_ads_toggle")
        panel:NumSlider("Aim sensitivity", "cl_sandswep_ads_sens", 0.1, 2, 2)
        panel:NumSlider("Scope sensitivity", "cl_sandswep_scope_sens", 0.1, 2, 2)
        panel:NumSlider("Scope zoom compensation", "cl_sandswep_scope_sens_match", 0, 1, 2)

        panel:Help("Free aim (enabled in the server options)")
        panel:NumSlider("Recentre speed", "cl_sandswep_deadzone_recenter", 0, 20, 1)

        ResetButton(panel, {"cl_sandswep_ads_toggle", "cl_sandswep_ads_sens", "cl_sandswep_scope_sens", "cl_sandswep_scope_sens_match",
            "cl_sandswep_deadzone_recenter"})
    end)

    spawnmenu.AddToolMenuOption("Options", CATEGORY, "sandswep_view", "View & Movement", "", "", function(panel)
        panel:ClearControls()
        panel:NumSlider("Viewmodel FOV offset", "cl_sandswep_vmfov", -30, 40, 0)
        panel:CheckBox("Keep FOV offset while aiming", "cl_sandswep_vmfov_aim")
        panel:NumSlider("Viewmodel offset right", "cl_sandswep_vm_offset_x", -10, 10, 2)
        panel:NumSlider("Viewmodel offset forward", "cl_sandswep_vm_offset_y", -10, 10, 2)
        panel:NumSlider("Viewmodel offset up", "cl_sandswep_vm_offset_z", -10, 10, 2)
        panel:NumSlider("Animation camera", "cl_sandswep_cameraanim", 0, 3, 2)
        panel:NumSlider("Walk bob", "cl_sandswep_bob", 0, 3, 2)
        panel:NumSlider("Idle breathing", "cl_sandswep_breath", 0, 3, 2)
        panel:NumSlider("Sprint sway", "cl_sandswep_sprintcam", 0, 3, 2)
        panel:NumSlider("Turn sway (free aim off)", "cl_sandswep_sway", 0, 3, 2)
        panel:CheckBox("Invert turn sway", "cl_sandswep_sway_invert")
        panel:CheckBox("Centred bipod hold", "cl_sandswep_bipod_centered")

        ResetButton(panel, {"cl_sandswep_vmfov", "cl_sandswep_vmfov_aim", "cl_sandswep_vm_offset_x", "cl_sandswep_vm_offset_y",
            "cl_sandswep_vm_offset_z", "cl_sandswep_cameraanim", "cl_sandswep_bob", "cl_sandswep_breath", "cl_sandswep_sprintcam",
            "cl_sandswep_sway", "cl_sandswep_sway_invert", "cl_sandswep_bipod_centered"})
    end)

    spawnmenu.AddToolMenuOption("Options", CATEGORY, "sandswep_scopes", "Scopes", "", "", function(panel)
        panel:ClearControls()
        panel:NumSlider("Resolution", "cl_sandswep_scope_resolution", 0.25, 1, 2)
        panel:NumSlider("Recoil FOV kick", "cl_sandswep_fovkick", 0, 3, 2)

        ResetButton(panel, {"cl_sandswep_scope_resolution", "cl_sandswep_fovkick"})
    end)

    spawnmenu.AddToolMenuOption("Options", CATEGORY, "sandswep_hud", "HUD", "", "", function(panel)
        panel:ClearControls()
        panel:CheckBox("Enabled", "cl_sandswep_hud")
        panel:CheckBox("Health and armour", "cl_sandswep_hud_health")
        panel:CheckBox("Always show", "cl_sandswep_hud_always")
        panel:NumSlider("Show time (s)", "cl_sandswep_hud_show_time", 0, 30, 1)
        panel:CheckBox("Show fire mode changes", "cl_sandswep_hud_show_firemode")
        panel:NumSlider("Size", "cl_sandswep_hud_scale", 0.5, 2, 2)
        panel:CheckBox("Aim dot", "cl_sandswep_crosshair")
        panel:CheckBox("Hide default crosshair", "cl_sandswep_hide_crosshair")
        panel:CheckBox("Toggle customization menu", "cl_sandswep_customize_toggle")
        panel:CheckBox("Custom spawnmenu tabs", "cl_sandswep_spawnmenu")
        panel:CheckBox("Weapon pack HUD and menu styles", "cl_sandswep_pack_styles")

        ResetButton(panel, {"cl_sandswep_hud", "cl_sandswep_hud_health", "cl_sandswep_hud_always", "cl_sandswep_hud_show_time",
            "cl_sandswep_hud_show_firemode", "cl_sandswep_hud_scale", "cl_sandswep_crosshair", "cl_sandswep_hide_crosshair",
            "cl_sandswep_customize_toggle", "cl_sandswep_spawnmenu", "cl_sandswep_pack_styles"})
    end)

    spawnmenu.AddToolMenuOption("Options", CATEGORY, "sandswep_effects", "Effects", "", "", function(panel)
        panel:ClearControls()
        panel:CheckBox("Casings", "cl_sandswep_shells")
        panel:NumSlider("Casing lifetime (s)", "cl_sandswep_shell_life", 0, 120, 0)
        panel:Button("Clear casings", "sandswep_clearshells")
        panel:CheckBox("Dropped mags", "cl_sandswep_magdrop")
        panel:NumSlider("Mag lifetime (s)", "cl_sandswep_magdrop_life", 1, 300, 0)
        panel:Button("Clear mags", "sandswep_clearmags")

        panel:Help("Muzzle flash")
        panel:CheckBox("Dynamic light", "cl_sandswep_muzzlefx_light")

        panel:Help("Weapon lights")
        panel:CheckBox("Shadows", "cl_sandswep_light_shadows")

        ResetButton(panel, {"cl_sandswep_shells", "cl_sandswep_shell_life", "cl_sandswep_magdrop", "cl_sandswep_magdrop_life",
            "cl_sandswep_muzzlefx_light", "cl_sandswep_light_shadows"})
    end)

    spawnmenu.AddToolMenuOption("Options", CATEGORY, "sandswep_controls", "Controls", "", "", function(panel)
        panel:ClearControls()
        panel:Help("Bind the same button twice to enable double tap.")
        panel:Help("Press MOUSE2 to unbind.")
        KeyRow(panel, "Fire mode", "cl_sandswep_key_firemode", "none", "cl_sandswep_key_firemode2")
        KeyRow(panel, "Safety", "cl_sandswep_key_safety", "none", "cl_sandswep_key_safety2")
        KeyRow(panel, "Melee", "cl_sandswep_key_melee", "none", "cl_sandswep_key_melee2")
        KeyRow(panel, "Grenade launcher", "cl_sandswep_key_gl", "none", "cl_sandswep_key_gl2")
        KeyRow(panel, "Bipod", "cl_sandswep_key_bipod", "none", "cl_sandswep_key_bipod2")
        KeyRow(panel, "Point aim (while aiming)", "cl_sandswep_key_pointaim", "none", "cl_sandswep_key_pointaim2")
        panel:NumSlider("Double tap delay (s)", "cl_sandswep_doubletap_delay", 0.05, 1, 2)
        KeyRow(panel, "Laser / light", "cl_sandswep_key_tactical", "")
        if HasNVG() then KeyRow(panel, "Night vision", "cl_sandswep_key_nvg", "none") end

        panel:NumSlider("Laser / light menu hold (s)", "cl_sandswep_tacmenu_hold", 0.05, 1, 2)
        if HasNVG() then panel:NumSlider("Night vision menu hold (s)", "cl_sandswep_nvgmenu_hold", 0.05, 1, 2) end
        local fast = panel:ComboBox("Quick reload", "cl_sandswep_fast_reload")
        fast:AddChoice("Double-tap reload", "0")
        fast:AddChoice("Always", "1")
        fast:AddChoice("When empty", "2")

        KeyRow(panel, "Rechamber", "cl_sandswep_key_rechamber", "", "cl_sandswep_key_rechamber2")
        panel:ControlHelp("Uses the reload key when no key is set.")

        ResetButton(panel, {"cl_sandswep_key_rechamber", "cl_sandswep_key_rechamber2",
            "cl_sandswep_key_firemode", "cl_sandswep_key_safety", "cl_sandswep_key_melee", "cl_sandswep_key_gl",
            "cl_sandswep_key_bipod", "cl_sandswep_key_pointaim", "cl_sandswep_key_tactical", "cl_sandswep_key_nvg",
            "cl_sandswep_key_firemode2", "cl_sandswep_key_safety2", "cl_sandswep_key_melee2", "cl_sandswep_key_gl2",
            "cl_sandswep_key_bipod2", "cl_sandswep_key_pointaim2",
            "cl_sandswep_doubletap_delay", "cl_sandswep_tacmenu_hold", "cl_sandswep_nvgmenu_hold",
            "cl_sandswep_fast_reload"})
    end)

    spawnmenu.AddToolMenuOption("Options", CATEGORY, "sandswep_mechanics", "Weapon Mechanics", "", "", function(panel)
        panel:ClearControls()
        panel:Help("Not every weapon pack supports these. Each section lists the installed packs it works with.")

        local packs = MechanicPacks()

        local malfunctions = MechanicSection(panel, "Malfunctions & durability", packs.malfunctions)
        KeyRow(malfunctions, "Inspect / fix malfunction", "cl_sandswep_key_inspect", "none", "cl_sandswep_key_inspect2")
        malfunctions:NumSlider("Malfunction chance multiplier", "sv_sandswep_malfunctions", 0, 10, 2)
        malfunctions:ControlHelp("0: weapons never jam")
        malfunctions:NumSlider("Durability wear multiplier", "sv_sandswep_durability_wear", 0, 10, 2)
        malfunctions:ControlHelp("0: weapons never wear out")
        malfunctions:NumSlider("Starting durability (%)", "sv_sandswep_durability_start", 1, 100, 0)
        malfunctions:Button("Repair held weapon", "sandswep_repair")
        malfunctions:Button("Jam held weapon (random)", "sandswep_malfunction")
        ResetButton(malfunctions, {"cl_sandswep_key_inspect", "cl_sandswep_key_inspect2",
            "sv_sandswep_malfunctions", "sv_sandswep_durability_wear", "sv_sandswep_durability_start"})

        local chamber = MechanicSection(panel, "Chamber check", packs.chambercheck)
        KeyRow(chamber, "Chamber check", "cl_sandswep_key_chambercheck", "none", "cl_sandswep_key_chambercheck2")
        ResetButton(chamber, {"cl_sandswep_key_chambercheck", "cl_sandswep_key_chambercheck2"})

        local firemode = MechanicSection(panel, "Fire mode check", packs.firemodecheck)
        KeyRow(firemode, "Fire mode check", "cl_sandswep_key_firemodecheck", "none", "cl_sandswep_key_firemodecheck2")
        ResetButton(firemode, {"cl_sandswep_key_firemodecheck", "cl_sandswep_key_firemodecheck2"})
    end)

    spawnmenu.AddToolMenuOption("Options", CATEGORY, "sandswep_server", "Server", "", "", function(panel)
        panel:ClearControls()
        panel:CheckBox("Bullets from the barrel", "sv_sandswep_barrelbullets")
        panel:CheckBox("First draw animation", "sv_sandswep_first_draw")
        panel:NumSlider("Recoil multiplier", "sv_sandswep_recoil_mult", 0, 3, 2)
        panel:NumSlider("Crouch recoil multiplier", "sv_sandswep_crouch_recoil", 0, 1, 2)
        panel:NumSlider("Damage multiplier", "sv_sandswep_damage_mult", 0, 5, 2)
        panel:NumSlider("Launcher damage to vehicles", "sv_sandswep_vehicle_damage", 0, 5, 2)
        panel:NumSlider("Reload speed multiplier", "sv_sandswep_reload_speed", 0.25, 3, 2)
        panel:CheckBox("Don't cancel reload on sprint", "sv_sandswep_sprint_reload")
        panel:CheckBox("Manual rechambering", "sv_sandswep_manual_cycle")
        panel:CheckBox("Block suit flashlight when no laser or light is attached", "sv_sandswep_block_flashlight")
        panel:CheckBox("Gunshot ear ringing", "sv_sandswep_hearing_loss")
        panel:CheckBox("Free aim", "sv_sandswep_freeaim")
        panel:NumSlider("Free aim size", "sv_sandswep_freeaim_scale", 0, 3, 2)
        panel:CheckBox("Track individual magazines", "sv_sandswep_magazines")
        panel:CheckBox("Remember attachments until map change", "sv_sandswep_session_loadouts")
        panel:CheckBox("Players can spawn with their own presets", "sv_sandswep_spawn_presets")
        panel:CheckBox("Shotguns breach doors", "sv_sandswep_shotgun_breach")
        panel:CheckBox("Explosives breach doors", "sv_sandswep_explosive_breach")
        panel:NumSlider("Breached door respawn (s)", "sv_sandswep_breach_respawn", 0, 120, 0)
        if HasNVG() then panel:CheckBox("Allow night vision", "sv_sandswep_nvg_allow") end
        if ConVarExists("sv_sandswep_frag_damage") then
            panel:CheckBox("Flashbang ear ringing", "sv_sandswep_flash_tinnitus")
            panel:CheckBox("Flashbang slows movement", "sv_sandswep_flash_slow")
            panel:NumSlider("Grenade damage multiplier", "sv_sandswep_frag_damage", 0, 5, 2)
        end

        ResetButton(panel, {"sv_sandswep_barrelbullets", "sv_sandswep_first_draw", "sv_sandswep_recoil_mult", "sv_sandswep_crouch_recoil", "sv_sandswep_reload_speed", "sv_sandswep_sprint_reload", "sv_sandswep_manual_cycle", "sv_sandswep_hearing_loss", "sv_sandswep_block_flashlight", "sv_sandswep_damage_mult", "sv_sandswep_vehicle_damage",
            "sv_sandswep_freeaim", "sv_sandswep_freeaim_scale", "sv_sandswep_magazines",
            "sv_sandswep_session_loadouts", "sv_sandswep_spawn_presets", "sv_sandswep_shotgun_breach", "sv_sandswep_explosive_breach", "sv_sandswep_breach_respawn", "sv_sandswep_nvg_allow",
            "sv_sandswep_flash_tinnitus", "sv_sandswep_flash_slow", "sv_sandswep_frag_damage"})
    end)

    spawnmenu.AddToolMenuOption("Options", CATEGORY, "sandswep_supply", "Supply Boxes", "", "", function(panel)
        panel:ClearControls()
        if not ConVarExists("quickloadout_enable") then
            Warning(panel, "Quick Loadouts is not installed, resupplying will not work")
        end

        panel:NumSlider("Magazines per resupply", "sv_sandswep_resupply_mags", 1, 10, 0)
        panel:NumSlider("Ammo box uses", "sv_sandswep_ammobox_uses", 1, 20, 0)

        ResetButton(panel, {"sv_sandswep_resupply_mags", "sv_sandswep_ammobox_uses"})
    end)

    spawnmenu.AddToolMenuOption("Options", CATEGORY, "sandswep_ballistics", "Ballistics", "", "", function(panel)
        panel:ClearControls()
        panel:CheckBox("Ballistics", "sv_sandswep_ballistics")
        panel:ControlHelp("Bullets take time to arrive and drop over distance. Off: they hit instantly")
        panel:NumSlider("Bullet gravity", "sv_sandswep_ballistics_gravity", 0, 3, 2)
        panel:ControlHelp("Multiplies how fast bullets fall over distance")
        panel:CheckBox("Bullets go through walls", "sv_sandswep_penetration")
        panel:NumSlider("Penetration depth", "sv_sandswep_penetration_mult", 0, 3, 2)
        panel:ControlHelp("Multiplies how much material a bullet can get through")
        panel:NumSlider("Max penetrations per bullet", "sv_sandswep_penetration_max", 0, 10, 0)
        panel:ControlHelp("How many walls, props or bodies one bullet can pass through")
        panel:NumSlider("Ricochet chance", "sv_sandswep_ricochet", 0, 3, 2)
        panel:ControlHelp("Multiplies how likely bullets are to bounce off hard surfaces at shallow angles. 0: never")
        panel:NumSlider("Tracer burn time (seconds)", "sv_sandswep_bullet_tracer_time", 0.5, 15, 1)
        panel:NumSlider("Show bullet paths (debug)", "sv_sandswep_ballistics_debug", 0, 3, 0)
        panel:ControlHelp("0: off, 1: paths only, 2: paths with short labels, 3: paths with full numbers")
        panel:NumSlider("Keep bullet paths for (seconds)", "sv_sandswep_ballistics_debug_time", 1, 600, 0)

        ResetButton(panel, {"sv_sandswep_ballistics", "sv_sandswep_ballistics_gravity",
            "sv_sandswep_penetration", "sv_sandswep_penetration_mult", "sv_sandswep_penetration_max", "sv_sandswep_ricochet",
            "sv_sandswep_bullet_tracer_time", "sv_sandswep_ballistics_debug", "sv_sandswep_ballistics_debug_time"})
    end)

    spawnmenu.AddToolMenuOption("Options", CATEGORY, "sandswep_developer", "Developer", "", "", function(panel)
        panel:ClearControls()
        panel:Button("Reload base", "sandswep_reloadbase")
        panel:Button("Profile for 30 seconds", "sandswep_profile", "30")
        panel:Button("Sight editor", "sandswep_sighteditor")
        panel:Button("Hand editor", "sandswep_handeditor")
        panel:Button("Attachment editor", "sandswep_atteditor")
        panel:Button("Print pose parameters", "sandswep_posedebug")
        panel:Button("Scope image preview", "sandswep_pipdebug")
        panel:Button("Test casing", "sandswep_testshell")
        panel:CheckBox("Freeze viewmodel", "cl_sandswep_debug_freezevm")
        SequenceStepper(panel)
    end)
end)
