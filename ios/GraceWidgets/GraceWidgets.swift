import SwiftUI
import WidgetKit

private let shared = UserDefaults(suiteName: "group." +
    String((Bundle.main.bundleIdentifier ?? "").dropLast(".GraceWidgets".count)) + ".widgets")

private struct Verse: Decodable {
    let text: String
    let reference: String
    var id: UUID? = nil
}

private struct Catalogue: Decodable {
    let verses: [Verse]
    static let items: [Verse] = {
        guard let url = Bundle.main.url(forResource: "daily_grace", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let book = try? JSONDecoder().decode(Catalogue.self, from: data) else { return [] }
        return book.verses
    }()
}

private struct Entry: TimelineEntry {
    let date: Date
    let verse: Verse
    let destination: String
}

private struct GraceProvider: TimelineProvider {
    let destination: String
    func local(_ date: Date) -> Entry {
        let verses = Catalogue.items
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let epoch = calendar.date(from: DateComponents(year: 1970, month: 1, day: 1))!
        let days = calendar.dateComponents([.day], from: epoch, to: calendar.startOfDay(for: date)).day ?? 0
        let fallback = Verse(text: destination == "quote" ? "Open Grace Connect for today’s message" : "Open Grace Connect", reference: "")
        let item = destination != "scripture" || verses.isEmpty ? fallback :
            verses[((days % verses.count) + verses.count) % verses.count]
        return Entry(date: date, verse: item, destination: destination)
    }
    private func word(_ data: Data) -> Verse? {
        guard data.count <= 32768, let row = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let text = (row["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        return Verse(text: String(text.prefix(1800)), reference: row["scripture_reference"] as? String ?? "",
                     id: UUID(uuidString: row["id"] as? String ?? ""))
    }
    func placeholder(in context: Context) -> Entry { local(Date()) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(local(Date()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date()
        if destination != "quote" {
            let calendar = Calendar.current
            let midnight = calendar.startOfDay(for: now)
            let dates = (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: midnight) }
            completion(Timeline(entries: ([now] + dates).map { local($0) }, policy: .atEnd))
            return
        }
        // Limit the public message fallback to today. Never store a user or access token.
        let cache = UserDefaults.standard
        let cached = (cache.object(forKey: "fetched") as? Date).flatMap { date in
            Calendar.current.isDate(date, inSameDayAs: now) ? cache.data(forKey: "message") : nil
        }.flatMap(word)
        func finish(_ verse: Verse?) {
            let entry = verse.map { Entry(date: now, verse: $0, destination: destination) } ?? local(now)
            completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(3600))))
        }
        guard let base = shared?.string(forKey: "url"), let url = URL(string: base),
              url.scheme == "https", url.host?.hasSuffix(".supabase.co") == true,
              let key = shared?.string(forKey: "key"), key.hasPrefix("sb_publishable_") else {
            finish(cached)
            return
        }
        var request = URLRequest(url: url.appendingPathComponent("rest/v1/rpc/get_daily_word_widget"))
        request.httpMethod = "POST"
        request.timeoutInterval = 6
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            guard (response as? HTTPURLResponse)?.statusCode == 200, let data = data else {
                finish(cached)
                return
            }
            guard let message = word(data) else {
                cache.removeObject(forKey: "message")
                finish(nil)
                return
            }
            cache.set(data, forKey: "message")
            cache.set(now, forKey: "fetched")
            finish(message)
        }.resume()
    }
}

private struct GraceFace: View {
    @Environment(\.widgetFamily) var family
    let entry: Entry
    var title: String {
        switch entry.destination {
        case "quote": return "Daily Word"
        case "shortcuts": return "Grace Connect"
        default: return "Daily Grace"
        }
    }
    func link(_ route: String) -> URL {
        let id = route == "quote" ? entry.verse.id : nil
        return URL(string: "gracewidgets://open/" + route + (id.map { "?id=" + $0.uuidString.lowercased() } ?? ""))!
    }
    var background: LinearGradient {
        let tones: [[UInt32]] = [[0x21446B, 0x0C1326], [0x146056, 0x071E29], [0x573A82, 0x19172E]]
        let colors = tones[min(2, max(0, shared?.integer(forKey: "skin") ?? 0))].map { value in
            Color(red: Double(value >> 16)/255, green: Double((value >> 8) & 255)/255, blue: Double(value & 255)/255)
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    @ViewBuilder var face: some View {
        if entry.destination == "shortcuts" {
            HStack {
                ForEach(["bible", "quiz", "events"], id: \.self) { name in
                    Link(destination: link(name)) {
                        VStack(spacing: 8) {
                            Image(systemName: name == "bible" ? "book" : (name == "quiz" ? "questionmark.circle" : "calendar"))
                            .font(.title3).foregroundColor(Color(red: 1, green: 0.87, blue: 0.64))
                                .frame(width: 40, height: 40).background(Circle().fill(Color.white.opacity(0.12)))
                            Text(name.capitalized).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
                        }.frame(maxWidth: .infinity)
                    }
                }
            }
        } else {
            let scale = CGFloat(min(1.25, max(0.85, shared?.object(forKey: "scale") as? Double ?? 1)))
            VStack(alignment: .leading, spacing: 7) {
                Text(title.uppercased()).font(.caption2.bold()).tracking(1.2).lineLimit(1).minimumScaleFactor(0.7).foregroundColor(Color(red: 1, green: 0.87, blue: 0.64))
                Text(entry.verse.text)
                    .font(.system(size: (family == .systemSmall ? 15 : family == .systemMedium ? 18 : 23) * scale, design: .serif))
                    .lineLimit(family == .systemSmall ? 5 : family == .systemMedium ? 4 : 11)
                    .minimumScaleFactor(0.76)
                if !entry.verse.reference.isEmpty {
                    Text(entry.verse.reference).font(.caption.bold()).lineLimit(1)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    @ViewBuilder var content: some View {
        if #available(iOSApplicationExtension 16.0, *), family == .accessoryInline {
            Text(entry.verse.reference.isEmpty ? title : entry.verse.reference)
        } else if #available(iOSApplicationExtension 16.0, *), family == .accessoryCircular {
            Image(systemName: entry.destination == "quote" ? "quote.bubble" : "book").accessibilityLabel(title)
        } else if #available(iOSApplicationExtension 16.0, *), family == .accessoryRectangular {
            if entry.destination == "shortcuts" {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Grace shortcuts", systemImage: "square.grid.2x2").font(.caption.bold())
                    Text("Bible · Quiz · Events").font(.caption2)
                }.lineLimit(1).minimumScaleFactor(0.7)
            } else {
                VStack(alignment: .leading) {
                    Text(entry.verse.reference.isEmpty ? title : entry.verse.reference).font(.caption.bold()).lineLimit(1)
                    Text(entry.verse.text).font(.caption).lineLimit(2)
                }
            }
        } else {
            face.foregroundColor(.white)
        }
    }
    var body: some View {
        let url = link(entry.destination)
        if #available(iOSApplicationExtension 17.0, *) {
            content.containerBackground(for: .widget) { background }.widgetURL(url)
        } else if #available(iOSApplicationExtension 16.0, *),
                  [.accessoryInline, .accessoryCircular, .accessoryRectangular].contains(family) {
            content.widgetURL(url)
        } else {
            content.padding().frame(maxWidth: .infinity, maxHeight: .infinity).background(background).widgetURL(url)
        }
    }
}

private struct GraceConfiguration {
    let route: String
    let title: String
    var families: [WidgetFamily] {
        var result: [WidgetFamily] = route == "shortcuts" ? [.systemMedium] :
            [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge]
        if #available(iOSApplicationExtension 16.0, *) {
            result.append(.accessoryRectangular)
            if route != "shortcuts" { result += [.accessoryCircular, .accessoryInline] }
        }
        return result
    }
    var configuration: some WidgetConfiguration {
        StaticConfiguration(kind: "Grace." + route, provider: GraceProvider(destination: route)) {
            GraceFace(entry: $0)
        }.configurationDisplayName(title).description("Open Grace Connect from your screen.").supportedFamilies(families)
    }
}

// WidgetKit creates each widget via its own parameterless initializer.
private struct ScriptureWidget: Widget {
    var body: some WidgetConfiguration {
        GraceConfiguration(route: "scripture", title: "Daily Grace").configuration
    }
}

private struct WordWidget: Widget {
    var body: some WidgetConfiguration {
        GraceConfiguration(route: "quote", title: "Daily Word").configuration
    }
}

private struct ShortcutWidget: Widget {
    var body: some WidgetConfiguration {
        GraceConfiguration(route: "shortcuts", title: "Grace shortcuts").configuration
    }
}

@main
struct GraceWidgetBundle: WidgetBundle {
    var body: some Widget {
        ScriptureWidget()
        WordWidget()
        ShortcutWidget()
    }
}
