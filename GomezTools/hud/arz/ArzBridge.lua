-- GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
-- ============================================================================
-- ArizonaHUD 3.0 — Reliable Lua <-> CEF Event Bridge (Phase 1.4 Diagnostics)
-- Compatibility: Lua 5.1 / LuaJIT, MoonLoader x86, CP1251 source files
-- ============================================================================

local ArzBridge = {}
ArzBridge.__index = ArzBridge

-- Configuration constants
local MAX_OUTBOX_SIZE = 32
local DEFAULT_TIMEOUT_MS = 600
local MAX_RETRIES = 3
local PROTOCOL_PREFIX = "ARZHUD|"
local HANDSHAKE_TIMEOUT_MS = 1500
local MAX_PACKET_LENGTH = 4096
local STREAM_FLUSH_INTERVAL_MS = 50 -- Coalescing telemetry rate limit
local SUMMARY_INTERVAL_MS = 60000   -- Periodic performance summary interval (60s)

-- Allowed inbound event names whitelist (security: prevent unauthorized Lua invocation)
local ALLOWED_INBOUND_EVENTS = {
    ["theme_changed"] = true,
    ["radar_calibrated"] = true,
    ["request_sync"] = true,
    ["component_ready"] = true,
    ["save_general_settings"] = true,
    ["request_config_sync"] = true,
    ["menu_closed"] = true,
    ["menu_opened"] = true,
    ["menu_open_failed"] = true,
    ["menu_close_rejected"] = true,
    ["hud_alive"] = true,
    ["hud_context_lost"] = true,
    ["hud_eval_failed"] = true,
    ["set_hud_style"] = true, -- [FIX 2026-12-14] HUD style cards in /hudmenu
    ["set_cef_mode"] = true, -- [2026-12-21] "CEF browser" tab in /hudmenu (lite/eco/snow)
    ["online_action"] = true, -- [ONLINE 2026-12-14] online tab / banner actions
    ["online_sync_result"] = true -- [ONLINE 2026-12-14] /time sync result from online.js
}

-- Bridge State enum
ArzBridge.STATE = {
    DISCONNECTED = "DISCONNECTED",
    INITIALIZING = "INITIALIZING",
    CONNECTED = "CONNECTED",
    DEGRADED_UNILATERAL = "DEGRADED_UNILATERAL" -- Fallback if reverse channel is absent
}

function ArzBridge.new(options)
    options = options or {}
    local self = setmetatable({}, ArzBridge)

    self.state = ArzBridge.STATE.DISCONNECTED
    self.sessionId = 0
    self.seqCounter = 0
    self.reverseChannelActive = false
    self.handshakeStartTime = 0

    -- Reliable outbox: seq -> { seq, msg, retries, nextRetryTime, timeoutTime, onSuccess, onFailure }
    self.outbox = {}
    self.outboxCount = 0

    -- Coalescing telemetry buffer for latest-value streaming
    self.telemetryBuffer = {}
    self.telemetryDirty = false
    self.lastStreamFlushTime = 0
    self.lastTelemetryFlushLogTime = 0
    self.telemetryFlushLogCount = 0

    -- Callback invoked when session becomes READY (used to push authoritative Snapshot)
    self.onSessionReady = options.onSessionReady or nil

    -- Callback for whitelisted inbound custom events from CEF
    self.onCustomEvent = options.onCustomEvent or nil

    -- Injected transport callbacks
    self.downTransport = options.downTransport or function(code)
        if _G.evalanon then _G.evalanon(code) end
    end

    -- JSON encoder / decoder hooks
    self.encodeJson = options.encodeJson or (_G.encodeJson or function(t)
        local function serialize(val)
            local tv = type(val)
            if tv == "string" then
                return string.format("%q", val):gsub("\n", "\\n"):gsub("\r", "\\r")
            elseif tv == "number" then
                -- Safe formatting for up to 99 trillion (IEEE 754 double exact integer)
                if val == math.floor(val) and math.abs(val) < 1e15 then
                    return string.format("%.0f", val)
                end
                return tostring(val)
            elseif tv == "boolean" then
                return tostring(val)
            elseif tv == "table" then
                local isArr = (#val > 0)
                local parts = {}
                if isArr then
                    for i = 1, #val do
                        table.insert(parts, serialize(val[i]))
                    end
                    return "[" .. table.concat(parts, ",") .. "]"
                else
                    for k, v in pairs(val) do
                        table.insert(parts, string.format("%q:%s", tostring(k), serialize(v)))
                    end
                    return "{" .. table.concat(parts, ",") .. "}"
                end
            elseif val == nil then
                return "null"
            end
            return "null"
        end
        return serialize(t)
    end)

    self.decodeJson = options.decodeJson or (_G.decodeJson or function(str)
        error("decodeJson not configured")
    end)

    -- Structured logger callback: supports logger(category, level, msg) or logger(msg)
    self.logger = options.logger or function(category, level, msg)
        if _G.print then
            if level and msg then
                _G.print(string.format("[ArizonaHUD] [%s] [%s] %s", category or "BRIDGE", level, msg))
            else
                _G.print(string.format("[ArizonaHUD] [BRIDGE] [INFO] %s", tostring(category)))
            end
        end
    end

    self.getTimeMs = options.getTimeMs or function()
        if _G.os and _G.os.clock then
            return math.floor(_G.os.clock() * 1000)
        end
        return math.floor(os.time() * 1000)
    end

    -- Diagnostic telemetry and performance counters (Phase 1.4)
    self.stats = {
        commandsSent = 0,
        ackOk = 0,
        ackError = 0,
        retries = 0,
        droppedPackets = 0,
        telemetryFlushes = 0,
        lastReadyTime = 0,
        lastAckTime = 0
    }
    self.lastSummaryTime = self.getTimeMs()

    return self
end

-- Safe logging helper
function ArzBridge:log(category, level, msg)
    if self.logger then
        pcall(self.logger, category, level, msg)
    end
end

-- Retrieve copy of diagnostic statistics
function ArzBridge:getStats()
    return {
        commandsSent = self.stats.commandsSent,
        ackOk = self.stats.ackOk,
        ackError = self.stats.ackError,
        retries = self.stats.retries,
        droppedPackets = self.stats.droppedPackets,
        telemetryFlushes = self.stats.telemetryFlushes,
        lastReadyTime = self.stats.lastReadyTime,
        lastAckTime = self.stats.lastAckTime
    }
end

-- Start or restart session on HUD injection / reload
-- CRITICAL: Must be called only AFTER hud.js injection has finished transmitting
function ArzBridge:beginSession(newSessionId)
    local now = self.getTimeMs()
    self.sessionId = newSessionId or (now .. "_" .. math.random(1000, 9999))
    self.seqCounter = 0
    self.state = ArzBridge.STATE.INITIALIZING
    self.reverseChannelActive = false
    self.handshakeStartTime = now

    -- Purge old pending outbox messages from previous session
    for seq, item in pairs(self.outbox) do
        if item.onFailure then
            pcall(item.onFailure, "SESSION_RESET")
        end
    end
    self.outbox = {}
    self.outboxCount = 0

    -- Reset telemetry buffer: stale values from old session MUST NEVER be flushed into new session
    self.telemetryBuffer = {}
    self.telemetryDirty = false
    self.lastStreamFlushTime = now
    self.lastTelemetryFlushLogTime = 0
    self.telemetryFlushLogCount = 0

    self:log("BRIDGE", "INFO", string.format("Beginning new session: %s", tostring(self.sessionId)))
    if self.onSessionReset then
        pcall(self.onSessionReset, self.sessionId)
    end

    -- Dispatch init handshake ping to CEF
    local pingPayload = self.encodeJson({
        session = self.sessionId,
        type = "PING",
        ts = now
    })
    local safeSessionLit = string.format("%q", tostring(self.sessionId)):gsub("\n", "\\n"):gsub("\r", "\\r")
    local jsCode = string.format(
        "if (window.__arzBridge) { window.__arzBridge.receiveHandshake(%s); } " ..
        "else if (window.__arzHudLastEvalError && typeof cef !== 'undefined' && typeof cef.SendMessage === 'function') { " ..
        "try { cef.SendMessage('ARZHUD|' + JSON.stringify({ session: %s, type: 'EVENT', name: 'hud_eval_failed', data: window.__arzHudLastEvalError }), 0); } catch(e) {} }",
        pingPayload, safeSessionLit
    )
    self.downTransport(jsCode)
    self:log("BRIDGE", "DEBUG", string.format("Dispatched PING handshake to CEF (session: %s)", tostring(self.sessionId)))
end

-- High-frequency telemetry streaming (COALESCING: buffers latest value, flushed on tick)
function ArzBridge:sendStreaming(eventName, data)
    -- Update telemetry buffer with latest value only (zero ACK overhead, no queue bloat)
    self.telemetryBuffer[eventName] = data
    self.telemetryDirty = true
end

-- Flush coalesced telemetry buffer to CEF
function ArzBridge:flushStreaming()
    if not self.telemetryDirty then return end

    -- Only flush if session is active or in degraded unilateral mode
    if self.state ~= ArzBridge.STATE.CONNECTED and self.state ~= ArzBridge.STATE.DEGRADED_UNILATERAL then
        return
    end

    local now = self.getTimeMs()
    self.lastStreamFlushTime = now
    self.telemetryDirty = false
    self.stats.telemetryFlushes = self.stats.telemetryFlushes + 1

    for eventName, data in pairs(self.telemetryBuffer) do
        local dataStr
        if type(data) == "table" then
            dataStr = self.encodeJson(data)
        elseif type(data) == "string" then
            dataStr = string.format("%q", data)
        elseif type(data) == "number" then
            -- Safe formatting up to 99 trillion (no scientific notation)
            if data == math.floor(data) and math.abs(data) < 1e15 then
                dataStr = string.format("%.0f", data)
            else
                dataStr = tostring(data)
            end
        elseif type(data) == "boolean" then
            dataStr = tostring(data)
        else
            dataStr = "null"
        end

        local jsCode = string.format(
            "if (window.__arzBridge) { window.__arzBridge.receiveStream('%s', %s); } " ..
            "else if (window.executeCustomEvent) { window.executeCustomEvent('%s', %s); }",
            eventName, dataStr, eventName, dataStr
        )
        self.downTransport(jsCode)
    end

    self.telemetryFlushLogCount = (self.telemetryFlushLogCount or 0) + 1
    local lastLog = self.lastTelemetryFlushLogTime or 0
    if now - lastLog >= 5000 then
        local elapsedSpan = (lastLog == 0) and 0 or math.floor(now - lastLog)
        self:log("BRIDGE", "DEBUG", string.format("Flushed coalesced telemetry (%d flushes in %dms, session: %s)",
            self.telemetryFlushLogCount, elapsedSpan, tostring(self.sessionId)))
        self.lastTelemetryFlushLogTime = now
        self.telemetryFlushLogCount = 0
    end
end

-- Reliable configuration command (Guaranteed delivery with ACK & Retry)
function ArzBridge:sendCommand(cmdName, payload, onSuccess, onFailure)
    local now = self.getTimeMs()
    self.stats.commandsSent = self.stats.commandsSent + 1

    -- If in degraded mode (no reverse channel confirmed), send directly without waiting for ACK
    if self.state == ArzBridge.STATE.DEGRADED_UNILATERAL then
        local payloadStr = (type(payload) == "table") and self.encodeJson(payload) or tostring(payload)
        local jsCode = string.format("if (window.__arzBridge) { window.__arzBridge.receiveCommandDirect('%s', %s); }", cmdName, payloadStr)
        self.downTransport(jsCode)
        self:log("BRIDGE", "DEBUG", string.format("Sending CMD direct (degraded): %s (session: %s)", cmdName, tostring(self.sessionId)))
        if onSuccess then pcall(onSuccess) end
        return 0
    end

    -- Bounded queue check (max 32 items)
    if self.outboxCount >= MAX_OUTBOX_SIZE then
        self.stats.droppedPackets = self.stats.droppedPackets + 1
        self:log("BRIDGE", "WARN", "Outbox capacity exceeded! Dropping oldest pending item.")
        local lowestSeq = nil
        for s, _ in pairs(self.outbox) do
            if not lowestSeq or s < lowestSeq then lowestSeq = s end
        end
        if lowestSeq and self.outbox[lowestSeq] then
            if self.outbox[lowestSeq].onFailure then
                pcall(self.outbox[lowestSeq].onFailure, "OUTBOX_OVERFLOW")
            end
            self.outbox[lowestSeq] = nil
            self.outboxCount = self.outboxCount - 1
        end
    end

    self.seqCounter = self.seqCounter + 1
    local seq = self.seqCounter

    local msg = {
        session = self.sessionId,
        seq = seq,
        type = "CMD",
        cmd = cmdName,
        payload = payload,
        ts = now
    }

    local item = {
        seq = seq,
        msg = msg,
        retries = 0,
        nextRetryTime = now + DEFAULT_TIMEOUT_MS,
        timeoutTime = now + (DEFAULT_TIMEOUT_MS * (MAX_RETRIES + 1)),
        onSuccess = onSuccess,
        onFailure = onFailure
    }

    self.outbox[seq] = item
    self.outboxCount = self.outboxCount + 1

    self:log("BRIDGE", "DEBUG", string.format("Sending CMD seq %d: %s (session: %s, outbox: %d)", seq, cmdName, tostring(self.sessionId), self.outboxCount))
    self:_sendOutboxItem(item)
    return seq
end

-- Internal transmission of an outbox command
function ArzBridge:_sendOutboxItem(item)
    local jsonStr = self.encodeJson(item.msg)
    local jsCode = string.format("if (window.__arzBridge) { window.__arzBridge.receiveCommand(%s); }", jsonStr)
    self.downTransport(jsCode)
end

-- Inbound packet processing (called from onSendPacket when packet 220/18 with ARZHUD| is caught)
function ArzBridge:handleInboundMessage(rawText)
    local now = self.getTimeMs()

    -- 1. Type and minimum prefix length check
    if type(rawText) ~= "string" or #rawText < #PROTOCOL_PREFIX then
        return false
    end

    -- 2. Prefix check (MUST be performed BEFORE length / payload checks)
    if rawText:sub(1, #PROTOCOL_PREFIX) ~= PROTOCOL_PREFIX then
        return false -- Not an ARZHUD packet, must pass through to game/server!
    end

    -- Positively identified as ARZHUD packet.
    -- From this point on, it MUST be suppressed from network transmission (return true).

    -- 3. Maximum packet length check
    if #rawText > MAX_PACKET_LENGTH then
        self.stats.droppedPackets = self.stats.droppedPackets + 1
        self:log("BRIDGE", "WARN", string.format("ARZHUD packet length (%d) exceeds max limit (%d). Suppressing from network without executing.", #rawText, MAX_PACKET_LENGTH))
        return true -- Suppress oversized packet from network, do NOT execute
    end

    -- 4. Minimum payload length check (prefix + at least "{}" or similar)
    if #rawText < #PROTOCOL_PREFIX + 2 then
        self.stats.droppedPackets = self.stats.droppedPackets + 1
        self:log("BRIDGE", "WARN", "Truncated ARZHUD packet body. Suppressing from network.")
        return true -- Suppress truncated packet from network
    end

    -- 5. JSON format check
    local body = rawText:sub(#PROTOCOL_PREFIX + 1)
    local ok, msg = pcall(self.decodeJson, body)
    if not ok or type(msg) ~= "table" then
        self.stats.droppedPackets = self.stats.droppedPackets + 1
        self:log("BRIDGE", "WARN", "Malformed JSON in ARZHUD packet: " .. tostring(body):sub(1, 100))
        return true -- Suppress malformed ARZHUD packet from network, do NOT execute
    end

    -- 6. Mandatory Session ID validation (MANDATORY: msg.session must exist and match active session)
    if not msg.session or tostring(msg.session) ~= tostring(self.sessionId) then
        self.stats.droppedPackets = self.stats.droppedPackets + 1
        self:log("BRIDGE", "WARN", string.format("Ignoring message with invalid/stale session: %s (active: %s)", tostring(msg.session), tostring(self.sessionId)))
        return true -- Suppress invalid session packet from network
    end

    -- 7. Message type dispatch & validation
    local mType = msg.type
    if mType == "READY" then
        -- READY is valid during INITIALIZING or recovery from DEGRADED_UNILATERAL
        local wasNotConnected = (self.state ~= ArzBridge.STATE.CONNECTED)
        local wasDegraded = (self.state == ArzBridge.STATE.DEGRADED_UNILATERAL)
        self.reverseChannelActive = true
        self.state = ArzBridge.STATE.CONNECTED
        self.stats.lastReadyTime = now

        local rtt = (self.handshakeStartTime > 0) and (now - self.handshakeStartTime) or 0
        self:log("BRIDGE", "INFO", string.format("Received READY from CEF (session: %s, rtt: %dms)", tostring(self.sessionId), rtt))

        if wasDegraded then
            self:log("BRIDGE", "INFO", string.format("Reverse channel RESTORED: DEGRADED_UNILATERAL -> CONNECTED (session: %s)", tostring(self.sessionId)))
        elseif wasNotConnected then
            self:log("BRIDGE", "INFO", string.format("Bridge state -> CONNECTED (reverse channel ACTIVE, session: %s)", tostring(self.sessionId)))
        end

        -- Flush pending outbox queue
        for _, item in pairs(self.outbox) do
            self:_sendOutboxItem(item)
        end

        -- Trigger authoritative snapshot sync callback if registered
        if wasNotConnected and self.onSessionReady then
            local okSync, syncErr = pcall(self.onSessionReady)
            if not okSync then
                self:log("BRIDGE", "ERROR", "Error in onSessionReady callback: " .. tostring(syncErr))
            end
        end

        -- Flush initial telemetry snapshot immediately
        self:flushStreaming()

    elseif mType == "ACK" then
        local seq = tonumber(msg.seq)
        local status = tostring(msg.status or "")

        -- Validate seq and status format
        if not seq or seq <= 0 or (status ~= "OK" and status ~= "DUPLICATE_OK" and status ~= "ERROR") then
            self.stats.droppedPackets = self.stats.droppedPackets + 1
            self:log("ACK", "WARN", "Invalid ACK message format: seq=" .. tostring(msg.seq) .. ", status=" .. status)
            return true
        end

        local item = self.outbox[seq]
        local elapsed = item and (now - (item.msg.ts or now)) or 0
        local cmdName = item and item.msg.cmd or "unknown"

        if status == "OK" or status == "DUPLICATE_OK" then
            -- Command succeeded on client!
            self.stats.ackOk = self.stats.ackOk + 1
            self.stats.lastAckTime = now
            self:log("ACK", "INFO", string.format("Received ACK %s for cmd seq %d (%s, elapsed: %dms, retries: %d)", status, seq, cmdName, elapsed, item and item.retries or 0))

            if item then
                self.outbox[seq] = nil
                self.outboxCount = math.max(0, self.outboxCount - 1)
                if item.onSuccess then
                    pcall(item.onSuccess, msg)
                end
            end
        elseif status == "ERROR" then
            -- Command failed on client: DO NOT treat as success!
            self.stats.ackError = self.stats.ackError + 1
            self:log("ACK", "WARN", string.format("Received ACK ERROR for cmd seq %d (%s, err: %s, elapsed: %dms)", seq, cmdName, tostring(msg.error), elapsed))

            if item then
                if item.retries < MAX_RETRIES then
                    -- Schedule retry with exponential backoff
                    item.retries = item.retries + 1
                    item.nextRetryTime = now + (DEFAULT_TIMEOUT_MS * (2 ^ item.retries))
                    self:log("BRIDGE", "WARN", string.format("Scheduled retry %d/%d for failed cmd seq %d (%s)", item.retries, MAX_RETRIES, seq, cmdName))
                else
                    -- Max retries exhausted
                    self.outbox[seq] = nil
                    self.outboxCount = math.max(0, self.outboxCount - 1)
                    self:log("BRIDGE", "ERROR", string.format("Command seq %d (%s) failed on client: max retries (%d) exhausted", seq, cmdName, MAX_RETRIES))
                    if item.onFailure then
                        pcall(item.onFailure, "CLIENT_ERROR: " .. tostring(msg.error))
                    end
                end
            end
        end

    elseif mType == "EVENT" then
        -- Strict whitelist check for event names
        local evName = tostring(msg.name or "")
        if ALLOWED_INBOUND_EVENTS[evName] then
            self:log("BRIDGE", "DEBUG", string.format("Received inbound custom event: %s", evName))
            if self.onCustomEvent then
                pcall(self.onCustomEvent, evName, msg.data, msg.session)
            end
        else
            self.stats.droppedPackets = self.stats.droppedPackets + 1
            self:log("BRIDGE", "WARN", "Blocked unauthorized event from CEF: " .. evName)
        end
    else
        self.stats.droppedPackets = self.stats.droppedPackets + 1
        self:log("BRIDGE", "WARN", "Unknown ARZHUD message type: " .. tostring(mType))
    end

    return true -- Successfully handled ARZHUD packet; suppress from network
end

-- Explicit transition to DEGRADED_UNILATERAL (on handshake timeout or direct trigger)
function ArzBridge:switchToDegraded()
    if self.state ~= ArzBridge.STATE.DEGRADED_UNILATERAL then
        self.state = ArzBridge.STATE.DEGRADED_UNILATERAL
        self.reverseChannelActive = false

        -- Flush all pending outbox items blindly in degraded mode
        for seq, item in pairs(self.outbox) do
            local payloadStr = (type(item.msg.payload) == "table") and self.encodeJson(item.msg.payload) or tostring(item.msg.payload)
            local jsCode = string.format("if (window.__arzBridge) { window.__arzBridge.receiveCommandDirect('%s', %s); }", item.msg.cmd, payloadStr)
            self.downTransport(jsCode)
            if item.onSuccess then pcall(item.onSuccess) end
        end
        self.outbox = {}
        self.outboxCount = 0

        -- Still sync snapshot in degraded mode
        if self.onSessionReady then
            pcall(self.onSessionReady)
        end
        self:flushStreaming()
    end
end

-- Periodic tick function (called in Lua main loop)
function ArzBridge:tick()
    local now = self.getTimeMs()

    -- 1. Coalescing Telemetry Flush (Rate-regulated, e.g. 50 ms)
    if self.telemetryDirty and (now - self.lastStreamFlushTime >= STREAM_FLUSH_INTERVAL_MS) then
        self:flushStreaming()
    end

    -- 2. Check handshake timeout in INITIALIZING state
    if self.state == ArzBridge.STATE.INITIALIZING then
        if now - self.handshakeStartTime > HANDSHAKE_TIMEOUT_MS then
            self:log("BRIDGE", "WARN", string.format("Handshake timeout (%dms) - reverse channel unconfirmed. Switched to DEGRADED_UNILATERAL (session: %s)", HANDSHAKE_TIMEOUT_MS, tostring(self.sessionId)))
            self:switchToDegraded()
            return
        end
    end

    -- 3. Process retries in CONNECTED state
    if self.state == ArzBridge.STATE.CONNECTED then
        local expiredSeqs = {}
        for seq, item in pairs(self.outbox) do
            if now >= item.nextRetryTime then
                if item.retries < MAX_RETRIES then
                    item.retries = item.retries + 1
                    -- Exponential backoff: 600ms, 1200ms, 2400ms
                    item.nextRetryTime = now + (DEFAULT_TIMEOUT_MS * (2 ^ item.retries))
                    self.stats.retries = self.stats.retries + 1
                    self:log("BRIDGE", "WARN", string.format("Retrying CMD seq %d (%s, attempt %d/%d, session: %s)", seq, item.msg.cmd, item.retries, MAX_RETRIES, tostring(self.sessionId)))
                    self:_sendOutboxItem(item)
                else
                    table.insert(expiredSeqs, seq)
                end
            end
        end

        for _, seq in ipairs(expiredSeqs) do
            local item = self.outbox[seq]
            if item then
                self.outbox[seq] = nil
                self.outboxCount = math.max(0, self.outboxCount - 1)
                self.stats.ackError = self.stats.ackError + 1
                self:log("BRIDGE", "ERROR", string.format("Command seq %d (%s) timed out: max retries (%d) exhausted (session: %s)", seq, item.msg.cmd, MAX_RETRIES, tostring(self.sessionId)))
                if item.onFailure then
                    pcall(item.onFailure, "TIMEOUT_MAX_RETRIES")
                end
            end
        end
    end

    -- 4. Periodic performance summary (every 60s)
    if (now - self.lastSummaryTime >= SUMMARY_INTERVAL_MS) then
        self.lastSummaryTime = now
        self:log("PERF", "INFO", string.format("Bridge summary (60s): state=%s, sent=%d, ackOk=%d, ackErr=%d, retries=%d, queue=%d, dropped=%d, flushes=%d",
            self.state, self.stats.commandsSent, self.stats.ackOk, self.stats.ackError, self.stats.retries, self.outboxCount, self.stats.droppedPackets, self.stats.telemetryFlushes))
    end
end

return ArzBridge
