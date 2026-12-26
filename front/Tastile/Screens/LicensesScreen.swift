import SwiftUI

/// 오픈소스 고지 (front-trip-look.md 3-4, front-conquest-dong.md 1절, front/THIRD_PARTY_NOTICES.md 와 같은 내용)
struct LicensesScreen: View {
    private struct Notice: Identifiable {
        let title: String
        let body: String
        var id: String { title }
    }

    private let notices = [
        Notice(title: "서울 구 경계 데이터",
               body: "원본: 통계청(KOSTAT) 2013 행정구역 경계\n가공: southkorea/seoul-maps (github.com/southkorea/seoul-maps), Lucy Park 외\n라이선스: Apache License 2.0 (www.apache.org/licenses/LICENSE-2.0)"),
        Notice(title: "서울 행정동 경계 데이터",
               body: "원본: 통계청 SGIS 행정동 경계 (공공누리 제1유형, 출처표시)\n가공: vuski/admdongkor ver20261001 (github.com/vuski/admdongkor)\n라이선스: Creative Commons Attribution 4.0 (CC BY 4.0, creativecommons.org/licenses/by/4.0)\n앱에 넣을 때 서울만 남기고 경계를 단순화했다."),
        Notice(title: "NAVER Maps iOS SDK",
               body: "navermaps/SPM-NMapsMap 3.24.1\nNAVER Cloud Platform Maps 이용약관을 따른다."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
                ForEach(notices) { notice in
                    VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                        Text(notice.title).font(.rounded(.headline)).foregroundStyle(DesignTokens.onSurface)
                        Text(notice.body).font(.footnote).foregroundStyle(DesignTokens.onSurfaceVariant)
                    }
                    .padding(DesignTokens.Space.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .whiteCard()
                }
            }
            .padding(DesignTokens.Space.md)
        }
        .background(DesignTokens.background.ignoresSafeArea())
        .navigationTitle("오픈소스 고지")
        .navigationBarTitleDisplayMode(.inline)
    }
}
