import SwiftUI

struct ClipPanelView: View {
    static let size = CGSize(width: 780, height: 480)
    @Bindable var model: ClipPanelModel
    var controller: ClipboardController?
    @FocusState private var searching: Bool
    private var history: ClipHistory { .shared }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .medium)).foregroundStyle(.secondary)
                TextField("Search your clipboard", text: $model.query).textFieldStyle(.plain).font(.system(size: 21)).focused($searching)
                if let until = history.pausedUntil { Text("Paused until \(until.formatted(date: .omitted, time: .shortened))").font(.system(size: 12)).foregroundStyle(Color.sill) }
            }
            .padding(.horizontal, 22).frame(height: 60)

            HStack(spacing: 6) {
                pill("All", nil)
                ForEach(ClipKind.allCases, id: \.self) { pill($0.title, $0) }
                Spacer()
            }
            .padding(.horizontal, 18).padding(.bottom, 10)
            Divider().opacity(0.6)

            let list = model.shown
            HStack(spacing: 0) {
                if list.isEmpty {
                    Empty(symbol: "doc.on.clipboard", title: history.items.isEmpty ? "Nothing copied yet" : "No copy matches",
                          detail: history.items.isEmpty ? "Copy something in any app and it shows up here." : "Try fewer letters, or another kind.").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { scroll in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(list.enumerated()), id: \.element.id) { i, item in
                                    ClipRow(item: item, number: i < 9 ? i + 1 : nil, selected: model.selected == item.id, picked: model.picked.contains(item.id)).id(item.id)
                                        .onTapGesture(count: 2) { controller?.paste(item) }
                                        .simultaneousGesture(TapGesture().modifiers(.command).onEnded {
                                            if model.picked.isEmpty, let s = model.selected { model.picked.insert(s) }
                                            model.picked.formSymmetricDifference([item.id])
                                        })
                                        .simultaneousGesture(TapGesture().onEnded { if !NSEvent.modifierFlags.contains(.command) { model.picked = [] }; model.selected = item.id })
                                        .onDrag { provider(item) }
                                }
                            }
                            .padding(8)
                        }
                        .onChange(of: model.selected) { _, id in if let id { scroll.scrollTo(id) } }
                    }
                    .frame(width: 330)
                    Divider().opacity(0.6)
                    ClipPreview(model: model, controller: controller).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider().opacity(0.6)
            HStack(spacing: 16) {
                hint("↩", model.picked.count > 1 ? "Paste \(model.picked.count) joined" : "Paste"); hint("⇧↩", "Plain text"); hint("⌘K", "Change"); hint("⌘P", "Pin"); hint("⌘⌫", "Forget")
                Spacer()
                if !history.saves { Button(history.isAsking ? "Waiting for your password" : "Unlock saved copies…") { history.unlock() }.buttonStyle(.plain).foregroundStyle(Color.sill).disabled(history.isAsking) }
            }
            .font(.system(size: 11)).padding(.horizontal, 20).frame(height: 36)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .shadow(color: .black.opacity(0.28), radius: 30, y: 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { searching = true }
    }

    private func pill(_ title: String, _ kind: ClipKind?) -> some View {
        let on = model.kind == kind
        return Button(title) { model.kind = kind }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).padding(.horizontal, 11).padding(.vertical, 5)
            .foregroundStyle(on ? AnyShapeStyle(Color.black) : AnyShapeStyle(.primary)).background(on ? AnyShapeStyle(Color.sill) : AnyShapeStyle(.primary.opacity(0.08)), in: .capsule).contentShape(.capsule)
    }

    private func hint(_ key: String, _ what: String) -> some View {
        HStack(spacing: 4) { Text(key).fontWeight(.semibold); Text(what).foregroundStyle(.secondary) }
    }

    private func provider(_ item: ClipItem) -> NSItemProvider {
        switch item.kind {
        case .file: item.files.first.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider()
        case .image: ClipHistory.shared.picture(item).map { NSItemProvider(object: $0) } ?? NSItemProvider()
        default: NSItemProvider(object: item.text as NSString)
        }
    }
}

private struct ClipRow: View {
    var item: ClipItem
    var number: Int?
    var selected: Bool
    var picked: Bool
    var body: some View {
        HStack(spacing: 10) {
            Group {
                if item.kind == .color, let c = NSColor(hex: item.text) { Circle().fill(Color(nsColor: c)).padding(5) }
                else if item.kind == .image, let p = ClipHistory.shared.picture(item) { Image(nsImage: p).resizable().aspectRatio(contentMode: .fill).frame(width: 28, height: 28).clipShape(.rect(cornerRadius: 6)) }
                else { Image(systemName: item.kind.symbol).font(.system(size: 13)).foregroundStyle(.secondary) }
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: 13)).lineLimit(1).blur(radius: item.secret ? 5 : 0)
                Text([item.appName, item.date.formatted(.relative(presentation: .named))].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if item.pinned { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(Color.sill) }
            if picked { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.sill) } else if let number { Text("⌘\(number)").font(.system(size: 11)).foregroundStyle(.tertiary) }
        }
        .padding(.horizontal, 10).padding(.vertical, 6).background(.primary.opacity(selected ? 0.12 : 0), in: .rect(cornerRadius: 12)).contentShape(.rect)
    }
}

/// A copy at thumbnail size, for the island.
struct ClipThumb: View {
    var item: ClipItem
    var body: some View {
        switch item.kind {
        case .color: Color(nsColor: NSColor(hex: item.text) ?? .gray).clipShape(.rect(cornerRadius: 12)).overlay { Text(item.text).font(.system(size: 11, weight: .semibold)).padding(4).background(.black.opacity(0.35), in: .capsule) }
        case .image: if let p = ClipHistory.shared.picture(item) { Image(nsImage: p).resizable().aspectRatio(contentMode: .fit).padding(6) }
        case .file: Image(nsImage: NSWorkspace.shared.trueIcon(item.files.first?.path ?? "/")).resizable().frame(width: 40, height: 40)
        default: Text(item.text.trimmingCharacters(in: .whitespacesAndNewlines)).font(.system(size: 10, design: item.kind == .code ? .monospaced : .default)).lineLimit(5).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(9)
        }
    }
}

private struct ClipPreview: View {
    @Bindable var model: ClipPanelModel
    var controller: ClipboardController?
    var body: some View {
        if model.changing { changes } else if let item = model.current { preview(item) }
    }

    private var changes: some View {
        let list = model.changes
        return VStack(alignment: .leading, spacing: 0) {
            if list.isEmpty { Text("Nothing to change in this one.").font(.system(size: 13)).foregroundStyle(.secondary).padding(20) }
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(list.enumerated()), id: \.offset) { i, c in
                            Text(c.0.name).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 7)
                                .background(.primary.opacity(i == model.changeIndex ? 0.12 : 0), in: .rect(cornerRadius: 10)).contentShape(.rect).id(i)
                                .onTapGesture { model.changeIndex = i }
                        }
                    }
                    .padding(8)
                }
                .onChange(of: model.changeIndex) { _, i in scroll.scrollTo(i) }
            }
            if list.indices.contains(model.changeIndex) {
                Divider().opacity(0.6)
                ScrollView { Text(list[model.changeIndex].1.prefix(3000)).font(.system(size: 12, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding(16) }.frame(height: 130)
            }
        }
    }

    @ViewBuilder private func preview(_ item: ClipItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if item.secret {
                VStack(spacing: 10) {
                    Image(systemName: "eye.slash").font(.system(size: 26)).foregroundStyle(.secondary)
                    Text("This looks private").font(.system(size: 14, weight: .semibold))
                    Text("Sill forgets it ten minutes after you copied it and never saves it.").font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Show and Keep") { ClipHistory.shared.reveal(item.id) }.buttonStyle(.glass)
                }
                .frame(maxWidth: 240).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                switch item.kind {
                case .image:
                    if let p = ClipHistory.shared.picture(item) { Image(nsImage: p).resizable().aspectRatio(contentMode: .fit).clipShape(.rect(cornerRadius: 10)).padding(18).frame(maxWidth: .infinity, maxHeight: .infinity) }
                case .color: ColorPreview(hex: item.text)
                case .file:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(item.files, id: \.self) { f in
                                HStack { Image(nsImage: NSWorkspace.shared.trueIcon(f.path)).resizable().frame(width: 40, height: 40); VStack(alignment: .leading) { Text(f.lastPathComponent).font(.system(size: 13, weight: .medium)); Text(f.deletingLastPathComponent().path).font(.system(size: 11)).foregroundStyle(.secondary) } }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    }
                case .link: linkPreview(item.text)
                default:
                    ScrollView {
                        Text(item.text.prefix(8000)).font(.system(size: item.kind == .code ? 12 : 14, design: item.kind == .code ? .monospaced : .default)).textSelection(.enabled)
                            .lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    }
                }
            }
            if item.kind == .text || item.kind == .code, !item.secret {
                Text("\(item.text.count) characters, \(item.text.split(whereSeparator: \.isWhitespace).count) words").font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.bottom, 12)
            }
        }
    }

    private func linkPreview(_ s: String) -> some View {
        let clean = Transform.cleanLink(s)
        return VStack(alignment: .leading, spacing: 12) {
            Text(URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines))?.host() ?? "Link").font(.system(size: 20, weight: .semibold))
            Text(s).font(.system(size: 13)).foregroundStyle(.secondary).textSelection(.enabled)
            if let clean {
                Text("Without tracking").font(.system(size: 12, weight: .semibold)).padding(.top, 6)
                Text(clean).font(.system(size: 13)).textSelection(.enabled)
                Button("Paste Without Tracking") { controller?.paste(text: clean) }.buttonStyle(.glass)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
    }
}

private struct ColorPreview: View {
    var hex: String
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            RoundedRectangle(cornerRadius: 16).fill(Color(nsColor: NSColor(hex: hex) ?? .gray)).frame(height: 130)
            ForEach([hex.uppercased(), Transform.color(hex) { "rgb(\($0.r), \($0.g), \($0.b))" }, Transform.color(hex, Transform.hsl), Transform.color(hex, Transform.oklch)].compactMap { $0 }, id: \.self) { v in
                Button { ClipHistory.shared.copyText(v) } label: { HStack { Text(v).font(.system(size: 13, design: .monospaced)); Spacer(); Image(systemName: "doc.on.doc").foregroundStyle(.secondary) }.contentShape(.rect) }.buttonStyle(.plain).help("Copy")
            }
            Spacer()
        }
        .padding(20)
    }
}
