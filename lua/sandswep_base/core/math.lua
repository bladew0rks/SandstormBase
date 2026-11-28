SandSwep = SandSwep or {}

local MATH = {}
SandSwep.Math = MATH

local lib = rtxlib

MATH.Clamp01 = lib.math.Clamp01
MATH.Smoothstep = lib.math.Smoothstep
MATH.Smoothstep01 = lib.math.Smoothstep01
MATH.Unit = lib.math.Unit
MATH.RotateXYZ = lib.math.RotateXYZ
MATH.TurnMatrix = lib.math.TurnMatrix
MATH.ReadMatrix = lib.math.ReadMatrix
MATH.CopyMatrix = lib.math.CopyMatrix
MATH.MulMatrix = lib.math.MulMatrix
MATH.InvMulMatrix = lib.math.InvMulMatrix
MATH.QuatRot = lib.math.QuatRot
MATH.RotMul = lib.math.RotMul
MATH.BetweenRot = lib.math.BetweenRot
MATH.BlendMatrix = lib.math.BlendMatrix

MATH.Lerp = lib.ease.Lerp
MATH.Damp = lib.ease.Damp
MATH.DampFactor = lib.ease.DampFactor

MATH.QuatDot = lib.quat.Dot
MATH.QuatNormalize = lib.quat.Normalize
MATH.QuatMul = lib.quat.Mul
MATH.QuatInverse = lib.quat.Inverse
MATH.QuatAxisAngle = lib.quat.AxisAngle
MATH.QuatToAxisAngle = lib.quat.ToAxisAngle
MATH.QuatRotate = lib.quat.Rotate
MATH.QuatSlerp = lib.quat.Slerp
MATH.QuatNlerp = lib.quat.Nlerp
MATH.QuatAngle = lib.quat.Angle
MATH.QuatFromRotation = lib.quat.FromRotation
MATH.QuatFromMatrix = lib.quat.FromMatrix
MATH.QuatToRotation = lib.quat.ToRotation
MATH.QuatToMatrix = lib.quat.ToMatrix
MATH.QuatFromAngles = lib.quat.FromAngles
MATH.QuatToAngles = lib.quat.ToAngles
MATH.QuatLookRotation = lib.quat.LookRotation
MATH.QuatLog = lib.quat.Log
MATH.QuatExp = lib.quat.Exp
MATH.QuatPow = lib.quat.Pow
MATH.QuatDifference = lib.quat.Difference
MATH.QuatToRotationVector = lib.quat.ToRotationVector
MATH.QuatAngularVelocity = lib.quat.AngularVelocity
MATH.QuatIntegrate = lib.quat.Integrate
MATH.Quaternion = lib.Quaternion

MATH.CopyBone = lib.bone.Copy
