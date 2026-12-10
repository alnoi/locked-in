import LockedInData
import LockedInDomain
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct NoteTextInput: View {
  @Binding var text: String
  var placeholder = "Написать заметку…"
  var submit: () -> Void
  var pastedImage: (NoteImage) -> Void
  var reportError: (String) -> Void
  var body: some View {
    #if os(macOS)
    NativeNoteTextInput(text: $text, submit: submit, attach: pastedImage, reportError: reportError)
      .fixedSize(horizontal: false, vertical: true)
      .overlay(alignment: .topLeading) {
        if text.isEmpty {
          Text(placeholder).foregroundStyle(.tertiary).padding(.top, 4).allowsHitTesting(false)
        }
      }
    #else
    Text(text.isEmpty ? " " : text + " ")
      .font(.body).lineLimit(1...7).foregroundStyle(.clear)
      .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
      .overlay(alignment: .topLeading) {
        TextEditor(text: $text).font(.body).scrollContentBackground(.hidden)
          .background(.clear)
          .overlay(alignment: .topLeading) {
            if text.isEmpty {
              Text(placeholder).foregroundStyle(.tertiary)
                .padding(.leading, 5).padding(.top, 4).allowsHitTesting(false)
            }
          }
      }
    #endif
  }
}

struct NoteImagesEditor: View {
  let model: AppModel
  @Binding var images: [NoteImage]
  var commentID: UUID?
  var saving = false
  var didChange: () -> Void = {}
  let reportError: (String) -> Void
  @State private var pickerInteraction = NoteAttachmentInteraction()
  @State private var targeted = false
  @State private var dropFailed = false
  @State private var choosingPhoto = false
  @State private var importing = false
  @State private var photo: PhotosPickerItem?
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      NoteImageGallery(model: model, images: images, commentID: commentID) { id in
        images.removeAll { $0.id == id }
        didChange()
      }
      HStack(spacing: 10) {
        Button {
          pickerInteraction.begin()
          importing = true
        } label: {
          HStack(spacing: 4) {
            Image(systemName: targeted ? "plus.circle.fill" : "paperclip").frame(width: 13)
            Text("Прикрепить файл")
          }.padding(.horizontal, 6).padding(.vertical, 4)
            .foregroundStyle(dropFailed ? Color.red : targeted ? Color.accent : Color.secondary)
            .background(targeted ? Color.accent.opacity(0.12) : Color.clear,
              in: RoundedRectangle(cornerRadius: 6))
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }.onDrop(of: [.fileURL, .image, .data], isTargeted: $targeted, perform: attachProviders)
          .animation(.easeInOut(duration: 0.1), value: targeted)
          .help("До 5 файлов по 5 МБ. Можно перетащить файл на кнопку.")
        if saving { ProgressView().controlSize(.mini).accessibilityLabel("Сохранение вложений") }
        #if os(iOS)
        Button { pickerInteraction.begin(); choosingPhoto = true } label: {
          Image(systemName: "photo.on.rectangle").accessibilityLabel("Выбрать из фото")
        }
        #endif
        Button(action: pasteImage) {
          Image(systemName: "doc.on.clipboard").accessibilityLabel("Вставить вложение")
        }
      }.font(.caption).buttonStyle(.plain).controlSize(.small)
        .disabled(images.count >= NoteAttachmentRules.maxCount)
        #if os(macOS)
        .onPasteCommand(of: [.fileURL, .image], perform: attachProvidersForPaste)
        #endif
    }

    #if os(macOS)
    .background {
      CenteredNoteFilePicker(isPresented: $importing, completion: importFile).allowsHitTesting(false)
    }
    #else
    .fileImporter(isPresented: $importing, allowedContentTypes: [.data], onCompletion: importFile)
    #endif
    .onChange(of: importing) { _, shown in if !shown { pickerInteraction.end() } }
    .photosPicker(isPresented: $choosingPhoto, selection: $photo, matching: .images)
    .onChange(of: choosingPhoto) { _, shown in if !shown { pickerInteraction.end() } }
    .onDisappear { pickerInteraction.end() }
    .onChange(of: photo) { _, value in
      guard let value else { return }
      let interaction = NoteAttachmentInteraction(); interaction.begin()
      Task {
        defer { interaction.end() }
        do {
          guard let data = try await value.loadTransferable(type: Data.self) else {
            throw RequestFailure.invalidAttachment
          }
          append(try NoteFileImport.image(data))
        } catch { reportError(UserFacingErrors.message(error)) }
        photo = nil
      }
    }
  }
  private func importFile(_ result: Result<URL, Error>) {
    defer { pickerInteraction.end() }
    do { append(try NoteFileImport.file(result.get())) }
    catch {
      if (error as NSError).code != NSUserCancelledError { reportError(UserFacingErrors.message(error)) }
    }
  }
  private func append(_ attachment: NoteImage) {
    do { images = try NoteFileImport.appending(attachment, to: images); dropFailed = false; didChange() }
    catch { dropFailed = true; reportError(UserFacingErrors.message(error)) }
  }
  private func attachProvidersForPaste(_ providers: [NSItemProvider]) { _ = attachProviders(providers) }
  private func attachProviders(_ providers: [NSItemProvider]) -> Bool {
    guard !providers.isEmpty else { return false }
    guard providers.count + images.count <= NoteAttachmentRules.maxCount else {
      dropFailed = true; reportError("В заметку можно прикрепить до 5 файлов."); return false
    }
    let interaction = NoteAttachmentInteraction(); interaction.begin()
    Task {
      defer { interaction.end() }
      for provider in providers {
        do { append(try await NoteFileImport.provider(provider)) }
        catch { dropFailed = true; reportError(UserFacingErrors.message(error)) }
      }
    }
    return true
  }

  private func pasteImage() {
    do { for attachment in try NoteFileImport.pasteboard() { append(attachment) } }
    catch { reportError(UserFacingErrors.message(error)) }
  }
}

struct NoteImageGallery: View {
  let model: AppModel
  let images: [NoteImage]
  var commentID: UUID?
  var remove: ((UUID) -> Void)?
  var body: some View {
    if !images.isEmpty {
      ScrollView(.horizontal) {
        HStack(spacing: 8) {
          ForEach(images) { image in
            Group {
              if image.isPreviewImage {
                NoteImageThumbnail(model: model, image: image, commentID: commentID)
              } else {
                NoteFileTile(model: model, attachment: image, commentID: commentID)
              }
            }
              .overlay(alignment: .topTrailing) {
                if let remove {
                  Button { remove(image.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                      .foregroundStyle(.white).frame(width: 19, height: 19)
                      .background(.black.opacity(0.72), in: Circle()).contentShape(Circle())
                  }.buttonStyle(.plain).padding(4).accessibilityLabel("Убрать вложение")
                }
              }
          }
        }
      }.scrollIndicators(.hidden)
    }
  }
}

private struct NoteImageThumbnail: View {
  let model: AppModel
  let image: NoteImage
  let commentID: UUID?
  @State private var picture: Image?
  @State private var failure: String?
  @State private var preview = false
  var body: some View {
    Button { if picture != nil { preview = true } } label: {
      ZStack {
        RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.06))
        if let picture { picture.resizable().scaledToFill() }
        else if failure != nil { Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary) }
        else { ProgressView().controlSize(.small) }
      }.frame(width: 82, height: 66).clipShape(RoundedRectangle(cornerRadius: 9))
        .contentShape(RoundedRectangle(cornerRadius: 9))
    }.buttonStyle(.plain).accessibilityLabel("Открыть картинку")
      .help(failure ?? image.fileName)
      .popover(isPresented: $preview) {
        if let picture {
          picture.resizable().scaledToFit().frame(width: 300, height: 320).padding(12)
            .presentationCompactAdaptation(.popover)
        }
      }
      .task(id: image.id) {
        do {
          let data = try await model.noteImageData(image, commentID: commentID)
          #if os(macOS)
          guard let decoded = NSImage(data: data) else { throw RequestFailure.invalidAttachment }
          picture = Image(nsImage: decoded)
          #else
          guard let decoded = UIImage(data: data) else { throw RequestFailure.invalidAttachment }
          picture = Image(uiImage: decoded)
          #endif
        } catch { failure = UserFacingErrors.message(error) }
      }
  }
}
