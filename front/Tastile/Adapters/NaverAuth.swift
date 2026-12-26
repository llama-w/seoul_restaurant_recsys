import Foundation
import NMapsMap
import Observation

/// 네이버 지도 인증 상태. 키가 비어 있으면 SDK를 건드리지 않고 `.noKey`.
@Observable
final class NaverAuth: NSObject, NMFAuthManagerDelegate {
    enum Status: Equatable {
        case noKey
        case pending
        case ready
        case failed(code: Int)
    }

    private(set) var status: Status = .noKey

    override init() {
        super.init()
        #if DEBUG
        // UI 테스트: `-NoNaverMap YES`면 지도 없는 화면을 본다 (front-visit-diary.md 2-2)
        if UserDefaults.standard.bool(forKey: "NoNaverMap") { return }
        #endif
        let key = (Bundle.main.object(forInfoDictionaryKey: "NMFNcpKeyId") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty else { return }
        status = .pending
        let manager = NMFAuthManager.shared()
        manager.delegate = self
        manager.client = NMFNcpKeyClient(ncpKeyId: key)
    }

    /// 지도를 그려도 되는 상태 (인증 결과가 오기 전에도 그린다: 실패하면 바로 대체 화면으로 바뀐다)
    var showsMap: Bool {
        switch status {
        case .pending, .ready: true
        case .noKey, .failed: false
        }
    }

    func authorized(_ state: NMFAuthState, error: Error?) {
        DispatchQueue.main.async {
            if let error {
                NSLog("NaverAuth failed: code=%d %@", (error as NSError).code, error.localizedDescription)
                self.status = .failed(code: (error as NSError).code)
            } else {
                self.status = .ready
            }
        }
    }
}
