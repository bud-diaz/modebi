import Foundation
import Testing
@testable import ModebiCore

@MainActor
struct FilesCoordinatorTests {
  private let profile = HostProfile(displayName: "Ubuntu", host: "potna.local", username: "bud")

  private func makeCoordinator(client: FakeModebiBridgeClient = FakeModebiBridgeClient()) -> FilesCoordinator {
    let tokenStore = CompanionTokenStore(access: FakeKeychainAccess())
    try? tokenStore.saveToken("fake-token", for: profile.id)
    return FilesCoordinator(client: client, tokenStore: tokenStore)
  }

  @Test func listFilesReturnsTheDecodedListing() async {
    let client = FakeModebiBridgeClient()
    client.listFilesResult = .success(
      DirectoryListing(path: "/home/bud", entries: [FileEntry(name: "Desktop", path: "/home/bud/Desktop", kind: "directory")])
    )
    let coordinator = makeCoordinator(client: client)

    let listing = await coordinator.listFiles(path: nil, host: profile)

    #expect(listing?.entries.map(\.name) == ["Desktop"])
    #expect(client.listedPaths == [nil])
  }

  @Test func listFilesWithoutPairingFailsWithoutCallingTheClient() async {
    let client = FakeModebiBridgeClient()
    let tokenStore = CompanionTokenStore(access: FakeKeychainAccess())
    let coordinator = FilesCoordinator(client: client, tokenStore: tokenStore)

    let listing = await coordinator.listFiles(path: "/home/bud", host: profile)

    #expect(listing == nil)
    #expect(client.listedPaths.isEmpty)
  }

  @Test func listFilesFailurePopulatesLastError() async {
    let client = FakeModebiBridgeClient()
    client.listFilesResult = .failure(ModebiBridgeError.server(status: 403, error: "forbidden", message: "Hidden path."))
    let coordinator = makeCoordinator(client: client)

    let listing = await coordinator.listFiles(path: "/home/bud/.ssh", host: profile)

    #expect(listing == nil)
    #expect(coordinator.lastError == .server(status: 403, error: "forbidden", message: "Hidden path."))
  }

  @Test func readFileReturnsTheDecodedContent() async {
    let client = FakeModebiBridgeClient()
    client.readFileResult = .success(TextFileResponse(path: "/home/bud/notes.txt", content: "hello", size: 5))
    let coordinator = makeCoordinator(client: client)

    let file = await coordinator.readFile(path: "/home/bud/notes.txt", host: profile)

    #expect(file?.content == "hello")
    #expect(client.readPaths == ["/home/bud/notes.txt"])
  }

  @Test func readFileUnsupportedTypeSurfacesTheServerError() async {
    let client = FakeModebiBridgeClient()
    client.readFileResult = .failure(ModebiBridgeError.server(status: 415, error: "not_utf8", message: "Not a text file."))
    let coordinator = makeCoordinator(client: client)

    let file = await coordinator.readFile(path: "/home/bud/photo.jpg", host: profile)

    #expect(file == nil)
    #expect(coordinator.lastError?.userMessage == "Not a text file.")
  }
}
