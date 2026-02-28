-- ============================================================
-- LocalScript.lua
-- 배치 위치: StarterPlayerScripts/GameClient (LocalScript)
-- 클라이언트 측 UI 및 이벤트 처리
-- ============================================================

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService      = game:GetService("TweenService")
local UserInputService  = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer
local PlayerGui   = LocalPlayer:WaitForChild("PlayerGui")

-- GameConfig 및 RemoteEvent 로드
local GameConfig  = require(ReplicatedStorage:WaitForChild("GameConfig"))
local EventFolder = ReplicatedStorage:WaitForChild("GameEvents")

local function getEvent(name)    return EventFolder:WaitForChild(name) end
local function getFunction(name) return EventFolder:WaitForChild(name) end

local EvtRevealRole       = getEvent("RevealRole")
local EvtPhaseChange      = getEvent("PhaseChange")
local EvtPlayerEliminated = getEvent("PlayerEliminated")
local EvtGameResult       = getEvent("GameResult")
local EvtGameStateUpdate  = getEvent("GameStateUpdate")
local EvtChatMessage      = getEvent("ChatMessage")
local EvtPoliceResult     = getEvent("PoliceResult")

local EvtVoteSubmit       = getEvent("VoteSubmit")
local EvtNightAction      = getEvent("NightAction")
local EvtChatSend         = getEvent("ChatSend")

-- ============================================================
-- 클라이언트 로컬 상태
-- ============================================================
local ClientState = {
    myRole         = nil,    -- RevealRole 수신 후 설정
    currentPhase   = GameConfig.PHASES.WAITING,
    alivePlayers   = {},     -- {userId, name, alive, voteCount}[]
    selectedVote   = nil,    -- 현재 선택한 투표 대상 userId
    nightCommand   = nil,    -- 밤 액션 command 문자열
    nightTargets   = {},     -- 밤 타겟 목록
}

-- ============================================================
-- UI 생성 헬퍼
-- ============================================================
local C = GameConfig.UI_COLORS

local function makeUDim2(xs, xo, ys, yo)
    return UDim2.new(xs, xo, ys, yo)
end

local function createFrame(parent, name, size, pos, color, zIndex)
    local f       = Instance.new("Frame")
    f.Name        = name
    f.Size        = size
    f.Position    = pos
    f.BackgroundColor3 = color or C.Panel
    f.BorderSizePixel  = 0
    f.ZIndex      = zIndex or 1
    f.Parent      = parent
    return f
end

local function createLabel(parent, name, text, size, pos, textColor, fontSize, zIndex)
    local l           = Instance.new("TextLabel")
    l.Name            = name
    l.Size            = size
    l.Position        = pos
    l.Text            = text
    l.TextColor3      = textColor or C.TextPrimary
    l.BackgroundTransparency = 1
    l.Font            = Enum.Font.GothamBold
    l.TextSize        = fontSize or 14
    l.TextWrapped     = true
    l.TextXAlignment  = Enum.TextXAlignment.Left
    l.ZIndex          = zIndex or 2
    l.Parent          = parent
    return l
end

local function createButton(parent, name, text, size, pos, bgColor, textColor, zIndex)
    local b               = Instance.new("TextButton")
    b.Name                = name
    b.Size                = size
    b.Position            = pos
    b.Text                = text
    b.TextColor3          = textColor or C.TextPrimary
    b.BackgroundColor3    = bgColor or C.ButtonNormal
    b.BorderSizePixel     = 0
    b.Font                = Enum.Font.GothamBold
    b.TextSize            = 13
    b.AutoButtonColor     = false
    b.ZIndex              = zIndex or 2
    b.Parent              = parent

    -- 호버 효과
    b.MouseEnter:Connect(function()
        TweenService:Create(b, TweenInfo.new(0.1), {
            BackgroundColor3 = C.ButtonHover
        }):Play()
    end)
    b.MouseLeave:Connect(function()
        TweenService:Create(b, TweenInfo.new(0.1), {
            BackgroundColor3 = bgColor or C.ButtonNormal
        }):Play()
    end)

    return b
end

local function addStroke(instance, color, thickness)
    local s           = Instance.new("UIStroke")
    s.Color           = color or C.PanelBorder
    s.Thickness       = thickness or 1
    s.Parent          = instance
end

local function addCorner(instance, radius)
    local c           = Instance.new("UICorner")
    c.CornerRadius    = UDim.new(0, radius or 6)
    c.Parent          = instance
end

local function addPadding(instance, top, right, bottom, left)
    local p           = Instance.new("UIPadding")
    p.PaddingTop      = UDim.new(0, top    or 6)
    p.PaddingRight    = UDim.new(0, right  or 6)
    p.PaddingBottom   = UDim.new(0, bottom or 6)
    p.PaddingLeft     = UDim.new(0, left   or 6)
    p.Parent          = instance
end

-- ============================================================
-- ScreenGui 초기화
-- ============================================================
local ScreenGui       = Instance.new("ScreenGui")
ScreenGui.Name        = "GameUI"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent      = PlayerGui

-- ============================================================
-- 1. 상단 상태 바
-- ============================================================
local TopBar = createFrame(ScreenGui, "TopBar",
    makeUDim2(1,0, 0,44),
    makeUDim2(0,0, 0,0),
    C.Background, 5)
addStroke(TopBar, C.PanelBorder, 1)

local LblPhase = createLabel(TopBar, "LblPhase", "대기 중",
    makeUDim2(0.3,0, 1,0), makeUDim2(0.01,0, 0,0),
    C.DayColor, 16, 6)
LblPhase.TextXAlignment = Enum.TextXAlignment.Left

local LblRound = createLabel(TopBar, "LblRound", "",
    makeUDim2(0.3,0, 1,0), makeUDim2(0.35,0, 0,0),
    C.TextSecondary, 14, 6)
LblRound.TextXAlignment = Enum.TextXAlignment.Center

local LblTimer = createLabel(TopBar, "LblTimer", "",
    makeUDim2(0.3,0, 1,0), makeUDim2(0.69,0, 0,0),
    C.TextPrimary, 16, 6)
LblTimer.TextXAlignment = Enum.TextXAlignment.Right

-- ============================================================
-- 2. 우측 패널 (역할 정보 + 플레이어 목록)
-- ============================================================
local RightPanel = createFrame(ScreenGui, "RightPanel",
    makeUDim2(0.22,0, 0.9,0),
    makeUDim2(0.78,0, 0.05,0),
    C.Panel, 3)
addCorner(RightPanel, 8)
addStroke(RightPanel, C.PanelBorder, 1)

-- 역할 정보 카드
local RoleCard = createFrame(RightPanel, "RoleCard",
    makeUDim2(1,0, 0,90),
    makeUDim2(0,0, 0,0),
    C.Background, 4)
addCorner(RoleCard, 8)
addStroke(RoleCard, C.PanelBorder, 1)

local LblRoleTitle = createLabel(RoleCard, "LblRoleTitle", "역할 배정 대기 중",
    makeUDim2(1,-10, 0,24), makeUDim2(0,5, 0,4),
    C.TextSecondary, 18, 5)
LblRoleTitle.TextXAlignment = Enum.TextXAlignment.Center

local LblRoleDesc = createLabel(RoleCard, "LblRoleDesc", "",
    makeUDim2(1,-10, 0,56), makeUDim2(0,5, 0,30),
    C.TextSecondary, 11, 5)
LblRoleDesc.TextWrapped = true
LblRoleDesc.TextXAlignment = Enum.TextXAlignment.Center

-- 플레이어 목록
local LblPlayersTitle = createLabel(RightPanel, "LblPlayersTitle", "플레이어",
    makeUDim2(1,0, 0,20), makeUDim2(0,0, 0,94),
    C.TextSecondary, 12, 4)
LblPlayersTitle.TextXAlignment = Enum.TextXAlignment.Center

local PlayerListScroll = Instance.new("ScrollingFrame")
PlayerListScroll.Name                   = "PlayerListScroll"
PlayerListScroll.Size                   = makeUDim2(1,0, 1,-118)
PlayerListScroll.Position               = makeUDim2(0,0, 0,118)
PlayerListScroll.BackgroundTransparency = 1
PlayerListScroll.BorderSizePixel        = 0
PlayerListScroll.ScrollBarThickness     = 3
PlayerListScroll.CanvasSize             = makeUDim2(0,0, 0,0)
PlayerListScroll.ZIndex                 = 4
PlayerListScroll.Parent                 = RightPanel

local PlayerListLayout = Instance.new("UIListLayout")
PlayerListLayout.SortOrder     = Enum.SortOrder.LayoutOrder
PlayerListLayout.Padding       = UDim.new(0, 3)
PlayerListLayout.Parent        = PlayerListScroll

-- ============================================================
-- 3. 채팅 패널 (좌측 하단)
-- ============================================================
local ChatPanel = createFrame(ScreenGui, "ChatPanel",
    makeUDim2(0.55,0, 0.38,0),
    makeUDim2(0,0, 0.62,0),
    C.Panel, 3)
addCorner(ChatPanel, 8)
addStroke(ChatPanel, C.PanelBorder, 1)

local ChatScroll = Instance.new("ScrollingFrame")
ChatScroll.Name                   = "ChatScroll"
ChatScroll.Size                   = makeUDim2(1,-4, 1,-36)
ChatScroll.Position               = makeUDim2(0,2, 0,2)
ChatScroll.BackgroundTransparency = 1
ChatScroll.BorderSizePixel        = 0
ChatScroll.ScrollBarThickness     = 3
ChatScroll.CanvasSize             = makeUDim2(0,0, 0,0)
ChatScroll.ZIndex                 = 4
ChatScroll.Parent                 = ChatPanel

local ChatLayout = Instance.new("UIListLayout")
ChatLayout.SortOrder   = Enum.SortOrder.LayoutOrder
ChatLayout.Padding     = UDim.new(0, 2)
ChatLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
ChatLayout.FillDirection = Enum.FillDirection.Vertical
ChatLayout.Parent      = ChatScroll

local ChatInputBar = createFrame(ChatPanel, "ChatInputBar",
    makeUDim2(1,0, 0,32),
    makeUDim2(0,0, 1,-32),
    C.Background, 4)

local ChatInput = Instance.new("TextBox")
ChatInput.Name              = "ChatInput"
ChatInput.Size              = makeUDim2(1,-60, 1,-4)
ChatInput.Position          = makeUDim2(0,2, 0,2)
ChatInput.BackgroundColor3  = C.Panel
ChatInput.TextColor3        = C.TextPrimary
ChatInput.PlaceholderText   = "메시지 입력... (Enter)"
ChatInput.PlaceholderColor3 = C.TextSecondary
ChatInput.Font              = Enum.Font.Gotham
ChatInput.TextSize          = 13
ChatInput.BorderSizePixel   = 0
ChatInput.ClearTextOnFocus  = false
ChatInput.ZIndex            = 5
ChatInput.Parent            = ChatInputBar
addCorner(ChatInput, 4)
addPadding(ChatInput, 2, 4, 2, 6)

local BtnSendChat = createButton(ChatInputBar, "BtnSendChat", "전송",
    makeUDim2(0,54, 1,-4), makeUDim2(1,-56, 0,2),
    C.ButtonNormal, C.TextPrimary, 5)
addCorner(BtnSendChat, 4)

-- ============================================================
-- 4. 액션 패널 (투표 / 밤 액션 — 채팅 우측)
-- ============================================================
local ActionPanel = createFrame(ScreenGui, "ActionPanel",
    makeUDim2(0.21,0, 0.38,0),
    makeUDim2(0.565,0, 0.62,0),
    C.Panel, 3)
addCorner(ActionPanel, 8)
addStroke(ActionPanel, C.PanelBorder, 1)
ActionPanel.Visible = false

local LblActionTitle = createLabel(ActionPanel, "LblActionTitle", "",
    makeUDim2(1,0, 0,24), makeUDim2(0,0, 0,4),
    C.DayColor, 14, 4)
LblActionTitle.TextXAlignment = Enum.TextXAlignment.Center

local ActionScroll = Instance.new("ScrollingFrame")
ActionScroll.Name                   = "ActionScroll"
ActionScroll.Size                   = makeUDim2(1,-8, 1,-36)
ActionScroll.Position               = makeUDim2(0,4, 0,30)
ActionScroll.BackgroundTransparency = 1
ActionScroll.BorderSizePixel        = 0
ActionScroll.ScrollBarThickness     = 3
ActionScroll.CanvasSize             = makeUDim2(0,0, 0,0)
ActionScroll.ZIndex                 = 4
ActionScroll.Parent                 = ActionPanel

local ActionLayout = Instance.new("UIListLayout")
ActionLayout.SortOrder = Enum.SortOrder.LayoutOrder
ActionLayout.Padding   = UDim.new(0, 4)
ActionLayout.Parent    = ActionScroll

-- ============================================================
-- 5. 게임 결과 오버레이
-- ============================================================
local ResultOverlay = createFrame(ScreenGui, "ResultOverlay",
    makeUDim2(1,0, 1,0), makeUDim2(0,0, 0,0),
    Color3.fromRGB(0,0,0), 10)
ResultOverlay.BackgroundTransparency = 0.35
ResultOverlay.Visible = false

local ResultCard = createFrame(ResultOverlay, "ResultCard",
    makeUDim2(0.5,0, 0.55,0),
    makeUDim2(0.25,0, 0.2,0),
    C.Panel, 11)
addCorner(ResultCard, 12)
addStroke(ResultCard, C.PanelBorder, 2)

local LblResultTitle = createLabel(ResultCard, "LblResultTitle", "게임 종료",
    makeUDim2(1,0, 0,40), makeUDim2(0,0, 0,10),
    C.DayColor, 26, 12)
LblResultTitle.TextXAlignment = Enum.TextXAlignment.Center

local LblResultReason = createLabel(ResultCard, "LblResultReason", "",
    makeUDim2(0.9,0, 0,30), makeUDim2(0.05,0, 0,52),
    C.TextPrimary, 14, 12)
LblResultReason.TextXAlignment = Enum.TextXAlignment.Center
LblResultReason.TextWrapped    = true

local ResultRoleScroll = Instance.new("ScrollingFrame")
ResultRoleScroll.Name                   = "ResultRoleScroll"
ResultRoleScroll.Size                   = makeUDim2(0.9,0, 1,-140)
ResultRoleScroll.Position               = makeUDim2(0.05,0, 0,90)
ResultRoleScroll.BackgroundTransparency = 1
ResultRoleScroll.BorderSizePixel        = 0
ResultRoleScroll.ScrollBarThickness     = 3
ResultRoleScroll.CanvasSize             = makeUDim2(0,0, 0,0)
ResultRoleScroll.ZIndex                 = 12
ResultRoleScroll.Parent                 = ResultCard

local ResultRoleLayout = Instance.new("UIListLayout")
ResultRoleLayout.Padding   = UDim.new(0, 3)
ResultRoleLayout.SortOrder = Enum.SortOrder.LayoutOrder
ResultRoleLayout.Parent    = ResultRoleScroll

-- ============================================================
-- 6. 플레이어 제거 알림 배너
-- ============================================================
local EliminationBanner = createFrame(ScreenGui, "EliminationBanner",
    makeUDim2(0.4,0, 0,50),
    makeUDim2(0.3,0, 0.08,0),
    Color3.fromRGB(30,10,10), 8)
addCorner(EliminationBanner, 8)
addStroke(EliminationBanner, Color3.fromRGB(200,50,50), 2)
EliminationBanner.Visible = false

local LblElimination = createLabel(EliminationBanner, "LblElimination", "",
    makeUDim2(1,-10, 1,0), makeUDim2(0,5, 0,0),
    C.TextPrimary, 13, 9)
LblElimination.TextXAlignment = Enum.TextXAlignment.Center

-- ============================================================
-- UI 업데이트 함수들
-- ============================================================

-- 상단 바 갱신
local phaseLabels = {
    [GameConfig.PHASES.WAITING] = { text = "대기 중",  color = C.TextSecondary },
    [GameConfig.PHASES.DAY]     = { text = "낮 — 토론", color = C.DayColor },
    [GameConfig.PHASES.VOTING]  = { text = "투표 중",  color = Color3.fromRGB(255,150,50) },
    [GameConfig.PHASES.NIGHT]   = { text = "밤",       color = C.NightColor },
    [GameConfig.PHASES.ENDED]   = { text = "종료",     color = C.TextSecondary },
}

local function updateTopBar(state)
    local p = phaseLabels[state.phase] or { text = state.phase, color = C.TextPrimary }
    LblPhase.Text       = p.text
    LblPhase.TextColor3 = p.color

    if state.round and state.round > 0 then
        LblRound.Text = "라운드 " .. state.round
    elseif state.phase == GameConfig.PHASES.WAITING then
        local need = (state.neededPlayers or GameConfig.MIN_PLAYERS) - (state.playerCount or 0)
        if need > 0 then
            LblRound.Text = "인원 부족 (" .. (state.playerCount or 0) .. "/" .. (state.neededPlayers or GameConfig.MIN_PLAYERS) .. "명)"
        else
            local remaining = (state.neededPlayers and GameConfig.TIMING.WAITING_COUNTDOWN or 30)
                              - (state.waitingCountdown or 0)
            LblRound.Text = "시작까지 " .. remaining .. "초"
        end
    else
        LblRound.Text = ""
    end

    if state.timerValue and state.timerValue > 0 then
        LblTimer.Text = "⏱ " .. state.timerValue .. "s"
        LblTimer.TextColor3 = state.timerValue <= 10 and Color3.fromRGB(255,80,80) or C.TextPrimary
    else
        LblTimer.Text = ""
    end
end

-- 역할 카드 갱신
local function updateRoleCard(roleData)
    if not roleData then
        LblRoleTitle.Text       = "역할 배정 대기 중"
        LblRoleTitle.TextColor3 = C.TextSecondary
        LblRoleDesc.Text        = ""
        return
    end
    LblRoleTitle.Text       = roleData.roleName
    LblRoleTitle.TextColor3 = roleData.roleColor or C.TextPrimary
    LblRoleDesc.Text        = roleData.roleDescription or ""
end

-- 플레이어 목록 갱신
local function updatePlayerList(players, phase)
    -- 기존 항목 제거
    for _, child in ipairs(PlayerListScroll:GetChildren()) do
        if child:IsA("Frame") or child:IsA("TextLabel") then
            child:Destroy()
        end
    end

    local rowHeight = 26
    local totalHeight = 0

    for i, p in ipairs(players) do
        local row = createFrame(PlayerListScroll, "Row" .. i,
            makeUDim2(1,-4, 0,rowHeight),
            makeUDim2(0,2, 0,0),
            p.alive and C.Panel or Color3.fromRGB(40,40,50), 5)
        addCorner(row, 4)
        row.LayoutOrder = i

        -- 생사 표시
        local statusDot = createFrame(row, "Dot",
            makeUDim2(0,8, 0,8),
            makeUDim2(0,6, 0.5,-4),
            p.alive and Color3.fromRGB(50,200,80) or Color3.fromRGB(100,100,100), 6)
        addCorner(statusDot, 4)

        -- 이름
        local lName = createLabel(row, "Name", p.name,
            makeUDim2(0.6,0, 1,0), makeUDim2(0,20, 0,0),
            p.alive and C.TextPrimary or C.TextSecondary, 12, 6)
        lName.TextXAlignment = Enum.TextXAlignment.Left
        if not p.alive then
            lName.Text = "✗ " .. p.name
        end

        -- 투표 수 (투표 페이즈)
        if phase == GameConfig.PHASES.VOTING and p.alive then
            local lVote = createLabel(row, "Votes", "🗳 " .. (p.voteCount or 0),
                makeUDim2(0.35,0, 1,0), makeUDim2(0.65,0, 0,0),
                Color3.fromRGB(255,200,50), 11, 6)
            lVote.TextXAlignment = Enum.TextXAlignment.Right
        end

        totalHeight = totalHeight + rowHeight + 3
    end

    PlayerListScroll.CanvasSize = makeUDim2(0,0, 0, totalHeight)
end

-- ============================================================
-- 투표 버튼 생성
-- ============================================================
local function buildVoteButtons(alivePlayers)
    -- 기존 버튼 제거
    for _, c in ipairs(ActionScroll:GetChildren()) do
        if not c:IsA("UIListLayout") then c:Destroy() end
    end

    ClientState.selectedVote = nil
    LblActionTitle.Text       = "투표 — 제거할 플레이어"
    LblActionTitle.TextColor3 = Color3.fromRGB(255,150,50)
    ActionPanel.Visible       = true

    local totalH = 0
    for _, p in ipairs(alivePlayers) do
        if p.userId ~= LocalPlayer.UserId then
            local btn = createButton(ActionScroll, "Vote_" .. p.userId,
                p.name,
                makeUDim2(1,0, 0,30),
                makeUDim2(0,0, 0,0),
                C.ButtonNormal, C.TextPrimary, 5)
            addCorner(btn, 5)
            btn.LayoutOrder = 1

            btn.MouseButton1Click:Connect(function()
                -- 선택 강조 초기화
                for _, sib in ipairs(ActionScroll:GetChildren()) do
                    if sib:IsA("TextButton") then
                        sib.BackgroundColor3 = C.ButtonNormal
                    end
                end
                btn.BackgroundColor3   = Color3.fromRGB(180, 80, 40)
                ClientState.selectedVote = p.userId
                EvtVoteSubmit:FireServer(p.userId)
            end)

            totalH = totalH + 34
        end
    end

    ActionScroll.CanvasSize = makeUDim2(0,0, 0, totalH)
end

-- ============================================================
-- 밤 액션 버튼 생성
-- ============================================================
local function buildNightButtons(targets, label, command)
    for _, c in ipairs(ActionScroll:GetChildren()) do
        if not c:IsA("UIListLayout") then c:Destroy() end
    end

    if not targets or #targets == 0 then
        ActionPanel.Visible = false
        return
    end

    LblActionTitle.Text = label .. " 대상 선택"
    LblActionTitle.TextColor3 = C.NightColor
    ActionPanel.Visible = true

    local totalH = 0
    for _, p in ipairs(targets) do
        local btn = createButton(ActionScroll, "Night_" .. p.userId,
            p.name,
            makeUDim2(1,0, 0,30),
            makeUDim2(0,0, 0,0),
            Color3.fromRGB(60,40,100), C.TextPrimary, 5)
        addCorner(btn, 5)
        btn.LayoutOrder = 1

        btn.MouseButton1Click:Connect(function()
            for _, sib in ipairs(ActionScroll:GetChildren()) do
                if sib:IsA("TextButton") then
                    sib.BackgroundColor3 = Color3.fromRGB(60,40,100)
                end
            end
            btn.BackgroundColor3 = Color3.fromRGB(120, 60, 180)
            EvtNightAction:FireServer(command, p.userId)
        end)

        totalH = totalH + 34
    end

    ActionScroll.CanvasSize = makeUDim2(0,0, 0, totalH)
end

-- ============================================================
-- 채팅 메시지 추가
-- ============================================================
local MAX_CHAT_LINES = 80
local chatLineCount  = 0

local function addChatLine(data)
    chatLineCount = chatLineCount + 1

    -- 오래된 줄 삭제
    local children = ChatScroll:GetChildren()
    local labelCount = 0
    for _, c in ipairs(children) do
        if c:IsA("TextLabel") then labelCount = labelCount + 1 end
    end
    if labelCount >= MAX_CHAT_LINES then
        for _, c in ipairs(ChatScroll:GetChildren()) do
            if c:IsA("TextLabel") then
                c:Destroy()
                break
            end
        end
    end

    local prefix = data.isSystem and "" or (data.sender .. ": ")
    local full   = prefix .. (data.message or "")

    local lbl = Instance.new("TextLabel")
    lbl.Name              = "Line" .. chatLineCount
    lbl.Size              = makeUDim2(1,-6, 0,0)
    lbl.BackgroundTransparency = 1
    lbl.Text              = full
    lbl.TextColor3        = data.color or C.TextPrimary
    lbl.Font              = data.isSystem and Enum.Font.GothamBold or Enum.Font.Gotham
    lbl.TextSize          = 12
    lbl.TextWrapped       = true
    lbl.AutomaticSize     = Enum.AutomaticSize.Y
    lbl.TextXAlignment    = Enum.TextXAlignment.Left
    lbl.LayoutOrder       = chatLineCount
    lbl.ZIndex            = 5
    lbl.Parent            = ChatScroll

    -- 스크롤을 최하단으로
    task.defer(function()
        ChatScroll.CanvasPosition = Vector2.new(0,
            math.max(0, ChatScroll.AbsoluteCanvasSize.Y - ChatScroll.AbsoluteSize.Y))
    end)
end

-- ============================================================
-- 제거 배너 표시
-- ============================================================
local function showEliminationBanner(playerName, roleName, reason)
    LblElimination.Text = playerName .. "님 제거 [" .. roleName .. "] — " .. reason
    EliminationBanner.Visible = true

    TweenService:Create(EliminationBanner, TweenInfo.new(0.3),
        { BackgroundTransparency = 0 }):Play()

    task.delay(4, function()
        TweenService:Create(EliminationBanner, TweenInfo.new(0.5),
            { BackgroundTransparency = 1 }):Play()
        task.wait(0.5)
        EliminationBanner.Visible = false
    end)
end

-- ============================================================
-- 게임 결과 오버레이 표시
-- ============================================================
local function showResultOverlay(data)
    LblResultTitle.Text = data.winnerTeam == "citizen"
        and "시민팀 승리!" or "마피아팀 승리!"
    LblResultTitle.TextColor3 = data.winnerTeam == "citizen"
        and C.CitizenColor or C.MafiaColor

    LblResultReason.Text = data.reason or ""

    -- 역할 공개 목록
    for _, c in ipairs(ResultRoleScroll:GetChildren()) do
        if not c:IsA("UIListLayout") then c:Destroy() end
    end

    local totalH = 0
    for _, entry in ipairs(data.roleReveal or {}) do
        local row = createFrame(ResultRoleScroll, "Row_" .. entry.playerName,
            makeUDim2(1,0, 0,24),
            makeUDim2(0,0, 0,0),
            Color3.fromRGB(30,30,45), 13)
        addCorner(row, 4)
        row.LayoutOrder = totalH

        local nameColor = entry.alive and C.TextPrimary or C.TextSecondary
        local roleColor = entry.roleTeam == "mafia" and C.MafiaColor or C.CitizenColor

        local lName = createLabel(row, "N", entry.playerName,
            makeUDim2(0.55,0, 1,0), makeUDim2(0,6, 0,0),
            nameColor, 12, 14)

        local lRole = createLabel(row, "R", entry.roleName,
            makeUDim2(0.4,0, 1,0), makeUDim2(0.58,0, 0,0),
            roleColor, 12, 14)
        lRole.TextXAlignment = Enum.TextXAlignment.Right

        if not entry.alive then
            local lDead = createLabel(row, "D", "[제거됨]",
                makeUDim2(0.2,0, 1,0), makeUDim2(0.78,0, 0,0),
                C.TextSecondary, 10, 14)
            lDead.TextXAlignment = Enum.TextXAlignment.Right
        end

        totalH = totalH + 27
    end
    ResultRoleScroll.CanvasSize = makeUDim2(0,0, 0, totalH)

    ResultOverlay.Visible = true
    TweenService:Create(ResultOverlay, TweenInfo.new(0.5),
        { BackgroundTransparency = 0.3 }):Play()

    -- 10초 후 자동 닫기 (서버에서 초기화되면 사라짐)
    task.delay(10, function()
        TweenService:Create(ResultOverlay, TweenInfo.new(0.5),
            { BackgroundTransparency = 1 }):Play()
        task.wait(0.5)
        ResultOverlay.Visible = false
    end)
end

-- ============================================================
-- 원격 이벤트 수신
-- ============================================================

-- 역할 공개
EvtRevealRole.OnClientEvent:Connect(function(roleData)
    ClientState.myRole = roleData
    updateRoleCard(roleData)
    addChatLine({
        sender   = "[시스템]",
        message  = "당신의 역할: " .. roleData.roleName .. " — " .. roleData.roleDescription,
        isSystem = true,
        color    = roleData.roleColor,
    })
end)

-- 페이즈 변경
EvtPhaseChange.OnClientEvent:Connect(function(data)
    ClientState.currentPhase = data.phase

    -- 낮: 액션 패널 숨김
    if data.phase == GameConfig.PHASES.DAY then
        ActionPanel.Visible = false

    -- 투표: 투표 버튼 생성
    elseif data.phase == GameConfig.PHASES.VOTING then
        buildVoteButtons(data.aliveList or {})

    -- 밤: 특수 역할이면 버튼 생성
    elseif data.phase == GameConfig.PHASES.NIGHT then
        if data.nightTargets and ClientState.myRole and ClientState.myRole.nightAction then
            buildNightButtons(
                data.nightTargets,
                data.nightActionLabel    or "액션",
                data.nightActionCommand  or "action"
            )
        else
            ActionPanel.Visible = false
        end
    end
end)

-- 플레이어 제거
EvtPlayerEliminated.OnClientEvent:Connect(function(data)
    showEliminationBanner(data.playerName, data.roleName, data.reason)
end)

-- 게임 종료 결과
EvtGameResult.OnClientEvent:Connect(function(data)
    ActionPanel.Visible = false
    showResultOverlay(data)
end)

-- 전체 상태 동기화
EvtGameStateUpdate.OnClientEvent:Connect(function(state)
    ClientState.currentPhase = state.phase
    updateTopBar(state)

    if state.players then
        ClientState.alivePlayers = state.players
        updatePlayerList(state.players, state.phase)
    end

    -- 게임 리셋 시 UI 정리
    if state.phase == GameConfig.PHASES.WAITING then
        ActionPanel.Visible = false
        updateRoleCard(nil)
        ClientState.myRole = nil
    end
end)

-- 채팅 수신
EvtChatMessage.OnClientEvent:Connect(function(data)
    addChatLine(data)
end)

-- 경찰 조사 결과
EvtPoliceResult.OnClientEvent:Connect(function(data)
    addChatLine({
        sender   = "[조사 결과]",
        message  = data.targetName .. "님 → " .. data.result,
        isSystem = true,
        color    = Color3.fromRGB(220,190,50),
    })
end)

-- ============================================================
-- 채팅 전송
-- ============================================================
local function sendChat()
    local msg = ChatInput.Text
    if not msg or #msg:match("^%s*(.-)%s*$") == 0 then
        ChatInput.Text = ""
        return
    end
    msg = msg:match("^%s*(.-)%s*$")  -- trim
    if #msg == 0 then return end

    if ClientState.currentPhase == GameConfig.PHASES.NIGHT then
        addChatLine({
            sender   = "[시스템]",
            message  = "밤에는 채팅할 수 없습니다.",
            isSystem = true,
            color    = C.TextSecondary,
        })
        ChatInput.Text = ""
        return
    end

    EvtChatSend:FireServer(msg)
    ChatInput.Text = ""
end

BtnSendChat.MouseButton1Click:Connect(sendChat)

ChatInput.FocusLost:Connect(function(enterPressed)
    if enterPressed then sendChat() end
end)

-- ============================================================
-- 키보드 단축키: Enter로 채팅 포커스
-- ============================================================
UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if input.KeyCode == Enum.KeyCode.Return and not ChatInput:IsFocused() then
        ChatInput:CaptureFocus()
    end
end)

print("[GameClient] 비밀 역할 게임 클라이언트가 시작되었습니다.")
