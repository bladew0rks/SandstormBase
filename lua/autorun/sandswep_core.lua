AddCSLuaFile()
AddCSLuaFile("sandswep_base/vendor/rtxlib/init.lua")
AddCSLuaFile("sandswep_base/core/math.lua")

include("sandswep_base/vendor/rtxlib/init.lua")

SandSwep = SandSwep or {}
include("sandswep_base/core/math.lua")

SandSwep.VisualFrameTime = rtxlib.ease.Delta
