-- ============================================================
-- GameConfig.lua
-- 배치 위치: ReplicatedStorage/GameConfig (ModuleScript)
-- 클라이언트와 서버 모두 접근하는 게임 설정 모듈
-- ============================================================

local GameConfig = {}

-- 역할 정의
GameConfig.ROLES = {
    MAFIA = {
        name       = "마피아",
        team       = "mafia",
        description = "밤에 시민을 제거합니다. 낮에는 정체를 숨기세요.",
        color      = Color3.fromRGB(220, 50, 50),
        nightAction = true,
        nightActionLabel = "공격",
        nightActionCommand = "kill",
    },
    CITIZEN = {
        name       = "시민",
        team       = "citizen",
        description = "토론으로 마피아를 찾아 투표로 제거하세요.",
        color      = Color3.fromRGB(80, 160, 220),
        nightAction = false,
        nightActionLabel = nil,
        nightActionCommand = nil,
    },
    DOCTOR = {
        name       = "의사",
        team       = "citizen",
        description = "밤에 한 명을 마피아 공격으로부터 보호합니다.",
        color      = Color3.fromRGB(50, 210, 110),
        nightAction = true,
        nightActionLabel = "보호",
        nightActionCommand = "protect",
    },
    POLICE = {
        name       = "경찰",
        team       = "citizen",
        description = "밤에 한 명의 정체(마피아/시민)를 조사합니다.",
        color      = Color3.fromRGB(220, 190, 50),
        nightAction = true,
        nightActionLabel = "조사",
        nightActionCommand = "investigate",
    },
}

-- 게임 페이즈 열거형
GameConfig.PHASES = {
    WAITING = "waiting",   -- 대기실
    DAY     = "day",       -- 낮 토론
    VOTING  = "voting",    -- 투표
    NIGHT   = "night",     -- 밤 액션
    RESULT  = "result",    -- 결과 표시
    ENDED   = "ended",     -- 게임 종료
}

-- 각 페이즈별 제한 시간(초)
GameConfig.TIMING = {
    WAITING_COUNTDOWN    = 30,   -- 인원 충족 후 자동 시작 카운트다운
    DAY_DISCUSSION       = 60,   -- 낮 토론 시간
    VOTING               = 30,   -- 투표 시간
    NIGHT                = 30,   -- 밤 액션 시간
    RESULT_DISPLAY       = 5,    -- 결과 표시 후 다음 페이즈까지 대기
}

-- 참가 인원 제한
GameConfig.MIN_PLAYERS = 4
GameConfig.MAX_PLAYERS = 8

-- 인원수별 역할 분배 테이블
-- 키: 총 플레이어 수 / 값: {역할명 = 인원수}
GameConfig.ROLE_DISTRIBUTION = {
    [4] = { MAFIA = 1, CITIZEN = 2, DOCTOR = 1 },
    [5] = { MAFIA = 1, CITIZEN = 3, DOCTOR = 1 },
    [6] = { MAFIA = 2, CITIZEN = 2, DOCTOR = 1, POLICE = 1 },
    [7] = { MAFIA = 2, CITIZEN = 3, DOCTOR = 1, POLICE = 1 },
    [8] = { MAFIA = 2, CITIZEN = 4, DOCTOR = 1, POLICE = 1 },
}

-- UI 색상 팔레트
GameConfig.UI_COLORS = {
    Background     = Color3.fromRGB(15, 15, 25),
    Panel          = Color3.fromRGB(25, 25, 40),
    PanelBorder    = Color3.fromRGB(60, 60, 100),
    TextPrimary    = Color3.fromRGB(230, 230, 240),
    TextSecondary  = Color3.fromRGB(150, 150, 170),
    ButtonNormal   = Color3.fromRGB(50, 80, 140),
    ButtonHover    = Color3.fromRGB(70, 110, 190),
    ButtonDanger   = Color3.fromRGB(160, 40, 40),
    DayColor       = Color3.fromRGB(255, 220, 80),
    NightColor     = Color3.fromRGB(80, 80, 200),
    SystemMessage  = Color3.fromRGB(180, 180, 100),
    MafiaColor     = Color3.fromRGB(220, 50, 50),
    CitizenColor   = Color3.fromRGB(80, 160, 220),
    Eliminated     = Color3.fromRGB(90, 90, 90),
}

return GameConfig
