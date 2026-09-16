//
//  ContentView.swift
//  HtmlReview
//
//  Created by company on 2026/9/1.
//

import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {

    @StateObject private var importer = SiteImporter()
    @State private var showFolderPicker = false
    @State private var showArchivePicker = false
    @State private var showFilePicker = false

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "globe")
                .imageScale(.large)
                .font(.system(size: 48))
                .foregroundStyle(
                    LinearGradient(colors: [Color(red: 0.40, green: 0.63, blue: 0.96),
                                            Color(red: 0.23, green: 0.75, blue: 0.95)],
                                   startPoint: .leading,
                                   endPoint: .trailing))
                .padding(.top, 40)
            Text("导入 HTML 站点进行预览")
                .font(.headline)
                .foregroundStyle(.white)
            VStack(spacing: 12) {
                Button {
                    showFolderPicker = true
                } label: {
                    Label("导入文件夹", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .fileImporter(isPresented: $showFolderPicker,
                              allowedContentTypes: [.folder]) { result in
                    handleImport(result, action: importer.importFolder)
                }

                Button {
                    showArchivePicker = true
                } label: {
                    Label("导入 ZIP 压缩包", systemImage: "doc.zipper")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.white)
                .fileImporter(isPresented: $showArchivePicker,
                              allowedContentTypes: [.zip]) { result in
                    handleImport(result, action: importer.importArchive)
                }

                Button {
                    showFilePicker = true
                } label: {
                    Label("导入 HTML 文件", systemImage: "doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.white)
                .fileImporter(isPresented: $showFilePicker,
                              allowedContentTypes: [.html]) { result in
                    handleImport(result, action: importer.importFile)
                }
            }
            .padding(.horizontal, 40)

            if importer.history.isEmpty {
                Spacer()
            } else {
                historyList
            }
        }
        .padding()
        .background(
            LinearGradient(colors: [Color(red: 0.13, green: 0.15, blue: 0.35),
                                    Color(red: 0.09, green: 0.12, blue: 0.26)],
                           startPoint: .top,
                           endPoint: .bottom)
            .ignoresSafeArea())
        .fullScreenCover(item: $importer.site) { site in
            PreviewScreen(site: site)
        }
        .sheet(isPresented: entrySelectionPresented, onDismiss: {
            if importer.entryCandidates != nil { importer.cancelEntrySelection() }
        }) {
            entrySelectionSheet
        }
        .alert("导入失败",
               isPresented: errorPresented,
               actions: { Button("好", role: .cancel) { importer.errorMessage = nil } },
               message: { Text(importer.errorMessage ?? "") })
    }

    // MARK: - History list

    private var historyList: some View {
        List {
            Section {
                ForEach(importer.history) { record in
                    Button {
                        importer.open(record)
                    } label: {
                        HStack {
                            Image(systemName: "doc.text")
                                .foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.name)
                                    .foregroundStyle(.white)
                                Text(record.date.formatted(date: .abbreviated,
                                                           time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                    }
                    .listRowBackground(Color.white.opacity(0.08))
                }
                .onDelete(perform: importer.delete)
            } header: {
                Text("历史记录")
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: - Entry selection sheet

    private var entrySelectionPresented: Binding<Bool> {
        Binding(
            get: { importer.entryCandidates != nil },
            set: { if !$0 { importer.cancelEntrySelection() } })
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { importer.errorMessage != nil },
            set: { if !$0 { importer.errorMessage = nil } })
    }

    private var entrySelectionSheet: some View {
        NavigationStack {
            List(importer.entryCandidates ?? [], id: \.path) { url in
                Button(importer.displayPath(for: url)) {
                    importer.chooseEntry(url)
                }
            }
            .navigationTitle("选择入口页面")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("取消") { importer.cancelEntrySelection() }
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - Helpers

    private func handleImport(_ result: Result<URL, Error>,
                              action: (URL) -> Void) {
        switch result {
        case .success(let url):
            action(url)
        case .failure(let error):
            importer.errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    ContentView()
}
