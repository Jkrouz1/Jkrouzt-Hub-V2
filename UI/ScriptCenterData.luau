-- UI/ScriptCenterData: curated catalog taxonomy and Script Center configuration.
-- Search results are discovery metadata, never trusted executable code.
local Data = {
    Version = "2.0",
    -- Script Gallery: owner-curated, immediately runnable scripts only. Grid layout only.
    -- Add an entry only after its exact source has been reviewed. Nothing here is a placeholder.
    -- Entry fields: { Id, Title, Description, Category, Source (required to be runnable), AccentColor (Color3, optional), Game (optional) }
    Gallery = {
        {
            Id = "jkrouzt_hub_v1",
            Title = "Jkrouzt Hub V1",
            Description = "The original Jkrouzt Hub release.",
            Category = "JKROUZT ORIGINAL",
            Creator = "Jkrouzt",
            OriginLabel = "DEFAULT FROM JKROUZT",
            ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/jkrouztv1.png",
            Source = "loadstring(game:HttpGet('https://raw.githubusercontent.com/Jkrouz1/Jkrouzt-Hub-BETA-/refs/heads/main/499f0210-f2f6-4ff2-bfc1-41828b1344b3.luau'))()",
        },
    },
    -- Seed folders for a fresh Script Library. Users can add, rename and delete folders; Uncategorized always exists.
    Library = {
        { Id = "admin", Name = "Admin", Description = "Administrative utilities and command interfaces.", Examples = { "Infinite Yield" }, Trust = "Review required" },
        { Id = "gui", Name = "GUI", Description = "Inspection and interface utilities.", Examples = { "Dex Explorer" }, Trust = "Review required" },
        { Id = "hub", Name = "Hub", Description = "Curated multi-feature hubs.", Examples = { "Redz Hub" }, Trust = "Review required" },
        { Id = "fe", Name = "FE", Description = "Server-replicated features only where the experience legitimately supports them.", Examples = {}, Trust = "Compatibility and permission review" },
        { Id = "fd", Name = "FD", Description = "Client-only visual or filtered utilities; no claim of server-side effect.", Examples = {}, Trust = "Client-side only" },
    },
    -- Owner-supplied default Library entries. SeedId is persisted separately so a user can remove
    -- one permanently without it being re-added on every launch. External sources remain unverified.
    LibraryDefaults = {
        { SeedId = "dhika_infinite_yield", Id = "dhika_infinite_yield", Title = "Infinite Yield", Source = 'loadstring(game:HttpGet("https://raw.githubusercontent.com/EdgeIY/infiniteyield/master/source"))()', Provider = "Default from Jkrouzt", Creator = "Edge (Infinite Yield team)", CreatorProfile = "https://github.com/EdgeIY", Game = "Universal", Category = "Admin", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "External source · review before running", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/infinite_yield.png" },
        { SeedId = "dhika_sirius", Id = "dhika_sirius", Title = "Sirius", Source = 'loadstring(game:HttpGet("https://sirius.menu/script"))()', Provider = "Default from Jkrouzt", Creator = "Sirius team", CreatorProfile = "https://github.com/SiriusSoftwareLtd", Game = "Universal", Category = "Hub", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "External source · review before running", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/sirius.png" },
        { SeedId = "dhika_owlhub", Id = "dhika_owlhub", Title = "Owl Hub", Source = 'loadstring(game:HttpGet("https://raw.githubusercontent.com/CriShoux/OwlHub/master/OwlHub.txt"))()', Provider = "Default from Jkrouzt", Creator = "Google Chrome & CriShoux", CreatorProfile = "https://github.com/CriShoux/OwlHub", Game = "Universal", Category = "Hub", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "External source · review before running", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/owl_hub.png" },
        { SeedId = "jkrouzt_yarhm", Id = "jkrouzt_yarhm", Title = "YARHM", Source = 'loadstring(game:HttpGet("https://scriptblox.com/raw/Universal-Script-YARHM-12403"))()', Provider = "Default from Jkrouzt", Creator = "Aetherion", Game = "Universal · MM2 · Flee the Facility · Forsaken", Category = "Hub", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "External source · review before running", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/yarhm.png" },
        { SeedId = "dhika_delta_keyboard", Id = "dhika_delta_keyboard", Title = "Delta Keyboard", Source = 'loadstring(game:HttpGet("https://raw.githubusercontent.com/AZYsGithub/Delta-Scripts/refs/heads/main/MobileKeyboard.txt", true))()', Provider = "Default from Jkrouzt", Creator = "Lxnny & Chillz (Delta Team)", Game = "Universal · Mobile", Category = "GUI", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "External source · review before running", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/delta_keyboard.png" },
        { SeedId = "dhika_dex_plus_plus", Id = "dhika_dex_plus_plus", Title = "Dex++", Source = 'loadstring(game:HttpGet("https://github.com/AZYsGithub/DexPlusPlus/releases/latest/download/out.lua"))()', Provider = "Default from Jkrouzt", Creator = "AZYsGithub", CreatorProfile = "https://github.com/AZYsGithub/DexPlusPlus", Game = "Universal", Category = "GUI", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "External source · review before running", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/dex_plus_plus.png" },
        { SeedId = "dhika_cobalt", Id = "dhika_cobalt", Title = "Cobalt", Source = 'loadstring(game:HttpGet("https://gitlab.com/upio/cobalt/-/releases/permalink/latest/downloads/Cobalt.luau"))()', Provider = "Default from Jkrouzt", Creator = "upio", CreatorProfile = "https://gitlab.com/upio", Game = "Universal", Category = "GUI", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "External source · review before running", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/cobalt.png" },
        { SeedId = "dhika_uai", Id = "dhika_uai", Title = "UAI", Source = 'loadstring(game:HttpGet("https://raw.githubusercontent.com/Project-Ptolemy/ProjectUAI/main/dist/uai.lua"))()', Provider = "Default from Jkrouzt", Creator = "Project Ptolemy", CreatorProfile = "https://github.com/Project-Ptolemy", Game = "Universal", Category = "GUI", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "External source · review before running", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/uai.png" },
        { SeedId = "dhika_dropkick", Id = "dhika_dropkick", Title = "Dropkick", Source = 'loadstring(game:HttpGet("https://raw.githubusercontent.com/platinww/CrustyMain/refs/heads/main/universal/DropKick.lua"))()', Provider = "Default from Jkrouzt", Creator = "platinww", CreatorProfile = "https://github.com/platinww", Game = "Universal", Category = "FE", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "Experience-dependent · external source", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/dropkick.png" },
        { SeedId = "dhika_emote_gui", Id = "dhika_emote_gui", Title = "Emote GUI", Source = 'loadstring(game:HttpGet("https://raw.githubusercontent.com/7yd7/Hub/refs/heads/Branch/GUIS/Emotes.lua"))()', Provider = "Default from Jkrouzt", Creator = "7yd7", CreatorProfile = "https://github.com/7yd7", Game = "Universal", Category = "FE", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "External source · review before running", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/emote_gui.png" },
        { SeedId = "dhika_star_glitcher", Id = "dhika_star_glitcher", Title = "Star Glitcher", Source = 'loadstring(game:HttpGet("https://scriptblox.com/raw/Universal-Script-Star-glitcher-by-Black-Hat-63129"))()', Provider = "Default from Jkrouzt", Creator = "White_hat", SourceReference = "https://scriptblox.com/script/Universal-Script-Star-glitcher-by-Black-Hat-63129", Game = "Universal", Category = "FE", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "External ScriptBlox source · inspect before running", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/star_glitcher.png" },
        { SeedId = "dhika_spectrum_glitcher", Id = "dhika_spectrum_glitcher", Title = "Spectrum Glitcher (Modified)", Source = 'loadstring(game:HttpGet("https://raw.githubusercontent.com/Jkrouz1/Fd/refs/heads/main/Spectrum%20Glitcher.txt"))()', Provider = "Default from Jkrouzt", Creator = "Lvnaware", OriginalConcept = "Birdmaid", ModifiedBy = "Jkrouzt", Game = "Universal", Category = "FD", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "Modified by Jkrouzt · original Spectrum Glitcher by Lvnaware", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/spectrum_glitcher.png" },
        { SeedId = "dhika_sin_dragon_head", Id = "dhika_sin_dragon_head", Title = "Sin Dragon Head", Source = 'loadstring(game:HttpGet("https://raw.githubusercontent.com/Jkrouz1/Fd/refs/heads/main/Sin%20Dragon%20Head.txt"))()', Provider = "Default from Jkrouzt", Creator = "CKBackup (Sugarie Saffron)", Game = "Universal", Category = "FD", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "External source · review before running", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/sin_dragon_head.png" },
        { SeedId = "dhika_grab_knife", Id = "dhika_grab_knife", Title = "Grab Knife", Source = 'loadstring(game:HttpGet("https://raw.githubusercontent.com/Jkrouz1/Fd/refs/heads/main/%5BRecharacter%5D%20Grab%20Knife%20V4.txt"))()', Provider = "Default from Jkrouzt", Creator = "mustardfoot & Tollonis", Game = "Universal", Category = "FD", OriginLabel = "DEFAULT FROM JKROUZT", Trust = "External source · review before running", ThumbnailPath = "Jkrouzt/Assets/ScriptCenterThumbnails/grab_knife.png" },
    },
    SearchSources = {
        { Id = "scriptblox", Name = "ScriptBlox", Host = "scriptblox.com", Attribution = "Powered by ScriptBlox.com" },
    },
    -- Thumbnail pipeline limits. Hosts are matched as exact name or subdomain suffix. Any other host is refused.
    -- The Roblox hosts are used only for the game-icon fallback. Extend ScriptBloxHosts only from observed provider responses.
    Thumbnails = {
        -- Kept outside the Jkrouzt project/config tree. This is executor-local storage, not Roblox ContentProvider storage.
        CacheFolder = "JkrouztThumbCache",
        ScriptBloxHosts = { "scriptblox.com" },
        RobloxHosts = { "roblox.com", "rbxcdn.com" },
        UseRobloxGameIconFallback = true,
        MaxImageBytes = 524288,
        MaxFiles = 40,
        MaxBytes = 6291456,
        MaxConcurrent = 2,
        TimeoutSeconds = 20,
        FailureRetrySeconds = 120,
    },
    Search = { PageSize = 20 },
}
return Data
