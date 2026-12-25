AddCSLuaFile()

SandSwep = SandSwep or {}

function SandSwep.AddSound(name, paths, opts)
    opts = opts or {}

    sound.Add({
        name    = name,
        channel = opts.channel or CHAN_AUTO,
        volume  = opts.volume or 1,
        level   = opts.level or 75,
        pitch   = opts.pitch or { 95, 105 },
        sound   = paths,
    })

    return name
end

local handleIn, handleOut = {}, {}
for i = 1, 6 do
    handleIn[i] = string.format("sandstorm/shared/foley/ads_in_%02d.ogg", i)
    handleOut[i] = string.format("sandstorm/shared/foley/ads_out_%02d.ogg", i)
end

SandSwep.AddSound("SandSwep.Foley",      handleIn,  { volume = 0.5, level = 60, pitch = { 98, 102 } })
SandSwep.AddSound("SandSwep.FoleyLight", handleOut, { volume = 0.35, level = 55, pitch = { 98, 102 } })
SandSwep.AddSound("SandSwep.ADS.RifleIn", { "sandstorm/shared/foley/ads_in_01.ogg", "sandstorm/shared/foley/ads_in_02.ogg", "sandstorm/shared/foley/ads_in_03.ogg", "sandstorm/shared/foley/ads_in_04.ogg", "sandstorm/shared/foley/ads_in_05.ogg", "sandstorm/shared/foley/ads_in_06.ogg" }, { volume = 0.71, level = 60, pitch = { 98, 102 } })
SandSwep.AddSound("SandSwep.ADS.RifleOut", { "sandstorm/shared/foley/ads_out_01.ogg", "sandstorm/shared/foley/ads_out_02.ogg", "sandstorm/shared/foley/ads_out_03.ogg", "sandstorm/shared/foley/ads_out_04.ogg", "sandstorm/shared/foley/ads_out_05.ogg", "sandstorm/shared/foley/ads_out_06.ogg" }, { volume = 0.71, level = 60, pitch = { 98, 102 } })
SandSwep.AddSound("SandSwep.ADS.SidearmIn", { "sandstorm/shared/foley/ads_in_sidearm_01.ogg", "sandstorm/shared/foley/ads_in_sidearm_02.ogg", "sandstorm/shared/foley/ads_in_sidearm_03.ogg", "sandstorm/shared/foley/ads_in_sidearm_04.ogg", "sandstorm/shared/foley/ads_in_sidearm_05.ogg", "sandstorm/shared/foley/ads_in_sidearm_06.ogg" }, { volume = 0.71, level = 60, pitch = { 98, 102 } })
SandSwep.AddSound("SandSwep.ADS.SidearmOut", { "sandstorm/shared/foley/ads_out_sidearm_01.ogg", "sandstorm/shared/foley/ads_out_sidearm_02.ogg", "sandstorm/shared/foley/ads_out_sidearm_03.ogg", "sandstorm/shared/foley/ads_out_sidearm_04.ogg", "sandstorm/shared/foley/ads_out_sidearm_05.ogg", "sandstorm/shared/foley/ads_out_sidearm_06.ogg" }, { volume = 0.71, level = 60, pitch = { 98, 102 } })
SandSwep.AddSound("SandSwep.Dry.Rifle", { "sandstorm/shared/foley/rifle_dry_fire_01.ogg", "sandstorm/shared/foley/rifle_dry_fire_02.ogg", "sandstorm/shared/foley/rifle_dry_fire_03.ogg" }, { volume = 0.7, level = 60, channel = CHAN_ITEM })
SandSwep.AddSound("SandSwep.Dry.Carbine", { "sandstorm/shared/foley/carbine_dry_fire_01.ogg", "sandstorm/shared/foley/carbine_dry_fire_02.ogg", "sandstorm/shared/foley/carbine_dry_fire_03.ogg" }, { volume = 0.7, level = 60, channel = CHAN_ITEM })
SandSwep.AddSound("SandSwep.Dry.LMG", { "sandstorm/shared/foley/lmg_dry_fire_01.ogg", "sandstorm/shared/foley/lmg_dry_fire_02.ogg", "sandstorm/shared/foley/lmg_dry_fire_03.ogg" }, { volume = 0.7, level = 60, channel = CHAN_ITEM })
SandSwep.AddSound("SandSwep.Dry.Pistol", { "sandstorm/shared/foley/pistol_dry_fire_01.ogg", "sandstorm/shared/foley/pistol_dry_fire_02.ogg", "sandstorm/shared/foley/pistol_dry_fire_03.ogg" }, { volume = 0.7, level = 60, channel = CHAN_ITEM })
SandSwep.AddSound("SandSwep.Dry.SMG", { "sandstorm/shared/foley/smg_dry_fire_01.ogg", "sandstorm/shared/foley/smg_dry_fire_02.ogg", "sandstorm/shared/foley/smg_dry_fire_03.ogg" }, { volume = 0.7, level = 60, channel = CHAN_ITEM })
SandSwep.AddSound("SandSwep.Dry.Launcher", { "sandstorm/shared/foley/launcher_dry_fire_01.ogg", "sandstorm/shared/foley/launcher_dry_fire_02.ogg", "sandstorm/shared/foley/launcher_dry_fire_03.ogg" }, { volume = 0.7, level = 60, channel = CHAN_ITEM })
SandSwep.AddSound("SandSwep.LowAmmo", "weapons/pistol/pistol_empty.wav",
    { volume = 0.35, level = 60, pitch = 100 })

local function BulletBy(place, set, count)
    local paths = {}
    for i = 1, count do
        paths[i] = string.format("sandstorm/shared/bulletby/%s_supersonic_bulletby%s_%02d.ogg", place, set, i)
    end

    return paths
end

for _, place in ipairs({ "indoor", "outdoor" }) do
    local crack = BulletBy(place, "", 10)
    table.Add(crack, BulletBy(place, "_alt", 12))
    table.Add(crack, BulletBy(place, "_whizz", 10))
    table.Add(crack, BulletBy(place, "_alt_whizz", 12))

    SandSwep.AddSound("SandSwep.BulletBy." .. place, crack, { level = 75, pitch = { 96, 104 }, channel = CHAN_STATIC })
end

SandSwep.AddSound("SandSwep.Resupply", { "sandstorm/shared/supply/resupply_01.ogg", "sandstorm/shared/supply/resupply_02.ogg", "sandstorm/shared/supply/resupply_03.ogg", "sandstorm/shared/supply/resupply_04.ogg" }, { level = 70, pitch = { 98, 102 } })
SandSwep.AddSound("SandSwep.LoadoutStart", "sandstorm/shared/supply/loadout_start.ogg", { level = 70, pitch = 100, channel = CHAN_ITEM })
SandSwep.AddSound("SandSwep.LoadoutEnd", "sandstorm/shared/supply/loadout_end.ogg", { level = 70, pitch = 100, channel = CHAN_ITEM })
