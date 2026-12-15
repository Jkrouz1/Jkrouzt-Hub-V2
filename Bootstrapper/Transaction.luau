-- File-level transaction with a journal. User data is explicitly excluded from managed payloads.
local Transaction = {}
local function parent(path)
    return path:match("^(.*)/[^/]+$")
end
local function validTransactionPath(path)
    if type(path) ~= "string" or path == "" or path:sub(1, 1) == "/" or path:sub(-1) == "/" or path:find("//", 1, true) or path:find("\\", 1, true) or path:find(":", 1, true) then
        return false
    end
    for part in path:gmatch("[^/]+") do
        if part == "." or part == ".." or not part:match("^[%w%._%-]+$") then return false end
    end
    return path == ".jkrouzt-install.json" or path == "Jkrouzt.bundle.luau"
        or path:sub(1, 7) == "Assets/" or path:sub(1, 19) == "BootstrapperAssets/"
end
function Transaction.new(env, root)
    return setmetatable({ env = env, root = root or "Jkrouzt", stage = (root or "Jkrouzt") .. ".stage", backup = (root or "Jkrouzt") .. ".backup", journal = (root or "Jkrouzt") .. ".transaction.json", written = {}, backedUp = {}, created = {} }, { __index = Transaction })
end
function Transaction:ensure(path)
    local current = ""
    for part in path:gmatch("[^/]+") do
        current = current == "" and part or current .. "/" .. part
        local ok, err = self.env:ensureFolder(current)
        if not ok then return false, err end
    end
    return true
end
function Transaction:saveJournal(state)
    local journal = { schema = 1, state = state or "staging", root = self.root, stage = self.stage,
        backup = self.backup, written = self.written, backedUp = self.backedUp, created = self.created }
    local encodedOk, encoded = pcall(self.env.jsonEncode, journal)
    if not encodedOk then return false, "cannot encode transaction journal" end
    return self.env:write(self.journal, encoded)
end
function Transaction:begin()
    local ok, err = self.env:ensureFolder(self.stage)
    if not ok then return false, "cannot create staging directory: " .. tostring(err) end
    local writeOk, writeErr = self:saveJournal("staging")
    if not writeOk then return false, "cannot write transaction journal: " .. tostring(writeErr) end
    return true
end
function Transaction.recover(env, root)
    root = root or "Jkrouzt"
    local journalPath = root .. ".transaction.json"
    if not env:exists(journalPath) then return true, "no pending transaction" end
    local body, readErr = env:read(journalPath)
    if type(body) ~= "string" then return false, "cannot read recovery journal: " .. tostring(readErr) end
    local decoded, journal = pcall(env.jsonDecode, body)
    if not decoded or type(journal) ~= "table" or journal.schema ~= 1 then return false, "recovery journal is invalid; manual recovery required" end
    if journal.state ~= "staging" and journal.state ~= "committing" and journal.state ~= "committed" then
        return false, "recovery journal has an unknown state"
    end
    for _, field in ipairs({"written", "backedUp", "created"}) do
        if type(journal[field] or {}) ~= "table" then return false, "recovery journal has an invalid " .. field .. " list" end
        for _, path in ipairs(journal[field] or {}) do
            if not validTransactionPath(path) then return false, "recovery journal contains an unsafe path" end
        end
    end
    local stageRoot = root .. ".stage"
    local backupRoot = root .. ".backup"
    local failures = {}
    if journal.state ~= "committed" and journal.state ~= "staging" then
        for _, path in ipairs(journal.backedUp or {}) do
            local old = env:read(backupRoot .. "/" .. path)
            if old == nil then
                table.insert(failures, "missing backup: " .. path)
            else
                local ok, err = env:write(root .. "/" .. path, old)
                if not ok then table.insert(failures, "restore failed: " .. path .. " / " .. tostring(err)) end
            end
        end
        for _, path in ipairs(journal.created or {}) do
            local target = root .. "/" .. path
            if env:exists(target) then
                local ok, err = env:remove(target)
                if not ok then table.insert(failures, "remove failed: " .. path .. " / " .. tostring(err)) end
            end
        end
    end
    if #failures > 0 then return false, "recovery incomplete: " .. table.concat(failures, "; ") end
    for _, path in ipairs(journal.written or {}) do
        local staged = stageRoot .. "/" .. path
        if env:exists(staged) then
            local ok, err = env:remove(staged)
            if not ok then table.insert(failures, "stage cleanup failed: " .. path .. " / " .. tostring(err)) end
        end
    end
    for _, path in ipairs(journal.backedUp or {}) do
        local backup = backupRoot .. "/" .. path
        if env:exists(backup) then
            local ok, err = env:remove(backup)
            if not ok then table.insert(failures, "backup cleanup failed: " .. path .. " / " .. tostring(err)) end
        end
    end
    if #failures > 0 then return false, "recovery completed but cleanup is incomplete: " .. table.concat(failures, "; ") end
    local removed, removeErr = env:remove(journalPath)
    if not removed then return false, "recovery completed but journal cleanup failed: " .. tostring(removeErr) end
    return true, journal.state == "committed" and "completed transaction cleanup" or "interrupted transaction recovered"
end
function Transaction:stageFile(path, body)
    local full = self.stage .. "/" .. path
    local dir = parent(full)
    if dir then local ok, err = self:ensure(dir); if not ok then return false, err end end
    table.insert(self.written, path)
    local journalOk, journalErr = self:saveJournal("staging")
    if not journalOk then return false, "cannot persist staging journal: " .. tostring(journalErr) end
    local ok, err = self.env:write(full, body)
    if not ok then return false, "staging write failed for " .. path .. ": " .. tostring(err) end
    return true
end
function Transaction:commit()
    -- Existing managed files are copied to backup before replacement; settings/plugins are not in manifest.
    local backupOk, backupErr = self.env:ensureFolder(self.backup)
    if not backupOk then return false, "cannot create backup: " .. tostring(backupErr) end
    for _, path in ipairs(self.written) do
        local target = self.root .. "/" .. path
        local stage = self.stage .. "/" .. path
        local dir = parent(target)
        if dir then local ok, err = self:ensure(dir); if not ok then return false, err end end
        if self.env:exists(target) then
            local old, readErr = self.env:read(target)
            if old == nil then return false, "cannot back up " .. path .. ": " .. tostring(readErr) end
            local backupPath = self.backup .. "/" .. path
            local backupDir = parent(backupPath)
            if backupDir then local ok, err = self:ensure(backupDir); if not ok then return false, err end end
            local ok, err = self.env:write(backupPath, old)
            if not ok then return false, "backup write failed for " .. path .. ": " .. tostring(err) end
            table.insert(self.backedUp, path)
        else
            table.insert(self.created, path)
        end
        local journalOk, journalErr = self:saveJournal("committing")
        if not journalOk then return false, "cannot persist commit journal: " .. tostring(journalErr) end
        local staged, stageErr = self.env:read(stage)
        if staged == nil then return false, "staged file missing: " .. path .. " / " .. tostring(stageErr) end
        local ok, err = self.env:write(target, staged)
        if not ok then return false, "commit failed for " .. path .. ": " .. tostring(err) end
    end
    local journalOk, journalErr = self:saveJournal("committed")
    if not journalOk then return false, "files committed but journal finalization failed: " .. tostring(journalErr) end
    return true
end
function Transaction:cleanup()
    local failures = {}
    for _, path in ipairs(self.written) do
        local target = self.stage .. "/" .. path
        if self.env:exists(target) then
            local ok, err = self.env:remove(target)
            if not ok then table.insert(failures, "stage " .. path .. ": " .. tostring(err)) end
        end
    end
    for _, path in ipairs(self.backedUp) do
        local target = self.backup .. "/" .. path
        if self.env:exists(target) then
            local ok, err = self.env:remove(target)
            if not ok then table.insert(failures, "backup " .. path .. ": " .. tostring(err)) end
        end
    end
    local journalOk, journalErr = self.env:remove(self.journal)
    if not journalOk then table.insert(failures, "journal: " .. tostring(journalErr)) end
    if #failures > 0 then return false, table.concat(failures, "; ") end
    return true
end
function Transaction:rollback()
    local failures = {}
    for _, path in ipairs(self.backedUp) do
        local old = self.env:read(self.backup .. "/" .. path)
        if old then
            local ok, err = self.env:write(self.root .. "/" .. path, old)
            if not ok then table.insert(failures, path .. ": " .. tostring(err)) end
        else
            table.insert(failures, path .. ": backup is missing")
        end
    end
    for _, path in ipairs(self.created) do
        local target = self.root .. "/" .. path
        if self.env:exists(target) then
            local ok, err = self.env:remove(target)
            if not ok then table.insert(failures, path .. ": cannot remove partially committed new file: " .. tostring(err)) end
        end
    end
    if #failures > 0 then return false, table.concat(failures, "; ") end
    return true
end
return Transaction
