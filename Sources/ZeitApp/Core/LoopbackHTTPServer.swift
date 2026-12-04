import Foundation
import Network
import os

/// An HTTP request, as far as a local tool needs one.
struct HTTPRequest: Sendable {
    let method: String
    /// The path alone, without the query string.
    let path: String
    /// Header names are lowercased.
    let headers: [String: String]
    let body: Data

    /// The path split on `/`, without empty parts: `/api/samples/x` is
    /// `["api", "samples", "x"]`.
    var pathComponents: [String] {
        path.split(separator: "/").map(String.init)
    }

    enum Parse {
        case complete(HTTPRequest)
        /// More bytes are needed.
        case incomplete
        case invalid
    }

    private static let headerEnd = Data("\r\n\r\n".utf8)
    private static let maxHeaderBytes = 64 * 1024
    private static let maxBodyBytes = 1024 * 1024

    /// Read a request from the bytes received so far on a connection.
    static func parse(_ buffer: Data) -> Parse {
        guard let end = buffer.range(of: headerEnd) else {
            return buffer.count > maxHeaderBytes ? .invalid : .incomplete
        }
        guard let head = String(data: buffer[buffer.startIndex..<end.lowerBound], encoding: .utf8) else {
            return .invalid
        }

        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count == 3 else { return .invalid }

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .invalid }
            let name = line[..<colon].lowercased()
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }

        let length = headers["content-length"].flatMap { Int($0) } ?? 0
        guard (0...maxBodyBytes).contains(length) else { return .invalid }
        let bodyStart = end.upperBound
        guard buffer.endIndex - bodyStart >= length else { return .incomplete }

        let target = requestLine[1]
        let path = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0]

        return .complete(HTTPRequest(
            method: String(requestLine[0]),
            path: String(path).removingPercentEncoding ?? String(path),
            headers: headers,
            body: Data(buffer[bodyStart..<(bodyStart + length)])
        ))
    }
}

struct HTTPResponse: Sendable {
    let status: Int
    let contentType: String
    let body: Data

    static func json<T: Encodable>(_ value: T, encoder: JSONEncoder, status: Int = 200) -> HTTPResponse {
        do {
            return HTTPResponse(status: status, contentType: "application/json", body: try encoder.encode(value))
        } catch {
            return .text("Could not encode the response: \(error.localizedDescription)", status: 500)
        }
    }

    static func text(_ text: String, status: Int) -> HTTPResponse {
        HTTPResponse(status: status, contentType: "text/plain; charset=utf-8", body: Data(text.utf8))
    }

    static let noContent = HTTPResponse(status: 204, contentType: "text/plain", body: Data())
    static let notFound = HTTPResponse.text("Not found", status: 404)

    fileprivate var serialized: Data {
        var head = "HTTP/1.1 \(status) \(Self.reason(status))\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"
        return Data(head.utf8) + body
    }

    private static func reason(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 204: return "No Content"
        case 400: return "Bad Request"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        default: return "Error"
        }
    }
}

/// An HTTP/1.1 server that only this machine can reach.
///
/// It listens on the loopback interface, serves one request per connection,
/// and answers only requests addressed to it by its own host and port, so a
/// web page that rebinds its domain to 127.0.0.1 cannot read from it.
final class LoopbackHTTPServer: @unchecked Sendable {
    typealias Handler = @Sendable (HTTPRequest) async -> HTTPResponse

    let port: UInt16
    private let listener: NWListener

    var url: URL { URL(string: "http://127.0.0.1:\(port)/")! }

    private init(port: UInt16, listener: NWListener) {
        self.port = port
        self.listener = listener
    }

    /// Start listening and return once the port is bound. Port 0 lets the
    /// system choose a free one.
    static func start(port: UInt16 = 0, handler: @escaping Handler) async throws -> LoopbackHTTPServer {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        parameters.acceptLocalOnly = true
        let listener = try NWListener(
            using: parameters,
            on: port == 0 ? .any : NWEndpoint.Port(rawValue: port)!
        )
        let queue = DispatchQueue(label: "co.invariante.zeit.http")

        let boundPort: UInt16 = try await withCheckedThrowingContinuation { continuation in
            // The listener reports every state change; only the first that
            // settles the start may resume the continuation.
            let settled = OSAllocatedUnfairLock(initialState: false)
            @Sendable func settle(_ result: Result<UInt16, Error>) {
                let first = settled.withLock { done in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(with: result) }
            }
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    settle(.success(listener.port?.rawValue ?? port))
                case .failed(let error):
                    settle(.failure(error))
                case .cancelled:
                    settle(.failure(CancellationError()))
                default:
                    break
                }
            }
            listener.newConnectionHandler = { connection in
                connection.start(queue: queue)
                Self.receive(on: connection, buffer: Data()) { request in
                    guard Self.isAddressedToUs(request, port: listener.port?.rawValue) else {
                        return .text("Unknown host", status: 403)
                    }
                    return await handler(request)
                }
            }
            listener.start(queue: queue)
        }

        return LoopbackHTTPServer(port: boundPort, listener: listener)
    }

    func stop() {
        listener.cancel()
    }

    private static func isAddressedToUs(_ request: HTTPRequest, port: UInt16?) -> Bool {
        guard let port, let host = request.headers["host"] else { return false }
        return host == "127.0.0.1:\(port)" || host == "localhost:\(port)"
    }

    private static func receive(on connection: NWConnection, buffer: Data, handler: @escaping Handler) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
            var buffer = buffer
            if let data { buffer.append(data) }

            switch HTTPRequest.parse(buffer) {
            case .complete(let request):
                Task {
                    let response = await handler(request)
                    connection.send(content: response.serialized, completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                }
            case .invalid:
                connection.send(content: HTTPResponse.text("Bad request", status: 400).serialized,
                                completion: .contentProcessed { _ in connection.cancel() })
            case .incomplete:
                if isComplete || error != nil {
                    connection.cancel()
                } else {
                    receive(on: connection, buffer: buffer, handler: handler)
                }
            }
        }
    }
}
