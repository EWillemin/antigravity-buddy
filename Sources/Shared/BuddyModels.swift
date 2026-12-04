import Foundation

enum BuddyNotifications {
    static let stateChanged = "com.kiki.antigravitybuddy.stateChanged" as CFString
}

enum BuddyPaths {
    static var appSupportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("AntigravityBuddy", isDirectory: true)
    }

    static var stateFileURL: URL {
        appSupportDir.appendingPathComponent("state.json")
    }

    static var lockFileURL: URL {
        appSupportDir.appendingPathComponent("state.lock")
    }

    static var settingsFileURL: URL {
        appSupportDir.appendingPathComponent("settings.json")
    }
}

struct BuddyState: Codable {
    var version: Int = 1
    var updatedAt: TimeInterval
    var activeConversationId: String?
    var conversations: [String: ConversationState]
    var dailyStats: DailyStats

    static func empty(dateKey: String = DailyStats.todayKey()) -> BuddyState {
        BuddyState(
            version: 1,
            updatedAt: Date().timeIntervalSince1970,
            activeConversationId: nil,
            conversations: [:],
            dailyStats: DailyStats.empty(dateKey: dateKey)
        )
    }
}

struct ConversationState: Codable {
    var id: String
    var status: String // "idle", "thinking", "tool", "done", "error", "canceled"
    var workspacePath: String?
    var cwd: String?
    var modelName: String?
    var lastUserInput: String?
    var currentTool: String?
    var currentToolDetail: String?
    var lastError: String?
    var stepCount: Int
    var invocationNum: Int
    var contextTokens: Int
    var sessionTokens: Int
    var sessionOutputTokens: Int
    var todayDateKey: String?
    var todayTokens: Int
    var todayOutputTokens: Int
    var transcriptPath: String?
    var transcriptOffset: UInt64
    var turnStartedAt: TimeInterval?
    var turnDurationSeconds: Double?
    var updatedAt: TimeInterval

    enum CodingKeys: String, CodingKey {
        case id, status, workspacePath, cwd, modelName, lastUserInput, currentTool, currentToolDetail
        case lastError, stepCount, invocationNum, contextTokens, sessionTokens, sessionOutputTokens
        case todayDateKey, todayTokens, todayOutputTokens
        case transcriptPath, transcriptOffset, turnStartedAt, turnDurationSeconds, updatedAt
    }

    init(
        id: String,
        status: String,
        workspacePath: String? = nil,
        cwd: String? = nil,
        modelName: String? = nil,
        lastUserInput: String? = nil,
        currentTool: String? = nil,
        currentToolDetail: String? = nil,
        lastError: String? = nil,
        stepCount: Int = 0,
        invocationNum: Int = 0,
        contextTokens: Int = 0,
        sessionTokens: Int = 0,
        sessionOutputTokens: Int = 0,
        todayDateKey: String? = nil,
        todayTokens: Int = 0,
        todayOutputTokens: Int = 0,
        transcriptPath: String? = nil,
        transcriptOffset: UInt64 = 0,
        turnStartedAt: TimeInterval? = nil,
        turnDurationSeconds: Double? = nil,
        updatedAt: TimeInterval
    ) {
        self.id = id
        self.status = status
        self.workspacePath = workspacePath
        self.cwd = cwd
        self.modelName = modelName
        self.lastUserInput = lastUserInput
        self.currentTool = currentTool
        self.currentToolDetail = currentToolDetail
        self.lastError = lastError
        self.stepCount = stepCount
        self.invocationNum = invocationNum
        self.contextTokens = contextTokens
        self.sessionTokens = sessionTokens
        self.sessionOutputTokens = sessionOutputTokens
        self.todayDateKey = todayDateKey
        self.todayTokens = todayTokens
        self.todayOutputTokens = todayOutputTokens
        self.transcriptPath = transcriptPath
        self.transcriptOffset = transcriptOffset
        self.turnStartedAt = turnStartedAt
        self.turnDurationSeconds = turnDurationSeconds
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        status = try c.decode(String.self, forKey: .status)
        workspacePath = try c.decodeIfPresent(String.self, forKey: .workspacePath)
        cwd = try c.decodeIfPresent(String.self, forKey: .cwd)
        modelName = try c.decodeIfPresent(String.self, forKey: .modelName)
        lastUserInput = try c.decodeIfPresent(String.self, forKey: .lastUserInput)
        currentTool = try c.decodeIfPresent(String.self, forKey: .currentTool)
        currentToolDetail = try c.decodeIfPresent(String.self, forKey: .currentToolDetail)
        lastError = try c.decodeIfPresent(String.self, forKey: .lastError)
        stepCount = try c.decodeIfPresent(Int.self, forKey: .stepCount) ?? 0
        invocationNum = try c.decodeIfPresent(Int.self, forKey: .invocationNum) ?? 0
        contextTokens = try c.decodeIfPresent(Int.self, forKey: .contextTokens) ?? 0
        sessionTokens = try c.decodeIfPresent(Int.self, forKey: .sessionTokens) ?? 0
        sessionOutputTokens = try c.decodeIfPresent(Int.self, forKey: .sessionOutputTokens) ?? 0
        todayDateKey = try c.decodeIfPresent(String.self, forKey: .todayDateKey)
        todayTokens = try c.decodeIfPresent(Int.self, forKey: .todayTokens) ?? 0
        todayOutputTokens = try c.decodeIfPresent(Int.self, forKey: .todayOutputTokens) ?? 0
        transcriptPath = try c.decodeIfPresent(String.self, forKey: .transcriptPath)
        transcriptOffset = try c.decodeIfPresent(UInt64.self, forKey: .transcriptOffset) ?? 0
        turnStartedAt = try c.decodeIfPresent(TimeInterval.self, forKey: .turnStartedAt)
        turnDurationSeconds = try c.decodeIfPresent(Double.self, forKey: .turnDurationSeconds)
        updatedAt = try c.decode(TimeInterval.self, forKey: .updatedAt)
    }

    var isRunning: Bool {
        status == "thinking" || status == "tool"
    }

    var projectName: String? {
        let path = workspacePath ?? cwd
        guard let path, !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path).lastPathComponent
    }
}

struct DailyStats: Codable {
    var dateKey: String
    var completedTurns: Int
    var toolCalls: Int
    var errorsCount: Int
    var activeSeconds: Double
    var dailyTokens: Int
    var dailyOutputTokens: Int
    var toolCounts: [String: Int]
    var lastModel: String?

    enum CodingKeys: String, CodingKey {
        case dateKey, completedTurns, toolCalls, errorsCount, activeSeconds
        case dailyTokens, dailyOutputTokens, toolCounts, lastModel
    }

    init(
        dateKey: String,
        completedTurns: Int,
        toolCalls: Int,
        errorsCount: Int,
        activeSeconds: Double,
        dailyTokens: Int = 0,
        dailyOutputTokens: Int = 0,
        toolCounts: [String: Int],
        lastModel: String?
    ) {
        self.dateKey = dateKey
        self.completedTurns = completedTurns
        self.toolCalls = toolCalls
        self.errorsCount = errorsCount
        self.activeSeconds = activeSeconds
        self.dailyTokens = dailyTokens
        self.dailyOutputTokens = dailyOutputTokens
        self.toolCounts = toolCounts
        self.lastModel = lastModel
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dateKey = try c.decode(String.self, forKey: .dateKey)
        completedTurns = try c.decodeIfPresent(Int.self, forKey: .completedTurns) ?? 0
        toolCalls = try c.decodeIfPresent(Int.self, forKey: .toolCalls) ?? 0
        errorsCount = try c.decodeIfPresent(Int.self, forKey: .errorsCount) ?? 0
        activeSeconds = try c.decodeIfPresent(Double.self, forKey: .activeSeconds) ?? 0
        dailyTokens = try c.decodeIfPresent(Int.self, forKey: .dailyTokens) ?? 0
        dailyOutputTokens = try c.decodeIfPresent(Int.self, forKey: .dailyOutputTokens) ?? 0
        toolCounts = try c.decodeIfPresent([String: Int].self, forKey: .toolCounts) ?? [:]
        lastModel = try c.decodeIfPresent(String.self, forKey: .lastModel)
    }

    static func todayKey(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func empty(dateKey: String = todayKey()) -> DailyStats {
        DailyStats(
            dateKey: dateKey,
            completedTurns: 0,
            toolCalls: 0,
            errorsCount: 0,
            activeSeconds: 0,
            dailyTokens: 0,
            dailyOutputTokens: 0,
            toolCounts: [:],
            lastModel: nil
        )
    }
}
