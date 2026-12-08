local G = getgenv()

if G.__BALL_PARRY_GUI and type(G.__BALL_PARRY_GUI.stop) == "function" then
    pcall(G.__BALL_PARRY_GUI.stop)
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local fireSignal = firesignal
local getConnections = getconnections
local getUpvalues = getupvalues
local getUpvalue = getupvalue
local debugGetUpvalue = debug and debug.getupvalue
local debugInfo = debug and debug.info
local clipboard = setclipboard or toclipboard

local CONTACT_RADIUS = 12
local BASE_TRIGGER_TTI = 0.18
local MIN_TRIGGER_TTI = 0.10
local SPEED_WINDOW_REDUCTION = 0.0004
local PING_WINDOW_FACTOR = 0.50
local MAX_PING_BUFFER = 0.060
local MAX_VISUAL_RADIUS = 42
local MAX_LINEAR_MISS = 22
local MIN_CLOSING_SPEED = 7
local POSITION_VELOCITY_MAX_AGE = 0.05
local TARGET_STABLE_TIME = 0.025
local TARGET_STABLE_SAMPLES = 2

local RETRY_INTERVAL = 0.15
local FALLBACK_CONFIRM_WINDOW = 0.32
local DEBUG_INTERVAL = 0.16
local POSITION_SAMPLE_MIN_DT = 0.012
local POSITION_SAMPLE_MAX_DT = 0.25

local state = {
    alive = true,
    enabled = true,
    stopping = false,
    stopFinalized = false,
    connection = nil,
    characterConnection = nil,
    animationConnection = nil,
    inputConnection = nil,
    successConnection = nil,
    noobConnection = nil,
    m1Connection = nil,
    blockHandler = nil,
    handlerButton = nil,
    handlerMode = "UNRESOLVED",
    lastHandlerResolve = 0,
    lastBlockAttempt = 0,
    pendingFallback = nil,
    m1Stopped = false,
    lastGateLog = 0,
    visualCandidate = nil,
    lastStatus = "Ожидание мяча",
    lastUiUpdate = 0,
    radiusVisible = true
}

local ballStates = setmetatable({}, {__mode = "k"})
local logs = {}
local finalizeStop

local function log(...)
    local values = {}

    for i = 1, select("#", ...) do
        values[i] = tostring(select(i, ...))
    end

    local line = table.concat(values, " ")
    table.insert(logs, line)

    while #logs > 350 do
        table.remove(logs, 1)
    end

    print(line)
end

local function copyReport()
    if type(clipboard) == "function" then
        pcall(clipboard, table.concat(logs, "\n"))
    end
end

local gui = Instance.new("ScreenGui")
gui.Name = "BallParryController"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999
gui.Parent = player:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(260, 174)
frame.Position = UDim2.new(1, -280, 0, 100)
frame.BackgroundColor3 = Color3.fromRGB(25, 28, 38)
frame.BorderSizePixel = 0
frame.Parent = gui

Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(75, 85, 110)
stroke.Parent = frame

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -48, 0, 29)
title.Position = UDim2.fromOffset(12, 4)
title.BackgroundTransparency = 1
title.Text = "AUTO PARRY"
title.TextColor3 = Color3.fromRGB(240, 240, 250)
title.TextSize = 15
title.Font = Enum.Font.GothamBold
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = frame

local function makeButton(text, size, position, color)
    local button = Instance.new("TextButton")
    button.Size = size
    button.Position = position
    button.BackgroundColor3 = color
    button.BorderSizePixel = 0
    button.Text = text
    button.TextColor3 = Color3.fromRGB(245, 245, 250)
    button.TextSize = 13
    button.Font = Enum.Font.GothamBold
    button.Parent = frame
    Instance.new("UICorner", button).CornerRadius = UDim.new(0, 7)
    return button
end

local closeButton = makeButton(
    "×",
    UDim2.fromOffset(29, 27),
    UDim2.new(1, -35, 0, 5),
    Color3.fromRGB(145, 48, 55)
)
closeButton.TextSize = 21

local toggleButton = makeButton(
    "АВТОБЛОК: ВКЛ",
    UDim2.new(1, -24, 0, 34),
    UDim2.fromOffset(12, 39),
    Color3.fromRGB(35, 135, 85)
)

local radiusButton = makeButton(
    "СФЕРА: ВКЛ",
    UDim2.new(1, -24, 0, 29),
    UDim2.fromOffset(12, 80),
    Color3.fromRGB(45, 95, 135)
)

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -24, 0, 20)
statusLabel.Position = UDim2.fromOffset(12, 116)
statusLabel.BackgroundTransparency = 1
statusLabel.Text = state.lastStatus
statusLabel.TextColor3 = Color3.fromRGB(185, 195, 210)
statusLabel.TextSize = 11
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.Parent = frame

local zoneLabel = Instance.new("TextLabel")
zoneLabel.Size = UDim2.new(1, -24, 0, 30)
zoneLabel.Position = UDim2.fromOffset(12, 140)
zoneLabel.BackgroundTransparency = 1
zoneLabel.Text = "ЗОНА: ожидание мяча"
zoneLabel.TextColor3 = Color3.fromRGB(145, 190, 220)
zoneLabel.TextSize = 10
zoneLabel.Font = Enum.Font.Gotham
zoneLabel.TextXAlignment = Enum.TextXAlignment.Left
zoneLabel.TextYAlignment = Enum.TextYAlignment.Top
zoneLabel.Parent = frame

local radiusAdornment = Instance.new("SphereHandleAdornment")
radiusAdornment.Name = "AutoParryTriggerSphere"
radiusAdornment.Adornee = nil
radiusAdornment.Radius = 1
radiusAdornment.Color3 = Color3.fromRGB(80, 205, 255)
radiusAdornment.Transparency = 0.62
radiusAdornment.AlwaysOnTop = false
radiusAdornment.ZIndex = 5
radiusAdornment.CFrame = CFrame.new()
radiusAdornment.Visible = false
radiusAdornment.Parent = workspace

local function setRadiusVisible(value)
    state.radiusVisible = value
    radiusAdornment.Visible = value and state.visualCandidate ~= nil
    radiusButton.Text = value and "СФЕРА: ВКЛ" or "СФЕРА: ВЫКЛ"
    radiusButton.BackgroundColor3 = value
        and Color3.fromRGB(45, 95, 135)
        or Color3.fromRGB(75, 75, 85)
end

radiusButton.Activated:Connect(function()
    if state.alive then
        setRadiusVisible(not state.radiusVisible)
    end
end)

local function setEnabled(value)
    state.enabled = value

    toggleButton.Text = value and "АВТОБЛОК: ВКЛ" or "АВТОБЛОК: ВЫКЛ"
    toggleButton.BackgroundColor3 = value
        and Color3.fromRGB(35, 135, 85)
        or Color3.fromRGB(145, 65, 65)

    state.lastStatus = value and "Отслеживание мячей" or "Автоблок выключен"
    statusLabel.Text = state.lastStatus

    log("[AUTO PARRY] Enabled:", value)
    copyReport()
end

local function getBlockButton()
    local playerGui = player:FindFirstChildOfClass("PlayerGui")
    local hotbar = playerGui and playerGui:FindFirstChild("Hotbar")
    local button = hotbar and hotbar:FindFirstChild("Block")

    if button and button:IsA("GuiButton") then
        return button
    end

    return nil
end

local function getFunctionName(fn)
    if type(debugInfo) == "function" then
        local ok, name = pcall(debugInfo, fn, "n")
        if ok and type(name) == "string" then
            return name
        end
    end

    return ""
end

local function findNamedUpvalue(callback, wantedName)
    if type(getUpvalues) == "function" then
        local ok, values = pcall(getUpvalues, callback)

        if ok and type(values) == "table" then
            for key, value in pairs(values) do
                if key == wantedName and type(value) == "function" then
                    return value
                end

                if type(value) == "function"
                    and getFunctionName(value) == wantedName then
                    return value
                end
            end
        end
    end

    local getter = debugGetUpvalue or getUpvalue

    if type(getter) == "function" then
        for index = 1, 40 do
            local ok, first, second = pcall(getter, callback, index)

            if not ok or (first == nil and second == nil) then
                break
            end

            local name
            local value

            if type(first) == "string" then
                name = first
                value = second
            elseif type(second) == "string" then
                value = first
                name = second
            else
                value = first
            end

            if name == wantedName and type(value) == "function" then
                return value
            end

            if type(value) == "function"
                and getFunctionName(value) == wantedName then
                return value
            end
        end
    end

    return nil
end

local function resolveGameBlockHandler()
    local button = getBlockButton()

    if not button then
        return false
    end

    if button ~= state.handlerButton then
        state.handlerButton = button
        state.blockHandler = nil
        state.handlerMode = "UNRESOLVED"
    end

    if state.blockHandler then
        return true
    end

    local now = os.clock()

    if now - state.lastHandlerResolve < 1 then
        return false
    end

    state.lastHandlerResolve = now

    if type(getConnections) == "function" then
        local ok, connections = pcall(getConnections, button.Activated)

        if ok and type(connections) == "table" then
            for _, connection in ipairs(connections) do
                local callback

                pcall(function()
                    callback = connection.Function
                end)

                if type(callback) == "function" then
                    local handler = findNamedUpvalue(callback, "fn6")

                    if type(handler) == "function" then
                        state.blockHandler = handler
                        state.handlerMode = "DIRECT_FN6"
                        log("[AUTO PARRY] Resolved game fn6 from Block.Activated")
                        log("[AUTO PARRY] Direct handler returns actual game acceptance")
                        copyReport()
                        return true
                    end
                end
            end
        end
    end

    if state.handlerMode ~= "FIRESIGNAL_FALLBACK" then
        state.handlerMode = "FIRESIGNAL_FALLBACK"
        log("[AUTO PARRY] Direct fn6 extraction unavailable")
        log("[AUTO PARRY] Using firesignal fallback with animation confirmation")
        copyReport()
    end

    return false
end

local function markLocalInputAccepted(reason)
    local pending = state.pendingFallback

    if not pending then
        log("[AUTO PARRY] Local parry animation observed without a tracked input")
        copyReport()
        return
    end

    if pending.localAccepted then
        return
    end

    pending.localAccepted = true
    pending.localAcceptedAt = os.clock()

    log(
        "[AUTO PARRY] LOCAL INPUT ANIMATION",
        "BALL=", pending.ballName,
        "SOURCE=", reason,
        "SERVER_CONFIRM=WAITING"
    )

    state.lastStatus = "Локальная анимация; жду сервер"
    copyReport()
end

local function getRecentMinimumDistance(ballState, now, maxAge)
    local history = ballState.distanceHistory

    if not history then
        return math.huge
    end

    local minimum = math.huge
    local cutoff = now - maxAge

    for _, sample in ipairs(history) do
        if sample.at >= cutoff then
            minimum = math.min(minimum, sample.distance)
        end
    end

    return minimum
end

local function markServerParrySuccess()
    local pending = state.pendingFallback
    local now = os.clock()

    if pending then
        pending.ballState.fired = true
        pending.ballState.acceptedAt = now
        pending.ballState.lastAttempt = now

        local minimumDistance =
            getRecentMinimumDistance(pending.ballState, now, 0.5)

        log(
            "[AUTO PARRY] SERVER PARRY CONFIRMED",
            "BALL=", pending.ballName,
            "LOCAL_ANIMATION=", pending.localAccepted == true,
            "CONFIRM_DELAY=", string.format("%.3f", now - pending.at),
            "TRIGGER_DIST=", pending.triggerDistance and string.format("%.2f", pending.triggerDistance) or "NA",
            "TRIGGER_CLOSING=", pending.triggerClosing and string.format("%.2f", pending.triggerClosing) or "NA",
            "TRIGGER_ETA=", pending.triggerEta and string.format("%.3f", pending.triggerEta) or "NA",
            "TRIGGER_ZONE=", pending.triggerZoneRadius and string.format("%.1f", pending.triggerZoneRadius) or "NA",
            "MIN_DIST_500MS=", minimumDistance == math.huge and "NA" or string.format("%.2f", minimumDistance)
        )

        state.pendingFallback = nil
        state.lastStatus = "Сервер подтвердил парирование"
    else
        log("[AUTO PARRY] ParrySuccess received without a pending automated input")
    end

    copyReport()

    if state.stopping and finalizeStop then
        finalizeStop()
    end
end

local function attemptGameBlock(ball, ballState, candidate)
    resolveGameBlockHandler()

    if state.pendingFallback then
        return "PENDING"
    end

    local pending = {
        ballState = ballState,
        ballName = ball.Name,
        at = os.clock(),
        triggerDistance = candidate and candidate.distance or nil,
        triggerClosing = candidate and candidate.closingSpeed or nil,
        triggerEta = candidate and candidate.eta or nil,
        triggerZoneRadius = candidate and candidate.zoneRadius or nil
    }

    state.pendingFallback = pending
    ballState.lastAttempt = pending.at

    if state.blockHandler then
        local ok, accepted = pcall(state.blockHandler)

        if not ok then
            if state.pendingFallback == pending then
                state.pendingFallback = nil
            end

            log("[AUTO PARRY] Direct fn6 call failed:", accepted)
            state.blockHandler = nil
            state.handlerMode = "UNRESOLVED"
            return "ERROR"
        end

        if accepted == true then
            if state.pendingFallback == pending then
                markLocalInputAccepted("fn6-return")
            end

            return state.pendingFallback == pending and "PENDING_SERVER_CONFIRMATION" or "ACCEPTED"
        end

        if accepted == false then
            if state.pendingFallback == pending then
                state.pendingFallback = nil
            end

            ballState.lastRejectedAt = os.clock()
            state.lastStatus = "Игра пока отклоняет блок"
            return "REJECTED"
        end

        return state.pendingFallback == pending and "PENDING" or "ACCEPTED"
    end

    local button = getBlockButton()

    if not button then
        if state.pendingFallback == pending then
            state.pendingFallback = nil
        end

        state.lastStatus = "Кнопка Block не найдена"
        return "NO_BUTTON"
    end

    if type(fireSignal) ~= "function" then
        if state.pendingFallback == pending then
            state.pendingFallback = nil
        end

        state.lastStatus = "Нет fn6 и firesignal"
        return "NO_EXECUTOR_API"
    end

    log("[AUTO PARRY] Dispatching Block.Activated", "BALL=", ball.Name)

    local ok, err = pcall(fireSignal, button.Activated)

    if not ok then
        if state.pendingFallback == pending then
            state.pendingFallback = nil
        end

        log("[AUTO PARRY] firesignal failed:", err)
        return "ERROR"
    end

    if state.pendingFallback == pending then
        state.lastStatus = "Сигнал отправлен, жду подтверждение"
        return "FALLBACK_SENT"
    end

    return "ACCEPTED"
end

local function readZoomiesVelocity(ball)
    local zoomies = ball:FindFirstChild("zoomies")

    if not zoomies then
        return nil
    end

    local ok, velocity = pcall(function()
        return zoomies.VectorVelocity
    end)

    if ok and typeof(velocity) == "Vector3" then
        return velocity
    end

    return nil
end

local function getBallVelocity(ball, ballState, now)
    local position = ball.Position
    local zoomiesVelocity = readZoomiesVelocity(ball)

    if ballState.lastPosition and ballState.lastPositionAt then
        local dt = now - ballState.lastPositionAt

        if dt >= POSITION_SAMPLE_MIN_DT then
            if dt <= POSITION_SAMPLE_MAX_DT then
                local measuredVelocity =
                    (position - ballState.lastPosition) / dt

                if measuredVelocity.Magnitude > 0.5 then
                    ballState.lastObservedVelocity = measuredVelocity
                    ballState.lastObservedVelocityAt = now
                end
            else
                ballState.lastObservedVelocity = nil
                ballState.lastObservedVelocityAt = nil
            end

            ballState.lastPosition = position
            ballState.lastPositionAt = now
        end
    else
        ballState.lastPosition = position
        ballState.lastPositionAt = now
    end

    local cachedObservedVelocity = ballState.lastObservedVelocity
    local cachedObservedAt = ballState.lastObservedVelocityAt
    local observedAge = cachedObservedAt and now - cachedObservedAt or math.huge
    local observedIsFresh =
        cachedObservedVelocity ~= nil
        and observedAge <= POSITION_VELOCITY_MAX_AGE

    local zoomiesSpeed = zoomiesVelocity and zoomiesVelocity.Magnitude or 0
    local positionSpeed =
        observedIsFresh and cachedObservedVelocity.Magnitude or 0
    local assemblySpeed = 0

    local assemblyOk, assemblyVelocity = pcall(function()
        return ball.AssemblyLinearVelocity
    end)

    if assemblyOk and typeof(assemblyVelocity) == "Vector3" then
        assemblySpeed = assemblyVelocity.Magnitude
    end

    if observedIsFresh and positionSpeed > 0.5 then
        return cachedObservedVelocity,
            positionSpeed,
            "POSITION_DELTA",
            zoomiesSpeed,
            positionSpeed,
            assemblySpeed,
            observedAge
    end

    if zoomiesVelocity and zoomiesSpeed > 0.5 then
        return zoomiesVelocity,
            zoomiesSpeed,
            "ZOOMIES",
            zoomiesSpeed,
            positionSpeed,
            assemblySpeed,
            observedAge
    end

    if zoomiesVelocity then
        return zoomiesVelocity,
            zoomiesSpeed,
            "ZOOMIES_ZERO",
            zoomiesSpeed,
            positionSpeed,
            assemblySpeed,
            observedAge
    end

    return Vector3.zero,
        0,
        "NO_SPEED",
        zoomiesSpeed,
        positionSpeed,
        assemblySpeed,
        observedAge
end

local function getBallState(ball, target, from, now)
    local ballState = ballStates[ball]

    if not ballState then
        ballState = {
            stableTarget = nil,
            pendingTarget = target,
            pendingTargetAt = now,
            pendingTargetSamples = 1,
            lastFrom = from,
            lastPosition = nil,
            lastPositionAt = nil,
            lastDebug = 0,
            lastAttempt = 0,
            lastRejectedAt = 0,
            fired = false,
            flightId = 0
        }

        ballStates[ball] = ballState
        return ballState
    end

    if target ~= ballState.pendingTarget then
        ballState.pendingTarget = target
        ballState.pendingTargetAt = now
        ballState.pendingTargetSamples = 1
    else
        ballState.pendingTargetSamples = ballState.pendingTargetSamples + 1
    end

    local targetIsStable =
        ballState.pendingTargetSamples >= TARGET_STABLE_SAMPLES
        and now - ballState.pendingTargetAt >= TARGET_STABLE_TIME

    if targetIsStable and ballState.stableTarget ~= ballState.pendingTarget then
        local previousTarget = ballState.stableTarget
        ballState.stableTarget = ballState.pendingTarget

        if ballState.stableTarget == player.Name
            and previousTarget ~= player.Name then
            ballState.fired = false
            ballState.lastAttempt = 0
            ballState.lastRejectedAt = 0
            ballState.flightId = ballState.flightId + 1

            log(
                "[AUTO PARRY] Stable inbound target acquired",
                "BALL=", ball.Name,
                "FROM=", ballState.lastFrom,
                "FLIGHT=", ballState.flightId
            )
        elseif previousTarget == player.Name
            and ballState.stableTarget ~= player.Name then
            log(
                "[AUTO PARRY] Stable target left local player",
                "BALL=", ball.Name,
                "TO=", ballState.stableTarget
            )
        end
    end

    ballState.lastFrom = from

    return ballState
end

local function logBall(
    ball,
    target,
    from,
    distance,
    speed,
    speedSource,
    closingSpeed,
    eta,
    window,
    zoneRadius,
    pingMs,
    alignment,
    linearMiss,
    positionAge,
    reason,
    ballState,
    zoomiesSpeed,
    positionSpeed,
    assemblySpeed
)
    local now = os.clock()

    if now - ballState.lastDebug < DEBUG_INTERVAL then
        return
    end

    ballState.lastDebug = now

    log(
        "[BALL CHECK]",
        "BALL=", ball.Name,
        "TARGET=", target,
        "FROM=", from,
        "DIST=", string.format("%.2f", distance),
        "SPEED=", string.format("%.2f", speed),
        "CLOSING=", string.format("%.2f", closingSpeed),
        "SPEED_SOURCE=", speedSource,
        "ZOOMIES_SPEED=", string.format("%.2f", zoomiesSpeed),
        "POSITION_SPEED=", string.format("%.2f", positionSpeed),
        "ASSEMBLY_SPEED_DIAGNOSTIC=", string.format("%.2f", assemblySpeed),
        "ALIGN=", string.format("%.2f", alignment),
        "LINEAR_MISS=", linearMiss == math.huge and "inf" or string.format("%.1f", linearMiss),
        "MISS_LIMIT=", string.format("%.1f", MAX_LINEAR_MISS),
        "ETA_CONTACT=", eta == math.huge and "inf" or string.format("%.3f", eta),
        "WINDOW=", string.format("%.3f", window),
        "ZONE_RADIUS=", string.format("%.1f", zoneRadius),
        "POSITION_AGE_MS=", positionAge == math.huge and "inf" or string.format("%.0f", positionAge * 1000),
        "PING_MS=", string.format("%.0f", pingMs),
        "FLIGHT=", ballState.flightId,
        "FIRED=", ballState.fired,
        "REASON=", reason
    )

    copyReport()
end

finalizeStop = function()
    if state.stopFinalized then
        return
    end

    state.stopFinalized = true
    state.stopping = false

    local connections = {
        state.connection,
        state.characterConnection,
        state.animationConnection,
        state.inputConnection,
        state.successConnection,
        state.noobConnection,
        state.m1Connection
    }

    for _, connection in ipairs(connections) do
        if connection then
            pcall(function()
                connection:Disconnect()
            end)
        end
    end

    if radiusAdornment then
        radiusAdornment:Destroy()
    end

    log("[AUTO PARRY] Completely stopped")
    copyReport()

    G.__BALL_PARRY_AUTO = nil
    G.__BALL_PARRY_GUI = nil

    if gui then
        gui:Destroy()
    end
end

local function stop()
    if not state.alive then
        return
    end

    state.alive = false
    state.enabled = false

    local immediateConnections = {
        state.connection,
        state.characterConnection,
        state.animationConnection,
        state.inputConnection,
        state.noobConnection,
        state.m1Connection
    }

    for _, connection in ipairs(immediateConnections) do
        if connection then
            pcall(function()
                connection:Disconnect()
            end)
        end
    end

    if radiusAdornment then
        radiusAdornment.Visible = false
    end

    if state.pendingFallback then
        state.stopping = true

        log(
            "[AUTO PARRY] Stop requested; keeping ParrySuccess listener for",
            FALLBACK_CONFIRM_WINDOW,
            "seconds"
        )
        copyReport()

        task.delay(FALLBACK_CONFIRM_WINDOW, function()
            if state.stopFinalized then
                return
            end

            if state.pendingFallback then
                local pending = state.pendingFallback

                log(
                    "[AUTO PARRY] STOPPED WITHOUT SERVER CONFIRMATION",
                    "BALL=", pending.ballName,
                    "LOCAL_ANIMATION=", pending.localAccepted == true,
                    "TRIGGER_DIST=", pending.triggerDistance and string.format("%.2f", pending.triggerDistance) or "NA",
                    "MIN_DIST_800MS=", (function()
                        local value = getRecentMinimumDistance(pending.ballState, os.clock(), 0.8)
                        return value == math.huge and "NA" or string.format("%.2f", value)
                    end)(),
                    "WAITED=", string.format("%.3f", os.clock() - pending.at)
                )

                state.pendingFallback = nil
                copyReport()
            end

            if finalizeStop then
                finalizeStop()
            end
        end)
    else
        finalizeStop()
    end
end

G.__BALL_PARRY_AUTO = state
G.__BALL_PARRY_GUI = {stop = stop}

toggleButton.Activated:Connect(function()
    if state.alive then
        setEnabled(not state.enabled)
    end
end)

closeButton.Activated:Connect(stop)

state.inputConnection = UserInputService.InputBegan:Connect(function(input, processed)
    if not processed and input.KeyCode == Enum.KeyCode.X and state.alive then
        stop()
    end
end)

local remotes = ReplicatedStorage:FindFirstChild("Remotes")
local successRemote = remotes and remotes:FindFirstChild("ParrySuccess")

if successRemote and successRemote:IsA("RemoteEvent") then
    state.successConnection = successRemote.OnClientEvent:Connect(function(...)
        if not state.alive and not state.stopping then
            return
        end

        local values = {}
        local args = table.pack(...)

        for i = 1, args.n do
            values[i] = tostring(args[i])
        end

        log("[AUTO PARRY] ParrySuccess received", table.concat(values, " | "))
        markServerParrySuccess()
    end)
end

local noobRemote = remotes and remotes:FindFirstChild("NoobParryHappened")

if noobRemote and noobRemote:IsA("RemoteEvent") then
    state.noobConnection = noobRemote.OnClientEvent:Connect(function()
        if state.alive then
            log("[AUTO PARRY] NoobParryHappened received; game parry lock reset")

            local pending = state.pendingFallback

            if pending and pending.localAccepted then
                pending.ballState.lastAttempt = os.clock()
                state.pendingFallback = nil

                log(
                    "[AUTO PARRY] Game reset arrived without ParrySuccess",
                    "BALL=", pending.ballName,
                    "SERVER_CONFIRMED=false",
                    "RETRY_UNLOCKED=true"
                )
            end

            copyReport()
        end
    end)
end

local m1StopRemote = remotes and remotes:FindFirstChild("M1Stop")

if m1StopRemote and m1StopRemote:IsA("BindableEvent") then
    state.m1Connection = m1StopRemote.Event:Connect(function(value)
        state.m1Stopped = value == true

        if state.m1Stopped then
            log("[AUTO PARRY] Game M1Stop gate active")
        else
            log("[AUTO PARRY] Game M1Stop gate cleared")
        end

        copyReport()
    end)
end

local function bindCharacter(character)
    if state.animationConnection then
        state.animationConnection:Disconnect()
        state.animationConnection = nil
    end

    local humanoid = character:FindFirstChildOfClass("Humanoid")
        or character:WaitForChild("Humanoid", 5)

    local animator = humanoid and (
        humanoid:FindFirstChildOfClass("Animator")
        or humanoid:WaitForChild("Animator", 5)
    )

    if not animator or not state.alive then
        return
    end

    state.animationConnection = animator.AnimationPlayed:Connect(function(track)
        local parryAnimation =
            track:GetAttribute("Parry") == true
            or track:GetAttribute("GrabParry") == true

        if not parryAnimation then
            return
        end

        log("[AUTO PARRY] Local parry animation observed")
        markLocalInputAccepted("ParryAnimation")
        copyReport()
    end)
end

state.characterConnection = player.CharacterAdded:Connect(function(character)
    task.spawn(bindCharacter, character)
end)

if player.Character then
    task.spawn(bindCharacter, player.Character)
end

local function getLocalGateReason()
    local character = player.Character

    if state.m1Stopped then
        return "M1STOP"
    end

    if character and character:GetAttribute("Stunned") then
        return "STUNNED"
    end

    if character and character:GetAttribute("DoNotParry") then
        return "DO_NOT_PARRY"
    end

    if player:GetAttribute("CurrentlyEquippedSword") == "COAL" then
        return "COAL_SWORD"
    end

    if player:GetAttribute("LobbyParry")
        and player:GetAttribute("InLobbyParryCooldown") then
        return "LOBBY_COOLDOWN"
    end

    return nil
end

local function getPingMs(now)
    if now - (state.lastPingAt or 0) < 0.5 then
        return state.pingMs or 0
    end

    state.lastPingAt = now
    state.pingMs = 0

    local ok, value = pcall(function()
        return game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue()
    end)

    if ok and type(value) == "number" then
        state.pingMs = math.max(0, value)
    end

    return state.pingMs
end

local function getTriggerWindow(closingSpeed, pingMs)
    local speedReduction =
        math.max(0, closingSpeed - 100) * SPEED_WINDOW_REDUCTION

    local pingBuffer = math.clamp(
        (pingMs / 1000) * PING_WINDOW_FACTOR,
        0,
        MAX_PING_BUFFER
    )

    return math.clamp(
        BASE_TRIGGER_TTI - speedReduction + pingBuffer,
        MIN_TRIGGER_TTI,
        BASE_TRIGGER_TTI + MAX_PING_BUFFER
    )
end

local function processFrame()
    if not state.alive then
        return
    end

    local now = os.clock()
    local pingMs = getPingMs(now)

    if state.pendingFallback
        and now - state.pendingFallback.at > FALLBACK_CONFIRM_WINDOW then
        local pending = state.pendingFallback
        pending.ballState.lastAttempt = now
        state.pendingFallback = nil

        local minimumDistance =
            getRecentMinimumDistance(pending.ballState, now, 0.8)

        log(
            "[AUTO PARRY] SERVER CONFIRMATION TIMEOUT",
            "BALL=", pending.ballName,
            "LOCAL_ANIMATION=", pending.localAccepted == true,
            "TRIGGER_DIST=", pending.triggerDistance and string.format("%.2f", pending.triggerDistance) or "NA",
            "TRIGGER_CLOSING=", pending.triggerClosing and string.format("%.2f", pending.triggerClosing) or "NA",
            "TRIGGER_ETA=", pending.triggerEta and string.format("%.3f", pending.triggerEta) or "NA",
            "MIN_DIST_800MS=", minimumDistance == math.huge and "NA" or string.format("%.2f", minimumDistance),
            "RETRY_UNLOCKED=true"
        )
        copyReport()
    end

    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local ballsFolder = workspace:FindFirstChild("Balls")

    state.visualCandidate = nil

    if not root or not ballsFolder then
        radiusAdornment.Visible = false
        zoneLabel.Text = "ЗОНА: ожидание персонажа / мяча"
        state.lastStatus = "Ожидание персонажа / мяча"
        return
    end

    if not state.enabled then
        radiusAdornment.Visible = false
        zoneLabel.Text = "TRACK: выключен"
        return
    end

    local rootVelocity = Vector3.zero
    pcall(function()
        rootVelocity = root.AssemblyLinearVelocity
    end)

    local trackedCount = 0
    local targetedAtPlayer = 0
    local visualCandidate = nil
    local actionCandidate = nil

    for _, ball in ipairs(ballsFolder:GetChildren()) do
        if ball:IsA("BasePart") and ball:GetAttribute("realBall") == true then
            trackedCount = trackedCount + 1

            local rawTarget = ball:GetAttribute("target")
            local from = ball:GetAttribute("from")
            local ballState = getBallState(ball, rawTarget, from, now)

            local velocity, speed, speedSource, zoomiesSpeed, positionSpeed, assemblySpeed, positionAge =
                getBallVelocity(ball, ballState, now)

            local offset = ball.Position - root.Position
            local distance = offset.Magnitude

            ballState.distanceHistory = ballState.distanceHistory or {}
            local distanceHistory = ballState.distanceHistory
            distanceHistory[#distanceHistory + 1] = {
                at = now,
                distance = distance
            }

            while distanceHistory[1]
                and now - distanceHistory[1].at > 0.8 do
                table.remove(distanceHistory, 1)
            end

            local toPlayer = distance > 0.001 and -offset.Unit or Vector3.zero

            local relativeVelocity = velocity - rootVelocity
            local relativeSpeed = relativeVelocity.Magnitude
            local closingSpeed = 0
            local alignment = 0

            local linearMiss = math.huge

            if relativeSpeed > 0.5 and distance > 0.001 then
                alignment = math.clamp(relativeVelocity.Unit:Dot(toPlayer), -1, 1)
                closingSpeed = relativeVelocity:Dot(toPlayer)

                if alignment > 0 then
                    linearMiss = distance * math.sqrt(
                        math.max(0, 1 - alignment * alignment)
                    )
                end
            end

            local targetConfirmed =
                rawTarget == player.Name
                and ballState.stableTarget == player.Name

            if targetConfirmed then
                targetedAtPlayer = targetedAtPlayer + 1

                if closingSpeed > MIN_CLOSING_SPEED then
                    local nominalWindow = getTriggerWindow(closingSpeed, pingMs)

                    local windowByVisualLimit =
                        (MAX_VISUAL_RADIUS - CONTACT_RADIUS) / closingSpeed

                    local effectiveWindow = math.min(
                        nominalWindow,
                        windowByVisualLimit
                    )

                    local zoneRadius = math.clamp(
                        CONTACT_RADIUS + closingSpeed * effectiveWindow,
                        CONTACT_RADIUS,
                        MAX_VISUAL_RADIUS
                    )

                    local eta = math.max(0, distance - CONTACT_RADIUS) / closingSpeed

                    local candidate = {
                        ball = ball,
                        ballState = ballState,
                        eta = eta,
                        window = effectiveWindow,
                        zoneRadius = zoneRadius,
                        distance = distance,
                        speed = speed,
                        closingSpeed = closingSpeed,
                        speedSource = speedSource,
                        zoomiesSpeed = zoomiesSpeed,
                        positionSpeed = positionSpeed,
                        assemblySpeed = assemblySpeed,
                        positionAge = positionAge,
                        alignment = alignment,
                        linearMiss = linearMiss,
                        pathAligned = linearMiss <= MAX_LINEAR_MISS,
                        from = from,
                        pingMs = pingMs
                    }

                    if not visualCandidate or eta < visualCandidate.eta then
                        visualCandidate = candidate
                    end

                    local reason

                    if linearMiss > MAX_LINEAR_MISS then
                        reason = "WAITING_FOR_PATH_TO_BEND"
                    elseif eta <= effectiveWindow then
                        reason = "INSIDE_CONTACT_WINDOW"
                    else
                        reason = "WAITING_FOR_CONTACT_WINDOW"
                    end

                    logBall(
                        ball,
                        rawTarget,
                        from,
                        distance,
                        speed,
                        speedSource,
                        closingSpeed,
                        eta,
                        effectiveWindow,
                        zoneRadius,
                        pingMs,
                        alignment,
                        linearMiss,
                        positionAge,
                        reason,
                        ballState,
                        zoomiesSpeed,
                        positionSpeed,
                        assemblySpeed
                    )

                    if not ballState.fired
                        and linearMiss <= MAX_LINEAR_MISS
                        and eta <= effectiveWindow
                        and (not actionCandidate or eta < actionCandidate.eta) then
                        actionCandidate = candidate
                    end
                else
                    logBall(
                        ball,
                        rawTarget,
                        from,
                        distance,
                        speed,
                        speedSource,
                        closingSpeed,
                        math.huge,
                        0,
                        CONTACT_RADIUS,
                        pingMs,
                        alignment,
                        linearMiss,
                        positionAge,
                        "NO_RADIAL_APPROACH",
                        ballState,
                        zoomiesSpeed,
                        positionSpeed,
                        assemblySpeed
                    )
                end
            end
        end
    end

    state.visualCandidate = visualCandidate

    if visualCandidate and state.radiusVisible then
        radiusAdornment.Adornee = root
        radiusAdornment.CFrame = CFrame.new()
        radiusAdornment.Radius = visualCandidate.zoneRadius
        radiusAdornment.Visible = true
        radiusAdornment.Color3 =
            visualCandidate.linearMiss > MAX_LINEAR_MISS
            and Color3.fromRGB(235, 155, 75)
            or (visualCandidate.eta <= visualCandidate.window
                and not visualCandidate.ballState.fired
                and Color3.fromRGB(255, 175, 70)
                or Color3.fromRGB(80, 205, 255))

        zoneLabel.Text = string.format(
            "TRIGGER SHELL %s | ETA %.2f / %.2f\nMISS %.1f / %.0f | R %.1f",
            visualCandidate.ball.Name,
            visualCandidate.eta,
            visualCandidate.window,
            visualCandidate.linearMiss,
            MAX_LINEAR_MISS,
            visualCandidate.zoneRadius
        )

        zoneLabel.TextColor3 =
            visualCandidate.linearMiss > MAX_LINEAR_MISS
            and Color3.fromRGB(235, 155, 75)
            or (visualCandidate.eta <= visualCandidate.window
                and not visualCandidate.ballState.fired
                and Color3.fromRGB(255, 190, 75)
                or Color3.fromRGB(145, 190, 220))
    else
        radiusAdornment.Adornee = nil
        radiusAdornment.Visible = false
        zoneLabel.Text = string.format(
            "T:%d | INBOUND:%d | no active contact",
            trackedCount,
            targetedAtPlayer
        )
        zoneLabel.TextColor3 = Color3.fromRGB(145, 160, 180)
    end

    if actionCandidate
        and now - state.lastBlockAttempt >= RETRY_INTERVAL
        and not state.pendingFallback then
        local gateReason = getLocalGateReason()

        if gateReason then
            if now - state.lastGateLog >= 0.35 then
                state.lastGateLog = now
                log("[AUTO PARRY] Waiting for local game gate:", gateReason)
                copyReport()
            end
        elseif now - (actionCandidate.ballState.lastAttempt or 0) >= RETRY_INTERVAL then
            state.lastBlockAttempt = now

            log(
                "[AUTO PARRY] CONTACT-TIME TRIGGER",
                "BALL=", actionCandidate.ball.Name,
                "FROM=", actionCandidate.from,
                "DIST=", string.format("%.2f", actionCandidate.distance),
                "SPEED=", string.format("%.2f", actionCandidate.speed),
                "CLOSING=", string.format("%.2f", actionCandidate.closingSpeed),
                "ALIGN=", string.format("%.2f", actionCandidate.alignment),
                "LINEAR_MISS=", string.format("%.1f", actionCandidate.linearMiss),
                "SPEED_SOURCE=", actionCandidate.speedSource,
                "POSITION_SPEED=", string.format("%.2f", actionCandidate.positionSpeed),
                "POSITION_AGE_MS=", actionCandidate.positionAge == math.huge
                    and "inf"
                    or string.format("%.0f", actionCandidate.positionAge * 1000),
                "ZOOMIES_SPEED=", string.format("%.2f", actionCandidate.zoomiesSpeed),
                "ASSEMBLY_SPEED=", string.format("%.2f", actionCandidate.assemblySpeed),
                "ETA_CONTACT=", string.format("%.3f", actionCandidate.eta),
                "WINDOW=", string.format("%.3f", actionCandidate.window),
                "ZONE_RADIUS=", string.format("%.1f", actionCandidate.zoneRadius),
                "PING_MS=", string.format("%.0f", actionCandidate.pingMs)
            )

            local result = attemptGameBlock(
                actionCandidate.ball,
                actionCandidate.ballState,
                actionCandidate
            )

            if result == "REJECTED" then
                if now - (state.lastRejectLog or 0) >= 0.35 then
                    state.lastRejectLog = now
                    log(
                        "[AUTO PARRY] Game rejected fn6; retry remains armed",
                        "BALL=", actionCandidate.ball.Name
                    )
                    copyReport()
                end
            elseif result == "NO_BUTTON"
                or result == "NO_EXECUTOR_API"
                or result == "ERROR" then
                copyReport()
            end
        end
    end

    if now - state.lastUiUpdate >= 0.15 then
        state.lastUiUpdate = now

        if actionCandidate then
            state.lastStatus = string.format(
                "Контакт через %.3f сек",
                actionCandidate.eta
            )
        elseif visualCandidate then
            state.lastStatus = string.format(
                "Цель подтверждена · ETA %.3f",
                visualCandidate.eta
            )
        else
            state.lastStatus = "Отслеживание всех мячей"
        end

        statusLabel.Text = state.lastStatus
    end
end

log("[AUTO PARRY] Started")
log("[AUTO PARRY] Tracking every realBall in workspace.Balls")
log("[AUTO PARRY] Block condition: target == LocalPlayer.Name")
log("[AUTO PARRY] Primary velocity: ball.zoomies.VectorVelocity")
log("[AUTO PARRY] Fallback velocity: measured Position delta")
log("[AUTO PARRY] Impact ETA uses measured movement velocity when fresh, ZOOMIES as fallback")
log("[AUTO PARRY] Trigger gate includes instantaneous straight-path miss <=", MAX_LINEAR_MISS)
log("[AUTO PARRY] This path miss is a predictor, not the server hitbox radius")
log("[AUTO PARRY] Ping compensation uses half the measured Data Ping RTT; cap=", MAX_PING_BUFFER)
log("[AUTO PARRY] Sphere is a predicted trigger-time shell, NOT the server parry hitbox")
log("[AUTO PARRY] Server ParrySuccess is the only confirmation that consumes a ball")
log("[AUTO PARRY] Executor path: targeted Block.Activated fn6 upvalue extraction")
log("[AUTO PARRY] Game rejection does not consume the ball; retry stays armed")
log("[AUTO PARRY] Loop: RunService.PreSimulation")
log("[AUTO PARRY] Target metadata is debounced; sender changes do not rearm a flight")
log("[AUTO PARRY] Pending input is installed before firesignal to catch synchronous animation confirmation")
log("[AUTO PARRY] Press X or close the GUI to stop")

copyReport()

state.connection = RunService.PreSimulation:Connect(function()
    local ok, err = pcall(processFrame)

    if not ok then
        log("[AUTO PARRY] Frame error:", err)
        copyReport()
    end
end)
