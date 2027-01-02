import Foundation

@main
struct AtollCLI {
    static func main() {
        do {
            try run(Array(CommandLine.arguments.dropFirst()))
        } catch {
            fputs("atoll: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    static func run(_ args: [String]) throws {
        guard let command = args.first else {
            print(help)
            return
        }
        switch command {
        case "help", "-h", "--help":
            print(help)
        case "health":
            print(try request(method: "GET", path: "/v1/health", authorized: false))
        case "list":
            print(try request(method: "GET", path: "/v1/tasks"))
        case "create":
            let title = try flag(args, "--title")
            var body: [String: Any] = ["title": title]
            if let progress = optionalFlag(args, "--progress") { body["progress"] = progress }
            if let labels = optionalFlag(args, "--labels") { body["labels"] = labels.components(separatedBy: ",") }
            if let detail = optionalFlag(args, "--detail") { body["detail"] = detail }
            if let status = optionalFlag(args, "--status") { body["status"] = status }
            body["session"] = sessionBody(args) ?? currentSession()
            print(try request(method: "POST", path: "/v1/tasks", json: body))
        case "show":
            let number = try numberArg(args)
            print(try request(method: "GET", path: "/v1/tasks/\(number)"))
        case "move":
            let number = try numberArg(args)
            let status = try flag(args, "--to")
            var body: [String: Any] = ["status": status]
            body["sessionIfUnbound"] = currentSession()
            print(try request(method: "PATCH", path: "/v1/tasks/\(number)", json: body))
        case "update":
            let number = try numberArg(args)
            var body: [String: Any] = [:]
            if let title = optionalFlag(args, "--title") { body["title"] = title }
            if let progress = optionalFlag(args, "--progress") { body["progress"] = progress }
            if let labels = optionalFlag(args, "--labels") { body["labels"] = labels.components(separatedBy: ",") }
            if let detail = optionalFlag(args, "--detail") { body["detail"] = detail }
            if let status = optionalFlag(args, "--status") { body["status"] = status }
            body["sessionIfUnbound"] = sessionBody(args) ?? currentSession()
            print(try request(method: "PATCH", path: "/v1/tasks/\(number)", json: body))
        case "bind":
            let number = try numberArg(args)
            guard let session = sessionBody(args) else {
                throw CLIError.message("bind 需要 --session")
            }
            print(try request(method: "PATCH", path: "/v1/tasks/\(number)", json: ["session": session]))
        case "mcp":
            try MCPStdio.run()
        default:
            throw CLIError.message("未知命令 \(command)\n\n\(help)")
        }
    }

    static let help = """
    Atoll — 本地 agent 任务看板

    atoll health
    atoll list
    atoll create --title "标题" [--labels bug,docs] [--progress "一句话进度"] [--detail "备注"] [--status queued] [--session bc-…] [--session-title 名称] [--source grok-build] [--url https://…]
    atoll show 12
    atoll move 12 --to in_progress
    atoll update 12 --labels docs --progress "正在改接口" --detail "备注"
    atoll bind 12 --session bc-… --session-title "会话名" --source grok-build
    atoll mcp

    MCP：在 agent 里把命令配成 `atoll mcp`。应用需先打开。
    也可以 POST http://127.0.0.1:47821/mcp ，并带上本地令牌。

    状态：queued | in_progress | for_review | done | canceled
    来源：grok-build | cursor | claude | codex | gemini | copilot | windsurf | custom
    应用需先在本机打开。令牌位于 ~/Library/Application Support/Atoll/api-token
    """

    static func numberArg(_ args: [String]) throws -> Int {
        guard args.count >= 2, let number = Int(args[1].replacingOccurrences(of: "#", with: "")) else {
            throw CLIError.message("请提供任务编号，例如 12 或 #012")
        }
        return number
    }

    static func flag(_ args: [String], _ name: String) throws -> String {
        guard let value = optionalFlag(args, name), !value.isEmpty else {
            throw CLIError.message("缺少 \(name)")
        }
        return value
    }

    static func optionalFlag(_ args: [String], _ name: String) -> String? {
        guard let index = args.firstIndex(of: name), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }

    static func sessionBody(_ args: [String]) -> [String: Any]? {
        guard let id = AgentIdentity.nonempty(optionalFlag(args, "--session")) else { return nil }
        var session: [String: Any] = [
            "id": id,
            "title": optionalFlag(args, "--session-title") ?? id,
            "source": optionalFlag(args, "--source") ?? "grok-build"
        ]
        if let url = optionalFlag(args, "--url") {
            session["url"] = url
        } else if id.hasPrefix("bc-") {
            session["url"] = "https://cursor.com/agents/\(id)"
        }
        if let status = optionalFlag(args, "--session-status") {
            session["status"] = status
        }
        return session
    }

    static func currentSession() -> [String: Any]? {
        guard let identity = AgentIdentity.from(environment: ProcessInfo.processInfo.environment) else { return nil }
        return ["id": identity.id, "title": identity.id, "source": identity.source.rawValue,
                "lastActivityAt": Date().ISO8601Format()]
    }

    static func request(method: String, path: String, json: [String: Any]? = nil, authorized: Bool = true) throws -> String {
        let port = 47821
        guard let url = URL(string: "http://127.0.0.1:\(port)\(path)") else {
            throw CLIError.message("无效地址")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if authorized {
            request.setValue("Bearer \(try token())", forHTTPHeaderField: "Authorization")
        }
        if let json {
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
        }

        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<String, Error>!
        URLSession.shared.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            if let error {
                result = .failure(CLIError.message("连不上 Atoll。请先打开应用。\(error.localizedDescription)"))
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let text = String(data: data ?? Data(), encoding: .utf8) ?? ""
            if status >= 400 {
                result = .failure(CLIError.message(text))
            } else {
                result = .success(text)
            }
        }.resume()
        semaphore.wait()
        return try result.get()
    }

    static func token() throws -> String {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Atoll/api-token")
        let token = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw CLIError.message("找不到本地令牌，请先打开 Atoll") }
        return token
    }
}

enum CLIError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): text
        }
    }
}
