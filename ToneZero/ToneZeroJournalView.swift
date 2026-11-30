import SwiftUI

/// The journal behind the status line: what happened, when, and nothing else.
///
/// Rows are read-only on purpose. The only action is clearing the history, which
/// affects nothing but this list — the backup and the tones on the device stay
/// where they are.
struct ToneZeroJournalView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var status = ToneZeroStatusStore.shared
    @State private var confirmingClear = false

    private var events: [ToneZeroStatusStore.Event] {
        status.record.events.reversed()
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if events.isEmpty {
                        Text("Nothing recorded yet.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(events) { event in
                            row(event)
                        }
                    }
                } footer: {
                    Text("Only changes are recorded, so this stays short. ToneZero is not always running: a missing entry means nothing was observed, not that nothing happened.")
                        .font(.footnote)
                }

                Section {
                    Button(role: .destructive) {
                        confirmingClear = true
                    } label: {
                        Label("Clear change log", systemImage: "trash")
                    }
                    .disabled(events.isEmpty)
                } footer: {
                    Text("Clearing removes this history only. The backup and the tones on the device are untouched.")
                        .font(.footnote)
                }
            }
            .navigationTitle("Change log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            // An alert instead of a confirmation dialog: on iOS 26 the dialog
            // is drawn as a bubble that hides the cancel action, so a
            // destructive "Clear" was one tap away with no way back.
            .alert(
                "Clear the change log?",
                isPresented: $confirmingClear
            ) {
                Button("Cancel", role: .cancel) {}
                Button("Clear", role: .destructive) {
                    status.clearEvents()
                }
            } message: {
                Text("The current status stays as it is; only the history is removed.")
            }
        }
    }

    private func row(_ event: ToneZeroStatusStore.Event) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol(for: event.kind))
                .foregroundStyle(tint(for: event.kind))
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                label(for: event.kind)
                    .font(.subheadline)
                Text(verbatim: ToneZeroStamp.short(event.at))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func label(for kind: ToneZeroStatusStore.Event.Kind) -> Text {
        switch kind {
        case .applied:
            Text("Silence applied")
        case .restored:
            Text("Original tones restored")
        case .verifiedSilent:
            Text("Check: silenced")
        case .verifiedOriginal:
            Text("Check: original tones")
        case .lost:
            Text("Silence lost")
        case .reboot:
            Text("Device restarted")
        case .environment:
            Text("System environment changed")
        case .migrated:
            Text("Upgraded · no earlier record")
        }
    }

    private func symbol(for kind: ToneZeroStatusStore.Event.Kind) -> String {
        switch kind {
        case .applied: "speaker.slash.fill"
        case .restored: "arrow.uturn.backward.circle.fill"
        case .verifiedSilent: "checkmark.seal.fill"
        case .verifiedOriginal: "checkmark.seal"
        case .lost: "exclamationmark.triangle.fill"
        case .reboot: "power"
        case .environment: "gearshape"
        case .migrated: "clock.arrow.circlepath"
        }
    }

    private func tint(for kind: ToneZeroStatusStore.Event.Kind) -> Color {
        switch kind {
        case .applied, .lost: .orange
        case .restored, .verifiedSilent: .green
        case .verifiedOriginal, .environment, .migrated: .secondary
        case .reboot: .blue
        }
    }
}

#Preview {
    ToneZeroJournalView()
}
