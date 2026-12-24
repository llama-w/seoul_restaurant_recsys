import Foundation
import Network

/// UI 테스트용 가짜 gateway. 테스트 러너 안에서 돌고 폴더는 메모리에만 있다 (실데이터 DB 에 쓰지 않는다).
final class StubServer {
    private struct Folder {
        let id: Int
        var name: String
        var emoji: String
        var visibility: String
        var placeIds: [Int] = []
    }

    static let place: [String: Any] = [
        "id": 1, "name": "을지로 국수", "category": "KOREAN", "lat": 37.5663, "lng": 126.9779,
        "reviewCount": 12, "ratingAvg": 4.6, "roadAddress": "서울 중구 을지로 12",
    ]

    private let listener: NWListener
    private let queue = DispatchQueue(label: "stub")
    private var folders: [Folder] = []
    private var saved = false
    /// 켜면 그 요청을 409 로 거절한다
    var failsFolderCreate = false
    var failsFolderPut = false

    var baseURL: String { "http://127.0.0.1:\(listener.port?.rawValue ?? 0)" }

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [unowned self] connection in
            connection.start(queue: queue)
            receive(connection, Data())
        }
        listener.start(queue: queue)
        _ = ready.wait(timeout: .now() + 5)
    }

    func stop() { listener.cancel() }

    private func receive(_ connection: NWConnection, _ buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [unowned self] data, _, done, error in
            var buffer = buffer
            buffer.append(data ?? Data())
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
                let length = head.first { $0.lowercased().hasPrefix("content-length:") }
                    .flatMap { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) } ?? 0
                if buffer.count - end.upperBound >= length {
                    let request = head[0].components(separatedBy: " ")
                    let body = try? JSONSerialization.jsonObject(with: buffer[end.upperBound...]) as? [String: Any]
                    respond(connection, handle(request[0], request[1].components(separatedBy: "?")[0], body ?? [:]))
                    return
                }
            }
            if done || error != nil { connection.cancel() } else { receive(connection, buffer) }
        }
    }

    private func respond(_ connection: NWConnection, _ result: [String: Any]) {
        let status = result["errorCode"] == nil ? 200 : 409
        let body = (try? JSONSerialization.data(withJSONObject: ["code": status, "result": result])) ?? Data()
        let head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Conflict")\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func handle(_ method: String, _ path: String, _ body: [String: Any]) -> [String: Any] {
        let parts = path.split(separator: "/").dropFirst(2).map(String.init) // api/v1 를 뺀 조각
        switch (method, parts.first, parts.dropFirst().first) {
        case (_, "places", "recommend"): return ["strategy": "popularity", "items": [Self.place]]
        case (_, "places", "preferences"): return ["onboarded": true, "likes": [String](), "dislikes": [String]()]
        case (_, "places", "bookmarks"): return ["items": saved ? [Self.place] : []]
        case (_, "places", "bookmark-folders"): return folderResult(method, Array(parts.dropFirst(2)), body)
        case (_, "auth", "me"): return ["id": 1, "nickname": "배고픈 고양이 1"]
        case (_, "places", _) where parts.last == "bookmark":
            saved = method == "PUT"
            return [:]
        case (_, "places", _) where parts.last == "bookmark-folders":
            return ["folderIds": folders.filter { $0.placeIds.contains(1) }.map(\.id)]
        case ("GET", "places", "1") where parts.count == 2:
            return ["place": Self.place, "menus": [
                "items": (1...11).map { ["name": "국수 \($0)", "price": 9000] }, "source": "서울관광재단", "asOf": "2022",
            ]]
        default: return ["items": [Any]()] // 내 리뷰, 선택 버튼 개수
        }
    }

    /// `rest`: [], [folderId], [folderId, "places"], [folderId, "places", placeId]
    private func folderResult(_ method: String, _ rest: [String], _ body: [String: Any]) -> [String: Any] {
        guard let id = rest.first.flatMap(Int.init) else {
            guard method == "POST" else { return ["items": folders.reversed().map(json)] }
            if failsFolderCreate { return ["errorCode": "PLACE_FOLDER_NAME_DUPLICATE", "message": "x"] }
            let folder = Folder(id: folders.count + 1, name: body["name"] as? String ?? "",
                                emoji: body["emoji"] as? String ?? "📁", visibility: body["visibility"] as? String ?? "PRIVATE")
            folders.append(folder)
            return json(folder)
        }
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return [:] }
        switch (method, rest.count) {
        case ("PATCH", 1):
            folders[index].name = body["name"] as? String ?? folders[index].name
            folders[index].emoji = body["emoji"] as? String ?? folders[index].emoji
            folders[index].visibility = body["visibility"] as? String ?? folders[index].visibility
            return json(folders[index])
        case ("DELETE", 1): folders.remove(at: index)
        case ("GET", 2): return ["items": folders[index].placeIds.isEmpty ? [] : [Self.place]]
        case ("PUT", 3):
            if failsFolderPut { return ["errorCode": "PLACE_BOOKMARK_LIMIT", "message": "x"] }
            saved = true
            folders[index].placeIds = [1]
        case ("DELETE", 3): folders[index].placeIds = []
        default: break
        }
        return [:]
    }

    private func json(_ folder: Folder) -> [String: Any] {
        ["id": folder.id, "name": folder.name, "emoji": folder.emoji, "visibility": folder.visibility,
         "placeCount": folder.placeIds.count, "categories": folder.placeIds.map { _ in "KOREAN" }]
    }
}
