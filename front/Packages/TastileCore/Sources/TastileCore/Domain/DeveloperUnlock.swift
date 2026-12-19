/// 프로필 화면의 `개발자` 영역을 숨기는 장치: 버전 줄을 7번 누르면 열린다. 앱을 다시 켜면 다시 숨는다.
public struct DeveloperUnlock: Equatable, Sendable {
    public static let requiredTaps = 7

    public private(set) var taps = 0
    private let forced: Bool

    /// `forced`: UI 테스트가 처음부터 보이게 할 때
    public init(forced: Bool = false) { self.forced = forced }

    public var isUnlocked: Bool { forced || taps >= Self.requiredTaps }

    public mutating func tap() { taps += 1 }
}
