local G = getgenv()

if G.__BALL_PARRY_GUI and type(G.__BALL_PARRY_GUI.stop) == "function" then
    pcall(G.__BALL_PARRY_GUI.stop)
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local RS = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local clipboard = setclipboard or toclipboard
local fireSignal = firesignal

local CONTACT_LIMIT = 0.70
local MIN_CONTACT_LIMIT = 0.16
local SPEED_FOR_FULL_CONTACT_LIMIT = 220
local MAX_DISTANCE = 180
local MIN_CLOSING_SPEED = 8
local HIT_RADIUS = 12
local REARM_DELAY = 0.12
local REARM_DISTANCE_GAIN = 18
local REARM_RETURN_DISTANCE = 8
local DEBUG_INTERVAL = 0.15
local ACCEL_SAMPLE_INTERVAL = 0.05
local ACCEL_SMOOTHING = 0.35
local MAX_ACCELERATION = 700
local ACCEL_MIN_MAGNITUDE = 8
local ACCEL_DIRECTION_DOT = 0.20
local TREND_REQUIRED_SAMPLES = 3
local TREND_SMOOTHING = 0.45
local DISTANCE_HISTORY_INTERVAL = 0.035
local DISTANCE_HISTORY_WINDOW = 0.22
local DISTANCE_HISTORY_MAX_SAMPLES = 8
local SPEED_DROP_RESET_RATIO = 0.72
local SPEED_RISE_RESET_RATIO = 1.45
local VELOCITY_DIRECTION_RESET_DOT = 0.60
local PREDICTION_HORIZON = 1.0
local PREDICTION_STEP = 0.01

local state = {
    alive = true,
    enabled = true,
    heartbeat = nil,
    successConnection = nil,
    animationConnection = nil,
    characterAddedConnection = nil,
    m1StopConnection = nil,
    noobParryConnection = nil,
    m1Stopped = false,
    inputLockUntil = 0,
    lastAttemptAt = 0,
    lastInputAcceptedAt = 0,
    lastParrySuccessAt = 0,
    lastStatus = "Поиск входящих мячей",
    lastUpdate = 0,
    visualCandidate = nil
}

local logs = {}
local ballStates = setmetatable({}, {__mode = "k"})

local function log(...)
    local p = {}

    for i = 1, select("#", ...) do
        p[i] = tostring(select(i, ...))
    end

    local line = table.concat(p, " ")
    table.insert(logs, line)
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
frame.Size = UDim2.fromOffset(245, 171)
frame.Position = UDim2.new(1, -265, 0, 100)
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
    button.TextSize = 14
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
    "РАДИУС: ВКЛ",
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
zoneLabel.Size = UDim2.new(1, -24, 0, 18)
zoneLabel.Position = UDim2.fromOffset(12, 140)
zoneLabel.BackgroundTransparency = 1
zoneLabel.Text = "ЗОНА: ожидание мяча"
zoneLabel.TextColor3 = Color3.fromRGB(145, 190, 220)
zoneLabel.TextSize = 10
zoneLabel.Font = Enum.Font.Gotham
zoneLabel.TextXAlignment = Enum.TextXAlignment.Left
zoneLabel.Parent = frame

local radiusAdornment = Instance.new("SphereHandleAdornment")
radiusAdornment.Name = "AutoParryRadius"
radiusAdornment.Adornee = nil
radiusAdornment.Radius = HIT_RADIUS
radiusAdornment.Color3 = Color3.fromRGB(80, 205, 255)
radiusAdornment.Transparency = 0.28
radiusAdornment.AlwaysOnTop = false
radiusAdornment.ZIndex = 5
radiusAdornment.CFrame = CFrame.new()
radiusAdornment.Visible = true
radiusAdornment.Parent = workspace

state.radiusVisible = true

local function setRadiusVisible(value)
    state.radiusVisible = value
    radiusAdornment.Visible = value and state.visualCandidate ~= nil
    radiusButton.Text = value and "РАДИУС: ВКЛ" or "РАДИУС: ВЫКЛ"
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
    ballStates = setmetatable({}, {__mode = "k"})

    if value then
        toggleButton.Text = "АВТОБЛОК: ВКЛ"
        toggleButton.BackgroundColor3 = Color3.fromRGB(35, 135, 85)
        state.lastStatus = "Поиск входящих мячей"
    else
        toggleButton.Text = "АВТОБЛОК: ВЫКЛ"
        toggleButton.BackgroundColor3 = Color3.fromRGB(145, 65, 65)
        state.lastStatus = "Автоблок выключен"
    end

    statusLabel.Text = state.lastStatus
    log("[AUTO PARRY] Enabled:", value)
    copyReport()
end

local function stop()
    if not state.alive then
        return
    end

    state.alive = false
    state.enabled = false

    if state.heartbeat then
        state.heartbeat:Disconnect()
        state.heartbeat = nil
    end

    if state.successConnection then
        state.successConnection:Disconnect()
        state.successConnection = nil
    end

    if state.animationConnection then
        state.animationConnection:Disconnect()
        state.animationConnection = nil
    end

    if state.characterAddedConnection then
        state.characterAddedConnection:Disconnect()
        state.characterAddedConnection = nil
    end

    if state.m1StopConnection then
        state.m1StopConnection:Disconnect()
        state.m1StopConnection = nil
    end

    if state.noobParryConnection then
        state.noobParryConnection:Disconnect()
        state.noobParryConnection = nil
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

local remotes = RS:FindFirstChild("Remotes")
local successRemote = remotes and remotes:FindFirstChild("ParrySuccess")

if successRemote and successRemote:IsA("RemoteEvent") then
    state.successConnection = successRemote.OnClientEvent:Connect(function(...)
        if not state.alive then
            return
        end

        local args = table.pack(...)
        local values = {}

        for i = 1, args.n do
            values[i] = tostring(args[i])
        end

        state.lastParrySuccessAt = os.clock()
        state.inputLockUntil = 0
        log("[AUTO PARRY] ParrySuccess event received; game input lock cleared")
        log("[AUTO PARRY] ParrySuccess:", table.concat(values, " | "))
        copyReport()
    end)
end

local noobRemote = remotes and remotes:FindFirstChild("NoobParryHappened")

if noobRemote and noobRemote:IsA("RemoteEvent") then
    state.noobParryConnection = noobRemote.OnClientEvent:Connect(function(...)
        if not state.alive then
            return
        end

        log("[AUTO PARRY] NoobParryHappened received; game unlocks in 0.11s")

        task.delay(0.11, function()
            if state.alive then
                state.inputLockUntil = 0
                log("[AUTO PARRY] Game input lock cleared by NoobParryHappened")
                copyReport()
            end
        end)
    end)
end

local m1StopRemote = remotes and remotes:FindFirstChild("M1Stop")

if m1StopRemote and m1StopRemote:IsA("BindableEvent") then
    state.m1StopConnection = m1StopRemote.Event:Connect(function(value)
        state.m1Stopped = value == true

        if state.m1Stopped then
            log("[AUTO PARRY] Game input gate: M1Stop active")
        else
            log("[AUTO PARRY] Game input gate: M1Stop cleared")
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
        local isParryTrack =
            track:GetAttribute("Parry") == true
            or track:GetAttribute("GrabParry") == true

        if not isParryTrack then
            return
        end

        local now = os.clock()

        if now - state.lastAttemptAt <= 0.25 then
            state.lastInputAcceptedAt = now
            state.inputLockUntil = math.max(state.inputLockUntil, now + 1.5)

            log("[AUTO PARRY] GAME ACCEPTED INPUT: Parry animation started")
            log("[AUTO PARRY] Internal game lock estimated: 1.5s unless server reset arrives")
            copyReport()
        end
    end)
end

state.characterAddedConnection = player.CharacterAdded:Connect(function(character)
    task.spawn(bindCharacter, character)
end)

if player.Character then
    task.spawn(bindCharacter, player.Character)
end

local function getBlockButton()
    local pg = player:FindFirstChildOfClass("PlayerGui")
    local hotbar = pg and pg:FindFirstChild("Hotbar")
    local button = hotbar and hotbar:FindFirstChild("Block")

    if button and button:IsA("GuiButton") then
        return button
    end

    return nil
end

local function updateDistanceTrend(st, now, distance)
    st.distanceHistory = st.distanceHistory or {}

    if not st.lastDistanceHistoryTime
        or now - st.lastDistanceHistoryTime >= DISTANCE_HISTORY_INTERVAL then

        local history = st.distanceHistory

        table.insert(history, {
            time = now,
            distance = distance
        })

        st.lastDistanceHistoryTime = now

        while #history > DISTANCE_HISTORY_MAX_SAMPLES do
            table.remove(history, 1)
        end

        while #history > 2
            and now - history[1].time > DISTANCE_HISTORY_WINDOW do
            table.remove(history, 1)
        end

        local count = #history

        if count >= TREND_REQUIRED_SAMPLES then
            local meanTime = 0
            local meanDistance = 0

            for _, sample in ipairs(history) do
                meanTime = meanTime + sample.time
                meanDistance = meanDistance + sample.distance
            end

            meanTime = meanTime / count
            meanDistance = meanDistance / count

            local covariance = 0
            local timeVariance = 0

            for _, sample in ipairs(history) do
                local timeOffset = sample.time - meanTime
                covariance = covariance
                    + timeOffset * (sample.distance - meanDistance)
                timeVariance = timeVariance + timeOffset * timeOffset
            end

            if timeVariance > 0 then
                local measuredClosing = math.clamp(
                    -covariance / timeVariance,
                    -400,
                    400
                )

                st.distanceTrendRaw = measuredClosing

                if measuredClosing > MIN_CLOSING_SPEED then
                    local previousClosing = st.distanceClosing or 0

                    if previousClosing > 0 then
                        st.distanceClosing = previousClosing
                            + (measuredClosing - previousClosing)
                                * TREND_SMOOTHING
                    else
                        st.distanceClosing = measuredClosing
                    end

                    st.distanceClosingSamples = count
                    st.distanceNonClosingSince = nil
                elseif measuredClosing > -MIN_CLOSING_SPEED then
                    st.distanceClosing = (st.distanceClosing or 0) * 0.85
                    st.distanceClosingSamples = count
                    st.distanceNonClosingSince = nil
                else
                    st.distanceNonClosingSince =
                        st.distanceNonClosingSince or now
                    st.distanceClosing = (st.distanceClosing or 0) * 0.75

                    if now - st.distanceNonClosingSince
                        > DISTANCE_HISTORY_WINDOW then
                        st.distanceClosing = 0
                        st.distanceClosingSamples = 0
                    else
                        st.distanceClosingSamples = count
                    end
                end
            end
        else
            st.distanceClosingSamples = count
        end
    end
end

local function predict(ball, root, st, now)
    local relative = ball.Position - root.Position
    local distance = relative.Magnitude

    if distance <= 0 then
        return nil
    end

    local velocity =
        ball.AssemblyLinearVelocity - root.AssemblyLinearVelocity

    if not st.sampleVelocity then
        st.sampleVelocity = velocity
        st.sampleTime = now
        st.sampleDistance = distance
        st.acceleration = Vector3.zero
        st.lastMeasuredAcceleration = nil
        st.accelerationStableSamples = 0
    elseif now - st.sampleTime >= ACCEL_SAMPLE_INTERVAL then
        local dt = now - st.sampleTime

        if dt > 0 then
            local previousVelocity = st.sampleVelocity
            local previousSpeed = previousVelocity.Magnitude
            local currentSpeed = velocity.Magnitude
            local directionDot = 1

            if previousSpeed > 1 and currentSpeed > 1 then
                directionDot = previousVelocity.Unit:Dot(velocity.Unit)
            end

            local speedDropped =
                previousSpeed > 25
                and currentSpeed < previousSpeed * SPEED_DROP_RESET_RATIO

            local speedJumped =
                previousSpeed > 25
                and currentSpeed > previousSpeed * SPEED_RISE_RESET_RATIO

            local directionChanged =
                previousSpeed > 25
                and currentSpeed > 25
                and directionDot < VELOCITY_DIRECTION_RESET_DOT

            local discontinuity =
                speedDropped or speedJumped or directionChanged

            local measuredAcceleration =
                (velocity - previousVelocity) / dt

            local measuredMagnitude = measuredAcceleration.Magnitude

            if measuredMagnitude > MAX_ACCELERATION then
                measuredAcceleration =
                    measuredAcceleration.Unit * MAX_ACCELERATION
                measuredMagnitude = MAX_ACCELERATION
            end

            if discontinuity then
                st.acceleration = measuredAcceleration
                st.accelerationStableSamples = 1
            else
                st.acceleration =
                    (st.acceleration or Vector3.zero):Lerp(
                        measuredAcceleration,
                        ACCEL_SMOOTHING
                    )

                local previousMeasured = st.lastMeasuredAcceleration

                if measuredMagnitude >= ACCEL_MIN_MAGNITUDE then
                    if previousMeasured
                        and previousMeasured.Magnitude >= ACCEL_MIN_MAGNITUDE
                        and previousMeasured.Unit:Dot(measuredAcceleration.Unit)
                            >= ACCEL_DIRECTION_DOT then
                        st.accelerationStableSamples =
                            (st.accelerationStableSamples or 0) + 1
                    else
                        st.accelerationStableSamples = 1
                    end
                else
                    st.accelerationStableSamples = 0
                end
            end

            st.lastMeasuredAcceleration = measuredAcceleration
        end

        st.sampleVelocity = velocity
        st.sampleDistance = distance
        st.sampleTime = now
    end

    updateDistanceTrend(st, now, distance)

    local acceleration = st.acceleration or Vector3.zero
    local accelerationMagnitude = acceleration.Magnitude

    local speedSquared = velocity:Dot(velocity)
    local speed = math.sqrt(speedSquared)
    local closing = -relative.Unit:Dot(velocity)

    local centerETA = closing > 0 and distance / closing or math.huge
    local missDistance = distance

    local trajectoryContact = math.huge
    local contactSource = "TRAJECTORY"

    if distance <= HIT_RADIUS then
        trajectoryContact = 0
        contactSource = "INSIDE_RADIUS"
    end

    local previousTime = 0
    local previousDistance = distance
    local steps = math.ceil(PREDICTION_HORIZON / PREDICTION_STEP)

    for i = 1, steps do
        local t = math.min(i * PREDICTION_STEP, PREDICTION_HORIZON)
        local predictedPosition =
            relative + velocity * t + acceleration * (0.5 * t * t)
        local predictedDistance = predictedPosition.Magnitude

        if predictedDistance < missDistance then
            missDistance = predictedDistance
        end

        if trajectoryContact == math.huge
            and previousDistance > HIT_RADIUS
            and predictedDistance <= HIT_RADIUS then

            local low = previousTime
            local high = t

            for _ = 1, 9 do
                local middle = (low + high) * 0.5
                local middlePosition =
                    relative
                    + velocity * middle
                    + acceleration * (0.5 * middle * middle)

                if middlePosition.Magnitude <= HIT_RADIUS then
                    high = middle
                else
                    low = middle
                end
            end

            trajectoryContact = high
        end

        previousTime = t
        previousDistance = predictedDistance
    end

    local distanceTrendContact = math.huge

    if (st.distanceClosingSamples or 0) >= TREND_REQUIRED_SAMPLES
        and (st.distanceClosing or 0) > MIN_CLOSING_SPEED
        and (st.distanceTrendRaw or 0) > -MIN_CLOSING_SPEED then
        distanceTrendContact =
            math.max(0, distance - HIT_RADIUS) / st.distanceClosing
    end

    local contactTime = trajectoryContact

    if distanceTrendContact < contactTime then
        contactTime = distanceTrendContact
        contactSource = "DISTANCE_TREND"
    end

    return {
        distance = distance,
        speed = speed,
        closing = closing,
        centerETA = centerETA,
        miss = missDistance,
        contact = contactTime,
        trajectoryContact = trajectoryContact,
        distanceTrendContact = distanceTrendContact,
        acceleration = accelerationMagnitude,
        accelerationSamples = st.accelerationStableSamples or 0,
        distanceClosing = st.distanceClosing or 0,
        distanceClosingSamples = st.distanceClosingSamples or 0,
        distanceTrendRaw = st.distanceTrendRaw or 0,
        contactSource = contactSource,
        relative = relative,
        relativeVelocity = velocity,
        relativeAcceleration = acceleration
    }
end

local function getDynamicTriggerRadius(info, effectiveContactLimit)
    if info.contactSource == "INSIDE_RADIUS" then
        return HIT_RADIUS
    end

    if info.contactSource == "DISTANCE_TREND" then
        return math.clamp(
            HIT_RADIUS + math.max(0, info.distanceClosing) * effectiveContactLimit,
            HIT_RADIUS,
            MAX_DISTANCE
        )
    end

    local relative = info.relative
    local velocity = info.relativeVelocity
    local acceleration = info.relativeAcceleration

    if not relative or relative.Magnitude <= 0 then
        return HIT_RADIUS
    end

    local direction = relative.Unit
    local radius = HIT_RADIUS
    local steps = math.ceil(effectiveContactLimit / PREDICTION_STEP)

    for i = 1, steps do
        local t = math.min(i * PREDICTION_STEP, effectiveContactLimit)
        local displacement =
            velocity * t + acceleration * (0.5 * t * t)
        local along = displacement:Dot(direction)
        local perpendicularSquared = math.max(
            0,
            displacement:Dot(displacement) - along * along
        )

        if perpendicularSquared <= HIT_RADIUS * HIT_RADIUS then
            local candidateRadius =
                -along + math.sqrt(HIT_RADIUS * HIT_RADIUS - perpendicularSquared)

            if candidateRadius > radius then
                radius = candidateRadius
            end
        end
    end

    return math.clamp(radius, HIT_RADIUS, MAX_DISTANCE)
end

local function debugCandidate(ball, info, target, from, reason, st, now)
    if now - (st.lastDebug or 0) < DEBUG_INTERVAL then
        return
    end

    st.lastDebug = now

    log(
        "[BALL CHECK]",
        "BALL=", ball.Name,
        "TARGET=", target,
        "FROM=", from,
        "DIST=", string.format("%.2f", info.distance),
        "SPEED=", string.format("%.2f", info.speed),
        "ACCEL=", string.format("%.2f", info.acceleration),
        "ACCEL_STABLE=", info.accelerationSamples,
        "DIST_CLOSING=", string.format("%.2f", info.distanceClosing),
        "TREND_RAW=", string.format("%.2f", info.distanceTrendRaw),
        "TREND_SAMPLES=", info.distanceClosingSamples,
        "SOURCE=", info.contactSource,
        "CENTER_ETA=", string.format("%.3f", info.centerETA),
        "CONTACT=", string.format("%.3f", info.contact),
        "TRAJ_CONTACT=", info.trajectoryContact == math.huge and "inf" or string.format("%.3f", info.trajectoryContact),
        "TREND_CONTACT=", info.distanceTrendContact == math.huge and "inf" or string.format("%.3f", info.distanceTrendContact),
        "LIMIT=", string.format("%.3f", math.clamp(
            CONTACT_LIMIT * (info.speed / SPEED_FOR_FULL_CONTACT_LIMIT),
            MIN_CONTACT_LIMIT,
            CONTACT_LIMIT
        )),
        "MISS=", string.format("%.2f", info.miss),
        "REASON=", reason
    )

    copyReport()
end

local function processBall(ball, root, now)
    if not ball:IsA("BasePart") then
        return
    end

    if ball:GetAttribute("realBall") ~= true then
        return
    end

    local target = ball:GetAttribute("target")
    local from = ball:GetAttribute("from")

    local st = ballStates[ball]

    if not st then
        st = {
            fired = false,
            lastTarget = target,
            lastFrom = from,
            awayTargetSince = nil,
            awaySince = nil,
            lastDebug = 0
        }

        ballStates[ball] = st
    end

    local targetChanged = st.predictTarget ~= target
    local fromChanged = st.predictFrom ~= from

    if targetChanged then
        st.sampleVelocity = nil
        st.sampleTime = nil
        st.acceleration = Vector3.zero
        st.lastMeasuredAcceleration = nil
        st.accelerationStableSamples = 0
        st.distanceHistory = {}
        st.lastDistanceHistoryTime = nil
        st.distanceClosing = 0
        st.distanceClosingSamples = 0
        st.distanceTrendRaw = 0
        st.distanceNonClosingSince = nil
    elseif fromChanged then
        st.sampleVelocity = nil
        st.sampleTime = nil
        st.acceleration = Vector3.zero
        st.lastMeasuredAcceleration = nil
        st.accelerationStableSamples = 0

        local history = st.distanceHistory or {}

        while #history > 2 do
            table.remove(history, 1)
        end

        st.distanceHistory = history
        st.lastDistanceHistoryTime =
            history[#history] and history[#history].time or nil
        st.distanceClosing = 0
        st.distanceClosingSamples = #history
        st.distanceTrendRaw = 0
        st.distanceNonClosingSince = nil
    end

    st.predictFrom = from
    st.predictTarget = target

    local info = predict(ball, root, st, now)

    if not info or info.distance > MAX_DISTANCE then
        return
    end

    local effectiveContactLimit = math.clamp(
        CONTACT_LIMIT * (info.speed / SPEED_FOR_FULL_CONTACT_LIMIT),
        MIN_CONTACT_LIMIT,
        CONTACT_LIMIT
    )

    if target == player.Name and not st.fired and info.contact < math.huge then
        local visualRadius = getDynamicTriggerRadius(info, effectiveContactLimit)
        local visualScore = info.contact

        if not state.visualCandidate
            or visualScore < state.visualCandidate.score then
            state.visualCandidate = {
                radius = visualRadius,
                score = visualScore,
                ball = ball.Name,
                triggering = info.contact <= effectiveContactLimit
            }
        end
    end

    if st.fired then
        if target ~= player.Name then
            st.awayTargetSince = st.awayTargetSince or now

            if now - st.awayTargetSince >= REARM_DELAY then
                st.seenAwayTarget = true
            end
        else
            st.awayTargetSince = nil

            local returnedToMe =
                st.seenAwayTarget and from ~= player.Name

            local newSender =
                st.lastTarget == player.Name
                and st.lastFrom ~= from
                and from ~= nil
                and from ~= player.Name

            if returnedToMe or newSender then
                st.fired = false
                st.seenAwayTarget = false
                st.triggerDistance = nil
                st.postTriggerMaxDistance = nil
                st.sawPostTriggerSeparation = false

                log("[AUTO PARRY] New incoming segment:", ball.Name)
            else
                st.postTriggerMaxDistance = math.max(
                    st.postTriggerMaxDistance or info.distance,
                    info.distance
                )

                if st.triggerDistance
                    and st.postTriggerMaxDistance
                        >= st.triggerDistance + REARM_DISTANCE_GAIN then
                    st.sawPostTriggerSeparation = true
                end

                local returnedAfterClearSeparation =
                    st.sawPostTriggerSeparation
                    and info.distance
                        <= st.postTriggerMaxDistance - REARM_RETURN_DISTANCE
                    and (st.distanceClosing or 0) > MIN_CLOSING_SPEED
                    and (st.distanceTrendRaw or 0) > -MIN_CLOSING_SPEED

                if returnedAfterClearSeparation then
                    st.fired = false
                    st.triggerDistance = nil
                    st.postTriggerMaxDistance = nil
                    st.sawPostTriggerSeparation = false

                    log("[AUTO PARRY] Ball returned after clear separation:", ball.Name)
                end
            end
        end
    end

    st.lastTarget = target
    st.lastFrom = from

    if st.fired then
        return
    end

    if target ~= player.Name then
        return
    end

    if state.m1Stopped then
        debugCandidate(ball, info, target, from, "GAME_M1STOP_ACTIVE", st, now)
        return
    end

    if now < state.inputLockUntil then
        debugCandidate(
            ball,
            info,
            target,
            from,
            "GAME_INPUT_LOCK_" .. string.format("%.2f", state.inputLockUntil - now),
            st,
            now
        )
        return
    end

    local character = player.Character

    if character and character:GetAttribute("Stunned") then
        debugCandidate(ball, info, target, from, "GAME_CHARACTER_STUNNED", st, now)
        return
    end

    if character and character:GetAttribute("DoNotParry") then
        debugCandidate(ball, info, target, from, "GAME_DONOT_PARRY", st, now)
        return
    end

    if player:GetAttribute("CurrentlyEquippedSword") == "COAL" then
        debugCandidate(ball, info, target, from, "GAME_COAL_SWORD", st, now)
        return
    end

    if player:GetAttribute("LobbyParry")
        and player:GetAttribute("InLobbyParryCooldown") then
        debugCandidate(ball, info, target, from, "GAME_LOBBY_COOLDOWN", st, now)
        return
    end

    if info.speed < MIN_CLOSING_SPEED and info.distance > HIT_RADIUS then
        debugCandidate(ball, info, target, from, "SPEED_TOO_LOW", st, now)
        return
    end

    if info.contact == math.huge then
        debugCandidate(ball, info, target, from, "NO_PREDICTED_INTERSECTION", st, now)
        return
    end

    if info.contact > effectiveContactLimit then
        debugCandidate(
            ball,
            info,
            target,
            from,
            "CONTACT_TOO_LATE_LIMIT_" .. string.format("%.3f", effectiveContactLimit),
            st,
            now
        )
        return
    end

    local button = getBlockButton()

    if not button then
        state.lastStatus = "Кнопка блока не найдена"
        return
    end

    if type(fireSignal) ~= "function" then
        state.lastStatus = "firesignal недоступен"
        return
    end

    st.fired = true
    st.triggerDistance = info.distance
    st.postTriggerMaxDistance = info.distance
    st.sawPostTriggerSeparation = false
    st.seenAwayTarget = false

    state.lastStatus = string.format(
        "Блок · %.3f сек",
        info.contact
    )

    log(
        "[AUTO PARRY] TRIGGER",
        "BALL=", ball.Name,
        "FROM=", from,
        "TARGET=", target,
        "DIST=", string.format("%.2f", info.distance),
        "SPEED=", string.format("%.2f", info.speed),
        "ACCEL=", string.format("%.2f", info.acceleration),
        "ACCEL_STABLE=", info.accelerationSamples,
        "DIST_CLOSING=", string.format("%.2f", info.distanceClosing),
        "TREND_RAW=", string.format("%.2f", info.distanceTrendRaw),
        "TREND_SAMPLES=", info.distanceClosingSamples,
        "SOURCE=", info.contactSource,
        "CENTER_ETA=", string.format("%.3f", info.centerETA),
        "CONTACT=", string.format("%.3f", info.contact),
        "TRAJ_CONTACT=", info.trajectoryContact == math.huge and "inf" or string.format("%.3f", info.trajectoryContact),
        "TREND_CONTACT=", info.distanceTrendContact == math.huge and "inf" or string.format("%.3f", info.distanceTrendContact),
        "LIMIT=", string.format("%.3f", effectiveContactLimit),
        "MISS=", string.format("%.2f", info.miss)
    )

    local character = player.Character
    local before = character and character:GetAttribute("ParryTime")
    local attemptAt = os.clock()
    state.lastAttemptAt = attemptAt
    state.lastInputAcceptedAt = 0

    local ok, err = pcall(fireSignal, button.Activated)

    if ok then
        log("[AUTO PARRY] Block Activated fired")
    else
        st.fired = false
        st.triggerDistance = nil
        st.postTriggerMaxDistance = nil
        st.sawPostTriggerSeparation = false
        log("[AUTO PARRY] Activation error:", err)
    end

    task.delay(0.12, function()
        if not state.alive then
            return
        end

        local currentCharacter = player.Character
        local after = currentCharacter and currentCharacter:GetAttribute("ParryTime")

        log(
            "[AUTO PARRY] ParryTime",
            "BEFORE=", before,
            "AFTER=", after
        )

        local acceptedAnimation =
            state.lastInputAcceptedAt >= attemptAt

        local serverAcknowledged =
            state.lastParrySuccessAt >= attemptAt

        if acceptedAnimation then
            log("[AUTO PARRY] INPUT ACCEPTED by game controller")
        elseif serverAcknowledged then
            log("[AUTO PARRY] INPUT CONFIRMED by ParrySuccess event")
        else
            log("[AUTO PARRY] WARNING: Button signal fired, but no Parry animation or ParrySuccess confirmation was observed")
        end

        copyReport()
    end)

    copyReport()
end

log("[AUTO PARRY] Started")
log("[AUTO PARRY] Contact-time detection enabled")
log("[AUTO PARRY] Ball checked every Heartbeat")
log("[AUTO PARRY] Curved-path acceleration tracking enabled")
log("[AUTO PARRY] Rolling distance-history prediction enabled")
log("[AUTO PARRY] Brief distance increases no longer erase approach history")
log("[AUTO PARRY] Sudden speed/direction changes reseed acceleration from latest samples")
log("[AUTO PARRY] Contact inside hit radius bypasses closing-speed rejection")
log("[AUTO PARRY] Maximum contact limit:", CONTACT_LIMIT)
log("[AUTO PARRY] Adaptive contact timing enabled")
log("[AUTO PARRY] Minimum contact limit:", MIN_CONTACT_LIMIT)
log("[AUTO PARRY] Full contact limit at speed:", SPEED_FOR_FULL_CONTACT_LIMIT)
log("[AUTO PARRY] Hit radius:", HIT_RADIUS)
log("[AUTO PARRY] Explicit target required")
log("[AUTO PARRY] Press X to stop")

copyReport()

state.heartbeat = RunService.Heartbeat:Connect(function()
    if not state.alive then
        return
    end

    local now = os.clock()

    if now - state.lastUpdate >= 0.2 then
        state.lastUpdate = now
        statusLabel.Text = state.enabled and state.lastStatus or "Автоблок выключен"
    end

    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")

    state.visualCandidate = nil
    radiusAdornment.Adornee = nil
    radiusAdornment.Visible = false

    if not state.enabled then
        zoneLabel.Text = "ЗОНА: автоблок выключен"
        return
    end

    local ballsFolder = workspace:FindFirstChild("Balls")

    if not root or not ballsFolder then
        state.lastStatus = "Ожидание персонажа / мяча"
        zoneLabel.Text = "ЗОНА: ожидание персонажа / мяча"
        return
    end

    for _, ball in ipairs(ballsFolder:GetChildren()) do
        local ok, err = pcall(processBall, ball, root, now)

        if not ok then
            log("[AUTO PARRY] Detection error:", err)
        end
    end

    local visual = state.visualCandidate

    if visual then
        radiusAdornment.Radius = visual.radius
        radiusAdornment.Color3 = visual.triggering
            and Color3.fromRGB(255, 190, 75)
            or Color3.fromRGB(80, 205, 255)
        radiusAdornment.Adornee = state.radiusVisible and root or nil
        radiusAdornment.Visible = state.radiusVisible
        zoneLabel.Text = string.format(
            "ЗОНА: %.1f studs · %s",
            visual.radius,
            visual.ball
        )
        zoneLabel.TextColor3 = visual.triggering
            and Color3.fromRGB(255, 190, 75)
            or Color3.fromRGB(145, 190, 220)
    else
        zoneLabel.Text = "ЗОНА: нет предсказанного контакта"
        zoneLabel.TextColor3 = Color3.fromRGB(145, 160, 180)
    end
end)
