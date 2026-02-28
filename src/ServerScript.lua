-- ============================================================
-- ServerScript.lua
-- 배치 위치: ServerScriptService/GameServer (Script)
-- 서버 측 게임 로직 전체 관리
-- ============================================================

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- GameConfig 모듈 로드 (ReplicatedStorage에 배치되어 있어야 함)
local GameConfig = require(ReplicatedStorage:WaitForChild("GameConfig"))

-- ============================================================
-- RemoteEvent / RemoteFunction 생성
-- ============================================================
local EventFolder = Instance.new("Folder")
EventFolder.Name  = "GameEvents"
EventFolder.Parent = ReplicatedStorage

local function newEvent(name)
    local e = Instance.new("RemoteEvent")
    e.Name   = name
    e.Parent = EventFolder
    return e
end

local function newFunction(name)
    local f = Instance.new("RemoteFunction")
    f.Name   = name
    f.Parent = EventFolder
    return f
end

-- 서버 → 클라이언트
local EvtRevealRole       = newEvent("RevealRole")        -- 본인 역할 비밀 공개
local EvtPhaseChange      = newEvent("PhaseChange")       -- 페이즈 전환
local EvtPlayerEliminated = newEvent("PlayerEliminated")  -- 플레이어 제거 공지
local EvtGameResult       = newEvent("GameResult")        -- 게임 종료 결과
local EvtGameStateUpdate  = newEvent("GameStateUpdate")   -- 전체 상태 동기화
local EvtChatMessage      = newEvent("ChatMessage")       -- 채팅(시스템/일반)
local EvtPoliceResult     = newEvent("PoliceResult")      -- 경찰 조사 결과(개인)

-- 클라이언트 → 서버
local EvtVoteSubmit       = newEvent("VoteSubmit")        -- 투표
local EvtNightAction      = newEvent("NightAction")       -- 밤 액션 선택
local EvtChatSend         = newEvent("ChatSend")          -- 채팅 전송

-- ============================================================
-- 게임 상태 테이블
-- ============================================================
--[[
    players[userId] = {
        player   : Player,
        role     : GameConfig.ROLES[x],
        roleName : string,         -- 편의용
        alive    : bool,
        voteCount: number,         -- 현 라운드에서 받은 투표 수
    }
]]
local GameState = {
    phase        = GameConfig.PHASES.WAITING,
    round        = 0,
    timerValue   = 0,  -- 현재 페이즈 남은 시간 (UI 표시용)
    players      = {},
    votes        = {}, -- votes[voterUserId] = targetUserId
    nightActions = {   -- 밤 액션 수집
        mafiaTarget   = nil, -- userId
        doctorTarget  = nil, -- userId
        policeTarget  = nil, -- userId
    },
    waitingCountdown = 0,
    phaseThread  = nil, -- 현재 실행 중인 페이즈 코루틴 추적
}

-- ============================================================
-- 유틸 함수
-- ============================================================

-- 살아있는 플레이어 목록 반환
local function getAlivePlayers()
    local list = {}
    for _, d in pairs(GameState.players) do
        if d.alive then table.insert(list, d) end
    end
    return list
end

-- 팀별 생존자 수
local function countTeam(team)
    local n = 0
    for _, d in pairs(GameState.players) do
        if d.alive and d.role.team == team then n = n + 1 end
    end
    return n
end

-- 모든 클라이언트에게 현재 게임 상태 전송
local function broadcastState()
    local playerList = {}
    for uid, d in pairs(GameState.players) do
        table.insert(playerList, {
            userId    = uid,
            name      = d.player.Name,
            alive     = d.alive,
            voteCount = d.voteCount,
        })
    end
    EvtGameStateUpdate:FireAllClients({
        phase        = GameState.phase,
        round        = GameState.round,
        timerValue   = GameState.timerValue,
        players      = playerList,
        waitingCountdown = GameState.waitingCountdown,
        neededPlayers    = GameConfig.MIN_PLAYERS,
    })
end

-- 시스템 채팅 전체 전송
local function sysChat(msg, color)
    EvtChatMessage:FireAllClients({
        sender   = "[시스템]",
        message  = msg,
        isSystem = true,
        color    = color or GameConfig.UI_COLORS.SystemMessage,
    })
end

-- 특정 플레이어에게만 시스템 채팅
local function sysChatPrivate(player, msg, color)
    EvtChatMessage:FireClient(player, {
        sender   = "[시스템]",
        message  = msg,
        isSystem = true,
        color    = color or GameConfig.UI_COLORS.SystemMessage,
    })
end

-- ============================================================
-- 역할 배분
-- ============================================================
local function assignRoles(playerList)
    local count = #playerList
    local dist  = GameConfig.ROLE_DISTRIBUTION[count]
    if not dist then
        warn("[GameServer] 역할 배분 테이블 없음: " .. count)
        return false
    end

    -- 역할 풀 생성
    local pool = {}
    for roleKey, amount in pairs(dist) do
        local roleDef = GameConfig.ROLES[roleKey]
        for _ = 1, amount do
            table.insert(pool, { key = roleKey, def = roleDef })
        end
    end

    -- Fisher-Yates 셔플
    math.randomseed(os.time())
    for i = #pool, 2, -1 do
        local j = math.random(1, i)
        pool[i], pool[j] = pool[j], pool[i]
    end

    -- 플레이어에 역할 배정
    GameState.players = {}
    for i, player in ipairs(playerList) do
        local entry = pool[i]
        GameState.players[player.UserId] = {
            player    = player,
            role      = entry.def,
            roleName  = entry.def.name,
            alive     = true,
            voteCount = 0,
        }
    end

    -- 각 플레이어에게 역할 비밀 공개
    for uid, d in pairs(GameState.players) do
        EvtRevealRole:FireClient(d.player, {
            roleName        = d.role.name,
            roleTeam        = d.role.team,
            roleDescription = d.role.description,
            roleColor       = d.role.color,
            nightAction     = d.role.nightAction,
            nightActionLabel    = d.role.nightActionLabel,
            nightActionCommand  = d.role.nightActionCommand,
        })

        -- 마피아끼리 동료 공개
        if d.role.team == "mafia" then
            local allies = {}
            for uid2, d2 in pairs(GameState.players) do
                if d2.role.team == "mafia" and uid2 ~= uid then
                    table.insert(allies, d2.player.Name)
                end
            end
            if #allies > 0 then
                sysChatPrivate(d.player,
                    "마피아 동료: " .. table.concat(allies, ", "),
                    GameConfig.UI_COLORS.MafiaColor)
            else
                sysChatPrivate(d.player, "당신은 혼자인 마피아입니다.",
                    GameConfig.UI_COLORS.MafiaColor)
            end
        end
    end

    return true
end

-- ============================================================
-- 플레이어 제거
-- ============================================================
local function eliminatePlayer(userId, reason)
    local d = GameState.players[userId]
    if not d or not d.alive then return end

    d.alive = false

    EvtPlayerEliminated:FireAllClients({
        playerName = d.player.Name,
        roleName   = d.role.name,
        roleTeam   = d.role.team,
        reason     = reason,
    })

    sysChat(
        d.player.Name .. "님이 제거되었습니다. [" .. d.role.name .. "]",
        d.role.team == "mafia" and GameConfig.UI_COLORS.MafiaColor
                                or GameConfig.UI_COLORS.CitizenColor
    )
end

-- ============================================================
-- 승리 조건 확인
-- 반환: winnerTeam (string or nil), reason (string or nil)
-- ============================================================
local function checkWinCondition()
    local mafiaCount   = countTeam("mafia")
    local citizenCount = countTeam("citizen")

    if mafiaCount == 0 then
        return "citizen", "모든 마피아가 제거되었습니다! 시민팀 승리!"
    elseif mafiaCount >= citizenCount then
        return "mafia", "마피아 수가 시민 수 이상이 되었습니다! 마피아팀 승리!"
    end
    return nil, nil
end

-- ============================================================
-- 게임 종료
-- ============================================================
local function endGame(winnerTeam, reason)
    GameState.phase = GameConfig.PHASES.ENDED

    -- 전체 역할 공개
    local reveal = {}
    for _, d in pairs(GameState.players) do
        table.insert(reveal, {
            playerName = d.player.Name,
            roleName   = d.role.name,
            roleTeam   = d.role.team,
            alive      = d.alive,
        })
    end

    EvtGameResult:FireAllClients({
        winnerTeam = winnerTeam,
        reason     = reason,
        roleReveal = reveal,
    })

    broadcastState()

    -- 10초 후 대기실로 리셋
    task.delay(10, function()
        GameState.phase     = GameConfig.PHASES.WAITING
        GameState.round     = 0
        GameState.players   = {}
        GameState.votes     = {}
        GameState.nightActions = { mafiaTarget=nil, doctorTarget=nil, policeTarget=nil }
        GameState.waitingCountdown = 0
        broadcastState()
        sysChat("게임이 초기화되었습니다. 새 게임을 기다립니다.", GameConfig.UI_COLORS.DayColor)
    end)
end

-- ============================================================
-- 페이즈: 낮 (토론)
-- ============================================================
local function runDayPhase()
    GameState.phase = GameConfig.PHASES.DAY
    GameState.round = GameState.round + 1
    GameState.votes = {}
    for _, d in pairs(GameState.players) do d.voteCount = 0 end

    -- 살아있는 플레이어 목록 (투표 UI용)
    local aliveList = {}
    for _, d in pairs(getAlivePlayers()) do
        table.insert(aliveList, { userId = d.player.UserId, name = d.player.Name })
    end

    EvtPhaseChange:FireAllClients({
        phase      = GameConfig.PHASES.DAY,
        round      = GameState.round,
        duration   = GameConfig.TIMING.DAY_DISCUSSION,
        aliveList  = aliveList,
    })
    sysChat(
        "═══ " .. GameState.round .. "라운드 낮 시작 — 마피아를 찾아 토론하세요! ═══",
        GameConfig.UI_COLORS.DayColor
    )
    broadcastState()

    -- 카운트다운
    for i = GameConfig.TIMING.DAY_DISCUSSION, 1, -1 do
        if GameState.phase ~= GameConfig.PHASES.DAY then return end
        GameState.timerValue = i
        if i <= 10 then
            broadcastState()
        elseif i % 10 == 0 then
            broadcastState()
        end
        task.wait(1)
    end

    if GameState.phase == GameConfig.PHASES.DAY then
        -- 투표 페이즈로 전환
        task.spawn(function()
            runVotingPhase()
        end)
    end
end

-- ============================================================
-- 페이즈: 투표
-- ============================================================
local function runVotingPhase()
    GameState.phase = GameConfig.PHASES.VOTING
    GameState.votes = {}
    for _, d in pairs(GameState.players) do d.voteCount = 0 end

    local aliveList = {}
    for _, d in pairs(getAlivePlayers()) do
        table.insert(aliveList, { userId = d.player.UserId, name = d.player.Name })
    end

    EvtPhaseChange:FireAllClients({
        phase      = GameConfig.PHASES.VOTING,
        round      = GameState.round,
        duration   = GameConfig.TIMING.VOTING,
        aliveList  = aliveList,
    })
    sysChat("투표 시간! 제거할 플레이어를 선택하세요.", GameConfig.UI_COLORS.DayColor)
    broadcastState()

    -- 카운트다운
    for i = GameConfig.TIMING.VOTING, 1, -1 do
        if GameState.phase ~= GameConfig.PHASES.VOTING then return end
        GameState.timerValue = i
        broadcastState()
        task.wait(1)
    end

    if GameState.phase ~= GameConfig.PHASES.VOTING then return end

    -- 투표 집계
    local maxVotes  = 0
    local topUserId = nil
    local tied      = false

    for uid, d in pairs(GameState.players) do
        if d.alive then
            if d.voteCount > maxVotes then
                maxVotes  = d.voteCount
                topUserId = uid
                tied      = false
            elseif d.voteCount == maxVotes and maxVotes > 0 then
                tied = true
            end
        end
    end

    if tied or not topUserId or maxVotes == 0 then
        sysChat("투표 결과가 동점이거나 없어 아무도 제거되지 않았습니다.")
    else
        eliminatePlayer(topUserId, "낮 투표")
    end

    task.wait(GameConfig.TIMING.RESULT_DISPLAY)

    local winner, reason = checkWinCondition()
    if winner then
        endGame(winner, reason)
        return
    end

    task.spawn(function() runNightPhase() end)
end

-- ============================================================
-- 페이즈: 밤
-- ============================================================
local function runNightPhase()
    GameState.phase = GameConfig.PHASES.NIGHT
    GameState.nightActions = { mafiaTarget=nil, doctorTarget=nil, policeTarget=nil }

    -- 살아있는 타겟 목록 (자신 제외)
    local function buildTargetList(excludeUserId)
        local list = {}
        for _, d in pairs(getAlivePlayers()) do
            if d.player.UserId ~= excludeUserId then
                table.insert(list, { userId = d.player.UserId, name = d.player.Name })
            end
        end
        return list
    end

    EvtPhaseChange:FireAllClients({
        phase    = GameConfig.PHASES.NIGHT,
        round    = GameState.round,
        duration = GameConfig.TIMING.NIGHT,
    })
    sysChat("═══ 밤이 되었습니다. 눈을 감으세요... ═══", GameConfig.UI_COLORS.NightColor)

    -- 특수 역할에게 개인 알림 + 타겟 목록 전송
    for uid, d in pairs(GameState.players) do
        if d.alive and d.role.nightAction then
            local targets = buildTargetList(uid)
            EvtPhaseChange:FireClient(d.player, {
                phase       = GameConfig.PHASES.NIGHT,
                round       = GameState.round,
                duration    = GameConfig.TIMING.NIGHT,
                nightTargets = targets,
                nightActionLabel   = d.role.nightActionLabel,
                nightActionCommand = d.role.nightActionCommand,
            })
            sysChatPrivate(d.player,
                "능력을 사용하세요: [" .. d.role.nightActionLabel .. "]",
                d.role.color)
        end
    end

    broadcastState()

    -- 카운트다운
    for i = GameConfig.TIMING.NIGHT, 1, -1 do
        if GameState.phase ~= GameConfig.PHASES.NIGHT then return end
        GameState.timerValue = i
        if i % 5 == 0 or i <= 5 then broadcastState() end
        task.wait(1)
    end

    if GameState.phase ~= GameConfig.PHASES.NIGHT then return end

    -- 밤 액션 처리
    local mafiaTarget  = GameState.nightActions.mafiaTarget
    local doctorTarget = GameState.nightActions.doctorTarget
    local policeTarget = GameState.nightActions.policeTarget

    -- 경찰 조사 결과 (조사한 경찰에게만 전송)
    if policeTarget then
        local targetData = GameState.players[policeTarget]
        if targetData then
            for _, d in pairs(GameState.players) do
                if d.alive and d.role.name == "경찰" then
                    local result = targetData.role.team == "mafia" and "마피아" or "시민"
                    EvtPoliceResult:FireClient(d.player, {
                        targetName = targetData.player.Name,
                        result     = result,
                    })
                    sysChatPrivate(d.player,
                        "[조사 결과] " .. targetData.player.Name .. "님 → " .. result,
                        GameConfig.UI_COLORS.ROLES and GameConfig.UI_COLORS.ROLES.POLICE
                            or Color3.fromRGB(220, 190, 50))
                end
            end
        end
    end

    -- 마피아 공격 (의사가 보호하지 않은 경우에만 제거)
    if mafiaTarget then
        if mafiaTarget == doctorTarget then
            sysChat(
                "마피아가 공격했지만 의사가 목표물을 구했습니다!",
                GameConfig.UI_COLORS.CitizenColor
            )
        else
            eliminatePlayer(mafiaTarget, "마피아 공격")
        end
    else
        sysChat("이번 밤에는 아무 일도 일어나지 않았습니다.")
    end

    task.wait(GameConfig.TIMING.RESULT_DISPLAY)

    local winner, reason = checkWinCondition()
    if winner then
        endGame(winner, reason)
        return
    end

    task.spawn(function() runDayPhase() end)
end

-- ============================================================
-- 게임 시작
-- ============================================================
local function startGame()
    local playerList = Players:GetPlayers()
    local count      = #playerList

    if count < GameConfig.MIN_PLAYERS then
        sysChat("게임 시작 불가: 최소 " .. GameConfig.MIN_PLAYERS .. "명 필요 (현재 " .. count .. "명)")
        return false
    end

    -- 최대 인원 초과 시 앞에서 MAX명만 사용
    if count > GameConfig.MAX_PLAYERS then
        local trimmed = {}
        for i = 1, GameConfig.MAX_PLAYERS do trimmed[i] = playerList[i] end
        playerList = trimmed
    end

    if not assignRoles(playerList) then return false end

    sysChat("게임이 시작됩니다! 역할을 확인하세요.", GameConfig.UI_COLORS.DayColor)
    task.wait(3)
    task.spawn(function() runDayPhase() end)
    return true
end

-- ============================================================
-- 대기실 자동 카운트다운 루프
-- ============================================================
task.spawn(function()
    while true do
        task.wait(1)
        if GameState.phase == GameConfig.PHASES.WAITING then
            local count = #Players:GetPlayers()
            if count >= GameConfig.MIN_PLAYERS then
                GameState.waitingCountdown = GameState.waitingCountdown + 1
                if GameState.waitingCountdown >= GameConfig.TIMING.WAITING_COUNTDOWN then
                    GameState.waitingCountdown = 0
                    startGame()
                end
            else
                GameState.waitingCountdown = 0
            end
            broadcastState()
        end
    end
end)

-- ============================================================
-- 이벤트 핸들러: 투표
-- ============================================================
EvtVoteSubmit.OnServerEvent:Connect(function(player, targetUserId)
    if GameState.phase ~= GameConfig.PHASES.VOTING then return end

    -- 타입 검증
    if type(targetUserId) ~= "number" then return end

    local voterData  = GameState.players[player.UserId]
    local targetData = GameState.players[targetUserId]

    if not voterData or not voterData.alive then return end
    if not targetData or not targetData.alive then return end

    -- 이전 투표 취소
    local prev = GameState.votes[player.UserId]
    if prev then
        local prevData = GameState.players[prev]
        if prevData then prevData.voteCount = math.max(0, prevData.voteCount - 1) end
    end

    GameState.votes[player.UserId] = targetUserId
    targetData.voteCount            = targetData.voteCount + 1

    sysChat(player.Name .. "님이 " .. targetData.player.Name .. "님에게 투표했습니다.")
    broadcastState()
end)

-- ============================================================
-- 이벤트 핸들러: 밤 액션
-- ============================================================
EvtNightAction.OnServerEvent:Connect(function(player, command, targetUserId)
    if GameState.phase ~= GameConfig.PHASES.NIGHT then return end
    if type(command) ~= "string" then return end
    if type(targetUserId) ~= "number" then return end

    local actorData  = GameState.players[player.UserId]
    local targetData = GameState.players[targetUserId]

    if not actorData or not actorData.alive then return end
    if not targetData or not targetData.alive then return end

    local role = actorData.role

    if role.nightActionCommand == "kill" and command == "kill" then
        GameState.nightActions.mafiaTarget = targetUserId
        sysChatPrivate(player, "공격 대상 선택 완료.", role.color)

    elseif role.nightActionCommand == "protect" and command == "protect" then
        GameState.nightActions.doctorTarget = targetUserId
        sysChatPrivate(player, "보호 대상 선택 완료.", role.color)

    elseif role.nightActionCommand == "investigate" and command == "investigate" then
        GameState.nightActions.policeTarget = targetUserId
        sysChatPrivate(player, "조사 대상 선택 완료.", role.color)
    end
end)

-- ============================================================
-- 이벤트 핸들러: 채팅 전송
-- ============================================================
EvtChatSend.OnServerEvent:Connect(function(player, message)
    -- 밤에는 채팅 금지 (마피아끼리만 제한 없이 사용 가능하게 하려면 팀 확인 추가)
    if GameState.phase == GameConfig.PHASES.NIGHT then return end
    if GameState.phase == GameConfig.PHASES.WAITING or
       GameState.phase == GameConfig.PHASES.ENDED then
        -- 대기 및 종료 중에는 자유 채팅 허용
    else
        local d = GameState.players[player.UserId]
        if not d or not d.alive then return end
    end

    -- 메시지 검증
    if type(message) ~= "string" then return end
    message = message:sub(1, 200)   -- 최대 200자
    if #message == 0 then return end

    EvtChatMessage:FireAllClients({
        sender   = player.Name,
        message  = message,
        isSystem = false,
        color    = GameConfig.UI_COLORS.TextPrimary,
    })
end)

-- ============================================================
-- 플레이어 입장 / 퇴장 처리
-- ============================================================
Players.PlayerAdded:Connect(function(player)
    sysChat(player.Name .. "님이 게임에 참가했습니다.", GameConfig.UI_COLORS.CitizenColor)
    broadcastState()
end)

Players.PlayerRemoving:Connect(function(player)
    local d = GameState.players[player.UserId]
    if d and d.alive then
        d.alive = false
        sysChat(player.Name .. "님이 게임을 떠났습니다.")
        -- 승리 조건 재확인
        if GameState.phase ~= GameConfig.PHASES.WAITING and
           GameState.phase ~= GameConfig.PHASES.ENDED then
            local winner, reason = checkWinCondition()
            if winner then
                task.spawn(function() endGame(winner, reason) end)
            end
        end
    end
    broadcastState()
end)

print("[GameServer] 비밀 역할 게임 서버가 시작되었습니다.")
