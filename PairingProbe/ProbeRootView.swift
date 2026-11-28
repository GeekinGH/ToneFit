import SwiftUI
import UIKit

@main
struct PairingProbeApp: App {
    var body: some Scene {
        WindowGroup {
            ProbeRootView()
        }
    }
}

/// One screen, no navigation: the whole point is that everything needed to read
/// the outcome is visible within a second of returning from Settings.
struct ProbeRootView: View {
    @ObservedObject private var probe = ProbePairing.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    phaseCard
                    if let pin = probe.pin {
                        pinCard(pin)
                    }
                    broadcastCard
                    verdictCard
                    timelineCard
                    controls
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Pairing Probe")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { probe.refreshLines() }
            }
        }
    }

    private var phaseCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 12, height: 12)
                Text(probe.phase.rawValue)
                    .font(.title3.bold())
                Spacer(minLength: 0)
            }
            Text("Identity: \(probe.identityState)")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let outcome = probe.lastOutcome {
                Text(verbatim: outcome)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }

    private func pinCard(_ pin: String) -> some View {
        VStack(spacing: 10) {
            Text("PIN")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(verbatim: pin)
                .font(.system(size: 64, weight: .bold, design: .monospaced))
                .textSelection(.enabled)
            Button {
                probe.replayPIN()
            } label: {
                Label("Replay PIN", systemImage: "speaker.wave.2.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Color.orange.opacity(0.14), in: .rect(cornerRadius: 14))
    }

    private var broadcastCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Bonjour")
                .font(.headline)
            row("Service", probe.serviceID ?? "—")
            row("Port", probe.servicePort > 0 ? "\(probe.servicePort)" : "—")
            row("Published", probe.bonjourPublished ? "yes" : "no")
            if let error = probe.bonjourError {
                Text(verbatim: error)
                    .font(.caption.monospaced())
                    .foregroundStyle(.red)
            }
            Text("设置 › 隐私与安全性 › 开发者模式 里应能看到上面的 Service 名称。看不到就说明广播没到系统。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }

    private var verdictCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("怎么读结果")
                .font(.headline)
            bullet("设置里看不到设备名 → 广播/本地网络权限被容器挡住。")
            bullet("看到设备名、但没有 PIN → 连接没进入握手（accept 未执行）。")
            bullet("出现 PIN → 走到握手，问题只在 ToneFit 自身。")
            bullet("本 App 出 PIN 而 ToneFit 不出 → 容器没问题，去查 ToneFit。")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }

    private var timelineCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Timeline")
                    .font(.headline)
                Spacer()
                Text("\(probe.lines.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if probe.lines.isEmpty {
                Text("还没有日志。点下面的按钮开始。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(probe.lines.suffix(30).enumerated()), id: \.offset) { _, line in
                        Text(verbatim: line)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }

    private var controls: some View {
        VStack(spacing: 12) {
            if probe.running {
                Button {
                    probe.stop()
                } label: {
                    Label("停止", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
            } else {
                Button {
                    probe.start()
                } label: {
                    Label("开始配对", systemImage: "antenna.radiowaves.left.and.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }

            ShareLink(item: ProbeLog.shared.logFileURL) {
                Label("导出日志", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)

            HStack(spacing: 12) {
                Button("清除身份") { probe.resetIdentity() }
                    .buttonStyle(.bordered)
                Button("清空日志") { probe.clearLog() }
                    .buttonStyle(.bordered)
            }
            .font(.footnote)

            Text("这个 App 只做配对，不读写提示音，也不会碰 ToneFit 的配对文件。")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
    }

    private var statusColor: Color {
        switch probe.phase {
        case .idle: return .gray
        case .starting: return .orange
        case .broadcasting: return .blue
        case .pinShown: return .green
        case .paired: return .green
        case .failed: return .red
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(verbatim: value)
                .font(.footnote.monospaced())
                .multilineTextAlignment(.trailing)
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("•")
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}

#Preview {
    ProbeRootView()
}
