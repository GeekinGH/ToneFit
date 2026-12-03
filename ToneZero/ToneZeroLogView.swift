//
//  ToneZeroLogView.swift
//  ToneZero
//
//  The log, on the phone.
//
//  An export existed before this screen, but exporting means leaving the app,
//  finding a share target and reading the file somewhere else. On a device that
//  is exactly what you cannot do while standing next to the phone trying to
//  find out whether a background run worked. So the same text is also rendered
//  here, scrollable, selectable and copyable.
//

import SwiftUI
import UIKit

struct ToneZeroLogView: View {
    @Environment(\.dismiss) private var dismiss

    /// Held in state rather than read in `body`: the gather walks the file
    /// system and the in-memory buffer, and `body` runs far more often than
    /// the log changes.
    @State private var text = ""
    @State private var exportURL: URL?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    Text(verbatim: text.isEmpty ? String(localized: "The log is empty.") : text)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .id(Self.bottomID)
                }
                // The newest line is the interesting one, and a log that opens
                // at its first launch line hides it.
                .onAppear {
                    reload()
                    proxy.scrollTo(Self.bottomID, anchor: .bottom)
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .navigationTitle("Runtime Log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        UIPasteboard.general.string = text
                        copied = true
                    } label: {
                        Label("Copy log", systemImage: copied ? "checkmark.circle.fill" : "doc.on.doc")
                    }
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Share log", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if copied {
                    Label("Copied", systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                        .padding(.vertical, 8)
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private static let bottomID = "log-bottom"

    private func reload() {
        text = ToneZeroLog.shared.exportText()
        exportURL = ToneZeroLog.shared.exportFile()
        copied = false
    }
}

#Preview {
    ToneZeroLogView()
}
