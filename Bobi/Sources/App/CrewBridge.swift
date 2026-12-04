import Foundation

// MARK: - Crew: the socket the lead's tools call
//
// crew-mcp.mjs (the lead's MCP server) sends one line of JSON per tool call —
// {"crew": id, "token": …, "tool": "crew_assign", "args": {…}} — and waits for one line back:
// {"text": …, "isError": false}. A crew_wait can take minutes, so each connection is answered
// on its own, whenever its task is done. The socket is the user's alone (0600) and every Crew
// has its own token. Foundation only: scripts/test-crew.sh drives it.

struct CrewToolCall: Sendable {
    let crewID: UUID
    let token: String
    /// The member calling (its id), nil for an older lead.
    var memberID: UUID? = nil
    let tool: String
    let args: JSONValue
}

struct CrewToolAnswer: Sendable, Equatable {
    let text: String
    let isError: Bool
    static func error(_ text: String) -> CrewToolAnswer { CrewToolAnswer(text: text, isError: true) }
}

final class CrewBridge: @unchecked Sendable {
    let path: String
    private var fd: Int32 = -1
    private let handler: @Sendable (CrewToolCall) async -> CrewToolAnswer

    init(path: String, handler: @escaping @Sendable (CrewToolCall) async -> CrewToolAnswer) {
        self.path = path
        self.handler = handler
    }

    func start() throws {
        unlink(path)
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ACPError(code: -1, message: "socket() failed") }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else {
            throw ACPError(code: -1, message: "Socket path too long")
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) }
        }
        guard bound == 0 else { close(fd); throw ACPError(code: -1, message: "bind() failed") }
        chmod(path, 0o600)
        guard listen(fd, 16) == 0 else { close(fd); throw ACPError(code: -1, message: "listen() failed") }
        let listener = fd
        Thread.detachNewThread { [weak self] in
            while true {
                let client = accept(listener, nil, nil)
                if client < 0 { if errno == EINTR { continue } else { break } }
                guard let self else { close(client); break }
                self.serve(client)
            }
        }
    }

    func stop() {
        if fd >= 0 { shutdown(fd, SHUT_RDWR); close(fd); fd = -1 }
        unlink(path)
    }

    private func serve(_ client: Int32) {
        var nosig: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &nosig, socklen_t(MemoryLayout<Int32>.size))
        let handler = self.handler
        DispatchQueue.global(qos: .userInitiated).async {
            var line = Data()
            var buf = [UInt8](repeating: 0, count: 4096)
            reading: while line.count < 1_000_000 {
                let n = recv(client, &buf, buf.count, 0)
                if n <= 0 { break }
                for i in 0..<n {
                    if buf[i] == 0x0A { break reading }
                    line.append(buf[i])
                }
            }
            guard let message = JSONValue.decode(line),
                  let crew = message["crew"]?.string.flatMap(UUID.init(uuidString:)),
                  let tool = message["tool"]?.string else {
                Self.reply(client, .error("Bad request"))
                return
            }
            let call = CrewToolCall(crewID: crew, token: message["token"]?.string ?? "",
                                    memberID: message["member"]?.string.flatMap(UUID.init(uuidString:)),
                                    tool: tool, args: message["args"] ?? .object([:]))
            Task {
                let answer = await handler(call)
                Self.reply(client, answer)
            }
        }
    }

    private static func reply(_ client: Int32, _ answer: CrewToolAnswer) {
        var data = JSONValue.object(["text": .string(answer.text), "isError": .bool(answer.isError)]).encoded()
        data.append(0x0A)
        data.withUnsafeBytes { raw in
            var sent = 0
            while sent < raw.count {
                let n = send(client, raw.baseAddress! + sent, raw.count - sent, 0)
                if n <= 0 { break }
                sent += n
            }
        }
        close(client)
    }
}
