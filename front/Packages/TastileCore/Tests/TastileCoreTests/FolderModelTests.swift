import Foundation
import Testing
@testable import TastileCore

/// 폴더 상태 (spec/features/place-bookmark-folders.md "앱").
@MainActor
private final class SavedCount { var value = 0 }

@MainActor
struct FolderModelTests {
    private let api = FakeAPI()
    private let place = PlaceSummary(id: 9, name: "국수", category: "KOREAN", lat: 37.5, lng: 127, reviewCount: 0, ratingAvg: nil)
    private let busan = BookmarkFolder(id: 1, name: "부산", emoji: "🧳", visibility: .private, placeCount: 0, categories: [])
    private let saved = SavedCount()

    private func model(token: String? = "t") -> FolderModel {
        let session = SessionModel(api: api, tokens: FakeTokenStore(access: token), webAuth: FakeWebAuth(.failure(WebAuthCancelled())))
        return FolderModel(api: api, session: session, onPlaceSaved: { [saved] in saved.value += 1 })
    }

    @Test func loadShowsFoldersAndLoggedOutLoadsNothing() async {
        api.foldersResult = .success([busan])
        let folders = model()
        await folders.load()
        #expect(folders.folders == [busan])

        let guest = model(token: nil)
        guest.pick(place)
        await guest.load()
        #expect(guest.folders == [])
        #expect(guest.picking == nil)
        #expect(api.folderListCalls == 1)
    }

    @Test func loadFailureIsReported() async {
        api.foldersResult = .failure(.upstream(message: "x"))
        let folders = model()
        await folders.load()
        #expect(folders.loadFailed)
    }

    @Test func pickingAPlaceChecksTheFoldersThatHaveIt() async {
        api.foldersResult = .success([busan])
        api.folderIdsResult = .success([1])
        let folders = model()
        folders.pick(place)
        await folders.loadPicker()
        #expect(folders.picking == place)
        #expect(folders.checked == [1])
    }

    @Test func aFailedCheckLookupIsReportedNotShownAsUnchecked() async {
        api.folderIdsResult = .failure(.upstream(message: "x"))
        let folders = model()
        folders.pick(place)
        await folders.loadPicker()
        #expect(folders.checkFailed)
        #expect(folders.message == nil)
    }

    @Test func theCheckFailureDoesNotCoverAnotherMessageOrVanishOnToggle() async {
        api.folderIdsResult = .failure(.upstream(message: "x"))
        let folders = model()
        folders.pick(place)
        api.setFolderPlaceError = .client(errorCode: "PLACE_BOOKMARK_LIMIT", message: "x")
        await folders.toggle(folderId: 1)
        await folders.loadPicker()
        #expect(folders.message == "저장은 500곳까지 할 수 있어요")
        #expect(folders.checkFailed)
        api.setFolderPlaceError = nil
        await folders.toggle(folderId: 1)
        #expect(folders.checkFailed)
        folders.closePicker()
        #expect(!folders.checkFailed)
    }

    @Test func aLateAnswerForAClosedWindowIsDroppedWhenTheSamePlaceIsReopened() async {
        let folders = model()
        folders.pick(place)
        await loadPickerLate(folders, answering: [1]) {
            folders.closePicker()
            folders.pick(place)
        }
        #expect(folders.checked == [])
    }

    @Test func aFailedChangeGoesBackToTheLastConfirmedStateNotTheFirstAnswer() async {
        api.folderIdsResult = .success([])
        let folders = model()
        folders.pick(place)
        await folders.loadPicker()
        await folders.toggle(folderId: 1) // 넣기 성공
        api.folderError = .upstream(message: "x")
        await folders.toggle(folderId: 1) // 빼기 실패
        #expect(folders.checked == [1])
    }

    /// 체크 표시 응답을 붙잡아 두고, 그 사이에 `during`을 한 뒤 `ids`로 답한다
    private func loadPickerLate(_ folders: FolderModel, answering ids: [Int], during: () async -> Void) async {
        let gate = ManualClock()
        api.folderIdsHandler = {
            try await gate.sleep(for: .seconds(1))
            return ids
        }
        let load = Task { await folders.loadPicker() }
        await waitUntil { gate.pendingSleepers == 1 }
        await during()
        gate.advance(by: .seconds(1))
        await load.value
    }

    @Test func aLateCheckResponseKeepsWhatTheUserChangedMeanwhile() async {
        let folders = model()
        folders.pick(place)
        await loadPickerLate(folders, answering: [2, 3]) {
            await folders.toggle(folderId: 1) // 넣기
            await folders.toggle(folderId: 2) // 넣었다가
            await folders.toggle(folderId: 2) // 뺀다
        }
        #expect(folders.checked == [1, 3])
    }

    @Test func aLateCheckResponseKeepsTheNewlyCreatedFolder() async {
        let folders = model()
        folders.pick(place)
        await loadPickerLate(folders, answering: []) {
            _ = await folders.create(name: "부산", emoji: "🧳", visibility: .private)
        }
        #expect(folders.checked == [100])
    }

    @Test func aChangeThatFailedDoesNotHideTheServerAnswer() async {
        let folders = model()
        folders.pick(place)
        api.folderError = .upstream(message: "x")
        await loadPickerLate(folders, answering: [1]) {
            await folders.toggle(folderId: 1)
        }
        #expect(folders.checked == [1])
    }

    @Test func aChangeThatFailedAfterTheAnswerGoesBackToTheServerState() async {
        api.folderIdsResult = .success([])
        let folders = model()
        folders.pick(place)
        await folders.loadPicker()
        api.folderError = .upstream(message: "x")
        await folders.toggle(folderId: 1)
        #expect(folders.checked == [])
    }

    @Test func theMessageOfAFailedPutStaysAfterCreateReloads() async {
        api.foldersResult = .success([busan])
        api.folderError = nil
        let folders = model()
        folders.pick(place)
        api.setFolderPlaceError = .client(errorCode: "PLACE_BOOKMARK_LIMIT", message: "x")
        let ok = await folders.create(name: "제주", emoji: "📁", visibility: .private)
        #expect(ok)
        #expect(api.folderListCalls == 1) // 마지막 load()
        #expect(folders.message == "저장은 500곳까지 할 수 있어요")
        #expect(folders.checked == [])
    }

    @Test func creatingWhilePickingPutsThePlaceInTheNewFolder() async {
        let folders = model()
        folders.pick(place)
        let ok = await folders.create(name: "  부산 ", emoji: "🧳", visibility: .private)
        #expect(ok)
        #expect(api.createdFolders.map(\.name) == ["부산"])
        #expect(api.folderPlaceCalls.map(\.folderId) == [100])
        #expect(folders.checked == [100])
        #expect(saved.value == 1)
    }

    @Test func checkingAndUncheckingAddsAndRemoves() async {
        let folders = model()
        folders.pick(place)
        await folders.toggle(folderId: 1)
        #expect(folders.checked == [1])
        await folders.toggle(folderId: 1)
        #expect(folders.checked == [])
        #expect(api.folderPlaceCalls.map(\.included) == [true, false])
        #expect(saved.value == 1) // 뺄 때는 저장 상태가 바뀌지 않는다
    }

    @Test func aFailedCheckIsRevertedWithAMessage() async {
        api.folderError = .client(errorCode: "PLACE_FOLDER_PLACE_LIMIT", message: "x")
        let folders = model()
        folders.pick(place)
        await folders.toggle(folderId: 1)
        #expect(folders.checked == [])
        #expect(folders.message == "한 리스트에는 500곳까지 넣을 수 있어요")
    }

    @Test func errorCodesHaveTheirOwnMessage() async {
        let expected = [
            "PLACE_FOLDER_NAME_DUPLICATE": "같은 이름의 리스트가 있어요",
            "PLACE_FOLDER_LIMIT": "리스트는 50개까지 만들 수 있어요",
            "PLACE_BOOKMARK_LIMIT": "저장은 500곳까지 할 수 있어요",
            "PLACE_INVALID_FOLDER": "리스트 이름이나 그림을 확인해 주세요",
            "PLACE_FOLDER_NOT_FOUND": "리스트를 찾을 수 없어요",
            "SOMETHING_ELSE": "저장하지 못했어요",
        ]
        for (code, message) in expected {
            api.folderError = .client(errorCode: code, message: "x")
            let folders = model()
            let ok = await folders.create(name: "a", emoji: "📁", visibility: .private)
            #expect(!(ok))
            #expect(folders.message == message, "\(code)")
        }
    }

    @Test func updateAndDeleteCallTheServerAndReload() async {
        api.foldersResult = .success([busan])
        let folders = model()
        let updated = await folders.update(id: 1, name: "제주", emoji: "🍊", visibility: .public)
        #expect(updated)
        #expect(api.folderUpdates.map(\.visibility) == [.public])
        let deleted = await folders.delete(id: 1)
        #expect(deleted)
        #expect(api.deletedFolders == [1])
        #expect(api.folderListCalls == 2)
    }

    @Test func folderPlacesLoadAndRemember() async {
        api.folderPlacesResult = .success([place])
        let folders = model()
        #expect(folders.places[1] == nil)
        await folders.loadPlaces(folderId: 1)
        #expect(folders.places[1] == [place])

        api.folderPlacesResult = .failure(.upstream(message: "x"))
        await folders.loadPlaces(folderId: 2)
        #expect(folders.failedPlaces.contains(2))
    }

    @Test func nameIsCheckedBeforeSaving() {
        #expect(!(FolderModel.canSave(name: "   ")))
        #expect(!(FolderModel.canSave(name: String(repeating: "가", count: 21))))
        #expect(FolderModel.canSave(name: " " + String(repeating: "가", count: 20) + " "))
    }

    @Test func onlyAHeartThatEndsSavedIsReported() async {
        let session = SessionModel(api: api, tokens: FakeTokenStore(access: "t"), webAuth: FakeWebAuth(.failure(WebAuthCancelled())))
        var saved: [Int] = []
        let bookmarks = BookmarkModel(api: api, session: session, onChanged: {})
        bookmarks.onSaved = { saved.append($0.id) }
        _ = await bookmarks.toggle(place)
        _ = await bookmarks.toggle(place) // 해제
        #expect(saved == [9])
        api.bookmarkHandler = { _, _ in throw APIError.upstream(message: "x") }
        _ = await bookmarks.toggle(place)
        #expect(saved == [9])
    }
}
