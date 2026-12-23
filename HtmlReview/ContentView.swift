//
//  ContentView.swift
//  HtmlReview
//

import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var importer = SiteImporter()
    @State private var showFolderPicker = false
    @State private var showArchivePicker = false
    @State private var showFilePicker = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    desktopHeader
                    projectDesktop
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 32)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(width: 40, height: 40)
                            .background(.regularMaterial, in: Circle())
                    }
                    .accessibilityLabel("设置与导入")
                }
            }
        }
        .tint(Color.accentColor)
        .sheet(isPresented: $showSettings) { settingsSheet }
        .fullScreenCover(item: $importer.site) { PreviewScreen(site: $0) }
        .onChange(of: importer.site?.id) { _, newID in
            // The importer presents the preview as soon as it finishes. Close
            // the settings sheet first so the preview becomes the top screen.
            if newID != nil { showSettings = false }
        }
        .sheet(isPresented: entrySelectionPresented, onDismiss: {
            if importer.entryCandidates != nil { importer.cancelEntrySelection() }
        }) { entrySelectionSheet }
        .alert("导入失败", isPresented: errorPresented,
               actions: { Button("好", role: .cancel) { importer.errorMessage = nil } },
               message: { Text(importer.errorMessage ?? "") })
    }

    private var desktopHeader: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("HTML 快看").font(.largeTitle.weight(.bold))
            Text("你的网页项目") .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private var projectDesktop: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                sectionTitle("项目", subtitle: nil)
                Spacer()
                Text("\(importer.history.count)").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            if importer.history.isEmpty {
                ContentUnavailableView {
                    Label("桌面还是空的", systemImage: "square.grid.2x2")
                } description: {
                    Text("点右上角设置，导入你的第一个网页项目。")
                }
                .frame(maxWidth: .infinity, minHeight: 260)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 20)], alignment: .leading, spacing: 24) {
                    ForEach(importer.history) { record in
                        Button { importer.open(record) } label: {
                            VStack(spacing: 8) {
                                Image(systemName: "globe")
                                    .font(.system(size: 28, weight: .medium))
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, Color.accentColor)
                                    .frame(width: 62, height: 62)
                                    .background(LinearGradient(colors: [Color.accentColor, Color.blue.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .shadow(color: Color.accentColor.opacity(0.2), radius: 8, y: 4)
                                Text(record.name).font(.caption).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.center).frame(height: 32, alignment: .top)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu { Button("删除项目", role: .destructive) { importer.delete(record) } }
                        .accessibilityLabel("打开\(record.name)")
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }

    private var settingsSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("导入网页").font(.title2.weight(.bold))
                        Text("选择项目所在的位置，导入后会作为图标显示在桌面。")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    importSection
                    historySection
                }
                .padding(20)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { showSettings = false } } }
        }
        .presentationDetents([.large])
        // Present fileImporter from the settings sheet's own hierarchy. A
        // picker attached to the covered root view can fail to present on iOS.
        .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) {
            handleImport($0, action: importer.importFolder)
        }
        .fileImporter(isPresented: $showArchivePicker, allowedContentTypes: [.zip]) {
            handleImport($0, action: importer.importArchive)
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.html]) {
            handleImport($0, action: importer.importFile)
        }
    }

    private var importSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("开始导入", subtitle: "选择最适合你的文件来源")
            VStack(spacing: 0) {
                importRow(title: "导入文件夹", detail: "保留 CSS、脚本和图片等资源", symbol: "folder", prominent: true) { showFolderPicker = true }
                Divider().padding(.leading, 58)
                importRow(title: "导入 ZIP 压缩包", detail: "自动解压并识别入口页面", symbol: "doc.zipper") { showArchivePicker = true }
                Divider().padding(.leading, 58)
                importRow(title: "导入 HTML 文件", detail: "预览单个网页文件", symbol: "doc.text") { showFilePicker = true }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func importRow(title: String, detail: String, symbol: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(prominent ? Color.white : Color.accentColor)
                    .frame(width: 40, height: 40)
                    .background(prominent ? Color.accentColor : Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(detail)
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionTitle("最近预览", subtitle: nil)
                Spacer()
                if !importer.history.isEmpty {
                    Text("\(importer.history.count) 个项目")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if importer.history.isEmpty {
                ContentUnavailableView {
                    Label("还没有预览记录", systemImage: "clock.arrow.circlepath")
                } description: {
                    Text("导入一个网页后，它会显示在这里，方便你下次继续查看。")
                }
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(importer.history.enumerated()), id: \.element.id) { index, record in
                        Button { importer.open(record) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "globe")
                                    .font(.system(size: 17, weight: .medium))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 38, height: 38)
                                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(record.name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                                    Text(record.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .padding(14).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu { Button("删除记录", role: .destructive) { importer.delete(at: IndexSet(integer: index)) } }
                        if index < importer.history.count - 1 { Divider().padding(.leading, 64) }
                    }
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private func sectionTitle(_ title: String, subtitle: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.title3.weight(.bold)).foregroundStyle(.primary)
            if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private var entrySelectionPresented: Binding<Bool> {
        Binding(get: { importer.entryCandidates != nil }, set: { if !$0 { importer.cancelEntrySelection() } })
    }
    private var errorPresented: Binding<Bool> {
        Binding(get: { importer.errorMessage != nil }, set: { if !$0 { importer.errorMessage = nil } })
    }
    private var entrySelectionSheet: some View {
        NavigationStack {
            List(importer.entryCandidates ?? [], id: \.path) { url in
                Button(importer.displayPath(for: url)) { importer.chooseEntry(url) }
            }
            .navigationTitle("选择入口页面")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("取消") { importer.cancelEntrySelection() } } }
        }
        .presentationDetents([.medium])
    }
    private func handleImport(_ result: Result<URL, Error>, action: (URL) -> Void) {
        switch result {
        case .success(let url): action(url)
        case .failure(let error): importer.errorMessage = error.localizedDescription
        }
    }
}

#Preview { ContentView() }
