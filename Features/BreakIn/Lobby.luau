-- Features/BreakIn/Lobby: lobby (PlaceId 3851622790) role registration, integrated from the reference script.
local ctx = ...
local S = ctx.Require("Features/BreakIn/Shared")

local roleNames = {}
for _, role in ipairs(S.ROLES) do roleNames[#roleNames + 1] = role.name end

local function applyCharacterRole()
    local role = S.State("settings.breakin.lobby.role", "Bat")
    local kid = S.State("settings.breakin.lobby.kidBody", false) == true
    local skin = S.State("settings.breakin.lobby.roleSkin", false) == true
    if S.Fire("MakeRole", role, kid, skin) then S.Notify("Role: " .. tostring(role), "Success") end
end

local function applyWeaponRole()
    local weapon = S.State("settings.breakin.lobby.weapon", "Gun")
    local skin = S.State("settings.breakin.lobby.weaponSkin", false) == true
    if S.Fire("OutsideRole", weapon, skin) then S.Notify("Weapon: " .. tostring(weapon), "Success") end
end

local controls = {
    { Caption = "Registered role", Control = "Dropdown", StatePath = "settings.breakin.lobby.role", Value = "Bat", Options = roleNames, Width = 180,
        OnChanged = function(name)
            for _, role in ipairs(S.ROLES) do
                if role.name == name and S.Runtime then
                    -- The kid body style follows the role by default; it can still be changed afterwards.
                    pcall(function() S.Runtime.State:Set("settings.breakin.lobby.kidBody", role.kid) end)
                    break
                end
            end
        end },
    { Caption = "Kid body style", Control = "Toggle", StatePath = "settings.breakin.lobby.kidBody", Value = false },
    { Caption = "Role skin active", Control = "Toggle", StatePath = "settings.breakin.lobby.roleSkin", Value = false },
    S.Button("Character role", "APPLY CHARACTER ROLE", applyCharacterRole, 175),
    { Caption = "Registered weapon", Control = "Dropdown", StatePath = "settings.breakin.lobby.weapon", Value = "Gun", Options = S.OUTSIDE_ROLES, Width = 180 },
    { Caption = "Weapon skin active", Control = "Toggle", StatePath = "settings.breakin.lobby.weaponSkin", Value = false },
    S.Button("Weapon role", "APPLY WEAPON ROLE", applyWeaponRole, 160),
}

return {
    {
        Name = "BreakInLobbyRoles",
        Description = "Lobby role registration: character role with kid body and skin options, plus weapon role",
        Category = "Break In", Type = "Feature", DefaultState = false,
        UI = { Control = "Group", Title = "Lobby Roles", Collapsible = true, Collapsed = false, Gap = 5, Width = 245, Controls = controls },
        Init = function(env) S.SetRuntime(env.Jkrouzt) end,
    },
}
