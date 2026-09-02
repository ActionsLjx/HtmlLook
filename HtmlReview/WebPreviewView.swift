//
//  WebPreviewView.swift
//  HtmlReview
//
//  WKWebView wrapper that renders an imported HTML site.
//

import SwiftUI
import WebKit

struct WebPreviewView: UIViewRepresentable {

    let site: ImportedSite
    /// Bumped by the toolbar refresh button to trigger a reload.
    var reloadToken: Int = 0

    final class Coordinator {
        var lastReloadToken = 0
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.loadFileURL(site.entryURL, allowingReadAccessTo: site.rootURL)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.lastReloadToken != reloadToken else { return }
        context.coordinator.lastReloadToken = reloadToken
        // reloadFromOrigin bypasses the cache so on-disk edits show up.
        webView.reloadFromOrigin()
    }
}

/// Full-screen preview presented after a successful import.
struct PreviewScreen: View {

    let site: ImportedSite
    @Environment(\.dismiss) private var dismiss
    @State private var reloadToken = 0

    var body: some View {
        NavigationStack {
            WebPreviewView(site: site, reloadToken: reloadToken)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(site.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("关闭") { dismiss() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            reloadToken += 1
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
        }
    }
}

#Preview {
    PreviewScreen(site: ImportedSite(
        rootURL: URL(fileURLWithPath: "/tmp"),
        entryURL: URL(fileURLWithPath: "/tmp/index.html"),
        name: "示例站点"))
}
