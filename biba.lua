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
local MAX_DISTANCE = 180
local MIN_CLOSING_SPEED = 8
local HIT_RADIUS = 12
local REARM_DELAY = 0.12
local DEBUG_INTERVAL = 0.15

local state = {
    alive = true,
    enabled = true,
    heartbeat = nil,
    successConnection = nil,
    lastStatus = "Поиск входящих мячей",
    lastUpdate = 0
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
frame.Size = UDim2.fromOffset(245, 112)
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

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -24, 0, 20)
statusLabel.Position = UDim2.fromOffset(12, 82)
statusLabel.BackgroundTransparency = 1
statusLabel.Text = state.lastStatus
statusLabel.TextColor3 = Color3.fromRGB(185, 195, 210)
statusLabel.TextSize = 11
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.Parent = frame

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

        log("[AUTO PARRY] ParrySuccess:", table.concat(values, " | "))
        copyReport()
    end)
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

local function predict(ball, root)
    local relative = ball.Position - root.Position
    local distance = relative.Magnitude

    if distance <= 0 then
        return nil
    end

    local velocity =
        ball.AssemblyLinearVelocity - root.AssemblyLinearVelocity

    local speedSquared = velocity:Dot(velocity)
    local speed = math.sqrt(speedSquared)
    local closing = -relative.Unit:Dot(velocity)

    local centerETA = closing > 0 and distance / closing or math.huge
    local missDistance = math.huge
    local contactTime = math.huge

    if speedSquared > 0 then
        local projection = -relative:Dot(velocity) / speedSquared

        if projection >= 0 then
            missDistance = (relative + velocity * projection).Magnitude
        end

        local a = speedSquared
        local b = 2 * relative:Dot(velocity)
        local c = relative:Dot(relative) - HIT_RADIUS * HIT_RADIUS

        local discriminant = b * b - 4 * a * c

        if c <= 0 then
            contactTime = 0
        elseif discriminant >= 0 then
            local first = (-b - math.sqrt(discriminant)) / (2 * a)

            if first >= 0 then
                contactTime = first
            end
        end
    end

    return {
        distance = distance,
        speed = speed,
        closing = closing,
        centerETA = centerETA,
        miss = missDistance,
        contact = contactTime
    }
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
        "CENTER_ETA=", string.format("%.3f", info.centerETA),
        "CONTACT=", string.format("%.3f", info.contact),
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

    local info = predict(ball, root)

    if not info or info.distance > MAX_DISTANCE then
        return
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
                st.awaySince = nil

                log("[AUTO PARRY] New incoming segment:", ball.Name)
            end
        end

        if st.fired then
            if info.closing < -MIN_CLOSING_SPEED then
                st.awaySince = st.awaySince or now

                if now - st.awaySince >= REARM_DELAY then
                    st.fired = false
                    st.awaySince = nil
                    st.seenAwayTarget = false

                    log("[AUTO PARRY] Ball rearmed:", ball.Name)
                end
            else
                st.awaySince = nil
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

    if info.speed < MIN_CLOSING_SPEED then
        debugCandidate(ball, info, target, from, "SPEED_TOO_LOW", st, now)
        return
    end

    if info.closing <= MIN_CLOSING_SPEED then
        debugCandidate(ball, info, target, from, "NOT_CLOSING", st, now)
        return
    end

    if info.contact == math.huge then
        debugCandidate(ball, info, target, from, "NO_PREDICTED_INTERSECTION", st, now)
        return
    end

    if info.contact > CONTACT_LIMIT then
        debugCandidate(ball, info, target, from, "CONTACT_TOO_LATE", st, now)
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
    st.awaySince = nil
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
        "CENTER_ETA=", string.format("%.3f", info.centerETA),
        "CONTACT=", string.format("%.3f", info.contact),
        "MISS=", string.format("%.2f", info.miss)
    )

    local character = player.Character
    local before = character and character:GetAttribute("ParryTime")

    local ok, err = pcall(fireSignal, button.Activated)

    if ok then
        log("[AUTO PARRY] Block Activated fired")
    else
        st.fired = false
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

        copyReport()
    end)

    copyReport()
end

log("[AUTO PARRY] Started")
log("[AUTO PARRY] Contact-time detection enabled")
log("[AUTO PARRY] Contact limit:", CONTACT_LIMIT)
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

    if not state.enabled then
        return
    end

    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local ballsFolder = workspace:FindFirstChild("Balls")

    if not root or not ballsFolder then
        state.lastStatus = "Ожидание персонажа / мяча"
        return
    end

    for _, ball in ipairs(ballsFolder:GetChildren()) do
        local ok, err = pcall(processBall, ball, root, now)

        if not ok then
            log("[AUTO PARRY] Detection error:", err)
        end
    end
end)
