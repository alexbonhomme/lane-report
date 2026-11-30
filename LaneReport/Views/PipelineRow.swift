import SwiftUI

struct PipelineRow: View {
    let report: ItemReport
    @Environment(AppState.self) private var appState
    @State private var hovering = false
    @State private var expanded = false
    @State private var jobs: [JobInfo] = []
    @State private var jobsError: String?
    @State private var loadingJobs = false
    @State private var loadedRunID: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            rowHeader
            if expanded { detail }
        }
    }

    private var rowHeader: some View {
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

            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(expanded ? 90 : 0))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(hovering ? Color.primary.opacity(0.05) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { toggleExpanded() }
        .help(tooltip)
    }

    @ViewBuilder private var detail: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let run = report.run {
                if let title = run.title {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.primary.opacity(0.8))
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    if let event = run.event {
                        metaChip(event)
                    }
                    if let actor = run.actor {
                        metaChip(actor)
                    }
                    if let duration = run.durationSeconds {
                        metaChip(duration.shortFormatted)
                    }
                }
            }

            if loadingJobs {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Loading jobs…").font(.caption2).foregroundStyle(.secondary)
                }
            }
            if let jobsError {
                Label(jobsError, systemImage: "exclamationmark.triangle")
                    .font(.caption2).foregroundStyle(.orange).lineLimit(2)
            }
            ForEach(jobs) { job in
                JobRow(job: job)
            }

            HStack {
                if let url = report.run?.url {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("Open in browser", systemImage: "arrow.up.forward.square")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                }
                Spacer()
            }
        }
        .padding(.leading, 38)
        .padding(.trailing, 12)
        .padding(.bottom, 8)
    }

    private func metaChip(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Color.primary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 3))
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

    private func toggleExpanded() {
        withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
        guard expanded, loadedRunID != report.run?.runID else { return }
        loadedRunID = report.run?.runID
        loadJobs()
    }

    private func loadJobs() {
        guard report.run?.runID != nil else { return }
        loadingJobs = true
        jobsError = nil
        Task {
            do {
                jobs = try await appState.jobs(for: report)
            } catch {
                jobsError = error.localizedDescription
            }
            loadingJobs = false
        }
    }
}

struct JobRow: View {
    let job: JobInfo

    var body: some View {
        HStack(spacing: 6) {
            StatusIcon(status: job.status)
                .scaleEffect(0.8)
                .frame(width: 14)
            Text(job.name)
                .font(.caption)
                .lineLimit(1)
            Spacer()
            if let d = job.durationSeconds {
                Text(d.shortFormatted)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if job.url != nil {
                Button {
                    NSWorkspace.shared.open(job.url!)
                } label: {
                    Image(systemName: "arrow.up.forward")
                        .font(.caption2)
                }
                .buttonStyle(.borderless)
            }
        }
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
