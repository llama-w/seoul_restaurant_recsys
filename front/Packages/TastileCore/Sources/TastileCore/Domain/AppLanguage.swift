/// 등급·칭호 문구의 언어. 기기의 첫 번째 선호 언어가 한국어가 아니면 영어를 쓴다.
public enum AppLanguage: Equatable, Sendable {
    case korean, english

    public init(preferred languages: [String]) {
        let first = languages.first?.split(separator: "-").first
        self = first == "ko" ? .korean : .english
    }
}
