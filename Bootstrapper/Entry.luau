-- Runtime entry for the standalone Bootstrapper V5.6 bundle.
local Installer = require("Installer")
local GUI = require("GUI")
local RELEASE_TAG = "hub-v2.24.5"
local RELEASE_MANIFEST_URL = "https://raw.githubusercontent.com/Jkrouz1/Jkrouzt-Hub-V2/refs/tags/" .. RELEASE_TAG .. "/release-manifest.json"
local installer = Installer.new({ manifestUrl = RELEASE_MANIFEST_URL, tag = RELEASE_TAG, root = "Jkrouzt" })

local function execute(kind, controller, token)
    controller:SpawnProtected("Installation", function()
        local ok, err = installer:run(kind, function(state, fraction, message)
            if not controller:IsOperationCurrent(token) then return end
            if state == "Verifying" or state == "Staging" or state == "Committing" then
                local current = controller:GetLifecycleState()
                if current ~= state then controller:TransitionLifecycle(state, message) end
            end
            controller:SetProgress(fraction, message, state:upper())
        end)
        if not controller:IsOperationCurrent(token) then return end
        if ok then
            controller:FinishOperation(true, kind .. " completed")
            controller:CompleteInstall(installer.releases:getInstalledVersion() or "2.24.5")
        else
            controller:FinishOperation(false, err or "operation failed")
            controller:ReportError(kind == "install" and "Installation failed" or "Update failed", err, function(uiController, retryToken)
                execute(kind, uiController, retryToken)
            end, false)
        end
    end)
end

local function retryReleaseCheck(controller, token)
    controller:SpawnProtected("Release check retry", function()
        local checked, err = installer:check()
        if not controller:IsOperationCurrent(token) then return end
        if not checked then
            controller:FinishOperation(false, err or "release check failed")
            controller:ReportError("Release check failed", err, retryReleaseCheck, false)
            return
        end
        controller:SetVersions(checked.installedVersion or "Not installed", checked.latestVersion)
        if checked.state == "FreshInstall" then
            execute("install", controller, token)
        elseif checked.state == "UpdateAvailable" then
            execute("update", controller, token)
        else
            controller:FinishOperation(false, "The installed release is already current or newer")
            controller:TransitionLifecycle("CheckingEnvironment", "release check recovered")
            controller:TransitionLifecycle("CheckingInstallation", "installed version confirmed")
            controller:TransitionLifecycle("Installed", "no update required")
            controller:SetState("Installed")
        end
    end)
end

local status, checkError = installer:check()
local initial = "Fresh"
local currentVersion, latestVersion = "Not installed", "2.24.5"
if status then
    currentVersion = status.installedVersion or "Not installed"
    latestVersion = status.latestVersion
    if status.state == "Installed" then initial = "Installed"
    elseif status.state == "UpdateAvailable" then initial = "Update" end
end

local ui = GUI({
    InitialState = initial,
    CurrentVersion = currentVersion,
    LatestVersion = latestVersion,
    RequireHttpForLiveMode = true,
    RequireFilesystemForLiveMode = true,
    RequireHashForLiveMode = true,
})
ui.OnInstallRequested = function(controller, token) execute("install", controller, token) end
ui.OnUpdateRequested = function(controller, token) execute("update", controller, token) end
ui.OnClose = function() installer:cancel() end

if not status then
    ui:ReportError("Release check failed", checkError or "Unable to retrieve the release manifest.", retryReleaseCheck, false)
else
    ui:Log("INFO", "Bootstrapper", "Live installer connected; release " .. latestVersion)
end
return ui
