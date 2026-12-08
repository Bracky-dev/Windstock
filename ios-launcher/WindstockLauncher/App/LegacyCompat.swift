import SwiftUI
import UIKit
import Combine
import UniformTypeIdentifiers

// Stand-ins for SwiftUI/Foundation APIs newer than iOS 13, so one source tree builds both
// the normal launcher (iOS 16+, Xcode) and the legacy one (iOS 13-15,
// tools/build_legacy_binary.sh). Each wrapper uses the real API when the phone has it,
// so the iOS 16+ launcher looks and behaves exactly as before.

// MARK: - Navigation

struct WSNavStack<Content: View>: View {
    private let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        if #available(iOS 16, *) {
            NavigationStack { content }
        } else {
            NavigationView { content }.navigationViewStyle(StackNavigationViewStyle())
        }
    }
}

extension View {
    @ViewBuilder func wsTitle(_ title: Text) -> some View {
        if #available(iOS 14, *) { navigationTitle(title) } else { navigationBarTitle(title) }
    }
    func wsTitle(_ key: LocalizedStringKey) -> some View { wsTitle(Text(key)) }
    func wsTitle<S: StringProtocol>(_ s: S) -> some View { wsTitle(Text(s)) }

    @ViewBuilder func wsTitleMode(_ mode: NavigationBarItem.TitleDisplayMode) -> some View {
        if #available(iOS 14, *) { navigationBarTitleDisplayMode(mode) } else { self }
    }

    @ViewBuilder func wsHideNavBar() -> some View {
        if #available(iOS 16, *) { toolbar(.hidden, for: .navigationBar) } else { navigationBarHidden(true) }
    }

    /// toolbar { ToolbarItem(.cancellationAction) / (.confirmationAction) } on 14+,
    /// navigationBarItems on 13.
    @ViewBuilder func wsNavButtons<L: View, T: View>(@ViewBuilder leading: () -> L,
                                                    @ViewBuilder trailing: () -> T) -> some View {
        let l = leading(), t = trailing()
        if #available(iOS 14, *) {
            toolbar {
                ToolbarItem(placement: .cancellationAction) { l }
                ToolbarItem(placement: .confirmationAction) { t }
            }
        } else {
            navigationBarItems(leading: l, trailing: t)
        }
    }
    func wsNavButtons<T: View>(@ViewBuilder trailing: () -> T) -> some View {
        wsNavButtons(leading: { EmptyView() }, trailing: trailing)
    }
}

// MARK: - Content views

struct WSLabeledContent<Content: View>: View {
    private let title: Text
    private let content: Content
    init(_ key: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        title = Text(key); self.content = content()
    }
    init<S: StringProtocol>(_ s: S, @ViewBuilder content: () -> Content) {
        title = Text(s); self.content = content()
    }
    var body: some View {
        if #available(iOS 16, *) {
            LabeledContent { content } label: { title }
        } else {
            HStack {
                title
                Spacer()
                content.foregroundColor(.secondary).multilineTextAlignment(.trailing)
            }
        }
    }
}

extension WSLabeledContent where Content == Text {
    init<V: StringProtocol>(_ key: LocalizedStringKey, value: V) {
        self.init(key) { Text(value) }
    }
    init<S: StringProtocol, V: StringProtocol>(_ s: S, value: V) {
        self.init(s) { Text(value) }
    }
}

struct WSLabel: View {
    private let title: Text
    private let systemImage: String
    init(_ key: LocalizedStringKey, systemImage: String) { title = Text(key); self.systemImage = systemImage }
    init<S: StringProtocol>(_ s: S, systemImage: String) { title = Text(s); self.systemImage = systemImage }
    var body: some View {
        if #available(iOS 14, *) {
            Label { title } icon: { Image(systemName: systemImage) }
        } else {
            HStack(spacing: 8) { Image(systemName: systemImage); title }
        }
    }
}

extension View {
    @ViewBuilder func wsTitleAndIcon() -> some View {
        if #available(iOS 14.5, *) { labelStyle(.titleAndIcon) } else { self }
    }
}

struct WSProgress: View {
    private let value: Double?
    private let total: Double
    init() { value = nil; total = 1 }
    init<V: BinaryFloatingPoint>(value: V, total: V = 1) { self.value = Double(value); self.total = Double(total) }
    var body: some View {
        if #available(iOS 14, *) {
            if let value { ProgressView(value: value, total: total) } else { ProgressView() }
        } else if let value {
            WSLinearBar(fraction: total > 0 ? min(1, max(0, value / total)) : 0)
        } else {
            WSSpinner()
        }
    }
}

private struct WSLinearBar: View {
    let fraction: Double
    @Environment(\.wsTint) private var tint
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.25))
                Capsule().fill(tint ?? Color.accentColor).frame(width: g.size.width * CGFloat(fraction))
            }
        }
        .frame(height: 4)
    }
}

private struct WSSpinner: UIViewRepresentable {
    func makeUIView(context: Context) -> UIActivityIndicatorView {
        let v = UIActivityIndicatorView(style: .medium)
        v.startAnimating()
        return v
    }
    func updateUIView(_ v: UIActivityIndicatorView, context: Context) {}
}

private struct WSTintKey: EnvironmentKey { static let defaultValue: Color? = nil }
extension EnvironmentValues {
    var wsTint: Color? {
        get { self[WSTintKey.self] }
        set { self[WSTintKey.self] = newValue }
    }
}

struct WSLink<Label: View>: View {
    private let url: URL
    private let label: Label
    init(destination: URL, @ViewBuilder label: () -> Label) { url = destination; self.label = label() }
    var body: some View {
        if #available(iOS 14, *) {
            Link(destination: url) { label }
        } else {
            Button(action: { UIApplication.shared.open(url) }) { label }
        }
    }
}

extension WSLink where Label == Text {
    init(_ key: LocalizedStringKey, destination: URL) { self.init(destination: destination) { Text(key) } }
    init<S: StringProtocol>(_ s: S, destination: URL) { self.init(destination: destination) { Text(s) } }
}

/// ShareLink on 16+, a button that opens the share sheet below.
struct WSShareLink<Label: View>: View {
    private let item: Any
    private let subject: Text?
    private let message: Text?
    private let label: Label
    private let shareLink: AnyView?

    init(item: URL, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> Label) {
        self.item = item; self.subject = subject; self.message = message
        let l = label()
        self.label = l
        if #available(iOS 16, *) {
            shareLink = AnyView(ShareLink(item: item, subject: subject, message: message) { l })
        } else {
            shareLink = nil
        }
    }

    var body: some View {
        if let shareLink {
            shareLink
        } else {
            Button(action: present) { label }
        }
    }

    private func present() {
        var items: [Any] = [item]
        if message != nil, let url = item as? URL { items = [url] }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        WSPresenter.present(vc)
    }
}

enum WSPresenter {
    static func top() -> UIViewController? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
        var vc = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
        while let p = vc?.presentedViewController { vc = p }
        return vc
    }
    static func present(_ vc: UIViewController) {
        guard let top = top() else { return }
        if let pop = vc.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        }
        top.present(vc, animated: true)
    }
}

/// UITextView-backed TextEditor for iOS 13.
struct WSTextEditor: View {
    @Binding var text: String
    init(text: Binding<String>) { _text = text }
    var body: some View {
        if #available(iOS 14, *) { TextEditor(text: $text) } else { WSTextViewRep(text: $text) }
    }
}

private struct WSTextViewRep: UIViewRepresentable {
    @Binding var text: String
    func makeCoordinator() -> Coord { Coord(text: $text) }
    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.font = .preferredFont(forTextStyle: .body)
        v.backgroundColor = .clear
        v.delegate = context.coordinator
        return v
    }
    func updateUIView(_ v: UITextView, context: Context) { if v.text != text { v.text = text } }
    final class Coord: NSObject, UITextViewDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func textViewDidChange(_ v: UITextView) { text.wrappedValue = v.text }
    }
}

/// Re-renders its content once a minute (TimelineView(.everyMinute) on any iOS).
struct WSEveryMinute<Content: View>: View {
    @State private var now = Date()
    private let timer = Timer.publish(every: 15, on: .main, in: .common).autoconnect()
    private let content: (Date) -> Content
    init(@ViewBuilder content: @escaping (Date) -> Content) { self.content = content }
    var body: some View {
        content(now).onReceive(timer) { d in
            let cal = Calendar.autoupdatingCurrent
            if cal.component(.minute, from: d) != cal.component(.minute, from: now) { now = d }
        }
    }
}

// MARK: - Modifiers

extension View {
    @ViewBuilder func wsTint(_ c: Color) -> some View {
        if #available(iOS 15, *) { tint(c) } else { accentColor(c).environment(\.wsTint, c) }
    }

    @ViewBuilder func wsOverlay<V: View>(alignment: Alignment = .center,
                                         @ViewBuilder _ content: () -> V) -> some View {
        if #available(iOS 15, *) { overlay(alignment: alignment, content: content) }
        else { overlay(content(), alignment: alignment) }
    }

    @ViewBuilder func wsBackground<V: View>(alignment: Alignment = .center,
                                            @ViewBuilder _ content: () -> V) -> some View {
        if #available(iOS 15, *) { background(alignment: alignment, content: content) }
        else { background(content(), alignment: alignment) }
    }

    @ViewBuilder func wsMonospacedDigit() -> some View {
        if #available(iOS 15, *) { monospacedDigit() } else { self }
    }

    @ViewBuilder func wsTextSelectable() -> some View {
        if #available(iOS 15, *) { textSelection(.enabled) } else { self }
    }

    @ViewBuilder func wsOnSubmit(_ action: @escaping () -> Void) -> some View {
        if #available(iOS 15, *) { onSubmit(action) } else { self }
    }

    @ViewBuilder func wsTask(_ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        if #available(iOS 15, *) { task(action) } else { onAppear { Task { await action() } } }
    }

    @ViewBuilder func wsRefreshable(_ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        if #available(iOS 15, *) { refreshable(action: action) } else { self }
    }

    func wsOnChange<V: Equatable>(of value: V, perform action: @escaping (V) -> Void) -> some View {
        modifier(WSOnChange(value: value, action: action))
    }

    @ViewBuilder func wsBordered() -> some View {
        if #available(iOS 15, *) { buttonStyle(.bordered) } else { buttonStyle(WSBorderedStyle(prominent: false)) }
    }
    @ViewBuilder func wsBorderedProminent() -> some View {
        if #available(iOS 15, *) { buttonStyle(.borderedProminent) } else { buttonStyle(WSBorderedStyle(prominent: true)) }
    }

    func wsA11yLabel<S: StringProtocol>(_ s: S) -> some View { accessibility(label: Text(s)) }
    func wsA11yValue<S: StringProtocol>(_ s: S) -> some View { accessibility(value: Text(s)) }
    func wsA11yHint<S: StringProtocol>(_ s: S) -> some View { accessibility(hint: Text(s)) }
    func wsA11yHidden(_ hidden: Bool) -> some View { accessibility(hidden: hidden) }
    func wsA11yTraits(_ t: AccessibilityTraits) -> some View { accessibility(addTraits: t) }

    /// confirmationDialog with one action button on 15+, an action sheet below.
    @ViewBuilder func wsConfirm(_ title: String, isPresented: Binding<Bool>, button: String,
                                destructive: Bool, message: String,
                                action: @escaping () -> Void) -> some View {
        if #available(iOS 15, *) {
            confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible) {
                Button(button, role: destructive ? .destructive : nil, action: action)
            } message: {
                Text(message)
            }
        } else {
            actionSheet(isPresented: isPresented) {
                ActionSheet(title: Text(title), message: Text(message), buttons: [
                    destructive ? .destructive(Text(button), action: action) : .default(Text(button), action: action),
                    .cancel(),
                ])
            }
        }
    }

    /// File picker. `types` are UTIs ("public.data") or extensions prefixed with "." (".ipa").
    /// Below iOS 14 a UIKit picker is presented over everything, so several importers in one
    /// list cannot fight over one sheet.
    @ViewBuilder func wsFileImporter(isPresented: Binding<Bool>, types: [String],
                                     onCompletion: @escaping (Result<URL, Error>) -> Void) -> some View {
        if #available(iOS 14, *) {
            fileImporter(isPresented: isPresented, allowedContentTypes: WSFileTypes.utTypes(types),
                         onCompletion: onCompletion)
        } else {
            wsOnChange(of: isPresented.wrappedValue) { open in
                guard open else { return }
                WSDocumentPicker.present(types: types, multiple: false) { urls in
                    isPresented.wrappedValue = false
                    if let url = urls.first { onCompletion(.success(url)) }
                }
            }
        }
    }

    @ViewBuilder func wsFileImporter(isPresented: Binding<Bool>, types: [String], multiple: Bool = false,
                                     onCompletion: @escaping (Result<[URL], Error>) -> Void) -> some View {
        if #available(iOS 14, *) {
            fileImporter(isPresented: isPresented, allowedContentTypes: WSFileTypes.utTypes(types),
                         allowsMultipleSelection: multiple, onCompletion: onCompletion)
        } else {
            wsOnChange(of: isPresented.wrappedValue) { open in
                guard open else { return }
                WSDocumentPicker.present(types: types, multiple: multiple) { urls in
                    isPresented.wrappedValue = false
                    if !urls.isEmpty { onCompletion(.success(urls)) }
                }
            }
        }
    }

    /// Alert with a password field: SwiftUI's on 15+, a UIAlertController below.
    @ViewBuilder func wsPasswordAlert(_ title: String, isPresented: Binding<Bool>, password: Binding<String>,
                                      message: String, confirm: String,
                                      onConfirm: @escaping () -> Void,
                                      onCancel: @escaping () -> Void) -> some View {
        if #available(iOS 15, *) {
            alert(title, isPresented: isPresented) {
                SecureField("Password", text: password)
                Button(confirm, action: onConfirm)
                Button("Cancel", role: .cancel, action: onCancel)
            } message: {
                Text(message)
            }
        } else {
            wsOnChange(of: isPresented.wrappedValue) { open in
                guard open else { return }
                let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
                a.addTextField { f in f.isSecureTextEntry = true; f.placeholder = "Password" }
                a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
                    isPresented.wrappedValue = false
                    onCancel()
                })
                a.addAction(UIAlertAction(title: confirm, style: .default) { _ in
                    password.wrappedValue = a.textFields?.first?.text ?? ""
                    isPresented.wrappedValue = false
                    onConfirm()
                })
                WSPresenter.present(a)
            }
        }
    }
}

private struct WSOnChange<V: Equatable>: ViewModifier {
    let value: V
    let action: (V) -> Void
    @State private var last: V?
    func body(content: Content) -> some View {
        if #available(iOS 14, *) {
            content.onChange(of: value, perform: action)
        } else {
            content
                .onAppear { last = value }
                .onReceive([value].publisher.first()) { v in
                    guard let old = last else { last = v; return }
                    if old != v { last = v; action(v) }
                }
        }
    }
}

struct WSBorderedStyle: ButtonStyle {
    let prominent: Bool
    @Environment(\.wsTint) private var tint
    func makeBody(configuration: Configuration) -> some View {
        let c = tint ?? Color.accentColor
        return configuration.label
            .font(Font.body.weight(prominent ? .semibold : .regular))
            .padding(.horizontal, 12).padding(.vertical, 7)
            .foregroundColor(prominent ? .white : c)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(prominent ? c : c.opacity(0.15)))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

enum WSRole { case destructive, cancel }

extension Button where Label == Text {
    init(_ key: LocalizedStringKey, wsRole: WSRole?, action: @escaping () -> Void) {
        if #available(iOS 15, *) {
            self.init(key, role: wsRole.map { $0 == .destructive ? ButtonRole.destructive : .cancel },
                      action: action)
        } else {
            self.init(key, action: action)
        }
    }
}

extension Button {
    init(wsRole: WSRole?, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        if #available(iOS 15, *) {
            self.init(role: wsRole.map { $0 == .destructive ? ButtonRole.destructive : .cancel },
                      action: action, label: label)
        } else {
            self.init(action: action, label: label)
        }
    }
}

// MARK: - Files

enum WSFileTypes {
    @available(iOS 14, *)
    static func utTypes(_ types: [String]) -> [UTType] {
        types.map { t in
            t.hasPrefix(".") ? (UTType(filenameExtension: String(t.dropFirst())) ?? .data)
                             : (UTType(t) ?? .data)
        }
    }
    /// UTIs for the iOS 13 picker: extensions have no static UTI, so they widen to public.data.
    static func utis(_ types: [String]) -> [String] {
        Array(Set(types.map { $0.hasPrefix(".") ? "public.data" : $0 }))
    }
}

final class WSDocumentPicker: NSObject, UIDocumentPickerDelegate {
    private static var current: WSDocumentPicker?
    private let done: ([URL]) -> Void
    private init(_ done: @escaping ([URL]) -> Void) { self.done = done }

    /// A copying ("import") picker on any iOS.
    static func make(types: [String]) -> UIDocumentPickerViewController {
        if #available(iOS 14, *) {
            return UIDocumentPickerViewController(forOpeningContentTypes: WSFileTypes.utTypes(types), asCopy: true)
        }
        return UIDocumentPickerViewController(documentTypes: WSFileTypes.utis(types), in: .import)
    }

    static func present(types: [String], multiple: Bool, done: @escaping ([URL]) -> Void) {
        let picker = make(types: types)
        let me = WSDocumentPicker(done)
        picker.delegate = me
        picker.allowsMultipleSelection = multiple
        current = me
        WSPresenter.present(picker)
    }

    func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        done(urls); Self.current = nil
    }
    func documentPickerWasCancelled(_ c: UIDocumentPickerViewController) {
        done([]); Self.current = nil
    }
}

extension FileHandle {
    /// read(upToCount:) for iOS 13.0-13.3: nil at end of file.
    func wsRead(upToCount n: Int) -> Data? {
        if #available(iOS 13.4, *) { return try? read(upToCount: n) }
        let d = readData(ofLength: n)
        return d.isEmpty ? nil : d
    }
    func wsSeekToEnd() -> UInt64 {
        if #available(iOS 13.4, *) { return (try? seekToEnd()) ?? 0 }
        return seekToEndOfFile()
    }
    func wsReadToEnd() -> Data? {
        if #available(iOS 13.4, *) { return try? readToEnd() }
        return readDataToEndOfFile()
    }
}

// MARK: - Misc

extension Font {
    static var wsTitle3: Font {
        if #available(iOS 14, *) { return .title3 }
        return .system(size: 20)
    }
    static var wsCaption2: Font {
        if #available(iOS 14, *) { return .caption2 }
        return .system(size: 11)
    }
}

extension Locale {
    var wsRegionCode: String? {
        if #available(iOS 16, *) { return region?.identifier }
        return regionCode
    }
}

enum WSFormat {
    static func number<N: BinaryInteger>(_ n: N) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: Int64(n))) ?? "\(n)"
    }
    static func mediumDate(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f.string(from: d)
    }
    /// "3 Dec" in the phone's locale, like .dateTime.day().month(.abbreviated).
    static func dayMonth(_ d: Date) -> String {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("dMMM")
        return f.string(from: d)
    }
}

/// @AppStorage for iOS 13: UserDefaults-backed, read once per view identity.
@propertyWrapper
struct WSAppStorage<Value>: DynamicProperty {
    @State private var value: Value
    private let key: String
    init(wrappedValue: Value, _ key: String) {
        self.key = key
        _value = State(initialValue: (UserDefaults.standard.object(forKey: key) as? Value) ?? wrappedValue)
    }
    var wrappedValue: Value {
        get { value }
        nonmutating set { value = newValue; UserDefaults.standard.set(newValue, forKey: key) }
    }
    var projectedValue: Binding<Value> {
        Binding(get: { wrappedValue }, set: { wrappedValue = $0 })
    }
}

/// Dismiss for any iOS (Environment(\.dismiss) is 15+).
struct WSDismiss {
    let presentation: Binding<PresentationMode>
    func callAsFunction() { presentation.wrappedValue.dismiss() }
}

/// Async URLSession calls for iOS 13-14.
extension URLSession {
    func wsData(from url: URL) async throws -> (Data, URLResponse) {
        try await wsData(for: URLRequest(url: url))
    }
    func wsData(for request: URLRequest) async throws -> (Data, URLResponse) {
        if #available(iOS 15, *) { return try await data(for: request) }
        return try await withCheckedThrowingContinuation { cont in
            dataTask(with: request) { d, r, e in
                if let d, let r { cont.resume(returning: (d, r)) }
                else { cont.resume(throwing: e ?? URLError(.badServerResponse)) }
            }.resume()
        }
    }
}

// MARK: - Menus and fields

struct WSMenuItem {
    let title: String
    let destructive: Bool
    let action: () -> Void
    init(_ title: String, destructive: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.destructive = destructive; self.action = action
    }
}

/// Menu on 14+, an action sheet below.
struct WSMenu<Label: View>: View {
    let items: [WSMenuItem]
    let label: Label
    @State private var showing = false
    init(items: [WSMenuItem], @ViewBuilder label: () -> Label) { self.items = items; self.label = label() }
    var body: some View {
        if #available(iOS 14, *) {
            Menu {
                ForEach(items.indices, id: \.self) { i in
                    Button(LocalizedStringKey(items[i].title), wsRole: items[i].destructive ? .destructive : nil,
                           action: items[i].action)
                }
            } label: { label }
        } else {
            Button(action: { showing = true }) { label }
                .actionSheet(isPresented: $showing) {
                    ActionSheet(title: Text(""), buttons: items.map { item in
                        item.destructive ? .destructive(Text(item.title), action: item.action)
                                         : .default(Text(item.title), action: item.action)
                    } + [.cancel()])
                }
        }
    }
}

/// TextField(value:format: .number) on 15+, a NumberFormatter field below.
struct WSNumberField: View {
    private let title: String
    @Binding private var value: Double
    private let integer: Bool
    private let grouping: Bool
    init(_ title: String, value: Binding<Double>, integer: Bool = false, grouping: Bool = true) {
        self.title = title; _value = value; self.integer = integer; self.grouping = grouping
    }
    var body: some View {
        if #available(iOS 15, *) {
            if integer {
                TextField(title, value: Binding(get: { Int(value) }, set: { value = Double($0) }),
                          format: grouping ? .number : .number.grouping(.never))
            } else {
                TextField(title, value: $value, format: grouping ? .number : .number.grouping(.never))
            }
        } else {
            TextField(title, value: $value, formatter: formatter)
        }
    }
    private var formatter: NumberFormatter {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = grouping
        f.maximumFractionDigits = integer ? 0 : 6
        return f
    }
}

/// The dev-menu easter egg for phones without TimelineView/Canvas (iOS 13-14).
struct ChaosLiteView: View {
    @State private var hue = 0.0
    private let tick = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()
    var body: some View {
        ZStack {
            Color(hue: hue, saturation: 0.85, brightness: 1).opacity(0.28).edgesIgnoringSafeArea(.all)
            VStack(spacing: 6) {
                Text("WINDSTOCK")
                    .font(.system(size: 46, weight: .black, design: .rounded))
                    .foregroundColor(Color(hue: (hue + 0.5).truncatingRemainder(dividingBy: 1),
                                           saturation: 0.9, brightness: 1))
                    .shadow(color: Color.black.opacity(0.6), radius: 6)
                Text("BOOM!")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
            }
        }
        .onReceive(tick) { _ in hue = (hue + 0.0125).truncatingRemainder(dividingBy: 1) }
    }
}
