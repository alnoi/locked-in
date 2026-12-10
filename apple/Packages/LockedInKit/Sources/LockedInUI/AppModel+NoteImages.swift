import Foundation
import LockedInData
import LockedInDomain

extension AppModel {
  func noteImageData(_ image: NoteImage, commentID: UUID?) async throws -> Data {
    if let data = image.data { return data }
    guard let commentID, let session = authSession, session.expiresAt > .now else {
      throw AuthenticationError.sessionExpired
    }
    let repository = HTTPRepository(baseURL: try settings.validatedURL(), accessToken: session.accessToken)
    return try await NoteImageStore.shared.load(image: image, commentID: commentID,
      source: settings.identity + ":" + snapshot.user.id.uuidString, repository: repository)
  }
}
