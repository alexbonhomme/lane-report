import SwiftUI

struct PipelineRow: View {
    let report: ItemReport
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            StatusIcon(status: report.effectiveStatus)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(report.item.displayName)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 1) {
                if let run = report.run, let date = run.updatedAt {
                    Text(date, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if let detail = report.run?.detail ?? report.error {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(hovering ? Color.primary.opacity(0.05) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { openURL() }
        .help(tooltip)
    }

    private var subtitle: String {
        if let error = report.error { return "⚠︎ \(error)" }
        guard let run = report.run else { return "waiting…" }
        var parts: [String] = []
        if let w = run.workflow { parts.append(w) }
        if let b = run.branch { parts.append(b) }
        if let sha = run.commitSHA { parts.append(sha) }
        if let n = run.runNumber { parts.append("#\(n)") }
        return parts.isEmpty ? run.status.rawValue : parts.joined(separator: " · ")
    }

    private var tooltip: String {
        if let error = report.error { return error }
        if let run = report.run {
            var s = "\(report.item.displayName): \(run.status.rawValue)"
            if let u = run.url { s += "\n\(u.absoluteString)" }
            return s
        }
        return report.item.displayName
    }

    private func openURL() {
        guard let url = report.run?.url else { return }
        NSWorkspace.shared.open(url)
    }
}

struct StatusIcon: View {
    let status: RunStatus

    var body: some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, color)
            .font(.system(size: 14))
    }

    private var symbol: String {
        switch status {
        case .success: "checkmark.circle.fill"
        case .failure: "xmark.octagon.fill"
        case .running: "arrow.triangle.2.circlepath.circle.fill"
        case .queued: "clock.fill"
        case .cancelled: "slash.circle.fill"
        case .neutral: "minus.circle.fill"
        }
    }

    private var color: Color {
        switch status {
        case .success: .green
        case .failure: .red
        case .running, .queued: .orange
        case .cancelled, .neutral: .gray
        }
    }
}
