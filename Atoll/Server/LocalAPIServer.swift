import Foundation
import Network

final class LocalAPIServer: @unchecked Sendable {
    private let store: BoardStore
    private let token: String
    private let queue = DispatchQueue(label: "app.atoll.board.api")
    private var listener: NWListener?
    private var sseClients: [UUID: NWConnection] = [:]

    init(store: BoardStore, token: String) {
        self.store = store
        self.token = token
    }

    func start() throws {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredInterfaceType = .loopback
        let listener = try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: AppPaths.apiPort)!)
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
        self.listener = listener

        Task { @MainActor in
            _ = store.addListener { event in
                self.broadcast(event)
            }
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        queue.async {
            for client in self.sseClients.values {
                client.cancel()
            }
            self.sseClients.removeAll()
        }
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var next = buffer
            if let data { next.append(data) }
            if let headerEnd = next.range(of: Data("\r\n\r\n".utf8)) {
                let headerData = next.subdata(in: next.startIndex..<headerEnd.lowerBound)
                let bodyStart = headerEnd.upperBound
                guard let headerText = String(data: headerData, encoding: .utf8) else {
                    self.reply(connection, status: 400, body: ["error": "无效请求"])
                    return
                }
                let request = HTTPRequest.parse(headerText)
                let expected = request.contentLength
                let available = next.count - bodyStart
                if available < expected {
                    self.receive(on: connection, buffer: next)
                    return
                }
                let body = next.subdata(in: bodyStart..<(bodyStart + expected))
                self.handle(request, body: body, connection: connection)
                return
            }
            if isComplete || error != nil {
                connection.cancel()
                return
            }
            self.receive(on: connection, buffer: next)
        }
    }

    private func handle(_ request: HTTPRequest, body: Data, connection: NWConnection) {
        if request.method == "GET" && request.path == "/v1/health" {
            reply(connection, status: 200, body: ["ok": true, "port": Int(AppPaths.apiPort)])
            return
        }

        guard authorized(request) else {
            reply(connection, status: 401, body: ["error": BoardError.unauthorized.localizedDescription])
            return
        }

        if request.method == "GET" && request.path == "/v1/events" {
            startSSE(connection)
            return
        }

        if request.path == "/mcp" {
            if request.method == "GET" {
                reply(connection, status: 405, body: ["error": "MCP 使用 POST /mcp"])
                return
            }
            guard request.method == "POST" else {
                reply(connection, status: 405, body: ["error": "MCP 使用 POST /mcp"])
                return
            }
            Task { @MainActor in
                let result = BoardMCP.handle(body, store: self.store)
                if let data = result.data {
                    self.reply(connection, status: result.status, data: data)
                } else {
                    self.reply(connection, status: result.status, data: Data())
                }
            }
            return
        }

        Task { @MainActor in
            do {
                let payload = try self.route(request, body: body)
                self.reply(connection, status: 200, json: payload)
            } catch let error as BoardError {
                let status = error == .notFound ? 404 : 400
                self.reply(connection, status: status, body: ["error": error.localizedDescription])
            } catch {
                self.reply(connection, status: 500, body: ["error": error.localizedDescription])
            }
        }
    }

    @MainActor
    private func route(_ request: HTTPRequest, body: Data) throws -> Any {
        let decoder = JSONDecoder.atoll
        let encoder = JSONEncoder.atoll

        switch (request.method, request.path) {
        case ("GET", "/v1/tasks"):
            return try jsonObject(store.tasks, encoder: encoder)
        case ("POST", "/v1/tasks"):
            let draft = try decoder.decode(TaskDraft.self, from: body)
            return try jsonObject(store.create(draft), encoder: encoder)
        default:
            break
        }

        if let number = request.taskNumber {
            let task = try store.task(number: number)
            if request.method == "GET" && request.path == "/v1/tasks/\(number)" {
                return try jsonObject(task, encoder: encoder)
            }
            if request.method == "PATCH" && request.path == "/v1/tasks/\(number)" {
                let patch = try decoder.decode(TaskPatch.self, from: body)
                return try jsonObject(store.update(id: task.id, patch: patch), encoder: encoder)
            }
            if request.method == "POST" && request.path == "/v1/tasks/\(number)/status" {
                struct StatusBody: Decodable { var status: TaskStatus }
                let payload = try decoder.decode(StatusBody.self, from: body)
                return try jsonObject(store.move(id: task.id, to: payload.status), encoder: encoder)
            }
            if request.method == "DELETE" && request.path == "/v1/tasks/\(number)" {
                try store.delete(id: task.id)
                return ["ok": true]
            }
        }

        throw BoardError.badRequest("未知接口 \(request.method) \(request.path)")
    }

    private func authorized(_ request: HTTPRequest) -> Bool {
        if request.headers["authorization"] == "Bearer \(token)" { return true }
        if request.headers["x-atoll-token"] == token { return true }
        return false
    }

    private func startSSE(_ connection: NWConnection) {
        let id = UUID()
        sseClients[id] = connection
        let header = """
            HTTP/1.1 200 OK\r
            Content-Type: text/event-stream\r
            Cache-Control: no-cache\r
            Connection: keep-alive\r
            \r
            : connected\r
            \r

            """
        connection.send(content: Data(header.utf8), completion: .contentProcessed { _ in })
        connection.stateUpdateHandler = { [weak self] state in
            if case .cancelled = state { self?.sseClients[id] = nil }
            if case .failed = state { self?.sseClients[id] = nil }
        }
    }

    private func broadcast(_ event: StatusEvent?) {
        queue.async {
            let payload: String
            if let event, let data = try? JSONEncoder.atoll.encode(event), let text = String(data: data, encoding: .utf8) {
                payload = "event: status\ndata: \(text)\n\n"
            } else {
                payload = "event: reload\ndata: {}\n\n"
            }
            let data = Data(payload.utf8)
            for client in self.sseClients.values {
                client.send(content: data, completion: .contentProcessed { _ in })
            }
        }
    }

    private func reply(_ connection: NWConnection, status: Int, body: [String: Any]) {
        let data = (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data("{}".utf8)
        reply(connection, status: status, data: data)
    }

    private func reply(_ connection: NWConnection, status: Int, json: Any) {
        let data = (try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])) ?? Data("{}".utf8)
        reply(connection, status: status, data: data)
    }

    private func reply(_ connection: NWConnection, status: Int, data: Data) {
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 202: reason = "Accepted"
        case 401: reason = "Unauthorized"
        case 404: reason = "Not Found"
        case 405: reason = "Method Not Allowed"
        default: reason = "Error"
        }
        var header = "HTTP/1.1 \(status) \(reason)\r\n"
        header += "Content-Type: application/json; charset=utf-8\r\n"
        header += "Content-Length: \(data.count)\r\n"
        header += "Connection: close\r\n\r\n"
        var packet = Data(header.utf8)
        packet.append(data)
        connection.send(content: packet, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func jsonObject<T: Encodable>(_ value: T, encoder: JSONEncoder) throws -> Any {
        let data = try encoder.encode(value)
        return try JSONSerialization.jsonObject(with: data)
    }
}

private struct HTTPRequest {
    var method: String
    var path: String
    var headers: [String: String]
    var contentLength: Int

    var taskNumber: Int? {
        let parts = path.split(separator: "/")
        guard parts.count >= 3, parts[0] == "v1", parts[1] == "tasks" else { return nil }
        return Int(parts[2])
    }

    static func parse(_ text: String) -> HTTPRequest {
        let lines = text.split(separator: "\r\n", omittingEmptySubsequences: false)
        let first = lines.first?.split(separator: " ") ?? []
        let method = first.first.map(String.init) ?? "GET"
        let rawPath = first.dropFirst().first.map(String.init) ?? "/"
        let path = rawPath.split(separator: "?").first.map(String.init) ?? rawPath
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let index = line.firstIndex(of: ":") else { continue }
            let key = line[..<index].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: index)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }
        return HTTPRequest(
            method: method,
            path: path,
            headers: headers,
            contentLength: Int(headers["content-length"] ?? "0") ?? 0
        )
    }
}

extension JSONEncoder {
    static let atoll: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()
}

extension JSONDecoder {
    static let atoll: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
