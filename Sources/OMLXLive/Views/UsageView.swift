import SwiftUI
import LiveCore

struct UsageNumbers: View {
    let usage: Usage
    var compact = false
    var body: some View {
        HStack(spacing: 0) {
            column("请求数", Format.count(usage.totalRequests))
            if !compact {
                Divider()
                column("输入 Token", Format.count(usage.totalPromptTokens))
            }
            Divider()
            column("输出 Token", Format.count(usage.totalCompletionTokens))
            Divider()
            column("缓存命中率", Format.percent(usage.cacheRatio))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    private func column(_ label: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(label).font(.system(size: compact ? 11 : 12)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: compact ? 16 : 22, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.72)
        }.frame(maxWidth: .infinity)
    }
}

struct UsageView: View {
    let usage: Usage
    @State private var sort: Sort = .requests
    @State private var expanded = false
    enum Sort: String, CaseIterable, Identifiable {
        case requests = "请求数", output = "输出量", input = "输入量"
        var id: Self { self }
        func value(_ model: Usage.Model) -> Int {
            switch self {
            case .requests: model.requests
            case .output: model.completionTokens
            case .input: model.promptTokens
            }
        }
    }
    private struct Row {
        let name: String
        let count: Int
    }

    private var orderedRows: [Row] {
        var result: [Row] = []
        for (key, model) in usage.perModel {
            let value = sort.value(model)
            if value > 0 { result.append(Row(name: key, count: value)) }
        }
        return result.sorted { a, b in
            if a.count == b.count { return a.name < b.name }
            return a.count > b.count
        }
    }

    var body: some View {
        let rows = orderedRows
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("累计用量").font(.headline)
                Spacer()
                Text("来自 oMLX · 全部模型").font(.caption).foregroundStyle(.secondary)
            }
            UsageNumbers(usage: usage).padding(.vertical, 17).surface()
            if let highest = rows.first?.count {
                HStack {
                    Text("模型用量").font(.headline)
                    Spacer()
                    Picker("按用量排序", selection: $sort) {
                        ForEach(Sort.allCases) { sort in Text(sort.rawValue).tag(sort) }
                    }.labelsHidden().pickerStyle(.segmented).fixedSize().controlSize(.small)
                }.padding(.top, 5)
                VStack(spacing: 13) {
                    ForEach(rows.prefix(expanded ? rows.count : 6), id: \.name) { row in
                        HStack(spacing: 16) {
                            Text(row.name)
                                .lineLimit(1).truncationMode(.middle)
                                .frame(width: 246, alignment: .leading)
                                .help(row.name)
                            GeometryReader { geo in
                                Capsule().fill(.primary.opacity(0.055))
                                    .overlay(alignment: .leading) {
                                        Capsule()
                                            .fill(LinearGradient(colors: [.mintInk, .teal], startPoint: .leading, endPoint: .trailing))
                                            .frame(width: max(3, geo.size.width * CGFloat(row.count) / CGFloat(highest)))
                                    }
                            }
                            .frame(height: 7)
                            Text(Format.count(row.count)).monospacedDigit().frame(width: 93, alignment: .trailing)
                        }.font(.system(size: 12.5))
                    }
                }
                if rows.count > 6 {
                    Button(expanded ? "收起" : "查看全部 \(rows.count) 个模型") { expanded.toggle() }
                        .buttonStyle(.link).font(.system(size: 12)).foregroundStyle(Color.mintInk)
                        .padding(.top, 2)
                }
            }
        }
    }
}
