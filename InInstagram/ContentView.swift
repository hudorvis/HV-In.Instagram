import SwiftUI
import UniformTypeIdentifiers

enum Page: String, CaseIterable, Identifiable {
    case download = "Download", history = "History"
    var id: String { rawValue }
}

struct ContentView: View {
    @EnvironmentObject private var access: Access
    @Environment(\.scenePhase) private var phase
    @StateObject private var media = MediaStore()
    @StateObject private var login = Connection()
    @State private var page = Page.download
    @State private var filter = Filter.all
    @State private var link = ""
    @State private var index = 0
    @State private var loadedLink = ""
    @State private var showOffer = false
    @State private var importing = false
    @State private var settings = false
    @State private var full = false
    @State private var clearing = false
    @FocusState private var typing: Bool
    @AppStorage("palette") private var palette = PaletteChoice.yellowGreen
    @AppStorage("awake") private var awake = false
    @AppStorage("files") private var toFiles = false

    private var visible: [Item] { media.items.filter { filter.includes($0.details.kind) } }
    private var records: [Record] { media.records.filter { filter.includes($0.details.kind) } }
    private var hasLinks: Bool { Connection.origin != nil }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > proxy.size.height && proxy.size.width > 610
            if wide {
                HStack(spacing: 22) {
                    ScrollView(showsIndicators: false) {
                        controls
                        actions.padding(.top, 14)
                    }.frame(width: min(365, proxy.size.width * 0.43))
                    content.frame(maxWidth: .infinity, maxHeight: .infinity)
                }.padding(.horizontal, 18).padding(.vertical, 6)
            } else {
                VStack(spacing: 12) {
                    controls
                    content.frame(maxWidth: .infinity, maxHeight: .infinity)
                    actions
                }.padding(.horizontal, 18).padding(.bottom, 10)
                    .frame(maxWidth: 690).frame(maxWidth: .infinity)
            }
        }
        .background(InTheme.background.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.18), value: page)
        .onChange(of: login.token) { old, new in
            if old != nil && new != old && !loadedLink.isEmpty {
                discardSelection()
            }
        }
        .onChange(of: filter) { _, _ in index = 0 }
        .onChange(of: awake, initial: true) { _, _ in updateSleep() }
        .onChange(of: phase) { _, _ in updateSleep() }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            if !access.status.allowed {
                discardSelection()
                login.disconnect()
            }
        }
        .sheet(isPresented: $showOffer) {
            TrialSheet()
        }
        .onChange(of: access.status) { _, status in
            if status != .ready { showOffer = false }
            if status == .ready {
                discardSelection()
                login.disconnect()
            }
        }
        .sheet(isPresented: $settings) {
            SettingsView(login: login, palette: $palette, awake: $awake, files: $toFiles)
                .presentationDetents([.large])
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image, .movie], allowsMultipleSelection: true) { result in
            if case .success(let files) = result, !files.isEmpty, access.status.allowed {
                index = 0
                filter = .all
                loadedLink = ""
                link = ""
                media.load(files: files)
            } else if case .failure = result {
                media.message = "Couldn’t open the selected files."
            }
        }
        .sheet(isPresented: $media.showExport, onDismiss: { media.exporting = [] }) {
            FileExport(urls: media.exporting) { count in
                media.showExport = false
                media.message = count > 0 ? "Exported to Files." : nil
            }
        }
        .fullScreenCover(isPresented: $full) {
            Gallery(items: visible, index: $index, full: $full, expanded: true)
                .background(Color.black.ignoresSafeArea()).padding(.bottom, 12)
        }
        .confirmationDialog("Clear Photos history?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Clear History", role: .destructive) { media.clearHistory() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Saved files stay in Photos. Duplicate detection will start again.") }
    }

    private func updateSleep() { UIApplication.shared.isIdleTimerDisabled = awake && phase == .active }

    private var controls: some View {
        VStack(spacing: 10) {
            BrandLogo().padding(.horizontal, 40).frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) {
                    Button { typing = false; settings = true } label: {
                        Image(systemName: "gearshape").font(.title3).foregroundStyle(.white.opacity(0.82)).frame(width: 44, height: 44)
                    }.accessibilityLabel("Settings")
                }
            SegmentedPill(options: Page.allCases, selection: $page, primary: true) { $0.rawValue }
                .disabled(media.busy)
            SegmentedPill(options: Filter.allCases, selection: $filter) { $0.rawValue }
            if page == .download && hasLinks {
                HStack {
                    Image(systemName: "link").foregroundStyle(.secondary)
                    TextField("Your Instagram post or Reel", text: Binding(get: { link }, set: editLink))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .keyboardType(.URL).submitLabel(.go).focused($typing).onSubmit { load() }
                    if !link.isEmpty {
                        Button(action: discardSelection) label: { Image(systemName: "xmark.circle.fill") }
                            .accessibilityLabel("Clear link").tint(Color.secondary)
                        Button("Load", action: load)
                    }
                }.padding(.horizontal, 15).frame(height: 48).font(.subheadline)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                    .disabled(media.busy)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if access.status == .ready {
            VStack(spacing: 14) {
                Ring(symbol: "photo.on.rectangle.angled", palette: palette)
                    .frame(maxWidth: 290, maxHeight: 290).padding(6)
                Button { presentOffer() } label: {
                    HStack {
                        Text("14 Days of Full Access").font(.headline)
                        Image(systemName: "chevron.right").font(.footnote.bold())
                    }.padding(.vertical, 6)
                }.buttonStyle(.bordered).buttonBorderShape(.capsule).tint(palette.left)
                    .accessibilityHint("View free trial and purchase options")
            }
        } else if page == .history { history }
        else if let progress = media.progress {
            VStack(spacing: 16) {
                ProgressView(progress).tint(palette.left)
                Button("Cancel") { media.stop() }
            }
        } else if !visible.isEmpty {
            Gallery(items: visible, index: $index, full: $full, expanded: false)
        } else if !media.items.isEmpty {
            ContentUnavailableView("No matching media", systemImage: "line.3.horizontal.decrease.circle",
                                   description: Text("Select All Media to see the whole selection."))
        } else {
            VStack(spacing: 14) {
                Ring(symbol: "photo.on.rectangle.angled", palette: palette)
                    .frame(maxWidth: 290, maxHeight: 290).padding(6)
                if hasLinks {
                    if login.token == nil {
                        Button("Connect Instagram") { settings = true }.tint(palette.left)
                    } else {
                        Text("Paste a link to one of your posts.").font(.subheadline)
                    }
                    Button("Import from Files", systemImage: "folder") { importing = true }.font(.subheadline).tint(Color.secondary)
                } else {
                    Text("Choose photos or videos from Files.").font(.subheadline).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 6)
        }
    }

    @ViewBuilder private var history: some View {
        if records.isEmpty {
            ContentUnavailableView("No saves to show", systemImage: "photo.stack",
                                   description: Text("Photos saves matching your filter appear here."))
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(records) { record in
                        HStack(spacing: 12) {
                            Group {
                                if let bytes = record.preview, let image = UIImage(data: bytes) {
                                    Image(uiImage: image).resizable().scaledToFit()
                                } else { Image(systemName: "film") }
                            }.frame(width: 65, height: 68).background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 5) {
                                Text(record.details.summary).font(.subheadline)
                                Text(record.details.info)
                                Text(record.date, format: .dateTime.day().month().year().hour().minute())
                                    .foregroundStyle(.secondary)
                            }.font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                            Spacer()
                            if let source = record.source {
                                Link(destination: source) { Image(systemName: "arrow.up.right.square").frame(width: 36, height: 44) }
                                    .accessibilityLabel("Open original post")
                            }
                        }.padding(10).background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
        }
    }

    private func presentOffer() {
        typing = false
        showOffer = true
    }

    private func discardSelection() {
        full = false
        index = 0
        loadedLink = ""
        link = ""
        media.clearPreview()
    }

    private func editLink(_ value: String) {
        guard !media.busy else { return }
        if value != loadedLink && (!media.items.isEmpty || !loadedLink.isEmpty) {
            discardSelection()
        }
        link = value
        media.message = nil
    }

    private func load() {
        typing = false
        guard !media.busy else { return }
        guard access.status.allowed else { presentOffer(); return }
        guard let post = PostLink(link) else {
            media.message = "Use a direct instagram.com/p/ or /reel/ link."
            return
        }
        guard let token = login.token else {
            settings = true
            media.message = "Connect your account, then tap Load."
            return
        }
        index = 0
        filter = .all
        loadedLink = post.url.absoluteString
        link = loadedLink
        media.load(link: post, token: token)
    }

    private func paste() {
        guard let pasted = UIPasteboard.general.string else {
            media.message = "Copy a post link first."
            return
        }
        editLink(pasted)
        load()
    }

    @ViewBuilder private var actions: some View {
        if page == .history && access.status == .ready {
            VStack {
                Button("Restore Purchases") { Task { await access.restore() } }.disabled(access.isBusy)
                if let message = access.message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }.padding(.vertical, 10)
        } else if page == .history {
            if let issue = media.historyIssue {
                Text(issue).font(.footnote).foregroundStyle(.secondary)
            }
            Button("Clear History", systemImage: "trash", role: .destructive) { clearing = true }
                .disabled(media.records.isEmpty).padding(.vertical, 10)
        } else {
            VStack(spacing: 9) {
                if let message = media.message {
                    Text(message).multilineTextAlignment(.center).font(.footnote).foregroundStyle(.secondary)
                }
                if access.status.allowed && !media.items.isEmpty {
                    HStack {
                        if hasLinks { Button("Files", systemImage: "folder") { importing = true } }
                        Spacer()
                        if visible.count > 1 {
                            Button("Save All (\(visible.count))") { save(visible) }.tint(palette.right)
                            Spacer()
                        }
                        Button("Clear", systemImage: "xmark", action: discardSelection)
                    }.font(.footnote).padding(.horizontal, 8)
                }
                HStack(spacing: 0) {
                    Button {
                        typing = false
                        guard access.status.allowed else { presentOffer(); return }
                        if hasLinks { paste() } else { importing = true }
                    } label: {
                        Label(hasLinks ? "Paste Link" : "Import", systemImage: hasLinks ? "clipboard" : "folder")
                            .foregroundStyle(palette.left).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                    }
                    Rectangle().fill(.white.opacity(0.16)).frame(width: 1, height: 26)
                    Button {
                        if visible.indices.contains(index) { save([visible[index]]) }
                    } label: {
                        Label(media.saving ? "Saving…" : (toFiles ? "Save to Files" : "Save"), systemImage: "arrow.down.to.line")
                            .foregroundStyle(palette.right).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                    }.disabled(!visible.indices.contains(index)).opacity(visible.indices.contains(index) ? 1 : 0.4)
                }.buttonStyle(.plain).font(.system(size: 15, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
                    .frame(height: 60).background(.white.opacity(0.055), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.14)))
            }.disabled(media.busy)
        }
    }

    private func save(_ items: [Item]) { media.save(items, toFiles: toFiles, access: access) }
}

struct TrialSheet: View {
    @EnvironmentObject var access: Access
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PurchaseView(expired: false)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
        .onChange(of: access.status) { _, status in
            if status != .ready { dismiss() }
        }
    }
}

struct SettingsView: View {
    @State private var showOffer = false
    @State private var privacy = false
    @ObservedObject var login: Connection
    @Binding var palette: PaletteChoice
    @Binding var awake: Bool
    @Binding var files: Bool
    @EnvironmentObject private var access: Access
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if Connection.origin != nil && access.status.allowed {
                    Section("Instagram") {
                        if login.token != nil {
                            Button("Disconnect", role: .destructive) { login.disconnect() }
                            .buttonStyle(.borderless)
                        } else if login.busy {
                            Button("Cancel Sign-in") { login.disconnect() }
                        } else {
                            Button("Connect Instagram") { login.connect() }
                        }
                        if let message = login.error { Text(message).foregroundStyle(.secondary) }
                        Text("Use a Business or Creator account for your own posts. The login service exchanges your sign-in code. The app keeps the temporary access token in memory for this session.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section("Preferences") {
                    SegmentedPill(options: PaletteChoice.allCases, selection: $palette, swatches: { ($0.left, $0.right) }) { $0.rawValue }
                    Toggle("Keep Screen Awake", isOn: $awake)
                    Picker("Save to", selection: $files) {
                        Text("Photos").tag(false)
                        Text("Files").tag(true)
                    }
                    LabeledContent("Quality", value: "Source file")
                    Text("The app preserves file data and orientation. History and duplicate detection cover the last 500 items saved to Photos from this installation.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Licence") {
                    if case .trial(let end) = access.status {
                        LabeledContent("Trial ends", value: end.formatted(date: .abbreviated, time: .shortened))
                        Text("\(max(0, Int(ceil(end.timeIntervalSinceNow / 86400)))) days remaining")
                        UnlockButton()
                    } else if access.status == .ready {
                        Button("14 Days of Full Access") { showOffer = true }
                            .sheet(isPresented: $showOffer) { TrialSheet() }
                        UnlockButton()
                    } else if access.status == .unlocked {
                        Label("Full access", systemImage: "checkmark.seal.fill").foregroundStyle(palette.right)
                    }
                    RestoreControls()
                }.disabled(access.isBusy)
                Section {
                    LabeledContent("In.Instagram", value: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "–"))")
                    Button("Privacy policy") { privacy = true }.sheet(isPresented: $privacy) { PrivacyView() }
                    LabeledContent("Hudor Visual", value: "v26.12.27.01")
                }
            }.navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }
    }
}
