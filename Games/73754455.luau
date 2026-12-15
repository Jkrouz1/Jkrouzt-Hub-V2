-- SATKIA experience pack with exact PlaceId feature profiles.
-- A shared UniverseId does not imply that every place supports every feature.
local ctx = ...
local modules = {}
local loadErrors = {}

local PLACE_IDS = {
    Lobby = { [155382109] = true },
    Classic = {
        [2092166489] = true, [5740483929] = true, [3182083477] = true },
    Juggernaut = {
        [4678052190] = true },
    Killer = {
        [2092167559] = true },
    Infection = {
        [1076129670] = true },
}

local PROFILES = {
    Lobby = {
        SATKIAModeAutomationReport = true,
        SATKIABadgeAchiever = true,
    },
    Classic = {
        SATKIAModeAutomationReport = true,
        SATKIASurvivalReport = true,
        SATKIAAdaptiveSurvival = true,
        SATKIARespawnLoadoutRecovery = true,
        SATKIAWorldResourceScan = true,
        SATKIAAdaptiveWorldCollector = true,
        SATKIAStopWorldCollector = true,
        SATKIAKillerESP = true, SATKIAPlayerESP = true, SATKIAWeaponLocator = true,
        SATKIALocalHazardMitigation = true, SATKIAKillerSuppression = true,
        SATKIAZombieMorph = true, SATKIAAutoZombieMorph = true,
        SATKIAGetAllWeapons = true, SATKIAGetSelectedWeapon = true,
        SATKIAAutoGetWeapons = true, SATKIAAutoCollectSkinLoot = true,
        SATKIANavigation = true, SATKIAPackAPunchInspector = true,
        SATKIAHitboxExpander = true,
        SATKIAArea51PersonnelProgress = true,
        SATKIABadgeAchiever = true,
        SATKIAAutoPackAPunchStepwise = true, SATKIAAutoPackAPunchDirect = true,
        SATKIAGetAmmo = true, SATKIAPersonnelRouteAssistant = true,
        SATKIAAdaptiveObjectiveRunner = true,
        SATKIAMissionDirector = true, SATKIAStopMissionDirector = true,
    },
    Juggernaut = {
        SATKIAModeAutomationReport = true, SATKIASurvivalReport = true,
        SATKIAAdaptiveSurvival = true, SATKIARespawnLoadoutRecovery = true,
        SATKIAWorldResourceScan = true,
        SATKIAAdaptiveWorldCollector = true, SATKIAStopWorldCollector = true,
        SATKIAKillerESP = true, SATKIAPlayerESP = true, SATKIAWeaponLocator = true,
        SATKIALocalHazardMitigation = true, SATKIAKillerSuppression = true,
        SATKIAGetAllWeapons = true, SATKIAGetSelectedWeapon = true,
        SATKIAAutoGetWeapons = true, SATKIAAutoCollectSkinLoot = true,
        SATKIANavigation = true, SATKIAPackAPunchInspector = true,
        SATKIAHitboxExpander = true, SATKIARoundRoleInspector = true,
        SATKIABadgeAchiever = true,
    },
    Killer = {
        SATKIAModeAutomationReport = true, SATKIASurvivalReport = true,
        SATKIAAdaptiveSurvival = true, SATKIARespawnLoadoutRecovery = true,
        SATKIAWorldResourceScan = true,
        SATKIAAdaptiveWorldCollector = true, SATKIAStopWorldCollector = true,
        SATKIAKillerESP = true, SATKIAPlayerESP = true, SATKIAWeaponLocator = true,
        SATKIALocalHazardMitigation = true, SATKIAKillerSuppression = true,
        SATKIAGetAllWeapons = true, SATKIAGetSelectedWeapon = true,
        SATKIAAutoGetWeapons = true, SATKIAAutoCollectSkinLoot = true,
        SATKIANavigation = true, SATKIAPackAPunchInspector = true,
        SATKIARoundRoleInspector = true, SATKIABadgeAchiever = true,
    },
    Infection = {
        SATKIAModeAutomationReport = true, SATKIASurvivalReport = true,
        SATKIAAdaptiveSurvival = true, SATKIARespawnLoadoutRecovery = true,
        SATKIAWorldResourceScan = true,
        SATKIAAdaptiveWorldCollector = true, SATKIAStopWorldCollector = true,
        SATKIAKillerESP = true, SATKIAPlayerESP = true, SATKIAWeaponLocator = true,
        SATKIALocalHazardMitigation = true, SATKIAKillerSuppression = true,
        SATKIAGetAllWeapons = true, SATKIAGetSelectedWeapon = true,
        SATKIAAutoGetWeapons = true, SATKIAAutoCollectSkinLoot = true,
        SATKIANavigation = true, SATKIAPackAPunchInspector = true,
        SATKIAHitboxExpander = true, SATKIARoundRoleInspector = true,
        SATKIABadgeAchiever = true,
    },
}

local function resolveProfile(placeId)
    for name, ids in pairs(PLACE_IDS) do
        if ids[placeId] then return name end
    end
    return nil
end

local profile = resolveProfile(game.PlaceId)
if not profile then
    return {
        Name = "Survive and Kill the Killers in Area 51 (unsupported place)",
        Modules = {},
        LoadErrors = { "PlaceId " .. tostring(game.PlaceId) .. " is registered to the universe but has no feature profile." },
    }
end

for _, modulePath in ipairs({ "Features/SATKIA/Gameplay", "Features/SATKIA/WorldStatus", "Features/SATKIA/NativeAutomation", "Features/SATKIA/WorldCollector", "Features/SATKIA/SurvivalAssistant", "Features/SATKIA/RespawnRecovery", "Features/SATKIA/ModeAutomation" }) do
    local ok, result = ctx.TryRequire(modulePath)
    if ok and type(result) == "table" then
        for _, definition in ipairs(result) do
            if PROFILES[profile][definition.Name] then
                definition.PlaceProfile = profile
                modules[#modules + 1] = definition
            end
        end
    else
        loadErrors[#loadErrors + 1] = modulePath .. " failed to load: " .. tostring(result)
    end
end

return {
    Name = "Survive and Kill the Killers in Area 51 — " .. profile .. " Profile",
    Profile = profile,
    Modules = modules,
    LoadErrors = loadErrors,
}
