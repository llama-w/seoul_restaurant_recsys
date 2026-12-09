import SwiftUI

struct RootTabView: View {
    var body: some View {
        TabView {
            Text("지도").tabItem { Label("지도", systemImage: "map") }
            Text("내 리뷰").tabItem { Label("내 리뷰", systemImage: "star") }
            Text("내 정보").tabItem { Label("내 정보", systemImage: "person") }
        }
    }
}
