import Foundation

enum MCPStdio {
    static func run() throws {
        let stdin = FileHandle.standardInput
        var context = MCPClientContext(environment: ProcessInfo.processInfo.environment)
        var buffer = Data()
        while true {
            let chunk = stdin.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)
            while let message = nextMessage(from: &buffer) {
                if let response = try forward(message.body, context: &context) {
                    write(response, framed: message.framed)
                }
            }
        }
    }

    private static func nextMessage(from buffer: inout Data) -> (body: Data, framed: Bool)? {
        if let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)),
           let header = String(data: buffer.subdata(in: buffer.startIndex..<headerEnd.lowerBound), encoding: .utf8),
           header.lowercased().contains("content-length:") {
            let length = contentLength(in: header)
            let bodyStart = headerEnd.upperBound
            guard buffer.count >= bodyStart + length else { return nil }
            let body = buffer.subdata(in: bodyStart..<(bodyStart + length))
            buffer.removeSubrange(buffer.startIndex..<(bodyStart + length))
            return (body, true)
        }

        guard let newline = buffer.firstIndex(of: 0x0A) else { return nil }
        var line = buffer.subdata(in: buffer.startIndex..<newline)
        buffer.removeSubrange(buffer.startIndex...newline)
        if line.last == 0x0D { line.removeLast() }
        let trimmed = String(data: line, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty { return nextMessage(from: &buffer) }
        return (Data(trimmed.utf8), false)
    }

    private static func write(_ response: Data, framed: Bool) {
        if framed {
            var packet = Data("Content-Length: \(response.count)\r\n\r\n".utf8)
            packet.append(response)
            FileHandle.standardOutput.write(packet)
            return
        }
        FileHandle.standardOutput.write(response)
        FileHandle.standardOutput.write(Data("\n".utf8))
    }

    private static func contentLength(in header: String) -> Int {
        for line in header.split(separator: "\r\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "content-length" else { continue }
            return Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
        }
        return 0
    }

    private static func forward(_ message: Data, context: inout MCPClientContext) throws -> Data? {
        let object = (try? JSONSerialization.jsonObject(with: message)) as? [String: Any]
        let parsed = object != nil
        let isNotification = parsed && (object?["id"] == nil || object?["id"] is NSNull)
        do {
            let prepared = object.flatMap { context.prepare($0) }
            let body = try prepared.map { try JSONSerialization.data(withJSONObject: $0) } ?? message
            let (status, data) = try post(body)
            if isNotification || status == 202 || data.isEmpty {
                return nil
            }
            return data
        } catch {
            if isNotification { return nil }
            let id = object?["id"] ?? NSNull()
            let payload: [String: Any] = [
                "jsonrpc": "2.0",
                "id": id,
                "error": ["code": parsed ? -32000 : -32700, "message": parsed ? error.localizedDescription : "Parse error"]
            ]
            return try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        }
    }

    private static func post(_ body: Data) throws -> (Int, Data) {
        guard let url = URL(string: "http://127.0.0.1:47821/mcp") else {
            throw CLIError.message("无效地址")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(try AtollCLI.token())", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        request.timeoutInterval = 8

        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<(Int, Data), Error>!
        URLSession.shared.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            if let error {
                result = .failure(CLIError.message("连不上 Atoll。请先打开应用。\(error.localizedDescription)"))
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            result = .success((status, data ?? Data()))
        }.resume()
        semaphore.wait()
        let (status, data) = try result.get()
        if status == 401 {
            throw CLIError.message("本地令牌无效，请重新打开 Atoll")
        }
        if status >= 400 {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw CLIError.message(text.isEmpty ? "MCP 请求失败" : text)
        }
        return (status, data)
    }
}
