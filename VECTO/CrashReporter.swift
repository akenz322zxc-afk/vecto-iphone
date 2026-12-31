import Foundation
import MetricKit
import SwiftUI
import UIKit
import Darwin

/// In-app crash capture for personal device builds. Reports stay on the phone until the user shares them.
final class CrashReporter: NSObject, ObservableObject, MXMetricManagerSubscriber {
    static let shared = CrashReporter()

    @Published var launchReport: CrashReport?
    @Published private(set) var reports: [CrashReport] = []

    private let defaults = UserDefaults.standard
    private let crumbKey = "vecto.crash.breadcrumbs"
    private let lastActionKey = "vecto.crash.lastAction"
    private let safeMenuKey = "vecto.menu.safePresentation"
    private let pendingLaunchKey = "vecto.crash.pendingLaunch"
    private let lastLaunchKey = "vecto.crash.lastLaunch"
    private let maxCrumbs = 20
    private var started = false

    var useSafeMenuPresentation: Bool {
        defaults.bool(forKey: safeMenuKey)
    }

    var lastAction: String {
        defaults.string(forKey: lastActionKey) ?? ""
    }

    private override init() {
        super.init()
    }

    func start() {
        guard !started else { return }
        started = true
        prepareSignalStorage()
        MXMetricManager.shared.add(self)
        NSSetUncaughtExceptionHandler(vectoUncaughtExceptionHandler)
        installSignalHandlers()
        ingestDiskReports()
        if lastAction == "menu.open", launchReport != nil {
            defaults.set(true, forKey: safeMenuKey)
        }
        if launchReport != nil {
            defaults.set(true, forKey: pendingLaunchKey)
        }
        defaults.set(Date().timeIntervalSince1970, forKey: lastLaunchKey)
        refreshPublished()
    }

    func breadcrumb(_ action: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        var crumbs = defaults.stringArray(forKey: crumbKey) ?? []
        crumbs.append("\(stamp) \(action)")
        if crumbs.count > maxCrumbs { crumbs.removeFirst(crumbs.count - maxCrumbs) }
        defaults.set(crumbs, forKey: crumbKey)
        defaults.set(action, forKey: lastActionKey)
        defaults.synchronize()
        CrashSignalStorage.storeLastBreadcrumb(action)
    }

    func breadcrumbs() -> [String] {
        defaults.stringArray(forKey: crumbKey) ?? []
    }

    func dismissLaunchReport() {
        if let report = launchReport {
            delete(report)
        }
        launchReport = nil
        defaults.set(false, forKey: pendingLaunchKey)
        refreshPublished()
    }

    func delete(_ report: CrashReport) {
        try? FileManager.default.removeItem(at: report.url)
        refreshPublished()
        if launchReport?.id == report.id { launchReport = nil }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            guard let crashes = payload.crashDiagnostics, !crashes.isEmpty else { continue }
            for crash in crashes {
                let data = crash.jsonRepresentation()
                let name = "metrickit-\(Self.fileStamp()).json"
                write(data, name: name)
            }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.ingestDiskReports()
            if self.launchReport == nil, let newest = self.loadReports().first {
                self.launchReport = newest
                self.defaults.set(true, forKey: self.pendingLaunchKey)
            }
            self.refreshPublished()
        }
    }

    func didReceive(_ payloads: [MXMetricPayload]) {}

    private func refreshPublished() {
        reports = loadReports()
        if defaults.bool(forKey: pendingLaunchKey), launchReport == nil {
            launchReport = reports.first
        }
    }

    private func ingestDiskReports() {
        reports = loadReports()
        let lastLaunch = defaults.double(forKey: lastLaunchKey)
        let fresh = reports.first { lastLaunch == 0 || $0.date.timeIntervalSince1970 >= lastLaunch - 2 }
        if launchReport == nil, defaults.bool(forKey: pendingLaunchKey) || fresh != nil {
            launchReport = fresh ?? reports.first
            if launchReport != nil { defaults.set(true, forKey: pendingLaunchKey) }
        }
    }

    private func loadReports() -> [CrashReport] {
        let folder = Self.folder()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
        return files.compactMap { url -> CrashReport? in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                if let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) {
                    return CrashReport(url: url, text: text)
                }
                return nil
            }
            return CrashReport(url: url, text: text)
        }
        .sorted { $0.date > $1.date }
    }

    private func write(_ data: Data, name: String) {
        let url = Self.folder().appendingPathComponent(name)
        try? data.write(to: url, options: .atomic)
    }

    static func folder() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = base.appendingPathComponent("VECTOCrash", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func fileStamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }

    static func deviceModel() -> String {
        var info = utsname()
        uname(&info)
        return withUnsafePointer(to: &info.machine) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
    }

    static func headerLines(kind: String) -> [String] {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return [
            "VECTO crash report",
            "kind: \(kind)",
            "app: \(version) (\(build))",
            "iOS: \(UIDevice.current.systemVersion)",
            "device: \(deviceModel())",
            "last: \(CrashReporter.shared.lastAction)",
            "breadcrumbs:",
        ] + CrashReporter.shared.breadcrumbs()
    }

    private func prepareSignalStorage() {
        CrashSignalStorage.prepare(folder: Self.folder().path)
        CrashSignalStorage.storeAppInfo()
        CrashSignalStorage.storeLastBreadcrumb(lastAction)
    }

    private func installSignalHandlers() {
        let signals: [Int32] = [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE]
        for sig in signals {
            signal(sig, vectoSignalCatcher)
        }
    }
}

struct CrashReport: Identifiable, Equatable {
    enum Kind { case signal, exception, metricKit, other }

    let url: URL
    let text: String

    var id: String { url.lastPathComponent }
    var date: Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
    var kind: Kind {
        let name = url.lastPathComponent
        if name.hasPrefix("metrickit-") { return .metricKit }
        if name.hasPrefix("signal-") { return .signal }
        if name.hasPrefix("exception-") { return .exception }
        return .other
    }
    var title: String {
        switch kind {
        case .metricKit: return "MetricKit"
        case .signal: return "Сигнал"
        case .exception: return "Исключение"
        case .other: return url.lastPathComponent
        }
    }
}

enum CrashSignalStorage {
    static var folderPath: [CChar] = Array(repeating: 0, count: 1024)
    static var appInfo: [CChar] = Array(repeating: 0, count: 512)
    static var lastCrumb: [CChar] = Array(repeating: 0, count: 256)
    static var reportPath: [CChar] = Array(repeating: 0, count: 1200)

    static func prepare(folder: String) {
        copy(folder, into: &folderPath)
    }

    static func storeAppInfo() {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let line = "app \(version) (\(build)) iOS \(UIDevice.current.systemVersion) \(CrashReporter.deviceModel())"
        copy(line, into: &appInfo)
    }

    static func storeLastBreadcrumb(_ action: String) {
        copy(action, into: &lastCrumb)
    }

    private static func copy(_ text: String, into buffer: inout [CChar]) {
        buffer.withUnsafeMutableBufferPointer { dest in
            guard let base = dest.baseAddress else { return }
            memset(base, 0, dest.count)
            text.withCString { src in
                _ = strncpy(base, src, dest.count - 1)
            }
        }
    }
}

private let vectoUncaughtExceptionHandler: @convention(c) (NSException) -> Void = { exception in
    var lines = CrashReporter.headerLines(kind: "exception")
    lines.append("name: \(exception.name.rawValue)")
    lines.append("reason: \(exception.reason ?? "")")
    lines.append("stack:")
    lines.append(contentsOf: exception.callStackSymbols)
    let text = lines.joined(separator: "\n")
    let url = CrashReporter.folder().appendingPathComponent("exception-\(CrashReporter.fileStamp()).txt")
    try? text.write(to: url, atomically: true, encoding: .utf8)
    CrashReporter.shared.defaultsPending()
}

private let vectoSignalCatcher: @convention(c) (Int32) -> Void = { sig in
    CrashSignalStorage.writeSignalReport(sig)
    signal(sig, SIG_DFL)
    raise(sig)
}

extension CrashSignalStorage {
    static func writeSignalReport(_ sig: Int32) {
        let stamp = Int(Date().timeIntervalSince1970)
        folderPath.withUnsafeBufferPointer { folder in
            reportPath.withUnsafeMutableBufferPointer { path in
                guard let folderBase = folder.baseAddress, let pathBase = path.baseAddress else { return }
                memset(pathBase, 0, path.count)
                var offset = 0
                offset = appendCString(pathBase, capacity: path.count, offset: offset, folderBase)
                offset = appendLiteral(pathBase, capacity: path.count, offset: offset, "/signal-")
                offset = appendInt(pathBase, capacity: path.count, offset: offset, stamp)
                offset = appendLiteral(pathBase, capacity: path.count, offset: offset, "-")
                offset = appendInt(pathBase, capacity: path.count, offset: offset, Int(sig))
                _ = appendLiteral(pathBase, capacity: path.count, offset: offset, ".txt")
            }
        }
        let fd = reportPath.withUnsafeBufferPointer { pointer in
            open(pointer.baseAddress!, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        }
        guard fd >= 0 else { return }
        writeCString(fd, "VECTO crash report\nkind: signal\n")
        writeCString(fd, "signal: ")
        writeInt(fd, Int(sig))
        writeCString(fd, "\n")
        appInfo.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress { write(fd, base, strlen(base)) }
        }
        writeCString(fd, "\nlast: ")
        lastCrumb.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress { write(fd, base, strlen(base)) }
        }
        writeCString(fd, "\nstack:\n")
        for symbol in Thread.callStackSymbols {
            symbol.withCString { pointer in
                _ = write(fd, pointer, strlen(pointer))
            }
            writeCString(fd, "\n")
        }
        fsync(fd)
        close(fd)
    }

    private static func appendCString(_ dest: UnsafeMutablePointer<CChar>, capacity: Int, offset: Int, _ src: UnsafePointer<CChar>) -> Int {
        var index = offset
        var cursor = src
        while index < capacity - 1 && cursor.pointee != 0 {
            dest[index] = cursor.pointee
            index += 1
            cursor = cursor.advanced(by: 1)
        }
        dest[index] = 0
        return index
    }

    private static func appendLiteral(_ dest: UnsafeMutablePointer<CChar>, capacity: Int, offset: Int, _ text: StaticString) -> Int {
        var index = offset
        text.withUTF8Buffer { buffer in
            for byte in buffer where index < capacity - 1 {
                dest[index] = CChar(bitPattern: byte)
                index += 1
            }
        }
        dest[index] = 0
        return index
    }

    private static func appendInt(_ dest: UnsafeMutablePointer<CChar>, capacity: Int, offset: Int, _ value: Int) -> Int {
        var n = value
        var digits: [UInt8] = []
        if n == 0 { digits = [48] }
        let negative = n < 0
        if negative { n = -n }
        while n > 0 {
            digits.append(UInt8(48 + n % 10))
            n /= 10
        }
        var index = offset
        if negative, index < capacity - 1 {
            dest[index] = 45
            index += 1
        }
        for digit in digits.reversed() where index < capacity - 1 {
            dest[index] = CChar(digit)
            index += 1
        }
        dest[index] = 0
        return index
    }

    private static func writeCString(_ fd: Int32, _ text: String) {
        text.withCString { pointer in
            _ = write(fd, pointer, strlen(pointer))
        }
    }

    private static func writeInt(_ fd: Int32, _ value: Int) {
        var n = value
        var digits: [UInt8] = []
        if n == 0 { digits = [48] }
        let negative = n < 0
        if negative { n = -n }
        while n > 0 {
            digits.append(UInt8(48 + n % 10))
            n /= 10
        }
        if negative { digits.append(45) }
        digits.reverse()
        digits.withUnsafeBufferPointer { buffer in
            _ = write(fd, buffer.baseAddress, buffer.count)
        }
    }
}

extension CrashReporter {
    fileprivate func defaultsPending() {
        defaults.set(true, forKey: pendingLaunchKey)
        defaults.synchronize()
    }
}

struct CrashReportLaunchSheet: View {
    let report: CrashReport
    let close: () -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Приложение закрылось с ошибкой")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(VectoTheme.ink)
                Text("Отчёт можно скопировать или отправить. После закрытия файл удаляется с этого экрана.")
                    .font(.subheadline)
                    .foregroundStyle(VectoTheme.mute)
                ScrollView {
                    Text(report.text)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(VectoTheme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .padding(12)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                HStack(spacing: 10) {
                    Button("Скопировать") {
                        UIPasteboard.general.string = report.text
                    }
                    .buttonStyle(PressableStyle())
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(VectoTheme.stone, in: Capsule())
                    ShareLink(item: report.text) {
                        Text("Поделиться")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(PressableStyle())
                    .background(VectoTheme.ink, in: Capsule())
                    .foregroundStyle(.white)
                }
                Button("Закрыть", action: close)
                    .buttonStyle(PressableStyle())
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(16)
            .background(Backdrop())
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

struct CrashReportsView: View {
    @ObservedObject private var reporter = CrashReporter.shared

    var body: some View {
        List {
            if reporter.reports.isEmpty {
                Text("Сохранённых отчётов нет.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(reporter.reports) { report in
                    NavigationLink {
                        CrashReportDetail(report: report)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(report.title).font(.headline)
                            Text(report.url.lastPathComponent)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { index in
                    for item in index { reporter.delete(reporter.reports[item]) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle("Отчёты об ошибках")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { reporter.start() }
    }
}

private struct CrashReportDetail: View {
    let report: CrashReport

    var body: some View {
        ScrollView {
            Text(report.text)
                .font(.system(size: 12, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(16)
        }
        .background(Backdrop())
        .navigationTitle(report.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Скопировать") { UIPasteboard.general.string = report.text }
                ShareLink(item: report.text) { Text("Поделиться") }
            }
        }
    }
}
