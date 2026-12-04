import Charts
import LatticeCore
import SwiftUI

/// Finished games over time. "All" (the default) shows every scoring pool
/// at once — each with its fixed colour AND symbol, in the chart, the
/// legend, and the list rows — or filter down to one pool. Rows open
/// replays.
public struct HistoryView: View {
    /// Holds the widest label, the icon and "Daily".
    @ScaledMetric(relativeTo: .caption) private var variantColumnWidth: CGFloat = 76
    private let store: LatticeStore
    @Binding private var path: NavigationPath
    @Environment(\.colorScheme) private var colorScheme
    @State private var records: [GameRecord] = []
    /// nil = All.
    @State private var selectedVariant: String?
    /// Keyboard row cursor into `filtered`; Return opens it.
    @State private var cursor = 0

    public init(store: LatticeStore, path: Binding<NavigationPath>) {
        self.store = store
        _path = path
    }

    public var body: some View {
        NavigationStack(path: $path) {
            Group {
                if records.isEmpty {
                    Text("No finished games yet", bundle: .module)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    content
                }
            }
            .padding()
            .navigationDestination(for: GameRecord.self) { record in
                ReplayView(record: record)
            }
        }
        .onAppear {
            records = store.loadRecords()
            if let selected = selectedVariant, !presentVariants.contains(selected) {
                selectedVariant = nil
            }
        }
    }

    /// One line — label, date, score — or, when that won't fit (accessibility
    /// text sizes), the date under the label rather than wrapped to pieces.
    private func row(for record: GameRecord) -> some View {
        let date = Text(record.finishedAt, format: .dateTime.year().month().day())
            .foregroundStyle(.secondary)
        let score = Text(verbatim: "\(record.score)")
            .font(.headline.monospacedDigit())
        return ViewThatFits(in: .horizontal) {
            HStack {
                variantLabel(for: record)
                    .frame(width: variantColumnWidth, alignment: .leading)
                date.fixedSize()
                Spacer()
                score.fixedSize()
            }
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    variantLabel(for: record)
                    date
                }
                Spacer()
                score
            }
        }
    }

    /// A row's leading label. A daily says so: "5T#" is the scoring pool it
    /// shares with random-start challenges, which told a player nothing about
    /// where the game came from. The date column beside it says WHICH daily.
    /// The colour stays the pool's, so rows still tally with the chart.
    @ViewBuilder private func variantLabel(for record: GameRecord) -> some View {
        Label {
            Group {
                if record.isDaily {
                    Text("Daily", bundle: .module)
                } else {
                    Text(verbatim: record.variantKey)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        } icon: {
            Image(
                systemName: record.isDaily
                    ? "calendar" : VariantStyle.icon(for: record.variantKey)
            )
            .font(.caption)
            .foregroundStyle(VariantStyle.color(for: record.variantKey, scheme: colorScheme))
        }
    }

    /// Scoring pools that actually have records, in canonical slot order.
    private var presentVariants: [String] {
        let present = Set(records.map(\.variantKey))
        let ordered = VariantStyle.order.filter(present.contains)
        // Anything stored under a key no longer listed still shows up
        // (defensive).
        return ordered + present.subtracting(ordered).sorted()
    }

    private var filtered: [GameRecord] {
        guard let selectedVariant else { return records }
        return records.filter { $0.variantKey == selectedVariant }
    }

    /// The pools the chart currently shows, in canonical order.
    private var visibleVariants: [String] {
        guard let selectedVariant else { return presentVariants }
        return [selectedVariant]
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            if presentVariants.count > 1 {
                Picker(selection: $selectedVariant) {
                    Text("All", bundle: .module).tag(String?.none)
                    ForEach(presentVariants, id: \.self) { variant in
                        Text(verbatim: variant).tag(String?.some(variant))
                    }
                } label: {
                    Text("Variant", bundle: .module)
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            chart
                .frame(height: 220)
            List(Array(filtered.enumerated()), id: \.element.id) { index, record in
                NavigationLink(value: record) {
                    row(for: record)
                }
                .listRowBackground(index == cursor ? Color.accentColor.opacity(0.15) : nil)
            }
            .listStyle(.plain)
        }
        #if os(macOS)
        // Up/Down move the row cursor (Return opens it), Left/Right cycle the
        // filter — only on the list, not when a replay is pushed.
        .background(Group { if path.isEmpty { KeyCatcher(onKey: handle) } })
        #endif
    }

    #if os(macOS)
    private func handle(_ key: KeyCatcher.Key) {
        switch key {
        case .up: moveCursor(-1)
        case .down: moveCursor(1)
        case .left: cycleFilter(-1)
        case .right: cycleFilter(1)
        case .enter, .space:
            if filtered.indices.contains(cursor) { path.append(filtered[cursor]) }
        default: break
        }
    }
    #endif

    private func moveCursor(_ step: Int) {
        guard !filtered.isEmpty else { return }
        cursor = min(max(cursor + step, 0), filtered.count - 1)
    }

    private func cycleFilter(_ step: Int) {
        let options: [String?] = [nil] + presentVariants
        let current = options.firstIndex(of: selectedVariant) ?? 0
        selectedVariant = options[(current + step + options.count) % options.count]
        cursor = 0
    }

    private struct BestSample: Identifiable {
        let date: Date
        let best: Int
        var id: Date { date }
    }

    private struct BestSeries: Identifiable {
        let key: String
        let samples: [BestSample]
        var id: String { key }
    }

    // Scores as symbol-coded points per pool, each pool's running best as a
    // step line in the pool's colour. Colour and symbol scales share the
    // fixed per-key mapping, so the legend carries both.
    private var chart: some View {
        let chronological = filtered.sorted { $0.finishedAt < $1.finishedAt }
        let bests: [BestSeries] = visibleVariants.map { key in
            var best = 0
            let samples = chronological.filter { $0.variantKey == key }.map { record in
                best = max(best, record.score)
                return BestSample(date: record.finishedAt, best: best)
            }
            return BestSeries(key: key, samples: samples)
        }
        return Chart {
            ForEach(chronological) { record in
                PointMark(
                    x: .value("Date", record.finishedAt),
                    y: .value("Score", record.score)
                )
                .foregroundStyle(by: .value("Variant", record.variantKey))
                .symbol(by: .value("Variant", record.variantKey))
            }
            ForEach(bests) { series in
                ForEach(series.samples) { sample in
                    LineMark(
                        x: .value("Date", sample.date),
                        y: .value("Best", sample.best),
                        series: .value("Series", series.key)
                    )
                    .interpolationMethod(.stepEnd)
                    .foregroundStyle(by: .value("Variant", series.key))
                    .opacity(0.45)
                }
            }
        }
        .chartForegroundStyleScale(
            domain: visibleVariants,
            range: visibleVariants.map { VariantStyle.color(for: $0, scheme: colorScheme) }
        )
        .chartSymbolScale(
            domain: visibleVariants,
            range: visibleVariants.map(VariantStyle.chartSymbol(for:))
        )
        .chartLegend(visibleVariants.count > 1 ? .visible : .hidden)
    }
}
