import Foundation

/// 가게 상세의 `네이버 지도에서 보기` 주소 (front-list-first.md 4)
public enum NaverMapLink {
    /// 쿼리 값과 경로 한 칸 안에서 그대로 둘 글자 (`&`, `+`, `=`, `?`, `/`는 인코딩한다)
    private static let allowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "&+=?/")
        return set
    }()

    private static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    public static func app(name: String, lat: Double, lng: Double) -> URL {
        URL(string: "nmap://place?lat=\(lat)&lng=\(lng)&name=\(encode(name))&appname=com.llamaw.tastile")!
    }

    public static func web(name: String) -> URL {
        URL(string: "https://map.naver.com/p/search/\(encode(name))")!
    }
}
