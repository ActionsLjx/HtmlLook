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

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.loadFileURL(site.entryURL, allowingReadAccessTo: site.rootURL)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // Content is fixed for the lifetime of the preview.
    }
}

/// Full-screen preview presented after a successful import.
struct PreviewScreen: View {

    let site: ImportedSite
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WebPreviewView(site: site)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(site.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("关闭") { dismiss() }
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
