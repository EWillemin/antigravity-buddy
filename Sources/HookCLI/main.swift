import Foundation
import Darwin

private enum JSONValue: Decodable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? container.decode(Double.self) {
            self = .number(n)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else {
            self = .null
        }
    }

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }
}

private struct ToolCallPayload: Decodable {
    let id: String?
    let name: String?
    let args: [String: JSONValue]?
}

private struct HookInputPayload: Decodable {
    let conversationId: String?
    let workspacePaths: [String]?
    let transcriptPath: String?
    let modelName: String?
    let lastUserInput: String?
    let hookEventName: String?
    let cwd: String?
    let stepIdx: Int?
    let invocationNum: Int?
    let error: String?
    let terminationReason: String?
    let toolCall: ToolCallPayload?
}

private struct TranscriptLineTokens: Decodable {
    let type: String?
    let created_at: String?
    let model: String?
    let input_tokens: Int?
    let cache_read_tokens: Int?
    let output_tokens: Int?
}

private let plannerMarker = Data("\"PLANNER_RESPONSE\"".utf8)

private let todayStartUTCISO: String = {
    let start = Calendar.current.startOfDay(for: Date())
    let f = ISO8601DateFormatter()
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.formatOptions = [.withInternetDateTime]
    return f.string(from: start)
}()

private func updateTokensFromTranscript(conv: inout ConversationState, dailyStats: inout DailyStats, today: String) {
    if conv.todayDateKey != today {
        conv.todayDateKey = today
        conv.todayTokens = 0
        conv.todayOutputTokens = 0
    }
    guard let path = conv.transcriptPath, !path.isEmpty,
          let fh = FileHandle(forReadingAtPath: path) else { return }
    defer { try? fh.close() }

    let size = (try? fh.seekToEnd()) ?? 0
    if size < conv.transcriptOffset {
        conv.transcriptOffset = 0
        conv.sessionTokens = 0
        conv.sessionOutputTokens = 0
        conv.todayTokens = 0
        conv.todayOutputTokens = 0
    }
    guard size > conv.transcriptOffset else { return }

    try? fh.seek(toOffset: conv.transcriptOffset)
    let newData = fh.readDataToEndOfFile()
    guard !newData.isEmpty else { return }

    // Process only complete newline-terminated lines so half-written lines are never dropped.
    guard let lastNewline = newData.lastIndex(of: UInt8(ascii: "\n")) else { return }
    let completeSlice = newData[newData.startIndex...lastNewline]
    conv.transcriptOffset += UInt64(completeSlice.count)

    let decoder = JSONDecoder()
    for line in completeSlice.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true) {
        guard line.range(of: plannerMarker) != nil,
              let entry = try? decoder.decode(TranscriptLineTokens.self, from: Data(line)),
              entry.type == "PLANNER_RESPONSE" else { continue }

        let inp = entry.input_tokens ?? 0
        let cache = entry.cache_read_tokens ?? 0
        let out = entry.output_tokens ?? 0
        let totalStep = inp + cache + out
        guard totalStep > 0 else { continue }

        conv.contextTokens = totalStep
        conv.sessionTokens += totalStep
        conv.sessionOutputTokens += out
        if let m = entry.model, !m.isEmpty {
            conv.modelName = m
            dailyStats.lastModel = m
        }
        if let ts = entry.created_at, ts >= todayStartUTCISO {
            conv.todayTokens += totalStep
            conv.todayOutputTokens += out
        }
    }
}

private func sanitizeSnippet(_ text: String?, maxLength: Int) -> String? {
    guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
        return nil
    }
    let singleLine = raw
        .replacingOccurrences(of: "\n", with: " ")
        .replacingOccurrences(of: "\r", with: " ")
        .replacingOccurrences(of: "\t", with: " ")
    if singleLine.count <= maxLength {
        return singleLine
    }
    let idx = singleLine.index(singleLine.startIndex, offsetBy: maxLength - 1)
    return String(singleLine[..<idx]) + "…"
}

private func extractToolDetail(toolName: String, args: [String: JSONValue]?) -> String? {
    guard let args else { return nil }
    if let path = args["Path"]?.stringValue ?? args["ScriptPath"]?.stringValue {
        return URL(fileURLWithPath: path).lastPathComponent
    }
    if let cmd = args["CommandLine"]?.stringValue {
        return sanitizeSnippet(cmd, maxLength: 26)
    }
    if let summary = args["toolSummary"]?.stringValue {
        return sanitizeSnippet(summary, maxLength: 26)
    }
    if let query = args["query"]?.stringValue {
        return sanitizeSnippet(query, maxLength: 26)
    }
    if let role = args["Role"]?.stringValue ?? args["TypeName"]?.stringValue {
        return sanitizeSnippet(role, maxLength: 24)
    }
    if let focus = args["focus"]?.stringValue {
        return sanitizeSnippet(focus, maxLength: 26)
    }
    return nil
}

private func withStateLock(_ body: () -> Void) {
    let fm = FileManager.default
    let dir = BuddyPaths.appSupportDir
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

    let fd = open(BuddyPaths.lockFileURL.path, O_CREAT | O_RDWR, 0o600)
    if fd >= 0 {
        flock(fd, LOCK_EX)
        body()
        flock(fd, LOCK_UN)
        close(fd)
    } else {
        body()
    }
}

private func loadState(today: String) -> BuddyState {
    guard let data = try? Data(contentsOf: BuddyPaths.stateFileURL),
          var state = try? JSONDecoder().decode(BuddyState.self, from: data) else {
        return BuddyState.empty(dateKey: today)
    }
    if state.dailyStats.dateKey != today {
        state.dailyStats = DailyStats.empty(dateKey: today)
    }
    return state
}

private func saveState(_ state: BuddyState) {
    let encoder = JSONEncoder()
    guard let data = try? encoder.encode(state) else { return }
    let tmpURL = BuddyPaths.appSupportDir.appendingPathComponent("state.json.tmp.\(getpid())")
    do {
        try data.write(to: tmpURL)
        if rename(tmpURL.path, BuddyPaths.stateFileURL.path) != 0 {
            try? FileManager.default.removeItem(at: tmpURL)
        }
    } catch {
        try? FileManager.default.removeItem(at: tmpURL)
    }
}

private func applyPayload(_ payload: HookInputPayload) {
    let now = Date().timeIntervalSince1970
    let today = DailyStats.todayKey()
    let convID = payload.conversationId ?? "default"
    let event = payload.hookEventName ?? ""

    withStateLock {
        var state = loadState(today: today)

        let staleRunningCutoff = now - 1800
        let pruneCutoff = now - 86400
        for (key, var conv) in state.conversations {
            if conv.updatedAt < pruneCutoff {
                state.conversations.removeValue(forKey: key)
                continue
            }
            if conv.isRunning && conv.updatedAt < staleRunningCutoff {
                conv.status = "idle"
                conv.turnStartedAt = nil
                state.conversations[key] = conv
            }
        }

        var conv = state.conversations[convID] ?? ConversationState(
            id: convID,
            status: "idle",
            updatedAt: now
        )

        if let ws = payload.workspacePaths?.first, !ws.isEmpty {
            conv.workspacePath = ws
        }
        if let cwd = payload.cwd, !cwd.isEmpty {
            conv.cwd = cwd
        }
        if let tp = payload.transcriptPath, !tp.isEmpty {
            conv.transcriptPath = tp
        }
        if let model = payload.modelName, !model.isEmpty {
            conv.modelName = model
            state.dailyStats.lastModel = model
        }
        if let prompt = sanitizeSnippet(payload.lastUserInput, maxLength: 60) {
            conv.lastUserInput = prompt
        }

        switch event {
        case "SessionStart":
            conv.status = "idle"
            conv.lastError = nil
            conv.currentTool = nil
            conv.currentToolDetail = nil
            conv.stepCount = 0
            conv.invocationNum = 0
            conv.turnStartedAt = nil
            conv.turnDurationSeconds = nil

        case "PreInvocation":
            if !conv.isRunning || conv.turnStartedAt == nil {
                conv.turnStartedAt = now
                conv.turnDurationSeconds = nil
                conv.stepCount = 0
            }
            conv.status = "thinking"
            conv.lastError = nil
            if let inv = payload.invocationNum {
                conv.invocationNum = inv
            }

        case "PostToolUse":
            if !conv.isRunning || conv.turnStartedAt == nil {
                conv.turnStartedAt = now
            }
            let toolName = payload.toolCall?.name ?? "tool"
            conv.currentTool = toolName
            conv.currentToolDetail = extractToolDetail(toolName: toolName, args: payload.toolCall?.args)
            if let stepIdx = payload.stepIdx {
                conv.stepCount = max(conv.stepCount, stepIdx + 1)
            } else {
                conv.stepCount += 1
            }

            state.dailyStats.toolCalls += 1
            state.dailyStats.toolCounts[toolName, default: 0] += 1

            if let err = sanitizeSnippet(payload.error, maxLength: 60) {
                conv.lastError = err
                conv.status = "error"
                state.dailyStats.errorsCount += 1
            } else {
                conv.status = "tool"
            }

        case "PostInvocation":
            if let inv = payload.invocationNum {
                conv.invocationNum = inv
            }
            if conv.status == "idle" {
                conv.status = "thinking"
            }

        case "Stop":
            let duration: Double
            if let start = conv.turnStartedAt {
                duration = max(0, now - start)
            } else {
                duration = 0
            }
            conv.turnStartedAt = nil
            conv.turnDurationSeconds = duration
            state.dailyStats.completedTurns += 1
            state.dailyStats.activeSeconds += duration

            let reason = payload.terminationReason ?? "NO_TOOL_CALL"
            if reason == "USER_CANCELED" {
                conv.status = "canceled"
                conv.lastError = nil
            } else if reason == "ERROR" || reason == "MAX_INVOCATIONS" || reason == "MAX_FORCED_INVOCATIONS" || reason == "MAX_TOKEN_BUDGET_EXCEEDED" || (payload.error != nil && !payload.error!.isEmpty) {
                conv.status = "error"
                conv.lastError = sanitizeSnippet(payload.error, maxLength: 60) ?? reason
                state.dailyStats.errorsCount += 1
            } else {
                conv.status = "done"
                conv.lastError = nil
            }

        default:
            break
        }

        if event == "PreInvocation" || event == "PostInvocation" || event == "Stop" {
            updateTokensFromTranscript(conv: &conv, dailyStats: &state.dailyStats, today: today)
        }

        conv.updatedAt = now
        state.conversations[convID] = conv
        state.dailyStats.dailyTokens = state.conversations.values
            .filter { $0.todayDateKey == today }
            .reduce(0) { $0 + $1.todayTokens }
        state.dailyStats.dailyOutputTokens = state.conversations.values
            .filter { $0.todayDateKey == today }
            .reduce(0) { $0 + $1.todayOutputTokens }
        state.activeConversationId = convID
        state.updatedAt = now
        saveState(state)
    }

    let center = CFNotificationCenterGetDarwinNotifyCenter()
    CFNotificationCenterPostNotification(center, CFNotificationName(BuddyNotifications.stateChanged), nil, nil, true)
}

let stdinData = FileHandle.standardInput.readDataToEndOfFile()
var eventName = ""
if !stdinData.isEmpty, let payload = try? JSONDecoder().decode(HookInputPayload.self, from: stdinData) {
    eventName = payload.hookEventName ?? ""
    applyPayload(payload)
}

if eventName == "Stop" {
    FileHandle.standardOutput.write(Data("{\"decision\":\"allow\"}\n".utf8))
} else {
    FileHandle.standardOutput.write(Data("{}\n".utf8))
}
