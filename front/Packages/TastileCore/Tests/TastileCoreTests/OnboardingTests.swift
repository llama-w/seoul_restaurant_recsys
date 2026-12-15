import Foundation
import Testing
@testable import TastileCore

/// 온보딩·내 정보 (user-onboarding.md "화면").
@MainActor
struct OnboardingTests {
    // MARK: FoodPicker (순수)

    @Test func pickerAllowsUpToThreeAndDisablesTheRest() {
        var picker = FoodPicker()
        for code in ["PORK", "SUSHI", "CAFE"] { picker.toggle(code) }
        #expect(picker.selected == ["PORK", "SUSHI", "CAFE"])
        #expect(picker.isDisabled("STEW"))
        #expect(!picker.isDisabled("SUSHI"))
        picker.toggle("STEW") // 흐린 버튼은 눌러도 그대로
        #expect(picker.selected == ["PORK", "SUSHI", "CAFE"])
        picker.toggle("SUSHI") // 다시 누르면 취소
        #expect(picker.selected == ["PORK", "CAFE"])
        #expect(!picker.isDisabled("STEW"))
    }

    @Test func blockedCodesCannotBePicked() {
        var dislikes = FoodPicker(selected: [], blocked: ["SUSHI"])
        dislikes.toggle("SUSHI")
        #expect(dislikes.selected.isEmpty)
        #expect(dislikes.isDisabled("SUSHI"))
    }

    // MARK: 온보딩

    @MainActor final class Rig {
        let api = FakeAPI()
        let store: FakeTokenStore
        let session: SessionModel
        let model: OnboardingModel
        var finished = 0
        init(loggedIn: Bool = true) {
            store = FakeTokenStore(access: loggedIn ? "t" : nil, refresh: loggedIn ? "r" : nil, email: "a@b.com")
            session = SessionModel(api: api, tokens: store)
            var model: OnboardingModel!
            model = OnboardingModel(api: api, session: session, onFinished: {})
            self.model = model
            model.onFinished = { [unowned self] in self.finished += 1 }
            api.preferencesResult = .success(FoodPreferences(onboarded: false, likes: [], dislikes: []))
        }
    }

    @Test func notOnboardedAccountSeesOneScreenWithFeaturedFoodsFirst() async {
        let rig = Rig()
        await rig.model.check()
        #expect(rig.model.isPresented)
        #expect(rig.api.preferencesTokens == ["t"])
        #expect(rig.model.visibleGroups.map(\.name) == [""])
        #expect(rig.model.visibleGroups.flatMap(\.items).map(\.code) == ["PORK", "SUSHI", "CAFE"])
        rig.model.showAll()
        #expect(rig.model.visibleGroups.map(\.name) == ["한식", "일식·카페"])
        #expect(rig.model.visibleGroups.flatMap(\.items).count == 5)
    }

    @Test func onboardedAccountLoggedOutOrLoadFailureDoesNotSeeIt() async {
        let done = Rig()
        done.api.preferencesResult = .success(FoodPreferences(onboarded: true, likes: [], dislikes: []))
        await done.model.check()
        #expect(!done.model.isPresented)

        let anonymous = Rig(loggedIn: false)
        await anonymous.model.check()
        #expect(!anonymous.model.isPresented)
        #expect(anonymous.api.preferencesTokens.isEmpty)

        let failing = Rig()
        failing.api.preferencesResult = .failure(.upstream(message: "502"))
        await failing.model.check()
        #expect(!failing.model.isPresented) // 막지 않고 지도를 보여 준다

        let noFoods = Rig()
        noFoods.api.foodTypesResult = .failure(.network("x"))
        await noFoods.model.check()
        #expect(!noFoods.model.isPresented)
    }

    @Test func startSavesChosenLikesAndFinishes() async {
        let rig = Rig()
        await rig.model.check()
        rig.model.toggle("SUSHI")
        rig.model.toggle("PORK")
        await rig.model.start()
        #expect(rig.api.savedPreferences.map(\.likes) == [["SUSHI", "PORK"]])
        #expect(rig.api.savedPreferences.map(\.dislikes) == [[]])
        #expect(!rig.model.isPresented)
        #expect(rig.finished == 1)
    }

    @Test func startWithNothingAndSkipBothFinishWithEmptyLikes() async {
        for useSkip in [false, true] {
            let rig = Rig()
            await rig.model.check()
            rig.model.toggle("SUSHI")
            if useSkip { await rig.model.skip() } else { rig.model.toggle("SUSHI"); await rig.model.start() }
            #expect(rig.api.savedPreferences.map(\.likes) == [[]])
            #expect(!rig.model.isPresented)
            #expect(rig.finished == 1)
        }
    }

    @Test func saveFailureKeepsTheScreenWithAMessage() async {
        let rig = Rig()
        await rig.model.check()
        rig.api.savePreferencesResult = .failure(.network("x"))
        await rig.model.start()
        #expect(rig.model.isPresented)
        #expect(rig.model.message == "잠시 후 다시 시도해 주세요")
        #expect(rig.finished == 0)
    }

    @Test func logoutHidesTheScreen() async {
        let rig = Rig()
        await rig.model.check()
        rig.session.logout()
        await rig.model.check()
        #expect(!rig.model.isPresented)
    }

    // MARK: 내 정보

    @MainActor final class ProfileRig {
        let api = FakeAPI()
        let session: SessionModel
        let model: ProfileModel
        var tasteSaved = 0
        init() {
            session = SessionModel(api: api, tokens: FakeTokenStore(access: "t", refresh: "r", email: "a@b.com"))
            var model: ProfileModel!
            model = ProfileModel(api: api, session: session, onTasteSaved: {})
            self.model = model
            model.onTasteSaved = { [unowned self] in self.tasteSaved += 1 }
        }
    }

    @Test func profileLoadsNicknameAndClearsItWhenLoggedOut() async {
        let rig = ProfileRig()
        await rig.model.load()
        #expect(rig.model.nickname == "배고픈 고양이 27")
        rig.session.logout()
        await rig.model.load()
        #expect(rig.model.nickname == nil)
    }

    @Test func nicknameChangeShowsServerRuleMessages() async {
        let rig = ProfileRig()
        #expect(await rig.model.saveNickname("  새 닉네임 "))
        #expect(rig.model.nickname == "새 닉네임")
        #expect(rig.api.nicknameCalls.map(\.0) == ["  새 닉네임 "])

        rig.api.updateNicknameResult = .failure(.client(errorCode: "AUTH_NICKNAME_TAKEN", message: "x"))
        #expect(!(await rig.model.saveNickname("Tasty Cat")))
        #expect(rig.model.nicknameMessage == "이미 쓰고 있는 닉네임이에요")
        #expect(rig.model.nickname == "새 닉네임")

        rig.api.updateNicknameResult = .failure(.client(errorCode: "AUTH_INVALID_NICKNAME", message: "x"))
        #expect(!(await rig.model.saveNickname("!")))
        #expect(rig.model.nicknameMessage == "2~12자 한글·영문·숫자로 입력해 주세요")
    }

    @Test func tasteEditLoadsSavedValuesAndBlocksFavoritesFromDislikes() async {
        let rig = ProfileRig()
        rig.api.preferencesResult = .success(FoodPreferences(onboarded: true, likes: ["SUSHI"], dislikes: ["CAFE"]))
        #expect(await rig.model.loadTaste())
        #expect(rig.model.likes.selected == ["SUSHI"])
        #expect(rig.model.dislikes.selected == ["CAFE"])
        #expect(rig.model.dislikes.isDisabled("SUSHI"))
        #expect(rig.model.likes.isDisabled("CAFE"))
        rig.model.toggleLike("SUSHI")
        #expect(!rig.model.dislikes.isDisabled("SUSHI"))
        rig.model.toggleDislike("SUSHI")
        rig.model.toggleLike("PORK")

        #expect(await rig.model.saveTaste())
        #expect(rig.api.savedPreferences.last?.likes == ["PORK"])
        #expect(rig.api.savedPreferences.last?.dislikes == ["CAFE", "SUSHI"])
        #expect(rig.tasteSaved == 1)
    }

    @Test func tasteSaveFailureKeepsSelectionWithMessage() async {
        let rig = ProfileRig()
        #expect(await rig.model.loadTaste())
        rig.model.toggleLike("PORK")
        rig.api.savePreferencesResult = .failure(.upstream(message: "502"))
        #expect(!(await rig.model.saveTaste()))
        #expect(rig.model.tasteMessage == "잠시 후 다시 시도해 주세요")
        #expect(rig.model.likes.selected == ["PORK"])
        #expect(rig.tasteSaved == 0)
    }
}
