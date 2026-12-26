import WidgetKit
import Foundation
import SwiftUI

private var language: String {
    UserDefaults(suiteName: "group.com.ilahi.tefekkur")?.string(forKey: "hourly_language") ?? "tr"
}

private func localized(_ tr: String, _ en: String, _ ar: String) -> String {
    switch language {
    case "ar": return ar
    case "en": return en
    default: return tr
    }
}

struct HuzurVerseEntry: TimelineEntry {
    let date: Date
    let arabic: String
    let turkish: String
    let reference: String
}

struct HuzurTimelineProvider: TimelineProvider {
    private struct Verse: Decodable {
        let arabicShort, turkishShort, englishShort, commentary: String
        let reference, referenceEn, referenceAr: String
    }
    private struct Catalog: Decodable { let verses: [Verse] }

    private static let verses: [Verse] = {
        guard let url = Bundle.main.url(forResource: "hourly_verses", withExtension: "json"),
              let bytes = try? Data(contentsOf: url),
              let data = try? JSONDecoder().decode(Catalog.self, from: bytes)
        else { return [] }
        return data.verses
    }()

    private func entry(for date: Date, manualOffset: Int) -> HuzurVerseEntry {
        if let shared = UserDefaults(suiteName: "group.com.ilahi.tefekkur"),
           shared.string(forKey: "hourly_source") == "pinned",
           let arabic = shared.string(forKey: "hourly_arabic"),
           let turkish = shared.string(forKey: "hourly_translation"),
           let reference = shared.string(forKey: "hourly_reference"),
           !arabic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !turkish.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !reference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return HuzurVerseEntry(
                date: date,
                arabic: arabic,
                turkish: turkish,
                reference: reference
            )
        }

        let verses = Self.verses
        guard !verses.isEmpty else {
            return HuzurVerseEntry(date: date, arabic: "", turkish: "Huzur", reference: "")
        }
        let hourSlot = Int(date.timeIntervalSince1970 / 3600.0)
        let slot = ((hourSlot + manualOffset) % verses.count + verses.count) % verses.count
        let order = UserDefaults(suiteName: "group.com.ilahi.tefekkur")?.array(forKey: "hourly_order") as? [Int]
        let index: Int
        if let order = order, order.count == verses.count, verses.indices.contains(order[slot]) {
            index = order[slot]
        } else {
            index = slot
        }
        let verse = verses[index]
        return HuzurVerseEntry(
            date: date, arabic: verse.arabicShort,
            turkish: localized(verse.turkishShort, verse.englishShort, verse.commentary),
            reference: localized(verse.reference, verse.referenceEn, verse.referenceAr)
        )
    }

    func placeholder(in context: Context) -> HuzurVerseEntry {
        entry(for: Date(), manualOffset: 0)
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (HuzurVerseEntry) -> Void
    ) {
        let now = Date()
        let offset = UserDefaults(suiteName: "group.com.ilahi.tefekkur")?
            .integer(forKey: "hourly_manual_offset") ?? 0
        completion(entry(for: now, manualOffset: offset))
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<HuzurVerseEntry>) -> Void
    ) {
        let now = Date()
        let currentHour = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970 / 3600) * 3600)
        let offset = UserDefaults(suiteName: "group.com.ilahi.tefekkur")?
            .integer(forKey: "hourly_manual_offset") ?? 0

        var entries: [HuzurVerseEntry] = []
        entries.reserveCapacity(24)

        for step in 0..<24 {
            let date: Date
            if step == 0 {
                date = now
            } else {
                date = currentHour.addingTimeInterval(Double(step) * 3600)
            }
            entries.append(entry(for: date, manualOffset: offset))
        }

        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

extension View {
    @ViewBuilder
    func applyGlassBackground(_ family: WidgetFamily) -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(for: .widget) {
                LinearGradient(
                    colors: [
                        Color(red: 0.02, green: 0.07, blue: 0.12),
                        Color(red: 0.04, green: 0.15, blue: 0.20)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        } else if family == .systemSmall || family == .systemMedium || family == .systemLarge {
            self.frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: 0.02, green: 0.07, blue: 0.12))
        } else {
            self
        }
    }
}

struct HuzurKisaAyetWidgetView: View {
    var entry: HuzurTimelineProvider.Entry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Group {
            switch family {
            case .accessoryInline:
                Text(entry.turkish + " • " + entry.reference)
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 1) {
                        Text("HUZUR")
                            .font(.system(size: 8, weight: .bold))
                        Text(entry.reference)
                            .font(.system(size: 8.5, weight: .semibold))
                            .minimumScaleFactor(0.65)
                            .multilineTextAlignment(.center)
                    }
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.turkish)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(5)
                        .minimumScaleFactor(0.55)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("— " + entry.reference)
                        .font(.system(size: 9.5, weight: .bold))
                        .opacity(0.85)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Huzur")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Color(red: 1.0, green: 0.88, blue: 0.51))
                        Spacer()
                        Text(entry.reference)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(Color(red: 0.39, green: 1.0, blue: 0.85))
                    }
                    Spacer(minLength: 2)
                    Text(entry.turkish)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(family == .systemLarge ? 12 : 7)
                        .minimumScaleFactor(0.50)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
            }
        }
        .environment(\.layoutDirection, language == "ar" ? .rightToLeft : .leftToRight)
        .applyGlassBackground(family)
    }
}

struct HuzurGenisAyetWidgetView: View {
    var entry: HuzurTimelineProvider.Entry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    if !entry.arabic.isEmpty && entry.arabic != entry.turkish {
                        Text(entry.arabic)
                            .font(.system(size: 12.5, weight: .bold))
                            .lineLimit(family == .systemLarge ? 6 : (family == .systemMedium ? 3 : 1))
                            .minimumScaleFactor(0.50)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(entry.turkish)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(5)
                        .minimumScaleFactor(0.55)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("— " + entry.reference)
                        .font(.system(size: 9.5, weight: .medium))
                        .opacity(0.85)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(localized("Günün İlhamı", "Daily inspiration", "إلهام اليوم"))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(Color(red: 1.0, green: 0.88, blue: 0.51))
                        Spacer()
                        Text(entry.reference)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(Color(red: 0.39, green: 1.0, blue: 0.85))
                    }
                    Spacer(minLength: 2)
                    if !entry.arabic.isEmpty && entry.arabic != entry.turkish {
                        Text(entry.arabic)
                            .font(.system(size: family == .systemMedium ? 18 : 15, weight: .bold))
                            .foregroundColor(Color(red: 1.0, green: 0.96, blue: 0.88))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .lineLimit(family == .systemLarge ? 4 : (family == .systemMedium ? 2 : 1))
                            .minimumScaleFactor(0.60)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(entry.turkish)
                        .font(.system(size: family == .systemLarge ? 13 : (family == .systemMedium ? 12 : 11), weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(family == .systemLarge ? 7 : (family == .systemMedium ? 4 : 2))
                        .minimumScaleFactor(0.60)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(family == .systemMedium ? 14 : 10)
            }
        }
        .environment(\.layoutDirection, language == "ar" ? .rightToLeft : .leftToRight)
        .applyGlassBackground(family)
    }
}

struct HuzurKisaAyetWidget: Widget {
    let kind: String = "HuzurKisaAyetWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: HuzurTimelineProvider()) { entry in
            HuzurKisaAyetWidgetView(entry: entry)
        }
        .configurationDisplayName(localized("Huzur • Saatlik Ayet", "Huzur • Hourly verse", "حضور • آية الساعة"))
        .description(localized("Özenle seçilmiş kısa ayetler; her saat otomatik değişir.", "Short verses that change every hour.", "آيات قصيرة تتغير كل ساعة."))
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular, .systemSmall])
    }
}

struct HuzurGenisAyetWidget: Widget {
    let kind: String = "HuzurGenisAyetWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: HuzurTimelineProvider()) { entry in
            HuzurGenisAyetWidgetView(entry: entry)
        }
        .configurationDisplayName(localized("Huzur • Geniş İlham Kartı", "Huzur • Inspiration card", "حضور • بطاقة الإلهام"))
        .description(localized("Arapça metin ve kısa Türkçe meal içeren geniş saatlik ayet kartı.", "An hourly verse on a large card.", "آية الساعة في بطاقة كبيرة."))
        .supportedFamilies([.systemMedium, .systemLarge, .systemSmall, .accessoryRectangular])
    }
}

@main
struct HuzurWidgetBundle: WidgetBundle {
    var body: some Widget {
        HuzurKisaAyetWidget()
        HuzurGenisAyetWidget()
    }
}
