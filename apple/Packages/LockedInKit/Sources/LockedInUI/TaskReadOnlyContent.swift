import LockedInData
import LockedInDomain
import SwiftUI

struct TaskReadOnlyLinks: View {
  let links: TaskLinks
  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(links.urls.enumerated()), id: \.offset) { _, url in
        HStack(spacing: 10) {
          Image(systemName: "link").foregroundStyle(Color.accent)
            .frame(width: 28, height: 28).background(Color.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
          Link(destination: url) {
            VStack(alignment: .leading, spacing: 3) {
              Text(url.host ?? url.absoluteString).font(.callout.weight(.medium)).foregroundStyle(.primary)
              Text(url.absoluteString).font(.caption).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain).help(url.absoluteString)
        }.padding(12)
      }
      if links.urls.isEmpty {
        Text("Нет ссылок").font(.callout).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading).padding(12)
      }
    }
  }
}

struct TaskReadOnlyNotes: View {
  let model: AppModel
  let taskID: UUID
  var body: some View {
    ForEach(model.snapshot.comments.filter { $0.taskID == taskID }.sorted { $0.createdAt < $1.createdAt }) { note in
      VStack(alignment: .leading, spacing: 8) {
        Text(WebLinks.attributed(note.text)).tint(Color.accent).textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        NoteImageGallery(model: model, images: note.images, commentID: note.id)
      }
    }
  }
}
