-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- ============================================================================
-- ArizonaHUD 3.0 -- Temporary Developer Panel (DevTools) & Widget Editor (v5.3 Codex audit fixes)
-- Compatibility: Lua 5.1 / LuaJIT, MoonLoader x86, CP1251 source encoding
-- Includes:
--   FIX 1: Live Apply rollback to owned preview underlay, limited retry, close() flush
--   FIX 2: Controlled /rehud lifecycle via requestDevtoolsRehud(), new sessionId check, radarAcked
--   FIX 3: Single CEF synchronization per discrete user control change (no duplicates)
--   FIX 4: Guaranteed mimgui window close via X synchronization (win[0] & isOpen) and control restoration
--   FIX 5: Zero unregistered files in release archive and strict MANIFEST consistency
-- ============================================================================

local ArzHudDevTools = {}
ArzHudDevTools.__index = ArzHudDevTools

-- Safe dependency loading
local hasEncoding, encoding = pcall(require, "encoding")
local u8 = function(s) return s end
if hasEncoding and encoding then
    encoding.default = "CP1251"
    u8 = encoding.UTF8
end

local hasImgui, imgui = pcall(require, "mimgui")

-- Universal helpers for headless testing and mimgui runtime
local function makeBool(v)
    if hasImgui and imgui and imgui.new and imgui.new.bool then
        return imgui.new.bool(v and true or false)
    end
    return { [0] = (v and true or false) }
end

local function makeInt(v)
    if hasImgui and imgui and imgui.new and imgui.new.int then
        return imgui.new.int(math.floor(v or 0))
    end
    return { [0] = math.floor(v or 0) }
end

local function deepCopy(orig)
    if type(orig) ~= "table" then return orig end
    local copy = {}
    for k, v in pairs(orig) do
        copy[deepCopy(k)] = deepCopy(v)
    end
    return copy
end

local function hexToImVec4(hex, alpha)
    alpha = alpha or 1.0
    hex = tostring(hex or "#FFFFFF"):gsub("#", "")
    local num = tonumber(hex, 16) or 0
    local r = math.floor(num / 65536) % 256 / 255
    local g = math.floor(num / 256) % 256 / 255
    local b = num % 256 / 255
    if hasImgui and imgui and imgui.ImVec4 then
        return imgui.ImVec4(r, g, b, alpha)
    end
    return { x = r, y = g, z = b, w = alpha }
end

local function getFieldByPath(tbl, path)
    if not tbl or not path then return nil end
    local dot = path:find("%.")
    if not dot then
        return tbl[path]
    end
    local part1 = path:sub(1, dot - 1)
    local part2 = path:sub(dot + 1)
    if type(tbl[part1]) == "table" then
        return tbl[part1][part2]
    end
    return nil
end

local function setFieldByPath(tbl, path, val)
    if not tbl or not path then return end
    local dot = path:find("%.")
    if not dot then
        tbl[path] = val
        return
    end
    local part1 = path:sub(1, dot - 1)
    local part2 = path:sub(dot + 1)
    if type(tbl[part1]) ~= "table" then
        tbl[part1] = {}
    end
    tbl[part1][part2] = val
end

-- Catalog of supported themes matching CEF pal_defs in hud.js
-- FIX 2: Strict match to !ArizonaHUD.lua SafeStorage.validateWidgetConfig()
local THEMES = {
    { id = "amethyst", name = u8("Аметист (Amethyst)") },
    { id = "blood",    name = u8("Кровь (Blood)") },
    { id = "ice",      name = u8("Лед (Ice)") },
    { id = "gold",     name = u8("Золото (Gold)") },
    { id = "toxic",    name = u8("Токсик (Toxic)") },
    { id = "neon",     name = u8("Неон (Neon)") }
}

-- Catalog of supported SVG/CSS frame styles matching validateWidgetConfig()
local FRAMES = {
    { id = "bracket", name = u8("Bracket (Угловые скобы)") },
    { id = "solid",   name = u8("Solid (Сплошная)") },
    { id = "minimal", name = u8("Minimal (Тонкая)") },
    { id = "cyber",   name = u8("Cyber (Неоновый кибер)") },
    { id = "none",    name = u8("None (Без рамки)") }
}

local themeLabels, frameLabels = {}, {}
for _, item in ipairs(THEMES) do themeLabels[#themeLabels + 1] = item.name end
for _, item in ipairs(FRAMES) do frameLabels[#frameLabels + 1] = item.name end
local THEME_ITEMS = table.concat(themeLabels, "\0") .. "\0\0"
local FRAME_ITEMS = table.concat(frameLabels, "\0") .. "\0\0"

-- FIX 3: Compatibility mapping from DevTools path to !ArizonaHUD reloadAndReconcileWidgetConfig() keys
local FIELD_MAP_TO_RECONCILE = {
    ["enabled"] = "enabled",
    ["theme"] = "theme",
    ["frameStyle"] = "frameStyle",
    ["glow"] = "glow",
    ["damage.enabled"] = "damage",
    ["damage"] = "damage",
    ["payday.enabled"] = "payday",
    ["payday"] = "payday",
    ["time.enabled"] = "time",
    ["time"] = "time",
    ["radar.enabled"] = "radar_enabled",
    ["radar_enabled"] = "radar_enabled",
    ["radar.frameStyle"] = "radar_frameStyle",
    ["radar_frameStyle"] = "radar_frameStyle",
    ["radar.scale"] = "radar_scale",
    ["radar_scale"] = "radar_scale",
    ["radar.offsetX"] = "radar_offsetX",
    ["radar_offsetX"] = "radar_offsetX",
    ["radar.offsetY"] = "radar_offsetY",
    ["radar_offsetY"] = "radar_offsetY"
}

local currentInstance = nil

function ArzHudDevTools:markFieldModified(field)
    local key = FIELD_MAP_TO_RECONCILE[field] or field
    local marks = self.deps.getWidgetModifiedFields and self.deps.getWidgetModifiedFields() or {}
    if not self.localMarkedFields[field] then
        self.localMarkedFields[field] = {key=key, priorKey=marks[key], priorPath=marks[field],
            revision=self.externalRevisions[field] or 0}
    end
    if self.deps.markWidgetModified then
        self.deps.markWidgetModified(key)
        if key ~= field then self.deps.markWidgetModified(field) end
    end
end

function ArzHudDevTools:unmarkFieldModified(field)
    local own = self.localMarkedFields[field]
    if type(own) ~= "table" then return end
    local marks = self.deps.getWidgetModifiedFields and self.deps.getWidgetModifiedFields()
    if marks and own.revision == (self.externalRevisions[field] or 0) and not self.conflicts[field] then
        marks[own.key] = own.priorKey
        marks[field] = own.priorPath
    end
    self.localMarkedFields[field] = nil
end

function ArzHudDevTools:unmarkAllModifiedFields()
    for field, _ in pairs(self.userModified) do
        self:unmarkFieldModified(field)
    end
end

function ArzHudDevTools.new(deps)
    local self = setmetatable({}, ArzHudDevTools)
    self.deps = deps or {}

    -- Window lifecycle state
    self.isOpen = false
    self.win = makeBool(false)
    self.activeTab = 1
    self.frameSub = nil
    self.lastExternalCheckMs = 0

    -- Monotonic time provider
    self.getNowMs = function()
        if self.deps and self.deps.getMonotonicMs then
            return self.deps.getMonotonicMs()
        end
        return math.floor(os.clock() * 1000)
    end

    -- FIX 1: Explicit separation of persisted disk snapshot and local draft
    self.persistedSnapshot = deepCopy(self.deps.getPersistedConfig and self.deps.getPersistedConfig() or {})
    if not self.deps.getPersistedConfig then self.persistedSnapshot = deepCopy(self.deps.widgetConfig or {}) end
    self.persistedRevision = 0
    self.previewRecords = {}
    self.storageDepth = false
    self.baseSnapshot = deepCopy(self.deps.widgetConfig or {})
    self.draft = deepCopy(self.deps.widgetConfig or {})
    self.userModified = {}
    self.isDirty = false
    self.hasConflict = false
    self.conflicts = {}
    self.lastExternalCheckMs = 0
    self.externalNoticeText = ""
    self.conflictNoticeText = ""

    -- FIX 1: Robust Live Apply state tracking
    self.pendingLiveSave = false
    self.liveSaveDeadlineMs = 0
    self.liveRetryCount = 0
    self.lastLiveSyncMs = 0

    -- FIX 2: /rehud state machine tracking
    self.rehudState = "IDLE"
    self.rehudStartTimeMs = 0
    self.lastRehudMs = 0
    self.rehudInitialSessionId = ""

    -- UI Status text
    self.saveStatusText = ""
    self.saveStatusIsError = false
    self.saveStatusTimeMs = 0
    self.saveState = "IDLE" -- IDLE, SAVING, SUCCESS, SAVE_FAILED

    -- ImGui UI state wrappers
    self.uiEnabled = makeBool(false)
    self.uiThemeIdx = makeInt(0)
    self.uiFrameIdx = makeInt(0)
    self.uiGlow = makeInt(60)

    self.uiDamage = makeBool(true)
    self.uiPayday = makeBool(true)
    self.uiTime = makeBool(true)

    self.uiRadarEnabled = makeBool(false)
    self.uiRadarFrameIdx = makeInt(0)
    self.uiRadarX = makeInt(0)
    self.uiRadarY = makeInt(0)
    self.uiRadarScale = makeInt(100)
    self.uiRadarCalibrating = makeBool(false)

    self.uiLiveApply = makeBool(false)
    self.lastLiveApplyMode = false
    self.localMarkedFields = {}
    self.externalPendingFields = {}
    self.activeLivePreviewFields = {}
    self.externalRevisions = {}

    self:syncUiFromLiveConfig()
    return self
end

function ArzHudDevTools:syncUiFromLiveConfig()
    local live = self.deps.widgetConfig or {}
    if not self.isDirty then
        self.previewRecords = {}
        self.activeLivePreviewFields = {}
        self.baseSnapshot = deepCopy(live)
        self.draft = deepCopy(live)
        self.userModified = {}
        self.hasConflict = false
        self.conflicts = {}
        self.conflictNoticeText = ""
        self.externalNoticeText = ""
    end

    self.uiEnabled[0] = (self.draft.enabled == true)
    local curTheme = self.draft.theme or "amethyst"
    self.uiThemeIdx[0] = 0
    for i, t in ipairs(THEMES) do
        if t.id == curTheme then self.uiThemeIdx[0] = i - 1 break end
    end

    local curFrame = self.draft.frameStyle or "bracket"
    self.uiFrameIdx[0] = 0
    for i, f in ipairs(FRAMES) do
        if f.id == curFrame then self.uiFrameIdx[0] = i - 1 break end
    end

    self.uiGlow[0] = math.floor(self.draft.glow or 60)

    self.uiDamage[0] = (self.draft.damage and self.draft.damage.enabled ~= false)
    self.uiPayday[0] = (self.draft.payday and self.draft.payday.enabled ~= false)
    self.uiTime[0]   = (self.draft.time and self.draft.time.enabled ~= false)

    local r = self.draft.radar or {}
    self.uiRadarEnabled[0] = (r.enabled == true)
    local curRadarFrame = r.frameStyle or "bracket"
    self.uiRadarFrameIdx[0] = 0
    for i, f in ipairs(FRAMES) do
        if f.id == curRadarFrame then self.uiRadarFrameIdx[0] = i - 1 break end
    end
    self.uiRadarX[0] = math.floor(r.offsetX or 0)
    self.uiRadarY[0] = math.floor(r.offsetY or 0)
    self.uiRadarScale[0] = math.floor(r.scale or 100)

    if self.deps.getRadarCalibrating then
        self.uiRadarCalibrating[0] = (self.deps.getRadarCalibrating() == true)
    end
end

function ArzHudDevTools:syncDraftFromUi()
    self.draft.enabled = (self.uiEnabled[0] == true)
    local t = THEMES[self.uiThemeIdx[0] + 1]
    self.draft.theme = t and t.id or "amethyst"
    local f = FRAMES[self.uiFrameIdx[0] + 1]
    self.draft.frameStyle = f and f.id or "bracket"
    self.draft.glow = math.max(0, math.min(100, self.uiGlow[0]))

    if not self.draft.damage then self.draft.damage = {} end
    self.draft.damage.enabled = (self.uiDamage[0] == true)

    if not self.draft.payday then self.draft.payday = {} end
    self.draft.payday.enabled = (self.uiPayday[0] == true)

    if not self.draft.time then self.draft.time = {} end
    self.draft.time.enabled = (self.uiTime[0] == true)

    if not self.draft.radar then self.draft.radar = {} end
    self.draft.radar.enabled = (self.uiRadarEnabled[0] == true)
    local rf = FRAMES[self.uiRadarFrameIdx[0] + 1]
    self.draft.radar.frameStyle = rf and rf.id or "bracket"
    self.draft.radar.offsetX = self.uiRadarX[0]
    self.draft.radar.offsetY = self.uiRadarY[0]
    self.draft.radar.scale = self.uiRadarScale[0]
end

-- ============================================================================
-- Setter methods tracking user-modified fields explicitly
-- ============================================================================
function ArzHudDevTools:setTheme(themeId)
    for i, t in ipairs(THEMES) do
        if t.id == themeId then
            self.uiThemeIdx[0] = i - 1
            self.draft.theme = themeId
            self.userModified["theme"] = true
            self.isDirty = true
            return true
        end
    end
    return false
end

function ArzHudDevTools:setFrameStyle(frameId)
    for i, f in ipairs(FRAMES) do
        if f.id == frameId then
            self.uiFrameIdx[0] = i - 1
            self.draft.frameStyle = frameId
            self.userModified["frameStyle"] = true
            self.isDirty = true
            return true
        end
    end
    return false
end

function ArzHudDevTools:setRadarFrameStyle(frameId)
    for i, f in ipairs(FRAMES) do
        if f.id == frameId then
            self.uiRadarFrameIdx[0] = i - 1
            if not self.draft.radar then self.draft.radar = {} end
            self.draft.radar.frameStyle = frameId
            self.userModified["radar.frameStyle"] = true
            self.isDirty = true
            return true
        end
    end
    return false
end

function ArzHudDevTools:setGlow(glowVal)
    glowVal = math.max(0, math.min(100, math.floor(glowVal or 60)))
    self.uiGlow[0] = glowVal
    self.draft.glow = glowVal
    self.userModified["glow"] = true
    self.isDirty = true
    return true
end

-- ============================================================================
-- FIX 1: 3-Way Merge conflict detection against external changes
-- ============================================================================
-- ============================================================================
-- FIX 1: Robust Live Apply state transitions & live preview rollback
-- ============================================================================
function ArzHudDevTools:revertLivePreview()
    local live = self.deps.widgetConfig
    if not live then return false end
    local changed = false
    for field, rec in pairs(self.previewRecords) do
        if getFieldByPath(live, field) == rec.value then
            setFieldByPath(live, field, deepCopy(rec.underlay))
            changed = true
        end
    end
    self.previewRecords = {}
    self.activeLivePreviewFields = {}
    if changed and self.deps.syncWidgetConfigToCef then self.deps.syncWidgetConfigToCef() end
    return changed
end

function ArzHudDevTools:previewField(field)
    if self.conflicts[field] then return false end
    local live = self.deps.widgetConfig
    local rec = self.previewRecords[field]
    if not rec then
        rec = { underlay = deepCopy(getFieldByPath(live, field)) }
        self.previewRecords[field] = rec
    end
    rec.value = deepCopy(getFieldByPath(self.draft, field))
    setFieldByPath(live, field, rec.value)
    self.activeLivePreviewFields[field] = true
    return true
end

function ArzHudDevTools:notifyPersistedConfig(cfg, saved)
    self.persistedSnapshot = deepCopy(cfg)
    if saved then
        self.persistedRevision = self.persistedRevision + 1
        self.externalPendingFields = {}
    elseif self.storageRollback then
        -- A successful reload is authoritative for fields without a pending
        -- external owner. Preserve pending external values across failed saves.
        for field in pairs(self.storageCommitFields or {}) do
            local key = FIELD_MAP_TO_RECONCILE[field] or field
            if not self.storagePriorMarks[key] and not self.storagePriorMarks.all then
                setFieldByPath(self.storageRollback, field, deepCopy(getFieldByPath(cfg, field)))
            end
        end
    end
end

function ArzHudDevTools:withStorageTransaction(callback, fields, isSave)
    if self.storageDepth then return callback() end
    self:checkForExternalChanges()
    local live = self.deps.widgetConfig
    local suspended = self.previewRecords
    for field, rec in pairs(suspended) do
        if getFieldByPath(live, field) == rec.value then
            setFieldByPath(live, field, deepCopy(rec.underlay))
        end
    end
    self.previewRecords = {}
    self.activeLivePreviewFields = {}
    local before = deepCopy(live)
    local marks = self.deps.getWidgetModifiedFields and self.deps.getWidgetModifiedFields() or {}
    local priorMarks = deepCopy(marks)
    self.storageRollback = before
    self.storagePriorMarks = priorMarks
    self.storageCommitFields = fields or {}
    for field in pairs(fields or {}) do
        setFieldByPath(live, field, deepCopy(getFieldByPath(self.draft, field)))
        self:markFieldModified(field)
    end
    self.storageDepth = true
    local called, ok, err = pcall(callback)
    self.storageDepth = false
    if not called then err = tostring(ok); ok = false end
    if ok and isSave then
        self:notifyPersistedConfig(live, true)
    elseif not ok then
        for field in pairs(fields or {}) do
            setFieldByPath(live, field, deepCopy(getFieldByPath(before, field)))
        end
        marks = self.deps.getWidgetModifiedFields and self.deps.getWidgetModifiedFields() or {}
        for field in pairs(fields or {}) do
            local key = FIELD_MAP_TO_RECONCILE[field] or field
            marks[key] = priorMarks[key]
            marks[field] = priorMarks[field]
        end
        for key, value in pairs(priorMarks) do marks[key] = value end
    end
    for field in pairs(fields or {}) do self.localMarkedFields[field] = nil end
    self.storageRollback = nil
    self.storageCommitFields = nil
    self.storagePriorMarks = nil
    -- Observe reload/reconciliation changes before reinstating unrelated preview.
    for field, rec in pairs(suspended) do
        if not (fields and fields[field]) then
            local actual = getFieldByPath(live, field)
            if actual == rec.underlay and not self.conflicts[field] then
                self.previewRecords[field] = rec
                self.activeLivePreviewFields[field] = true
                setFieldByPath(live, field, rec.value)
            elseif actual ~= rec.underlay then
                self:notifyExternalChange(field, actual)
            end
        end
    end
    for field in pairs(fields or {}) do
        setFieldByPath(self.baseSnapshot, field, deepCopy(getFieldByPath(live, field)))
    end
    self:checkForExternalChanges()
    if not isSave and next(self.previewRecords) and self.deps.syncWidgetConfigToCef then
        self.deps.syncWidgetConfigToCef()
    end
    return ok, err
end

function ArzHudDevTools:handleLiveApplyTransition(newMode)
    local oldMode = (self.lastLiveApplyMode == true)
    newMode = (newMode == true)
    if oldMode == newMode then
        self.uiLiveApply[0] = newMode
        return
    end

    self.lastLiveApplyMode = newMode
    self.uiLiveApply[0] = newMode

    if oldMode and not newMode then
        -- Transition Live Apply ON -> OFF (Deferred Apply)
        self.pendingLiveSave = false
        self.liveRetryCount = 0
        self:revertLivePreview()
        self.activeLivePreviewFields = {}
        if self.isDirty then
            self.saveStatusText = u8("[INFO] Режим Live Apply отключен. Черновик готов к ручному применению.")
            self.saveStatusIsError = false
            self.saveStatusTimeMs = self:getNowMs()
        end
    elseif not oldMode and newMode then
        -- Transition Deferred Apply -> Live Apply ON
        -- FIX 2: Check for external changes BEFORE turning on live preview!
        self:checkForExternalChanges()

        local live = self.deps.widgetConfig
        if self.hasConflict then
            -- Conflict detected! Do NOT overwrite conflicting fields in live!
            self.pendingLiveSave = false
            self.saveStatusText = u8("[КОНФЛИКТ] Обнаружен конфликт с /hudwidgets. Выберите действие.")
            self.saveStatusIsError = true
            self.saveStatusTimeMs = self:getNowMs()

            -- Still preview non-conflicting fields if any
            if live and self.isDirty then
                local nonConflictApplied = false
                for field, _ in pairs(self.userModified) do
                    if not self.conflicts[field] then
                        self:previewField(field)
                        nonConflictApplied = true
                    end
                end
                if nonConflictApplied and self.deps.syncWidgetConfigToCef then
                    self.deps.syncWidgetConfigToCef()
                end
            end
        else
            -- No conflict: safely apply all userModified fields to live preview and schedule save
            if live and self.isDirty then
                for field, _ in pairs(self.userModified) do
                    self:previewField(field)
                end
                if self.deps.syncWidgetConfigToCef then
                    self.deps.syncWidgetConfigToCef()
                end
                self.pendingLiveSave = true
                self.liveSaveDeadlineMs = self:getNowMs() + 100
                self.liveRetryCount = 0
                self.saveState = "IDLE"
            end
        end
    end
end

function ArzHudDevTools:checkLiveApplyMode()
    local curMode = (self.uiLiveApply[0] == true)
    if self.lastLiveApplyMode ~= curMode then
        self:handleLiveApplyTransition(curMode)
    end
end

function ArzHudDevTools:setLiveApply(enabled)
    self:handleLiveApplyTransition(enabled)
end

function ArzHudDevTools:checkForExternalChanges()
    self:checkLiveApplyMode()
    local live = self.deps.widgetConfig or {}
    local fields = {"enabled", "theme", "frameStyle", "glow", "damage.enabled",
        "payday.enabled", "time.enabled", "radar.enabled", "radar.frameStyle",
        "radar.offsetX", "radar.offsetY", "radar.scale"}
    for _, field in ipairs(fields) do
        local rec = self.previewRecords[field]
        local expected = getFieldByPath(self.baseSnapshot, field)
        if rec then expected = rec.value end
        local actual = getFieldByPath(live, field)
        if actual ~= expected then self:notifyExternalChange(field, actual) end
    end
    self.hasConflict = next(self.conflicts) ~= nil
    return self.hasConflict
end

function ArzHudDevTools:pollExternalChanges()
    self:checkLiveApplyMode()
    local now = self:getNowMs()
    if now - self.lastExternalCheckMs >= 300 then
        self.lastExternalCheckMs = now
        return self:checkForExternalChanges()
    end
    return self.hasConflict
end

local CANONICAL_TO_PATH_MAP = {
    ["damage"] = "damage.enabled",
    ["payday"] = "payday.enabled",
    ["time"] = "time.enabled",
    ["radar_enabled"] = "radar.enabled",
    ["radar_frameStyle"] = "radar.frameStyle",
    ["radar_scale"] = "radar.scale",
    ["radar_offsetX"] = "radar.offsetX",
    ["radar_offsetY"] = "radar.offsetY"
}

function ArzHudDevTools:notifyExternalChange(field, val)
    if not field then return end
    field = CANONICAL_TO_PATH_MAP[field] or field
    local key = FIELD_MAP_TO_RECONCILE[field] or field
    if val == nil then val = getFieldByPath(self.deps.widgetConfig, field) end
    self.externalRevisions[field] = (self.externalRevisions[field] or 0) + 1
    self.externalPendingFields[field] = true
    self.externalPendingFields[key] = true
    self.previewRecords[field] = nil
    self.activeLivePreviewFields[field] = nil
    self.localMarkedFields[field] = nil
    self.localMarkedFields[key] = nil
    setFieldByPath(self.baseSnapshot, field, deepCopy(val))
    if self.userModified[field] and getFieldByPath(self.draft, field) ~= val then
        self.conflicts[field] = {field=field, draftVal=getFieldByPath(self.draft, field), externalVal=deepCopy(val)}
    else
        setFieldByPath(self.draft, field, deepCopy(val))
        self.userModified[field] = nil
        self.conflicts[field] = nil
    end
    self.hasConflict = next(self.conflicts) ~= nil
    self.isDirty = next(self.userModified) ~= nil
    if not self.isDirty then self.pendingLiveSave = false end
    self:syncUiFromLiveConfig()
end

function ArzHudDevTools:resolveConflict(resolution)
    local live = self.deps.widgetConfig or {}
    local now = self:getNowMs()

    if resolution == "accept_external" then
        for fName, c in pairs(self.conflicts) do
            setFieldByPath(self.draft, fName, c.externalVal)
            setFieldByPath(self.baseSnapshot, fName, c.externalVal)
            self.userModified[fName] = nil
            if self.activeLivePreviewFields then
                self.activeLivePreviewFields[fName] = nil
            end
            if self.localMarkedFields then
                self.localMarkedFields[fName] = nil
                local recKey = FIELD_MAP_TO_RECONCILE[fName] or fName
                self.localMarkedFields[recKey] = nil
            end
        end
        self.hasConflict = false
        self.conflicts = {}
        self.conflictNoticeText = ""

        local hasRemainingDirty = false
        for f, v in pairs(self.userModified) do
            if v then hasRemainingDirty = true break end
        end
        self.isDirty = hasRemainingDirty

        if self.isDirty then
            -- FIX 2: If currently in Live Apply mode and there are remaining dirty fields
            -- (e.g. non-conflicting previews that were applied during transition),
            -- properly schedule their debounced save!
            if self.uiLiveApply[0] then
                self.pendingLiveSave = true
                self.liveSaveDeadlineMs = now + 100
                self.liveRetryCount = 0
                self.saveState = "IDLE"
            end
        else
            self.pendingLiveSave = false
        end

        self:syncUiFromLiveConfig()
        return true
    elseif resolution == "keep_draft" then
        for fName, c in pairs(self.conflicts) do
            setFieldByPath(self.baseSnapshot, fName, c.externalVal)
        end
        self.hasConflict = false
        self.conflicts = {}
        self.conflictNoticeText = ""

        -- If currently in Live Apply mode, apply confirmed draft to live preview and schedule debounced save
        if self.uiLiveApply[0] then
            if live and self.isDirty then
                for field, _ in pairs(self.userModified) do
                    self:previewField(field)
                end
                if self.deps.syncWidgetConfigToCef then
                    self.deps.syncWidgetConfigToCef()
                end
                self.pendingLiveSave = true
                self.liveSaveDeadlineMs = now + 100
                self.liveRetryCount = 0
                self.saveState = "IDLE"
            end
        end
        return true
    end
    return false
end

-- ============================================================================
-- Transactional Save: confirmed disk state and owned live underlay
-- ============================================================================
function ArzHudDevTools:applyChanges(commitToDisk)
    self:checkLiveApplyMode()
    local now = self:getNowMs()
    local live = self.deps.widgetConfig
    if not live then return false, "NO_WIDGET_CONFIG" end

    -- Check for external changes before disk commit
    if commitToDisk and self:checkForExternalChanges() then
        self.saveStatusText = u8("[ERROR] Конфликт: сначала разрешите конфликт с /hudwidgets")
        self.saveStatusIsError = true
        self.saveStatusTimeMs = now
        self.pendingLiveSave = false
        return false, "CONFLICT_DETECTED"
    end

    if not commitToDisk then
        self:checkForExternalChanges()
        for field in pairs(self.userModified) do self:previewField(field) end
        if self.deps.syncWidgetConfigToCef then self.deps.syncWidgetConfigToCef() end
        return true
    end

    -- Mode 2: Atomic Disk Save (commitToDisk == true)
    local ok = false
    local err = nil
    if self.deps.saveWidgetConfig then
        ok, err = self:withStorageTransaction(self.deps.saveWidgetConfig, self.userModified, true)
    else
        ok = false
        err = "NO_SAVE_FUNCTION"
    end

    if ok then
        -- FIX 1: Update persistedSnapshot strictly on successful save!
        self.baseSnapshot = deepCopy(live)
        self.isDirty = false
        self.pendingLiveSave = false
        self.liveRetryCount = 0
        self.saveState = "SUCCESS"
        self.userModified = {}
        self.activeLivePreviewFields = {}
        self.saveStatusText = u8("[SUCCESS] Настройки виджетов успешно сохранены")
        self.saveStatusIsError = false
        self.saveStatusTimeMs = now
        if self.deps.syncWidgetConfigToCef then
            self.deps.syncWidgetConfigToCef()
        end
        return true
    else
        -- Revert CEF preview to persisted state
        if self.deps.syncWidgetConfigToCef then
            self.deps.syncWidgetConfigToCef()
        end

        -- FIX 3: Clean up widgetModifiedFields consistent with rollback mapping
        self:unmarkAllModifiedFields()

        self.activeLivePreviewFields = {}
        -- Retain user draft dirty
        self.isDirty = true

        -- FIX 1: In Live Apply, max 3 retries, then SAVE_FAILED with no automatic disk operations
        if self.uiLiveApply[0] then
            self.liveRetryCount = (self.liveRetryCount or 0) + 1
            if self.liveRetryCount <= 3 then
                self.pendingLiveSave = true
                self.liveSaveDeadlineMs = now + (500 * self.liveRetryCount)
                self.saveStatusText = u8(string.format("[RETRY %d/3] Ошибка записи (%s), повтор...", self.liveRetryCount, tostring(err)))
                self.saveStatusIsError = true
                self.saveStatusTimeMs = now
            else
                -- EXHAUSTED: disable automatic disk operations until user action
                self.pendingLiveSave = false
                self.saveState = "SAVE_FAILED"
                self.saveStatusText = u8(string.format("[SAVE_FAILED] Ошибка SafeStorage (%s). Нажмите «Повторить сохранение»", tostring(err)))
                self.saveStatusIsError = true
                self.saveStatusTimeMs = now
            end
        else
            self.saveState = "SAVE_FAILED"
            self.saveStatusText = u8(string.format("[ERROR] [SafeStorage] Ошибка (%s). Нажмите «Повторить сохранение»", tostring(err)))
            self.saveStatusIsError = true
            self.saveStatusTimeMs = now
        end
        return false, tostring(err)
    end
end

-- ============================================================================
-- FIX 4: Isolated field subset application (e.g. for resetRadarDefaults)
-- Does NOT commit unrelated dirty fields from userModified (e.g. theme)
-- ============================================================================
function ArzHudDevTools:applyFieldSubset(fieldsToApply, commitToDisk)
    local now = self:getNowMs()
    local live = self.deps.widgetConfig
    if not live then return false, "NO_WIDGET_CONFIG" end

    -- Check for external changes before disk commit (scoped strictly to fieldsToApply)
    if commitToDisk then
        self:checkForExternalChanges()
        local subsetConflict = false
        for _, field in ipairs(fieldsToApply) do
            if self.conflicts[field] then
                subsetConflict = true
                break
            end
        end
        if subsetConflict then
            self.saveStatusText = u8("[ERROR] Конфликт: настройки радара были изменены через /hudwidgets")
            self.saveStatusIsError = true
            self.saveStatusTimeMs = now
            self.pendingLiveSave = false
            return false, "CONFLICT_DETECTED"
        end
    end

    if not commitToDisk then
        self:checkForExternalChanges()
        for _, field in ipairs(fieldsToApply) do self:previewField(field) end
        if self.deps.syncWidgetConfigToCef then self.deps.syncWidgetConfigToCef() end
        return true
    end
    local commitFields = {}
    for _, field in ipairs(fieldsToApply) do commitFields[field] = true end

    -- Mode 2: Atomic Disk Save (commitToDisk == true)
    local ok = false
    local err = nil
    if self.deps.saveWidgetConfig then
        ok, err = self:withStorageTransaction(self.deps.saveWidgetConfig, commitFields, true)
    else
        ok = false
        err = "NO_SAVE_FUNCTION"
    end

    if ok then
        -- Disk snapshot was confirmed by the transaction; finish only this draft subset.
        for _, field in ipairs(fieldsToApply) do
            local committedVal = getFieldByPath(live, field)
            setFieldByPath(self.baseSnapshot, field, deepCopy(committedVal))
            self.userModified[field] = nil
            if self.activeLivePreviewFields then self.activeLivePreviewFields[field] = nil end
        end

        -- Recompute isDirty: check if any fields remain in userModified
        local hasRemainingDirty = false
        for f, v in pairs(self.userModified) do
            if v then
                hasRemainingDirty = true
                break
            end
        end
        self.isDirty = hasRemainingDirty

        self.saveStatusText = u8("[SUCCESS] Настройки радара сброшены по умолчанию")
        self.saveStatusIsError = false
        self.saveStatusTimeMs = now
        if self.deps.syncWidgetConfigToCef then
            self.deps.syncWidgetConfigToCef()
        end
        return true
    else
        if self.deps.syncWidgetConfigToCef then
            self.deps.syncWidgetConfigToCef()
        end

        self.saveStatusText = u8("[ERROR] [SafeStorage] Ошибка сброса радара: ") .. tostring(err)
        self.saveStatusIsError = true
        self.saveStatusTimeMs = now
        return false, tostring(err)
    end
end

function ArzHudDevTools:retryManualSave()
    self.liveRetryCount = 0
    self.saveState = "IDLE"
    return self:applyChanges(true)
end

function ArzHudDevTools:cancelChanges()
    self:checkLiveApplyMode()
    self:checkForExternalChanges()

    local live = self.deps.widgetConfig
    if live and self.persistedSnapshot then
        self:revertLivePreview()
    end

    -- Clean up canonical keys, preserving any external pending modification flags
    self:unmarkAllModifiedFields()
    self:setCalibration(false)

    -- In Deferred Apply: do NOT touch live! Revert draft and snapshots to current live
    self.draft = deepCopy(live or self.persistedSnapshot or {})
    self.baseSnapshot = deepCopy(live or self.persistedSnapshot or {})
    self.userModified = {}
    self.isDirty = false
    self.pendingLiveSave = false
    self.liveRetryCount = 0
    self.activeLivePreviewFields = {}
    self.hasConflict = false
    self.conflicts = {}
    self.conflictNoticeText = ""
    self.saveState = "IDLE"
    self.saveStatusText = u8("[INFO] Изменения черновика отменены")
    self.saveStatusIsError = false
    self.saveStatusTimeMs = self:getNowMs()
    self:syncUiFromLiveConfig()
    return true
end

function ArzHudDevTools:setCalibration(value)
    local previous = self.deps.getRadarCalibrating and self.deps.getRadarCalibrating() or false
    if self.deps.setRadarCalibrating then self.deps.setRadarCalibrating(value) end
    self.uiRadarCalibrating[0] = value
    if previous ~= value and self.deps.syncWidgetConfigToCef then self.deps.syncWidgetConfigToCef() end
end

function ArzHudDevTools:resetRadarDefaults()
    local prevCalibrating = false
    if self.deps.getRadarCalibrating then
        prevCalibrating = (self.deps.getRadarCalibrating() == true)
    end

    if not self.draft.radar then self.draft.radar = {} end
    self.draft.radar.enabled = false
    self.draft.radar.offsetX = 0
    self.draft.radar.offsetY = 0
    self.draft.radar.scale = 100
    self.draft.radar.frameStyle = "bracket"
    self.draft.calibrating = false

    self.userModified["radar.enabled"] = true
    self.userModified["radar.offsetX"] = true
    self.userModified["radar.offsetY"] = true
    self.userModified["radar.scale"] = true
    self.userModified["radar.frameStyle"] = true
    self.isDirty = true

    self:setCalibration(false)

    self:syncUiFromLiveConfig()

    local radarFields = {
        "radar.enabled",
        "radar.offsetX",
        "radar.offsetY",
        "radar.scale",
        "radar.frameStyle"
    }

    local ok, err
    if self.uiLiveApply[0] then
        -- In Live Apply: trigger isolated preview and schedule debounced save
        self.pendingLiveSave = true
        self.liveSaveDeadlineMs = self:getNowMs() + 100
        self.liveRetryCount = 0
        ok, err = self:applyFieldSubset(radarFields, false)
    else
        -- Isolated save of ONLY radar defaults to disk, preserving unrelated dirty draft fields (e.g. theme)
        ok, err = self:applyFieldSubset(radarFields, true)
    end

    if not ok then
        -- Rollback calibration state if apply failed
        self:setCalibration(prevCalibrating)
        self.draft.calibrating = prevCalibrating
    end

    return ok, err
end

function ArzHudDevTools:resetToDefaults()
    local defaults = {
        enabled = false,
        theme = "amethyst",
        frameStyle = "bracket",
        glow = 60,
        damage = { enabled = true },
        payday = { enabled = true },
        time = { enabled = true },
        radar = {
            enabled = false,
            frameStyle = "bracket",
            offsetX = 0,
            offsetY = 0,
            scale = 100
        }
    }
    self.draft = deepCopy(defaults)
    self.userModified = {
        ["enabled"] = true, ["theme"] = true, ["frameStyle"] = true, ["glow"] = true,
        ["damage.enabled"] = true, ["payday.enabled"] = true, ["time.enabled"] = true,
        ["radar.enabled"] = true, ["radar.frameStyle"] = true,
        ["radar.offsetX"] = true, ["radar.offsetY"] = true, ["radar.scale"] = true
    }
    self.isDirty = true
    self:syncUiFromLiveConfig()

    if self.uiLiveApply[0] then
        self:onDiscreteControlChanged()
        return true
    else
        return self:applyChanges(true)
    end
end

-- ============================================================================
-- FIX 3: Single CEF synchronization per discrete user control change
-- ============================================================================
function ArzHudDevTools:onDiscreteControlChanged()
    self.liveRetryCount = 0
    self.saveState = "IDLE"
    if self.uiLiveApply[0] then
        local now = self:getNowMs()
        self.pendingLiveSave = true
        self.liveSaveDeadlineMs = now + 100 -- 100ms debounce
        self:applyChanges(false) -- Preview in live & sync to CEF immediately (exactly 1 sync!)
    end
end

function ArzHudDevTools:processPendingLiveSave()
    if self.uiLiveApply[0] and self.pendingLiveSave and self.saveState ~= "SAVE_FAILED" then
        local now = self:getNowMs()
        if now >= self.liveSaveDeadlineMs then
            local ok, err = self:applyChanges(true)
            if ok then
                self.pendingLiveSave = false
                self.liveRetryCount = 0
                self.saveState = "SUCCESS"
                return true
            else
                if err == "CONFLICT_DETECTED" then
                    self.pendingLiveSave = false
                end
                -- Failure is handled by applyChanges(true) with rollback and scheduled retry/SAVE_FAILED transition
                return false, err
            end
        end
    end
    return false
end

-- ============================================================================
-- FIX 2: Controlled /rehud Callback & Deterministic State Machine
-- ============================================================================
function ArzHudDevTools:triggerRehud()
    local now = self:getNowMs()
    if self.rehudState == "STARTED" or self.rehudState == "BUSY" then
        self.saveStatusText = u8("[BUSY] [CEF] Перезагрузка уже выполняется...")
        self.saveStatusIsError = false
        self.saveStatusTimeMs = now
        return false, "BUSY"
    end

    if self.lastRehudMs > 0 and (now - self.lastRehudMs < 3000) then
        self.saveStatusText = u8("[BUSY] [Защита /rehud] Подождите перед повторной перезагрузкой")
        self.saveStatusIsError = true
        self.saveStatusTimeMs = now
        return false, "DEBOUNCE"
    end

    -- Snapshot pre-request session ID
    local sum = self.deps.getBridgeStatusSummary and self.deps.getBridgeStatusSummary() or {}
    self.rehudInitialSessionId = tostring(sum.sessionId or "")

    local ok = false
    local statusOrErr = nil

    -- FIX 2: Controlled callback requestDevtoolsRehud()
    if self.deps.requestDevtoolsRehud then
        local pcallOk, rOk, rCode = pcall(self.deps.requestDevtoolsRehud)
        if pcallOk then
            if rOk == true and rCode == "STARTED" then
                ok = true
                statusOrErr = "STARTED"
            elseif rCode == "BUSY" then
                ok = false
                statusOrErr = "BUSY"
            else
                ok = false
                statusOrErr = rCode or "INJECT_FAILED"
            end
        else
            ok = false
            statusOrErr = tostring(rOk)
        end
    elseif self.deps.injectCustomHud then
        -- Fallback: check isInjecting before calling
        if sum.isInjecting then
            ok = false
            statusOrErr = "BUSY"
        else
            local pcallOk, res = pcall(self.deps.injectCustomHud, true)
            if pcallOk and res ~= false then
                ok = true
                statusOrErr = "STARTED"
            else
                ok = false
                statusOrErr = res or "INJECT_FAILED"
            end
        end
    else
        ok = false
        statusOrErr = "NO_CALLBACK"
    end

    if ok then
        self.lastRehudMs = now
        self.rehudStartTimeMs = now
        self.rehudState = "BUSY"
        self.saveStatusText = u8("[BUSY] [CEF] Инжекция кода hud.js и сброс сессии...")
        self.saveStatusIsError = false
        self.saveStatusTimeMs = now
        return true, "STARTED"
    else
        if statusOrErr == "BUSY" then
            self.saveStatusText = u8("[BUSY] [CEF] Перезагрузка уже выполняется...")
            self.saveStatusIsError = false
        else
            self.rehudState = "ERROR"
            self.saveStatusText = u8("[ERROR] [CEF] Ошибка запуска: ") .. tostring(statusOrErr)
            self.saveStatusIsError = true
        end
        self.saveStatusTimeMs = now
        return false, statusOrErr
    end
end

function ArzHudDevTools:updateRehudStatus()
    if self.rehudState == "STARTED" or self.rehudState == "BUSY" then
        local now = self:getNowMs()
        local elapsed = now - self.rehudStartTimeMs

        local sum = self.deps.getBridgeStatusSummary and self.deps.getBridgeStatusSummary() or {}
        local currentSessionId = tostring(sum.sessionId or "")

        -- FIX 2: Strict verification for READY
        -- 1. Must be a genuinely new session
        local isNewSession = (currentSessionId ~= "NONE" and currentSessionId ~= "" and currentSessionId ~= self.rehudInitialSessionId)
        -- 2. Bridge must be CONNECTED
        local isBridgeConnected = (sum.bridgeState == "CONNECTED")
        -- 3. Both components must be READY
        local isWidgetsReady = (sum.widgetsReady == true)
        local isRadarReady = (sum.radarReady == true)
        -- 4. Initial radar config ACK must be confirmed for current session
        local isRadarAcked = false
        if self.deps.getRadarAcked then
            isRadarAcked = (self.deps.getRadarAcked() == true)
        elseif sum.radarAcked ~= nil then
            isRadarAcked = (sum.radarAcked == true)
        end

        if isNewSession and isBridgeConnected and isWidgetsReady and isRadarReady and isRadarAcked then
            self.rehudState = "READY"
            self.saveStatusText = u8("[READY] [CEF] HUD и компоненты (widgets/radar/ACK) успешно перезагружены!")
            self.saveStatusIsError = false
            self.saveStatusTimeMs = now
        elseif elapsed > 15000 then
            self.rehudState = "TIMEOUT"
            self.saveStatusText = u8("[TIMEOUT] [CEF] Превышено время ожидания готовности компонентов (>15с)")
            self.saveStatusIsError = true
            self.saveStatusTimeMs = now
        else
            self.saveStatusText = u8(string.format("[BUSY] [CEF] Перезагрузка... (%d сек)", math.floor(elapsed / 1000)))
        end
    end
end

-- ============================================================================
-- Anonymized Diagnostic Export without tonumber(sessionId) and with pcall
-- ============================================================================
function ArzHudDevTools:exportDiagnosticReport(customExportPath)
    local ok, resOrErr = pcall(function()
        local sum = self.deps.getBridgeStatusSummary and self.deps.getBridgeStatusSummary() or {}
        local cfg = self.deps.widgetConfig or {}

        local rawSessionId = tostring(sum.sessionId or "")
        local maskedSessionId = "none"
        if #rawSessionId > 0 then
            if #rawSessionId <= 4 then
                maskedSessionId = "***"
            else
                maskedSessionId = string.sub(rawSessionId, 1, 4) .. "_***"
            end
        end

        local isRadarAcked = false
        if self.deps.getRadarAcked then
            isRadarAcked = (self.deps.getRadarAcked() == true)
        elseif sum.radarAcked ~= nil then
            isRadarAcked = (sum.radarAcked == true)
        end

        local report = {
            timestamp = os.time(),
            bridge = {
                state = tostring(sum.bridgeState or "UNKNOWN"),
                reverseChannel = tostring(sum.reverseChannel or "UNKNOWN"),
                sessionMasked = maskedSessionId,
                outbox = tonumber(sum.outboxCount) or 0,
                pendingAck = tonumber(sum.pendingAck) or 0,
                retries = tonumber(sum.retries) or 0,
                errors = tonumber(sum.errors) or 0,
                cefInjection = tostring(sum.cefInjection or "UNKNOWN"),
                widgetsReady = (sum.widgetsReady == true),
                radarReady = (sum.radarReady == true),
                radarAcked = isRadarAcked
            },
            widgets = {
                enabled = (cfg.enabled == true),
                theme = tostring(cfg.theme or "amethyst"),
                frameStyle = tostring(cfg.frameStyle or "bracket"),
                glow = tonumber(cfg.glow) or 60,
                radarEnabled = (cfg.radar and cfg.radar.enabled == true)
            }
        }

        local exportPath = customExportPath
        if not exportPath then
            if getWorkingDirectory then
                exportPath = getWorkingDirectory() .. "\\cef\\arzhud_diag_export.json"
            else
                exportPath = "cef/arzhud_diag_export.json"
            end
        end

        local f, err = io.open(exportPath, "w")
        if not f then
            error("Cannot open file for writing (" .. tostring(exportPath) .. "): " .. tostring(err))
        end

        local jsonText = string.format([[
{
  "timestamp": %d,
  "bridge": {
    "state": "%s",
    "reverseChannel": "%s",
    "sessionMasked": "%s",
    "outbox": %d,
    "pendingAck": %d,
    "retries": %d,
    "errors": %d,
    "cefInjection": "%s",
    "widgetsReady": %s,
    "radarReady": %s,
    "radarAcked": %s
  },
  "widgets": {
    "enabled": %s,
    "theme": "%s",
    "frameStyle": "%s",
    "glow": %d,
    "radarEnabled": %s
  }
}
]],
            report.timestamp,
            report.bridge.state:gsub('"', '\\"'),
            report.bridge.reverseChannel:gsub('"', '\\"'),
            report.bridge.sessionMasked:gsub('"', '\\"'),
            report.bridge.outbox,
            report.bridge.pendingAck,
            report.bridge.retries,
            report.bridge.errors,
            report.bridge.cefInjection:gsub('"', '\\"'),
            tostring(report.bridge.widgetsReady),
            tostring(report.bridge.radarReady),
            tostring(report.bridge.radarAcked),
            tostring(report.widgets.enabled),
            report.widgets.theme:gsub('"', '\\"'),
            report.widgets.frameStyle:gsub('"', '\\"'),
            report.widgets.glow,
            tostring(report.widgets.radarEnabled)
        )

        f:write(jsonText)
        f:close()
        return exportPath
    end)

    if ok then
        self.saveStatusText = u8("[SUCCESS] Отчет сохранен: ") .. tostring(resOrErr)
        self.saveStatusIsError = false
        self.saveStatusTimeMs = self:getNowMs()
        return true, resOrErr
    else
        self.saveStatusText = u8("[ERROR] Ошибка экспорта: ") .. tostring(resOrErr)
        self.saveStatusIsError = true
        self.saveStatusTimeMs = self:getNowMs()
        return false, resOrErr
    end
end

-- ============================================================================
-- FIX 4: mimgui Lifecycle Management (OnFrame, LockPlayer, HideCursor, X Close)
-- ============================================================================
function ArzHudDevTools:setupRender()
    if not hasImgui or not imgui or not imgui.OnFrame then return end

    if self.frameSub and self.frameSub.Unsubscribe then
        self.frameSub:Unsubscribe()
        self.frameSub = nil
    end

    local sub = imgui.OnFrame(
        function()
            return (self.isOpen == true and self.win[0] == true)
        end,
        function()
            if not self.win[0] then
                if self.isOpen then
                    self:close()
                end
                return
            end

            self:pollExternalChanges()
            self:updateRehudStatus()
            self:processPendingLiveSave()

            imgui.SetNextWindowSize(imgui.ImVec2(640, 520), imgui.Cond.FirstUseEver)
            imgui.PushStyleVarFloat(imgui.StyleVar.WindowRounding, 8.0)
            imgui.PushStyleColor(imgui.Col.WindowBg, hexToImVec4("#150e1c", 0.96))
            imgui.PushStyleColor(imgui.Col.TitleBg, hexToImVec4("#241432", 1.0))
            imgui.PushStyleColor(imgui.Col.TitleBgActive, hexToImVec4("#2a1838", 1.0))
            imgui.PushStyleColor(imgui.Col.Button, hexToImVec4("#241730", 1.0))
            imgui.PushStyleColor(imgui.Col.ButtonHovered, hexToImVec4("#3b2250", 1.0))
            imgui.PushStyleColor(imgui.Col.ButtonActive, hexToImVec4("#522b72", 1.0))

            local isWindowOpen = imgui.Begin(u8("ArizonaHUD 3.0 DevTools & Widget Editor##ahdev"), self.win, imgui.WindowFlags.NoCollapse)

            -- FIX 4: Immediate sync if user clicked 'X'
            if not self.win[0] then
                imgui.End()
                imgui.PopStyleColor(6)
                imgui.PopStyleVar()
                self:close()
                return
            end

            if isWindowOpen then
                if imgui.Button(u8("  Диагностика  "), imgui.ImVec2(140, 28)) then self.activeTab = 1 end
                imgui.SameLine()
                if imgui.Button(u8("  Виджеты (Widget Editor)  "), imgui.ImVec2(190, 28)) then self.activeTab = 2 end
                imgui.SameLine()
                imgui.TextColored(hexToImVec4("#8a8094"), u8("| /huddev / /ahdev"))

                if #self.conflictNoticeText > 0 then
                    imgui.SameLine()
                    imgui.TextColored(hexToImVec4("#ff3b55"), self.conflictNoticeText)
                elseif #self.externalNoticeText > 0 then
                    imgui.SameLine()
                    imgui.TextColored(hexToImVec4("#f2c46b"), self.externalNoticeText)
                end

                imgui.Separator()

                if self.activeTab == 1 then
                    self:renderDiagnosticsTab()
                else
                    self:renderWidgetsTab()
                end
                imgui.End()
            else
                imgui.End()
                self:close()
            end
            imgui.PopStyleColor(6)
            imgui.PopStyleVar()
        end
    )

    sub.LockPlayer = true
    sub.HideCursor = false
    self.frameSub = sub
end

function ArzHudDevTools:toggle(arg)
    arg = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if arg == "widgets" or arg == "widget" then
        self.activeTab = 2
        self.win[0] = true
        self.isOpen = true
    elseif arg == "diag" or arg == "diagnostics" or arg == "status" then
        self.activeTab = 1
        self.win[0] = true
        self.isOpen = true
    else
        if self.isOpen then
            self:close()
            return
        else
            self.win[0] = true
            self.isOpen = true
        end
    end

    if self.isOpen then
        self:syncUiFromLiveConfig()
        if not self.frameSub then
            self:setupRender()
        end
    end
end

function ArzHudDevTools:close()
    self:checkLiveApplyMode()

    if self.pendingLiveSave then
        if self.uiLiveApply[0] then
            local ok, err = self:applyChanges(true)
            if not ok then
                if self.deps and self.deps.Logger and self.deps.Logger.warn then
                    self.deps.Logger.warn("DEVTOOLS", "Live apply save failed upon window close: " .. tostring(err))
                end
                -- FIX 2: Roll back uncommitted live previews if disk save failed upon close!
                self:revertLivePreview()
                self.saveState = "SAVE_FAILED"
            end
        else
            self:revertLivePreview()
            self.pendingLiveSave = false
        end
    else
        if not self.uiLiveApply[0] then
            self:revertLivePreview()
        else
            -- FIX 2: Live Apply is ON but pendingLiveSave is false (e.g. unresolved conflict or save failed):
            -- Roll back any active live preview fields to persisted snapshot so live is clean!
            if next(self.activeLivePreviewFields or {}) ~= nil then
                self:revertLivePreview()
            end
        end
    end

    self.isOpen = false
    self.win[0] = false
    self:setCalibration(false)
end

function ArzHudDevTools:destroy()
    self:close()
    if self.frameSub and self.frameSub.Unsubscribe then
        self.frameSub:Unsubscribe()
        self.frameSub = nil
    end
end

-- ============================================================================
-- Tabs rendering
-- ============================================================================
function ArzHudDevTools:renderDiagnosticsTab()
    local sum = self.deps.getBridgeStatusSummary and self.deps.getBridgeStatusSummary() or {}

    imgui.TextColored(hexToImVec4("#f2c46b"), u8("=== СОСТОЯНИЕ МОСТА И ТЕЛЕМЕТРИЯ ==="))
    imgui.Columns(2, "bridge_metrics", false)
    imgui.SetColumnWidth(0, 240)

    imgui.Text(u8("Состояние ArzBridge:")); imgui.NextColumn()
    local stateStr = tostring(sum.bridgeState or "UNKNOWN")
    local stateCol = (stateStr == "CONNECTED") and hexToImVec4("#7dff9a") or hexToImVec4("#ff3b55")
    imgui.TextColored(stateCol, stateStr); imgui.NextColumn()

    imgui.Text(u8("Обратный канал:")); imgui.NextColumn()
    local revStr = tostring(sum.reverseChannel or "UNKNOWN")
    local revCol = (revStr:find("ACTIVE") ~= nil) and hexToImVec4("#7dff9a") or hexToImVec4("#ffb05c")
    imgui.TextColored(revCol, revStr); imgui.NextColumn()

    imgui.Text(u8("ID сессии:")); imgui.NextColumn()
    imgui.Text(tostring(sum.sessionId or "NONE")); imgui.NextColumn()

    imgui.Text(u8("Исходящий буфер (outbox):")); imgui.NextColumn()
    imgui.Text(tostring(sum.outboxCount or 0)); imgui.NextColumn()

    imgui.Text(u8("Ожидают ACK:")); imgui.NextColumn()
    imgui.Text(tostring(sum.pendingAck or 0)); imgui.NextColumn()

    imgui.Text(u8("Повторные отправки (retries):")); imgui.NextColumn()
    imgui.Text(tostring(sum.retries or 0)); imgui.NextColumn()

    imgui.Text(u8("Ошибки ACK:")); imgui.NextColumn()
    local errCount = tonumber(sum.errors or 0)
    local errCol = (errCount == 0) and hexToImVec4("#7dff9a") or hexToImVec4("#ff3b55")
    imgui.TextColored(errCol, tostring(errCount)); imgui.NextColumn()

    imgui.Text(u8("Готовность виджетов:")); imgui.NextColumn()
    local wReady = (sum.widgetsReady == true)
    imgui.TextColored(wReady and hexToImVec4("#7dff9a") or hexToImVec4("#ff3b55"), wReady and "READY" or "WAITING"); imgui.NextColumn()

    imgui.Text(u8("Готовность радара:")); imgui.NextColumn()
    local rReady = (sum.radarReady == true)
    imgui.TextColored(rReady and hexToImVec4("#7dff9a") or hexToImVec4("#ff3b55"), rReady and "READY" or "WAITING"); imgui.NextColumn()

    imgui.Text(u8("ACK радара сессии:")); imgui.NextColumn()
    local isRadarAcked = (self.deps.getRadarAcked and self.deps.getRadarAcked() == true) or (sum.radarAcked == true)
    imgui.TextColored(isRadarAcked and hexToImVec4("#7dff9a") or hexToImVec4("#ff3b55"), isRadarAcked and "CONFIRMED" or "WAITING"); imgui.NextColumn()

    imgui.Columns(1)
    imgui.Separator()

    imgui.TextColored(hexToImVec4("#f2c46b"), u8("=== УПРАВЛЕНИЕ И ДЕБАГ ==="))
    if imgui.Button(u8("Тестовая перезагрузка CEF (/rehud)"), imgui.ImVec2(280, 26)) then
        self:triggerRehud()
    end
    imgui.SameLine()
    if imgui.Button(u8("Экспорт отчета диагностики"), imgui.ImVec2(240, 26)) then
        self:exportDiagnosticReport()
    end

    if self.deps.Logger and self.deps.Logger.isDebugEnabled and self.deps.Logger.setDebugEnabled then
        local isDbg = self.deps.Logger.isDebugEnabled()
        local dbgBool = makeBool(isDbg)
        if imgui.Checkbox(u8("Включить подробный DEBUG лог в moonloader.log"), dbgBool) then
            self.deps.Logger.setDebugEnabled(dbgBool[0] == true)
        end
    end

    if #self.saveStatusText > 0 then
        local col = self.saveStatusIsError and hexToImVec4("#ff3b55") or hexToImVec4("#7dff9a")
        imgui.TextColored(col, self.saveStatusText)
    end
end

function ArzHudDevTools:renderWidgetsTab()
    if self.hasConflict then
        imgui.PushStyleColor(imgui.Col.ChildBg, hexToImVec4("#240c14", 0.95))
        if imgui.BeginChild("conflict_box", imgui.ImVec2(0, 75), true) then
            imgui.TextColored(hexToImVec4("#ff3b55"), u8("ВНИМАНИЕ! Обнаружен конфликт: часть полей изменена извне через /hudwidgets."))
            if imgui.Button(u8("Принять внешние изменения"), imgui.ImVec2(220, 24)) then
                self:resolveConflict("accept_external")
            end
            imgui.SameLine()
            if imgui.Button(u8("Оставить свои (Перезаписать)"), imgui.ImVec2(220, 24)) then
                self:resolveConflict("keep_draft")
            end
        end
        imgui.EndChild()
        imgui.PopStyleColor(1)
        imgui.Separator()
    end

    local sliderEditFinished = false
    local sliderDragging = false

    -- FIX 3: Master switch Checkbox (single sync)
    if imgui.Checkbox(u8("Включить кастомизацию виджетов (enabled)"), self.uiEnabled) then
        self.draft.enabled = (self.uiEnabled[0] == true)
        self.userModified["enabled"] = true
        self.isDirty = true
        self:onDiscreteControlChanged()
    end
    imgui.Separator()

    imgui.Columns(2, "widgets_layout", false)
    imgui.SetColumnWidth(0, 380)

    -- Left Column: General Appearance
    imgui.TextColored(hexToImVec4("#f2c46b"), u8("Общее оформление"))

    -- FIX 3: Theme Combo (single sync)
    if imgui.ComboStr(u8("Тема (Theme)"), self.uiThemeIdx, THEME_ITEMS) then
        local t = THEMES[self.uiThemeIdx[0] + 1]
        self.draft.theme = t and t.id or "amethyst"
        self.userModified["theme"] = true
        self.isDirty = true
        self:onDiscreteControlChanged()
    end

    -- FIX 3: Frame Style Combo (single sync)
    if imgui.ComboStr(u8("Стиль рамки"), self.uiFrameIdx, FRAME_ITEMS) then
        local f = FRAMES[self.uiFrameIdx[0] + 1]
        self.draft.frameStyle = f and f.id or "bracket"
        self.userModified["frameStyle"] = true
        self.isDirty = true
        self:onDiscreteControlChanged()
    end

    -- Glow Slider
    if imgui.SliderInt(u8("Свечение (Glow %)"), self.uiGlow, 0, 100) then
        self.draft.glow = math.max(0, math.min(100, self.uiGlow[0]))
        self.userModified["glow"] = true
        self.isDirty = true
        sliderDragging = true
    end
    if imgui.IsItemDeactivatedAfterEdit() then
        sliderEditFinished = true
    end

    imgui.Separator()
    imgui.TextColored(hexToImVec4("#f2c46b"), u8("Кастомные элементы"))

    -- FIX 3: Custom widget checkboxes (single sync)
    if imgui.Checkbox(u8("Damage Informer"), self.uiDamage) then
        if not self.draft.damage then self.draft.damage = {} end
        self.draft.damage.enabled = (self.uiDamage[0] == true)
        self.userModified["damage.enabled"] = true
        self.isDirty = true
        self:onDiscreteControlChanged()
    end

    if imgui.Checkbox(u8("PayDay виджет"), self.uiPayday) then
        if not self.draft.payday then self.draft.payday = {} end
        self.draft.payday.enabled = (self.uiPayday[0] == true)
        self.userModified["payday.enabled"] = true
        self.isDirty = true
        self:onDiscreteControlChanged()
    end

    if imgui.Checkbox(u8("Время (/time)"), self.uiTime) then
        if not self.draft.time then self.draft.time = {} end
        self.draft.time.enabled = (self.uiTime[0] == true)
        self.userModified["time.enabled"] = true
        self.isDirty = true
        self:onDiscreteControlChanged()
    end

    imgui.NextColumn()

    -- Right Column: Radar Settings
    imgui.TextColored(hexToImVec4("#f2c46b"), u8("Настройки Радара"))

    -- FIX 3: Radar checkboxes & combo (single sync)
    if imgui.Checkbox(u8("Рамка радара (radar.enabled)"), self.uiRadarEnabled) then
        if not self.draft.radar then self.draft.radar = {} end
        self.draft.radar.enabled = (self.uiRadarEnabled[0] == true)
        self.userModified["radar.enabled"] = true
        self.isDirty = true
        self:onDiscreteControlChanged()
    end

    if imgui.ComboStr(u8("Рамка радара"), self.uiRadarFrameIdx, FRAME_ITEMS) then
        local rf = FRAMES[self.uiRadarFrameIdx[0] + 1]
        if not self.draft.radar then self.draft.radar = {} end
        self.draft.radar.frameStyle = rf and rf.id or "bracket"
        self.userModified["radar.frameStyle"] = true
        self.isDirty = true
        self:onDiscreteControlChanged()
    end

    if imgui.SliderInt(u8("Смещение X"), self.uiRadarX, -300, 300) then
        if not self.draft.radar then self.draft.radar = {} end
        self.draft.radar.offsetX = self.uiRadarX[0]
        self.userModified["radar.offsetX"] = true
        self.isDirty = true
        sliderDragging = true
    end
    if imgui.IsItemDeactivatedAfterEdit() then
        sliderEditFinished = true
    end

    if imgui.SliderInt(u8("Смещение Y"), self.uiRadarY, -300, 300) then
        if not self.draft.radar then self.draft.radar = {} end
        self.draft.radar.offsetY = self.uiRadarY[0]
        self.userModified["radar.offsetY"] = true
        self.isDirty = true
        sliderDragging = true
    end
    if imgui.IsItemDeactivatedAfterEdit() then
        sliderEditFinished = true
    end

    if imgui.SliderInt(u8("Масштаб %"), self.uiRadarScale, 40, 200) then
        if not self.draft.radar then self.draft.radar = {} end
        self.draft.radar.scale = self.uiRadarScale[0]
        self.userModified["radar.scale"] = true
        self.isDirty = true
        sliderDragging = true
    end
    if imgui.IsItemDeactivatedAfterEdit() then
        sliderEditFinished = true
    end

    if imgui.Checkbox(u8("Режим калибровки радара"), self.uiRadarCalibrating) then
        self:setCalibration(self.uiRadarCalibrating[0] == true)
    end

    if imgui.Button(u8("Сброс радара по умолчанию"), imgui.ImVec2(240, 24)) then
        self:resetRadarDefaults()
    end

    imgui.Columns(1)
    imgui.Separator()

    if imgui.Checkbox(u8("Live Apply (Синхронизация на лету)"), self.uiLiveApply) then
        self:handleLiveApplyTransition(self.uiLiveApply[0] == true)
    end
    imgui.SameLine()

    if not self.uiLiveApply[0] then
        if imgui.Button(u8("Применить"), imgui.ImVec2(130, 28)) then
            self:applyChanges(true)
        end
        imgui.SameLine()
    end

    if self.saveState == "SAVE_FAILED" or (self.uiLiveApply[0] and self.isDirty and not self.pendingLiveSave) then
        if imgui.Button(u8("Повторить сохранение"), imgui.ImVec2(180, 28)) then
            self:retryManualSave()
        end
        imgui.SameLine()
    end

    if imgui.Button(u8("Отмена"), imgui.ImVec2(100, 28)) then
        self:cancelChanges()
    end
    imgui.SameLine()

    if imgui.Button(u8("Сброс всех настроек"), imgui.ImVec2(170, 28)) then
        self:resetToDefaults()
    end

    -- FIX 3: Sliders Live Apply & debounced save processing (NO duplicate discrete syncs!)
    if self.uiLiveApply[0] then
        local now = self:getNowMs()

        -- 1. Slider dragging: throttled CEF preview (>= 60ms, 0 disk writes)
        if sliderDragging and (now - self.lastLiveSyncMs >= 60) then
            self.lastLiveSyncMs = now
            self:applyChanges(false)
        end

        -- 2. Slider release: immediate single atomic write
        if sliderEditFinished then
            self.pendingLiveSave = false
            self:applyChanges(true)
        else
            -- 3. Debounced pending disk commit
            self:processPendingLiveSave()
        end
    end

    if #self.saveStatusText > 0 then
        local col = self.saveStatusIsError and hexToImVec4("#ff3b55") or hexToImVec4("#7dff9a")
        imgui.TextColored(col, self.saveStatusText)
    end
end

function ArzHudDevTools.init(deps)
    if currentInstance and type(currentInstance.destroy) == "function" then
        currentInstance:destroy()
    end
    currentInstance = ArzHudDevTools.new(deps)
    return currentInstance
end

return ArzHudDevTools
