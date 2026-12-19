import SwiftUI
import UniformTypeIdentifiers

/// The journal in a file, and back: it's kept only on this Mac.
struct HistoryCopySettings: View {
    let count: Int

    @State private var document: HistoryFile?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var result: String?

    var body: some View {
        SettingsRow(title: "Копия истории", subtitle: result ?? "История хранится только на этом Mac. Из файла добавится то, чего в ней нет") {
            HStack(spacing: 8) {
                Button {
                    Task {
                        guard let data = try? await ViewingLog.copy() else {
                            result = "Не удалось прочитать историю"
                            return
                        }
                        document = HistoryFile(data: data)
                        isExporting = true
                    }
                } label: {
                    Text(verbatim: "Сохранить…")
                }
                .disabled(count == 0)
                .opacity(count == 0 ? 0.45 : 1)
                Button { isImporting = true } label: { Text(verbatim: "Загрузить…") }
            }
            .buttonStyle(KPSecondaryButtonStyle(size: 13))
        }
        .fileExporter(isPresented: $isExporting, document: document, contentType: .json, defaultFilename: "\(AppInfo.name) — история") { answer in
            switch answer {
            case .success: result = "Копия сохранена"
            case let .failure(error): result = "Не сохранилось: \(error.localizedDescription)"
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { answer in
            guard case let .success(url) = answer else { return }
            Task {
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
                do {
                    let added = try await ViewingLog.restore(Data(contentsOf: url))
                    result = added == 0 ? "Нового в файле нет" : "Добавлено: \(added.counted("просмотр", "просмотра", "просмотров"))"
                } catch {
                    result = "Это не копия истории, или файл повреждён"
                }
            }
        }
    }
}

struct HistoryFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration _: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
