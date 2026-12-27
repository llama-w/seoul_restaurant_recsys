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
    /// 남이 공개한 리스트 수 (id 101부터, 주인은 `맛집러`). 0이면 내 공개 폴더만 보인다
    var seededLists = 0
    var failsLike = false
    /// 켜면 `DELETE /auth/me`를 500으로 거절한다
    var failsDeleteMe = false
    private var appleBodies: [[String: Any]] = []
    private var deleteCodes: [String?] = []
    /// 받은 `POST /auth/apple/token` 본문
    var appleTokenBodies: [[String: Any]] { queue.sync { appleBodies } }
    /// 받은 `DELETE /auth/me`의 `appleAuthorizationCode` (본문이 없으면 nil)
    var deleteMeCodes: [String?] { queue.sync { deleteCodes } }
    /// 받은 추천 요청의 쿼리 문자열 (bbox 확인용)
    private var recommendQueries: [String] = []
    var lastRecommendQuery: String? { queue.sync { recommendQueries.last } }
    private var likedLists: Set<Int> = []
    /// 내 일기 (메모리). `seededDiaries`면 처음부터 가게 1에 일기 2편
    private var diaries: [[String: Any]] = []
    private var nextDiaryId = 1
    var seededDiaries = false {
        didSet {
            guard seededDiaries else { return }
            for (day, rating) in [("2026-12-20", 4), ("2026-11-03", 5)] {
                addDiary(["rating": rating, "content": "\(day) 국물", "visitedOn": day])
            }
        }
    }

    /// 일기가 있을 때 다녀온 가게 목록에 더하는 가게 (서울 정복판 확인용, 일기는 없다)
    var extraVisited: [[String: Any]] = []

    /// 다녀온 가게 한 곳. 서울 정복판은 좌표로 동을 찾는다 (front-conquest-dong.md 2절)
    static func visitedPlace(id: Int, name: String, lat: Double, lng: Double, count: Int, on day: String) -> [String: Any] {
        ["place": ["id": id, "name": name, "category": "JAPANESE", "lat": lat, "lng": lng,
                   "reviewCount": count, "ratingAvg": 4.0, "roadAddress": NSNull()],
         "visitCount": count,
         "latest": ["id": 900 + id, "visitedOn": day, "rating": 4, "content": NSNull(), "tags": [String]()]]
    }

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
                    let target = request[1].components(separatedBy: "?")
                    let query = target.count > 1 ? target[1] : ""
                    respond(connection, handle(request[0], target[0], query, body ?? [:]))
                    return
                }
            }
            if done || error != nil { connection.cancel() } else { receive(connection, buffer) }
        }
    }

    private func respond(_ connection: NWConnection, _ result: [String: Any]) {
        let status = (result["__status"] as? Int) ?? (result["errorCode"] == nil ? 200 : 409)
        let body = (try? JSONSerialization.data(withJSONObject: ["code": status, "result": result.filter { $0.key != "__status" }])) ?? Data()
        let head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func handle(_ method: String, _ path: String, _ query: String, _ body: [String: Any]) -> [String: Any] {
        let parts = path.split(separator: "/").dropFirst(2).map(String.init) // api/v1 를 뺀 조각
        if parts.first == "places", parts.contains("reviews") { return diaryResult(method, parts, query, body) }
        switch (method, parts.first, parts.dropFirst().first) {
        case (_, "places", "public-lists"): return publicListResult(method, Array(parts.dropFirst(2)), query)
        case (_, "places", "profiles"): return profile()
        case (_, "places", "recommend"):
            recommendQueries.append(query)
            return ["strategy": "popularity", "items": [Self.place]]
        case (_, "places", "search"):
            return ["items": [
                ["type": "STATION", "title": "을지로역", "subtitle": "근처", "lat": 37.566, "lng": 126.98, "place": NSNull()],
                ["type": "PLACE", "title": "을지로 국수", "subtitle": "서울 중구 을지로 12",
                 "lat": 37.5663, "lng": 126.9779, "place": Self.place],
            ]]
        case (_, "places", "preferences"): return ["onboarded": true, "likes": [String](), "dislikes": [String]()]
        case (_, "places", "bookmarks"): return ["items": saved ? [Self.place] : []]
        case (_, "places", "bookmark-folders"): return folderResult(method, Array(parts.dropFirst(2)), body)
        case ("POST", "auth", "apple"):
            appleBodies.append(body)
            return ["accessToken": "apple-access", "refreshToken": "apple-refresh", "expiresIn": 900]
        case ("DELETE", "auth", "me"):
            deleteCodes.append(body["appleAuthorizationCode"] as? String)
            return failsDeleteMe ? ["__status": 500, "errorCode": "INTERNAL", "message": "boom"] : [:]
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
        default: return ["items": [Any]()] // 선택 버튼 개수
        }
    }

    /// 일기: GET reviews/mine[?placeId], GET reviews/mine/places, POST {id}/reviews, PATCH·DELETE reviews/{id}
    private func diaryResult(_ method: String, _ parts: [String], _ query: String, _ body: [String: Any]) -> [String: Any] {
        let sorted = diaries.sorted {
            let a = $0["visitedOn"] as! String, b = $1["visitedOn"] as! String
            return a != b ? a > b : ($0["id"] as! Int) > ($1["id"] as! Int)
        }
        switch (method, parts.count) {
        case ("GET", 3):
            let placeId = query.split(separator: "&").first { $0.hasPrefix("placeId=") }.flatMap { Int($0.dropFirst(8)) }
            let items = placeId == nil ? sorted : sorted.filter { (($0["place"] as! [String: Any])["id"] as! Int) == placeId }
            return ["items": items, "nextCursor": NSNull()]
        case ("GET", 4):
            guard let latest = sorted.first else { return ["items": [Any]()] }
            return ["items": [["place": Self.place, "visitCount": diaries.count,
                               "latest": latest.filter { ["id", "visitedOn", "rating", "content", "tags"].contains($0.key) }]] + extraVisited]
        case ("POST", 3):
            return addDiary(body)
        case ("PATCH", 3):
            guard let id = Int(parts[2]), let i = diaries.firstIndex(where: { $0["id"] as? Int == id }) else { return [:] }
            for key in ["rating", "content", "tags", "visitedOn"] where body.keys.contains(key) { diaries[i][key] = body[key] }
            return diaries[i]
        case ("DELETE", 3):
            diaries.removeAll { $0["id"] as? Int == Int(parts[2]) }
            return [:]
        default:
            return ["items": [Any]()] // 선택 버튼 개수
        }
    }

    @discardableResult
    private func addDiary(_ body: [String: Any]) -> [String: Any] {
        let diary: [String: Any] = [
            "id": nextDiaryId, "rating": body["rating"] ?? 3, "content": body["content"] ?? NSNull(),
            "tags": body["tags"] ?? [String](), "visitedOn": body["visitedOn"] ?? "2026-12-26",
            "createdAt": "2026-12-26T03:00:00Z", "place": Self.place,
        ]
        nextDiaryId += 1
        diaries.append(diary)
        return diary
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

    /// `rest`: [], [folderId], [folderId, "like"], [folderId, "report"]
    private func publicListResult(_ method: String, _ rest: [String], _ query: String) -> [String: Any] {
        guard let id = rest.first.flatMap(Int.init) else {
            let all = publicCards()
            let second = query.contains("cursor=page2")
            let items = Array(second ? all.dropFirst(20) : all.prefix(20))
            return ["items": items, "nextCursor": !second && all.count > 20 ? "page2" as Any : NSNull()]
        }
        switch rest.dropFirst().first {
        case "like":
            if failsLike { return ["errorCode": "PLACE_UNAVAILABLE", "message": "x"] }
            if method == "PUT" { likedLists.insert(id) } else { likedLists.remove(id) }
            return ["folderId": id, "liked": likedLists.contains(id), "likeCount": likeCount(id)]
        case "report": return ["folderId": id, "reported": true]
        default:
            guard var card = publicCards().first(where: { $0["folderId"] as? Int == id }) else {
                return ["errorCode": "PLACE_LIST_NOT_FOUND", "message": "x"]
            }
            card["liked"] = likedLists.contains(id)
            card["mine"] = id < 100
            card["places"] = [Self.place]
            return card
        }
    }

    private func likeCount(_ id: Int) -> Int { (id == 101 ? 12 : 0) + (likedLists.contains(id) ? 1 : 0) }

    private func publicCards() -> [[String: Any]] {
        let mine = folders.reversed().filter { $0.visibility == "PUBLIC" && !$0.placeIds.isEmpty }
            .map { card($0.id, $0.name, $0.emoji, owner: 1, "배고픈 고양이 1") }
        let names = [("을지로 노포 산책", "🍜"), ("비 오는 날 전집", "🥟")]
        let others = (0..<seededLists).map { index in
            let (name, emoji) = index < names.count ? names[index] : ("동네 맛집 \(index + 1)", "🍚")
            return card(101 + index, name, emoji, owner: 7, "맛집러")
        }
        return mine + others
    }

    private func card(_ id: Int, _ name: String, _ emoji: String, owner: Int, _ nickname: String) -> [String: Any] {
        ["folderId": id, "name": name, "emoji": emoji, "owner": ["userId": owner, "nickname": nickname],
         "placeCount": 1, "likeCount": likeCount(id), "categories": ["KOREAN"]]
    }

    private func profile() -> [String: Any] {
        ["userId": 7, "nickname": "맛집러", "level": 4, "styleTitles": ["SOLO", "KOREAN"],
         "popularTitles": ["EVERYONES_GOURMET", "WEEKLY_TOP"], "likeCount": 61,
         "lists": publicCards().filter { ($0["owner"] as? [String: Any])?["userId"] as? Int == 7 }]
    }

    private func json(_ folder: Folder) -> [String: Any] {
        ["id": folder.id, "name": folder.name, "emoji": folder.emoji, "visibility": folder.visibility,
         "placeCount": folder.placeIds.count, "categories": folder.placeIds.map { _ in "KOREAN" }]
    }
}
