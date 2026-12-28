public import Foundation

/// The generator's side of Reylo's one-shot JSON-RPC exchange.
///
/// `reylo generate` writes one request line to standard input, closes it, and reads one response
/// line from standard output. This side only stores the request for ``Generator`` and
/// acknowledges it, so that every check and every message comes from the parent process.
public enum Respond {
    /// Stores the request read from `input` at `requestPath` and answers on `output`.
    ///
    /// - Returns: The exit status: 0 when the request was stored, 1 otherwise.
    public static func run(requestPath: String, input: FileHandle, output: FileHandle) -> Int32 {
        let request = input.readDataToEndOfFile()
        let envelope = (try? JSONSerialization.jsonObject(with: request)) as? [String: Any]
        let id = envelope?["id"] ?? NSNull()
        var response: [String: Any] = ["jsonrpc": "2.0", "id": id]
        var status: Int32 = 0
        do {
            guard envelope != nil else {
                throw CocoaError(.coderReadCorrupt)
            }
            try request.write(to: URL(fileURLWithPath: requestPath), options: .atomic)
            response["result"] = NSNull()
        } catch {
            response["error"] = [
                "code": 1, "message": "ReyloCodegen cannot store the request: \(error)",
            ]
            status = 1
        }
        let line = (try? JSONSerialization.data(withJSONObject: response)) ?? Data()
        output.write(line + Data("\n".utf8))
        return status
    }
}
