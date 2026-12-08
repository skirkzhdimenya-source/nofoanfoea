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

local TRIGGER_TTI = 0.55
local RETRY_INTERVAL = 0.10
local FALLBACK_CONFIRM_WINDOW = 0.30
local DEBUG_INTERVAL = 0.16
local POSITION_SAMPLE_MIN_DT = 0.012
local POSITION_SAMPLE_MAX_DT = 0.25

local state = {
    alive = true,
    enabled = true,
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

local function markPendingAccepted(reason)
    local pending = state.pendingFallback

    if not pending then
        return
    end

    if os.clock() - pending.at <= FALLBACK_CONFIRM_WINDOW + 0.15 then
        pending.ballState.fired = true
        pending.ballState.acceptedAt = os.clock()

        log(
            "[AUTO PARRY] FALLBACK INPUT ACCEPTED",
            "BALL=", pending.ballName,
            "CONFIRM=", reason
        )
    end

    state.pendingFallback = nil
    copyReport()
end

local function attemptGameBlock(ball, ballState)
    resolveGameBlockHandler()

    if state.blockHandler then
        local ok, accepted = pcall(state.blockHandler)

        if not ok then
            log("[AUTO PARRY] Direct fn6 call failed:", accepted)
            state.blockHandler = nil
            state.handlerMode = "UNRESOLVED"
            return "ERROR"
        end

        if accepted == true then
            ballState.fired = true
            ballState.acceptedAt = os.clock()
            log("[AUTO PARRY] GAME ACCEPTED BLOCK", "BALL=", ball.Name, "METHOD=fn6")
            state.lastStatus = "Блок принят игрой"
            copyReport()
            return "ACCEPTED"
        end

        if accepted == false then
            ballState.lastRejectedAt = os.clock()
            state.lastStatus = "Игра пока отклоняет блок"
            return "REJECTED"
        end

        log("[AUTO PARRY] fn6 returned unexpected value:", accepted)
        return "UNKNOWN"
    end

    local button = getBlockButton()

    if not button then
        state.lastStatus = "Кнопка Block не найдена"
        return "NO_BUTTON"
    end

    if type(fireSignal) ~= "function" then
        state.lastStatus = "Нет fn6 и firesignal"
        return "NO_EXECUTOR_API"
    end

    local ok, err = pcall(fireSignal, button.Activated)

    if not ok then
        log("[AUTO PARRY] firesignal failed:", err)
        return "ERROR"
    end

    state.pendingFallback = {
        ballState = ballState,
        ballName = ball.Name,
        at = os.clock()
    }

    state.lastStatus = "Сигнал отправлен, жду подтверждение"
    log("[AUTO PARRY] Block.Activated signal sent", "BALL=", ball.Name)
    return "FALLBACK_SENT"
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

    local observedVelocity = nil

    if ballState.lastPosition and ballState.lastPositionAt then
        local dt = now - ballState.lastPositionAt

        if dt >= POSITION_SAMPLE_MIN_DT and dt <= POSITION_SAMPLE_MAX_DT then
            observedVelocity = (position - ballState.lastPosition) / dt
        end
    end

    ballState.lastPosition = position
    ballState.lastPositionAt = now

    local zoomiesSpeed = zoomiesVelocity and zoomiesVelocity.Magnitude or 0
    local positionSpeed = observedVelocity and observedVelocity.Magnitude or 0
    local assemblySpeed = 0

    local assemblyOk, assemblyVelocity = pcall(function()
        return ball.AssemblyLinearVelocity
    end)

    if assemblyOk and typeof(assemblyVelocity) == "Vector3" then
        assemblySpeed = assemblyVelocity.Magnitude
    end

    if zoomiesVelocity and zoomiesSpeed > 0.5 then
        return zoomiesVelocity, zoomiesSpeed, "ZOOMIES", zoomiesSpeed, positionSpeed, assemblySpeed
    end

    if observedVelocity and positionSpeed > 0.5 then
        return observedVelocity, positionSpeed, "POSITION_DELTA", zoomiesSpeed, positionSpeed, assemblySpeed
    end

    if zoomiesVelocity then
        return zoomiesVelocity, zoomiesSpeed, "ZOOMIES_ZERO", zoomiesSpeed, positionSpeed, assemblySpeed
    end

    return Vector3.zero, 0, "NO_SPEED", zoomiesSpeed, positionSpeed, assemblySpeed
end

local function getBallState(ball, target, from)
    local ballState = ballStates[ball]

    if not ballState then
        ballState = {
            lastTarget = target,
            lastFrom = from,
            lastPosition = nil,
            lastPositionAt = nil,
            lastDebug = 0,
            lastAttempt = 0,
            lastRejectedAt = 0,
            fired = false
        }

        ballStates[ball] = ballState
        return ballState
    end

    if target ~= ballState.lastTarget then
        ballState.fired = false
        ballState.lastAttempt = 0
        ballState.lastRejectedAt = 0

        log(
            "[AUTO PARRY] Target changed; ball rearmed",
            "BALL=", ball.Name,
            "FROM=", ballState.lastTarget,
            "TO=", target
        )
    end

    if from ~= ballState.lastFrom
        and ballState.lastFrom ~= nil
        and from ~= nil then
        ballState.fired = false
        ballState.lastAttempt = 0
        ballState.lastRejectedAt = 0

        log(
            "[AUTO PARRY] Sender changed; new flight segment",
            "BALL=", ball.Name,
            "FROM=", ballState.lastFrom,
            "TO=", from
        )
    end

    ballState.lastTarget = target
    ballState.lastFrom = from

    return ballState
end

local function logBall(ball, target, from, distance, speed, eta, source, alignment, reason, ballState, zoomiesSpeed, positionSpeed, assemblySpeed)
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
        "SPEED_SOURCE=", source,
        "ZOOMIES_SPEED=", string.format("%.2f", zoomiesSpeed),
        "POSITION_SPEED=", string.format("%.2f", positionSpeed),
        "ASSEMBLY_SPEED_DIAGNOSTIC=", string.format("%.2f", assemblySpeed),
        "ALIGN=", string.format("%.2f", alignment),
        "ETA=", eta == math.huge and "inf" or string.format("%.3f", eta),
        "WINDOW=", string.format("%.2f", TRIGGER_TTI),
        "ZONE_RADIUS=", string.format("%.1f", speed * TRIGGER_TTI),
        "FIRED=", ballState.fired,
        "REASON=", reason
    )

    copyReport()
end

local function stop()
    if not state.alive then
        return
    end

    state.alive = false
    state.enabled = false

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

    gui:Destroy()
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
        if not state.alive then
            return
        end

        local values = {}
        local args = table.pack(...)

        for i = 1, args.n do
            values[i] = tostring(args[i])
        end

        log("[AUTO PARRY] ParrySuccess received", table.concat(values, " | "))
        markPendingAccepted("ParrySuccess")
        copyReport()
    end)
end

local noobRemote = remotes and remotes:FindFirstChild("NoobParryHappened")

if noobRemote and noobRemote:IsA("RemoteEvent") then
    state.noobConnection = noobRemote.OnClientEvent:Connect(function()
        if state.alive then
            log("[AUTO PARRY] NoobParryHappened received; game parry lock reset")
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
        markPendingAccepted("ParryAnimation")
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

local function processFrame()
    if not state.alive then
        return
    end

    local now = os.clock()

    if state.pendingFallback
        and now - state.pendingFallback.at > FALLBACK_CONFIRM_WINDOW then
        log(
            "[AUTO PARRY] Fallback signal was not confirmed",
            "BALL=", state.pendingFallback.ballName
        )
        state.pendingFallback = nil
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

    local trackedCount = 0
    local visualCandidate = nil
    local actionCandidate = nil

    for _, ball in ipairs(ballsFolder:GetChildren()) do
        if ball:IsA("BasePart") and ball:GetAttribute("realBall") == true then
            trackedCount = trackedCount + 1

            local target = ball:GetAttribute("target")
            local from = ball:GetAttribute("from")
            local ballState = getBallState(ball, target, from)

            local velocity, speed, speedSource, zoomiesSpeed, positionSpeed, assemblySpeed =
                getBallVelocity(ball, ballState, now)

            local offset = ball.Position - root.Position
            local distance = offset.Magnitude
            local eta = speed > 0 and distance / speed or math.huge

            local alignment = 0

            if speed > 0.5 and distance > 0.001 then
                alignment = velocity.Unit:Dot(-offset.Unit)
            end

            if speed > 0.5 then
                local priority = target == player.Name and 0 or 1
                local current = visualCandidate

                if not current
                    or priority < current.priority
                    or (priority == current.priority and eta < current.eta) then
                    visualCandidate = {
                        priority = priority,
                        ball = ball.Name,
                        target = target,
                        distance = distance,
                        speed = speed,
                        speedSource = speedSource,
                        eta = eta,
                        radius = speed * TRIGGER_TTI,
                        alignment = alignment,
                        triggering =
                            target == player.Name
                            and eta <= TRIGGER_TTI
                    }
                end
            end

            if target == player.Name and not ballState.fired and speed > 0.5 then
                local reason

                if eta <= TRIGGER_TTI then
                    reason = "INSIDE_TTI_WINDOW"

                    if not actionCandidate or eta < actionCandidate.eta then
                        actionCandidate = {
                            ball = ball,
                            ballState = ballState,
                            eta = eta,
                            distance = distance,
                            speed = speed,
                            speedSource = speedSource,
                            zoomiesSpeed = zoomiesSpeed,
                            positionSpeed = positionSpeed,
                            assemblySpeed = assemblySpeed,
                            alignment = alignment,
                            from = from
                        }
                    end
                else
                    reason = "WAITING_FOR_TTI"
                end

                logBall(
                    ball,
                    target,
                    from,
                    distance,
                    speed,
                    eta,
                    speedSource,
                    alignment,
                    reason,
                    ballState,
                    zoomiesSpeed,
                    positionSpeed,
                    assemblySpeed
                )
            elseif target == player.Name and speed <= 0.5 then
                logBall(
                    ball,
                    target,
                    from,
                    distance,
                    speed,
                    math.huge,
                    speedSource,
                    alignment,
                    "NO_VALID_SPEED",
                    ballState,
                    zoomiesSpeed,
                    positionSpeed,
                    assemblySpeed
                )
            end
        end
    end

    state.visualCandidate = visualCandidate

    if visualCandidate and state.radiusVisible then
        radiusAdornment.Adornee = root
        radiusAdornment.CFrame = CFrame.new()
        radiusAdornment.Radius = math.max(1, visualCandidate.radius)
        radiusAdornment.Visible = true
        radiusAdornment.Color3 = visualCandidate.triggering
            and Color3.fromRGB(255, 175, 70)
            or Color3.fromRGB(80, 205, 255)

        local targetLabel =
            visualCandidate.target == player.Name and "YOU" or "OTHER"

        zoneLabel.Text = string.format(
            "T:%d | %s %s\nETA %.2f / %.2f | SPEED %.0f | R %.1f",
            trackedCount,
            visualCandidate.ball,
            targetLabel,
            visualCandidate.eta,
            TRIGGER_TTI,
            visualCandidate.speed,
            visualCandidate.radius
        )

        zoneLabel.TextColor3 = visualCandidate.triggering
            and Color3.fromRGB(255, 190, 75)
            or Color3.fromRGB(145, 190, 220)
    else
        radiusAdornment.Adornee = nil
        radiusAdornment.Visible = false
        zoneLabel.Text = string.format("T:%d | tracking all real balls", trackedCount)
        zoneLabel.TextColor3 = Color3.fromRGB(145, 160, 180)
    end

    if actionCandidate and now - state.lastBlockAttempt >= RETRY_INTERVAL then
        local gateReason = getLocalGateReason()

        if gateReason then
            if now - state.lastGateLog >= 0.35 then
                state.lastGateLog = now
                log("[AUTO PARRY] Waiting for local game gate:", gateReason)
                copyReport()
            end
        elseif not state.pendingFallback then
            state.lastBlockAttempt = now

            log(
                "[AUTO PARRY] TTI TRIGGER",
                "BALL=", actionCandidate.ball.Name,
                "FROM=", actionCandidate.from,
                "DIST=", string.format("%.2f", actionCandidate.distance),
                "SPEED=", string.format("%.2f", actionCandidate.speed),
                "SPEED_SOURCE=", actionCandidate.speedSource,
                "ZOOMIES_SPEED=", string.format("%.2f", actionCandidate.zoomiesSpeed),
                "POSITION_SPEED=", string.format("%.2f", actionCandidate.positionSpeed),
                "ASSEMBLY_SPEED_DIAGNOSTIC=", string.format("%.2f", actionCandidate.assemblySpeed),
                "ALIGN=", string.format("%.2f", actionCandidate.alignment),
                "ETA=", string.format("%.3f", actionCandidate.eta),
                "WINDOW=", string.format("%.2f", TRIGGER_TTI)
            )

            local result = attemptGameBlock(
                actionCandidate.ball,
                actionCandidate.ballState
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
                "Входящий мяч · ETA %.3f",
                actionCandidate.eta
            )
        elseif not visualCandidate then
            state.lastStatus = "Отслеживание всех мячей"
        elseif visualCandidate.target ~= player.Name then
            state.lastStatus = "Ближайший мяч пока не нацелен на тебя"
        else
            state.lastStatus = string.format(
                "Цель подтверждена · ETA %.3f",
                visualCandidate.eta
            )
        end

        statusLabel.Text = state.lastStatus
    end
end

log("[AUTO PARRY] Started")
log("[AUTO PARRY] Tracking every realBall in workspace.Balls")
log("[AUTO PARRY] Block condition: target == LocalPlayer.Name")
log("[AUTO PARRY] Primary velocity: ball.zoomies.VectorVelocity")
log("[AUTO PARRY] Fallback velocity: measured Position delta")
log("[AUTO PARRY] Trigger condition: Distance / Speed <= ", TRIGGER_TTI)
log("[AUTO PARRY] Sphere radius: Speed * ", TRIGGER_TTI)
log("[AUTO PARRY] No fixed hit radius, acceleration extrapolation or radius cap")
log("[AUTO PARRY] Executor path: targeted Block.Activated fn6 upvalue extraction")
log("[AUTO PARRY] Game rejection does not consume the ball; retry stays armed")
log("[AUTO PARRY] Loop: RunService.PreSimulation")
log("[AUTO PARRY] Press X or close the GUI to stop")

copyReport()

state.connection = RunService.PreSimulation:Connect(function()
    local ok, err = pcall(processFrame)

    if not ok then
        log("[AUTO PARRY] Frame error:", err)
        copyReport()
    end
end)
