local FLAGS = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY)

CreateConVar("sv_sandswep_recoil_mult", "1", FLAGS, "Recoil multiplier for all weapons", 0, 10)
CreateConVar("sv_sandswep_crouch_recoil", "0.75", FLAGS, "Recoil multiplier while crouched (1 = no reduction)", 0, 1)
CreateConVar("sv_sandswep_freeaim", "1", FLAGS, "Free aim: the gun moves inside an aim cone before the camera follows", 0, 1)
CreateConVar("sv_sandswep_freeaim_scale", "1", FLAGS, "Free aim cone size", 0, 3)
CreateConVar("sv_sandswep_damage_mult", "1", FLAGS, "Bullet damage multiplier for all weapons", 0, 10)
CreateConVar("sv_sandswep_barrelbullets", "1", FLAGS, "Bullets from the barrel", 0, 1)
CreateConVar("sv_sandswep_reload_speed", "1", FLAGS, "Reload speed multiplier for all weapons", 0.1, 5)
CreateConVar("sv_sandswep_sprint_reload", "0", FLAGS, "Keep reloading when a sprint starts (0 = sprinting cancels the reload)", 0, 1)
CreateConVar("sv_sandswep_block_flashlight", "0", FLAGS, "Block the suit flashlight when the weapon has no laser or light attached", 0, 1)
CreateConVar("sv_sandswep_manual_cycle", "0", FLAGS, "Bolt and pump guns wait for a key press before they chamber the next round", 0, 1)
CreateConVar("sv_sandswep_hearing_loss", "1", FLAGS, "Firing very loud guns quickly without a bipod makes nearby ears ring", 0, 1)
CreateConVar("sv_sandswep_first_draw", "1", FLAGS, "Play the first draw animation the first time a weapon is equipped (0 = always the normal draw)", 0, 1)
CreateConVar("sv_sandswep_magazines", "1", FLAGS, "Track individual magazines (0 = spare rounds pool into full mags; quick reloads still drop the old mag)", 0, 1)

CreateConVar("sv_sandswep_malfunctions", "1", FLAGS, "Malfunction chance multiplier for weapons that support malfunctions (0 = off)", 0, 100)
CreateConVar("sv_sandswep_durability_wear", "1", FLAGS, "Durability lost per shot multiplier (0 = weapons never wear)", 0, 100)
CreateConVar("sv_sandswep_durability_start", "100", FLAGS, "Durability of newly spawned weapons that support malfunctions, in percent", 1, 100)

CreateConVar("sv_sandswep_ballistics", "1", FLAGS, "Bullets have travel time and drop (0 = instant hitscan)", 0, 1)
CreateConVar("sv_sandswep_penetration", "1", FLAGS, "Bullets go through walls, props and bodies", 0, 1)
CreateConVar("sv_sandswep_ballistics_gravity", "1", FLAGS, "Bullet drop multiplier", 0, 5)
CreateConVar("sv_sandswep_penetration_mult", "1", FLAGS, "Multiplies how far bullets get through walls and bodies", 0, 5)
CreateConVar("sv_sandswep_penetration_max", "3", FLAGS, "Most surfaces one bullet can go through", 0, 10)
CreateConVar("sv_sandswep_ricochet", "1", FLAGS, "Multiplies how likely bullets are to ricochet off hard surfaces (0 = never)", 0, 3)
CreateConVar("sv_sandswep_bullet_tracer_time", "6", FLAGS, "Seconds a tracer burns before it goes out", 0.5, 15)
CreateConVar("sv_sandswep_ballistics_debug", "0", FLAGS, "Bullet debug drawing: 1 paths, 2 short labels, 3 full labels", 0, 3)
CreateConVar("sv_sandswep_ballistics_debug_time", "60", FLAGS, "Seconds the bullet debug drawing stays visible", 1, 600)

CreateConVar("sv_sandswep_shotgun_breach", "1", FLAGS, "Shotguns blow doors off their hinges at close range", 0, 1)
CreateConVar("sv_sandswep_explosive_breach", "1", FLAGS, "SandSwep explosives blow doors off their hinges", 0, 1)
CreateConVar("sv_sandswep_breach_respawn", "30", FLAGS, "Seconds until a breached door respawns (0 = never)", 0, 600)
CreateConVar("sv_sandswep_vehicle_damage", "1", FLAGS, "Multiplies launcher damage to vehicles and helicopters", 0, 10)
CreateConVar("sv_sandswep_resupply_mags", "3", FLAGS, "Magazines the ammo box and the resupply crate give per use", 1, 20)
CreateConVar("sv_sandswep_ammobox_uses", "1", FLAGS, "How many times an ammo box can be used before it is gone", 1, 100)
CreateConVar("sv_sandswep_session_loadouts", "1", FLAGS, "Remember each player's attachments per weapon until the map changes", 0, 1)
CreateConVar("sv_sandswep_hud", "1", FLAGS, "Allow the Sandstorm HUD", 0, 1)
CreateConVar("sv_sandswep_spawn_presets", "1", FLAGS, "New weapons come with the attachment preset the player picked", 0, 1)

if SERVER then return end

CreateClientConVar("cl_sandswep_hud", "1", true, false, "Sandstorm HUD")
CreateClientConVar("cl_sandswep_hud_yield", "1", true, false, "Hide the Sandstorm HUD when another HUD replaces the default one")
CreateClientConVar("cl_sandswep_hud_health", "1", true, false, "Health and armour bars")
CreateClientConVar("cl_sandswep_hud_show_time", "3", true, false, "Seconds the HUD stays up", 0, 30)
CreateClientConVar("cl_sandswep_hud_show_firemode", "1", true, false, "Show fire mode changes")
CreateClientConVar("cl_sandswep_hud_always", "0", true, false, "Never hide the HUD")
CreateClientConVar("cl_sandswep_hud_scale", "1", true, false, "HUD size multiplier", 0.5, 2)

CreateClientConVar("cl_sandswep_spawnmenu", "1", true, false, "SandSwep weapon tabs in the spawnmenu (spawnmenu_reload to apply)", 0, 1)
CreateClientConVar("cl_sandswep_customize_toggle", "0", true, false, "Press the context menu key to open and close the customization menu", 0, 1)
CreateClientConVar("cl_sandswep_pack_styles", "1", true, false, "Weapon packs may use their own HUD and customization menu", 0, 1)
CreateClientConVar("cl_sandswep_menu_iconcache", "1", true, false, "Draw attachment menu icons from cached images", 0, 1)

CreateClientConVar("cl_sandswep_ads_toggle", "0", true, true, "Toggle aim")
CreateClientConVar("cl_sandswep_doubletap_delay", "0.3", true, true, "Double tap window for binds with the same key in both slots", 0.05, 1)
CreateClientConVar("cl_sandswep_fast_reload", "0", true, true, "Quick reload: 0 = double-tap reload, 1 = always, 2 = when empty", 0, 2)
CreateClientConVar("cl_sandswep_bipod_centered", "0", true, true, "Centred bipod hold")

CreateClientConVar("cl_sandswep_key_tactical", "", true, false, "Laser / light key (empty = flashlight bind)")
CreateClientConVar("cl_sandswep_tacmenu_hold", "0.22", true, false, "Hold time for the laser / light menu", 0.05, 1)

CreateClientConVar("cl_sandswep_fovkick", "1", true, false, "Camera FOV kick when firing while aiming", 0, 3)
CreateClientConVar("cl_sandswep_ads_sens", "1", true, false, "Aim sensitivity", 0.1, 2)
CreateClientConVar("cl_sandswep_scope_sens", "1", true, false, "Scope sensitivity", 0.1, 2)
CreateClientConVar("cl_sandswep_scope_sens_match", "0.5", true, false, "Scope zoom compensation (0-1)", 0, 1)
CreateClientConVar("cl_sandswep_debug_zoom", "0", false, false, "Debug: remove the variable zoom limit", 0, 1)

CreateClientConVar("cl_sandswep_sightdev", "0", false, false, "Sight editor mode")
CreateClientConVar("cl_sandswep_bob", "1", true, false, "Walk bob", 0, 3)
CreateClientConVar("cl_sandswep_breath", "1", true, false, "Idle breathing", 0, 3)
CreateClientConVar("cl_sandswep_debug_freezevm", "0", false, false, "Freeze the viewmodel", 0, 1)
CreateClientConVar("cl_sandswep_deadzone_recenter", "0", true, false, "Free aim recentre speed", 0, 20)
CreateClientConVar("cl_sandswep_crosshair", "1", true, false, "Aim dot")
CreateClientConVar("cl_sandswep_hide_crosshair", "1", true, false, "Hide the default crosshair on SandSwep weapons")
CreateClientConVar("cl_sandswep_vmfov", "0", true, false, "Viewmodel FOV offset (hip)", -30, 40)
CreateClientConVar("cl_sandswep_vmfov_aim", "0", true, false, "Keep the viewmodel FOV offset while aiming", 0, 1)
CreateClientConVar("cl_sandswep_vm_offset_x", "0", true, false, "Viewmodel offset right (hip)", -10, 10)
CreateClientConVar("cl_sandswep_vm_offset_y", "0", true, false, "Viewmodel offset forward (hip)", -10, 10)
CreateClientConVar("cl_sandswep_vm_offset_z", "0", true, false, "Viewmodel offset up (hip)", -10, 10)
CreateClientConVar("cl_sandswep_sprintcam", "1", true, false, "Sprint sway", 0, 3)
CreateClientConVar("cl_sandswep_cameraanim", "1", true, false, "Animation camera", 0, 3)
CreateClientConVar("cl_sandswep_sway", "1", true, false, "Viewmodel sway when turning (free aim off)", 0, 3)
CreateClientConVar("cl_sandswep_sway_invert", "0", true, false, "Turn sway leads the turn instead of trailing it", 0, 1)

CreateClientConVar("cl_sandswep_scope_resolution", "0.75", true, false, "Scope resolution (fraction of screen height)", 0.25, 1)
CreateClientConVar("cl_sandswep_debug_reticle", "0", false, false, "Debug: print reticle model sizing once a second", 0, 1)
CreateClientConVar("cl_sandswep_envtint", "1", true, false, "Strength of weapon reflections (they also follow the light level around you)", 0, 4)
CreateClientConVar("cl_sandswep_muzzlefx_light", "1", true, false, "Muzzle flash dynamic light", 0, 1)
CreateClientConVar("cl_sandswep_light_shadows", "1", true, false, "Weapon lights cast shadows", 0, 1)

CreateClientConVar("cl_sandswep_shells", "1", true, false, "Casings", 0, 1)
CreateClientConVar("cl_sandswep_shell_life", "15", true, false, "Casing lifetime (s)", 0, 120)
CreateClientConVar("cl_sandswep_magdrop", "1", true, false, "Quick reloads drop the mag", 0, 1)
CreateClientConVar("cl_sandswep_magdrop_life", "30", true, false, "Dropped mag lifetime (s)", 1, 300)

CreateClientConVar("cl_sandswep_handtarget_debug", "0", false, false, "Show hand target IK state", 0, 1)
CreateClientConVar("cl_sandswep_handtarget_elbow", "0", false, false, "How far the elbow swings to follow the hand target's direction", 0, 1)
CreateClientConVar("cl_sandswep_handtarget", "1", false, false, "Move the left hand onto foregrips and handguards", 0, 1)
CreateClientConVar("cl_sandswep_zoomhand", "1", true, false, "Left hand turns the zoom ring of supported variable scopes", 0, 1)
CreateClientConVar("cl_sandswep_zoomhand_strokes", "1", false, false, "Zoom hand turns the ring in wrist strokes; the zoom only moves while the hand turns and stands still during a regrip (0 = whole range in one wrist turn)", 0, 1)

CreateClientConVar("cl_sandswep_debug_seqstep", "0", false, false, "Hold the viewmodel on a chosen sequence frame (needs developer 1)", 0, 1)
CreateClientConVar("cl_sandswep_debug_seq", "", false, false, "Sequence held by the sequence stepper")
CreateClientConVar("cl_sandswep_debug_frame", "0", false, false, "Frame held by the sequence stepper", 0, 10000)

SandSwep.KeyBinds = {}

local function KeyConVar(name, default, help)
    CreateClientConVar("cl_sandswep_key_" .. name, default, true, false, help)
    CreateClientConVar("cl_sandswep_keycode_" .. name, "0", false, true, "internal: key code for cl_sandswep_key_" .. name)
    table.insert(SandSwep.KeyBinds, name)
end

for _, entry in ipairs({
    { "firemode", "x", "Fire mode key" },
    { "safety", "b", "Safety key" },
    { "melee", "mouse3", "Melee key" },
    { "gl", "g", "Grenade launcher key" },
    { "bipod", "h", "Bipod key" },
    { "pointaim", "mouse4", "Point aim key (while aiming)" },
    { "inspect", "l", "Inspect key (checks and clears a malfunction when jammed)" },
    { "chambercheck", "k", "Chamber check key" },
    { "firemodecheck", "j", "Fire mode check key" },
    { "rechamber", "", "Rechamber key for manual rechambering (empty = reload key)" },
}) do
    KeyConVar(entry[1], entry[2], entry[3])
    KeyConVar(entry[1] .. "2", "", entry[3] .. ", second slot (same key = double tap, other key = combo)")
end

CreateClientConVar("sandswep_tpik", "1", true, false, "Show the real viewmodel animations on player models in third person", 0, 1)
CreateClientConVar("sandswep_tpik_others", "1", true, false, "Apply to other players", 0, 1)
CreateClientConVar("sandswep_tpik_distance", "2048", true, false, "Other players past this distance use the plain world model, 0 = no limit", 0, 16384)
CreateClientConVar("sandswep_tpik_effects", "1", true, false, "Third person muzzle flashes come off the animated gun", 0, 1)
CreateClientConVar("sandswep_tpik_shells", "0", true, false, "Shell casings fly out of your gun in third person", 0, 1)
CreateClientConVar("sandswep_tpik_lod_distance", "768", true, false, "Other players past this distance solve their arms less often, 0 = off", 0, 16384)
CreateClientConVar("sandswep_tpik_mesh_lod1", "512", true, false, "Gun models switch to the half detail mesh past this distance, 0 = off", 0, 16384)
CreateClientConVar("sandswep_tpik_mesh_lod2", "1024", true, false, "Gun models switch to the low detail mesh past this distance, 0 = off", 0, 16384)
CreateClientConVar("cl_sandswep_tpik_ulna_twist", "0.5", true, false, "Share of the hand roll carried by the forearm twist bone", 0, 1)
