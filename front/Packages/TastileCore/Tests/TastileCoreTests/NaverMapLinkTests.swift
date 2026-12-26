import Testing
import Foundation
@testable import TastileCore

struct NaverMapLinkTests {
    @Test func appLinkEncodesTheName() {
        #expect(NaverMapLink.app(name: "비진도", lat: 37.5, lng: 127.0).absoluteString
                == "nmap://place?lat=37.5&lng=127.0&name=%EB%B9%84%EC%A7%84%EB%8F%84&appname=com.llamaw.tastile")
    }

    @Test func webLinkEncodesTheName() {
        #expect(NaverMapLink.web(name: "비진도").absoluteString
                == "https://map.naver.com/p/search/%EB%B9%84%EC%A7%84%EB%8F%84")
    }

    @Test func linksEncodeSpacesAndAmpersand() {
        let app = NaverMapLink.app(name: "A&B 식당", lat: 37.5, lng: 127.0).absoluteString
        #expect(app.contains("name=A%26B%20%EC%8B%9D%EB%8B%B9&appname="))
        #expect(app.components(separatedBy: "&").count == 4)
        #expect(NaverMapLink.web(name: "A&B 식당").absoluteString.hasSuffix("/A%26B%20%EC%8B%9D%EB%8B%B9"))
    }
}
