import WidgetKit
import Foundation
import SwiftUI

// BEGIN tested widget model
struct Verse208: Decodable {
    let ayahKey, arabicShort, turkishShort, englishShort: String
    let reference, referenceEn, referenceAr: String
}
struct Dua208: Decodable { let short, end, compact: [String] }
struct Catalog208: Decodable { let verses: [Verse208]; let prayers: [Dua208]? }
struct Reading208 {
    let body, short, source, compact, original: String
}
enum Widget208 {
    static func pick(_ code: String) -> Int { code == "ar" ? 2 : code == "en" ? 1 : 0 }
    static func slot(_ hour: Int, _ offset: Int, _ count: Int) -> Int {
        guard count > 0 else { return 0 }
        return (hour % count + offset % count + 2 * count) % count
    }
    static func verse(_ v: Verse208, lang: Int) -> Reading208 {
        let body = [v.turkishShort,v.englishShort,v.arabicShort][lang]
        return Reading208(body: body, short: body,
            source: [v.reference,v.referenceEn,v.referenceAr][lang],
            compact: v.ayahKey, original: lang == 2 ? "" : v.arabicShort)
    }
    static func dua(_ p: Dua208, lang: Int) -> Reading208 {
        Reading208(body: p.short[lang] + " " + p.end[lang], short: p.short[lang],
                   source: ["Dua","Prayer","دعاء"][lang],
                   compact: p.compact[lang], original: "")
    }
    static func day(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year,.month,.day], from: date)
        return String(format: "%04d%02d%02d", c.year ?? 0,c.month ?? 0,c.day ?? 0)
    }
    static func schedule(_ data: [String:[Int]], for date: Date) -> [Int] {
        guard let a = data[day(date)], a.count == 6, a == a.sorted(),
              a.allSatisfy({ (0..<1440).contains($0) }) else { return [] }
        return a
    }
    static func highlight(_ table: [String:[Int]], at date: Date)
        -> (times: [Int], next: Int?, tomorrow: Bool) {
        let calendar = Calendar(identifier: .gregorian)
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        var times = schedule(table, for: date)
        if let next = times.firstIndex(where: { $0 > minute }) {
            return (times, next, false)
        }
        guard !times.isEmpty, let day = calendar.date(byAdding:.day, value:1, to:date),
              let dawn = schedule(table, for:day).first else { return (times,nil,false) }
        times[0] = dawn
        return (times,0,true)
    }
    static func time(_ minute: Int) -> String {
        String(format:"%02d:%02d",minute / 60,minute % 60)
    }
}
// END tested widget model

private let shared = UserDefaults(suiteName: "group.com.ilahi.tefekkur")
private var lang: Int { Widget208.pick(shared?.string(forKey:"hourly_language") ?? "tr") }
private func localized(_ tr:String,_ en:String,_ ar:String) -> String { [tr,en,ar][lang] }
private enum Format208 { case short, full, prayer, times }
private struct Entry208: TimelineEntry {
    let date: Date
    var reading: Reading208? = nil
    var times: [Int] = []
    var next: Int? = nil
    var tomorrow = false
}
private struct Provider208: TimelineProvider {
    let mode: Format208
    static func catalog(_ name: String) -> Catalog208? {
        guard let url = Bundle.main.url(forResource:name,withExtension:"json"),
              let bytes = try? Data(contentsOf:url) else { return nil }
        return try? JSONDecoder().decode(Catalog208.self,from:bytes)
    }
    static let base = catalog("hourly_verses")?.verses ?? []
    static let more = catalog("widget208")
    static let extended = base + (more?.verses ?? [])
    // A compact feed contains complete ayat. Never manufacture a shorter translation.
    static let compact = extended.filter {
        max($0.turkishShort.count, $0.englishShort.count, $0.arabicShort.count) <= 54
    }
    func reading(_ date: Date, family: WidgetFamily) -> Reading208? {
        let hour = Int(date.timeIntervalSince1970 / 3600)
        if mode == .prayer {
            guard let list = Self.more?.prayers, !list.isEmpty else { return nil }
            return Widget208.dua(list[Widget208.slot(hour,0,list.count)],lang:lang)
        }
        if shared?.string(forKey:"hourly_source") == "pinned",
           let arabic = shared?.string(forKey:"hourly_arabic"), !arabic.isEmpty,
           let text = shared?.string(forKey:"hourly_translation"), !text.isEmpty,
           let ref = shared?.string(forKey:"hourly_reference"), !ref.isEmpty {
            let range = ref.range(of: #"[0-9]{1,3}:[0-9]{1,3}"#, options:.regularExpression)
            let key = range.map { String(ref[$0]) } ?? localized("Ayet","Verse","آية")
            let body = lang == 2 ? arabic : text
            return Reading208(body:body, short:body,source:ref,compact:key,original:body == arabic ? "" : arabic)
        }
        let offset = shared?.integer(forKey:"hourly_manual_offset") ?? 0
        let lock = family == .accessoryRectangular || family == .accessoryInline || family == .accessoryCircular
        let list = lock && !Self.compact.isEmpty ? Self.compact : (mode == .short ? Self.base : Self.extended)
        guard !list.isEmpty else { return nil }
        var index = Widget208.slot(hour, offset, list.count)
        if !lock && mode == .short, let order = shared?.array(forKey:"hourly_order") as? [Int],
           order.count == list.count, list.indices.contains(order[index]) { index = order[index] }
        return Widget208.verse(list[index],lang:lang)
    }
    func entry(_ date: Date, _ family: WidgetFamily) -> Entry208 {
        if mode != .times { return Entry208(date:date,reading:reading(date,family:family)) }
        let data = shared?.dictionary(forKey:"widget208_times") as? [String:[Int]] ?? [:]
        guard shared?.string(forKey:"widget208_zone") == TimeZone.autoupdatingCurrent.identifier else {
            return Entry208(date: date)
        }
        let result = Widget208.highlight(data, at:date)
        return Entry208(date:date,times:result.times,next:result.next,tomorrow:result.tomorrow)
    }
    func placeholder(in context: Context) -> Entry208 { entry(Date(),context.family) }
    func getSnapshot(in context: Context, completion: @escaping (Entry208)->Void) { completion(placeholder(in:context)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry208>)->Void) {
        let now = Date()
        var dates = [now]
        if mode == .times {
            let cal = Calendar(identifier:.gregorian)
            let start = cal.startOfDay(for:now)
            for day in 0...2 {
                guard let d = cal.date(byAdding:.day,value:day,to:start) else { continue }
                if d > now { dates.append(d) }
                for m in entry(d,context.family).times {
                    if let t = cal.date(bySettingHour:m/60,minute:m%60,second:0,of:d),t > now { dates.append(t) }
                }
            }
        } else {
            let start = floor(now.timeIntervalSince1970 / 3600)*3600
            for i in 1..<24 { dates.append(Date(timeIntervalSince1970:start+Double(i)*3600)) }
        }
        completion(Timeline(entries:dates.sorted().map { entry($0,context.family) }, policy:.atEnd))
    }
}

private struct Face208: View {
    let entry: Entry208
    let mode: Format208
    @Environment(\.widgetFamily) var family
    private let gold = Color(red:0.97,green:0.83,blue:0.58)
    private var small: Bool { family == .systemSmall }
    private var large: Bool { family == .systemLarge }
    private var accessory: Bool { [.accessoryInline,.accessoryRectangular,.accessoryCircular].contains(family) }
    private var paper: some View {
        LinearGradient(colors:[Color(red:0.113,green:0.148,blue:0.203),Color(red:0.029,green:0.046,blue:0.080)],
                       startPoint:.topLeading,endPoint:.bottomTrailing)
    }
    private func line(_ text:String,_ size:CGFloat) -> some View {
        Text(verbatim:text).font(.system(size:size,weight:.semibold)).lineLimit(1)
            .minimumScaleFactor(0.75).allowsTightening(true)
    }
    // Only offer blocks at their complete height. ViewThatFits rejects a block
    // before SwiftUI can truncate the last line or squeeze out the source.
    private func block(_ text:String,_ size:CGFloat) -> some View {
        Text(verbatim:text).font(.system(size:size,weight:.medium))
            .lineLimit(nil).fixedSize(horizontal:false,vertical:true)
    }
    @ViewBuilder private func reading(_ r:Reading208) -> some View {
        switch family {
        case .accessoryInline:
            Text(verbatim: mode == .prayer ? r.compact : (r.short.count <= 14 ? r.short : r.compact))
                .lineLimit(1).minimumScaleFactor(0.8)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                if mode == .prayer {
                    ViewThatFits {
                        block(r.short,10).multilineTextAlignment(.center)
                        block(r.compact,9).multilineTextAlignment(.center)
                        line(r.source,9)
                    }.padding(5)
                } else {
                    line(r.compact,12).monospacedDigit().environment(\.layoutDirection,.leftToRight).padding(4)
                }
            }
        default:
            let size: CGFloat = accessory ? 12 : large ? 19 : small ? 15 : 16
            VStack(alignment:.leading,spacing:accessory ? 2 : 5) {
                ViewThatFits(in:.vertical) {
                    if mode == .full && !r.original.isEmpty && !accessory {
                        VStack(alignment:.leading,spacing:6) {
                            block(r.original,size+1).frame(maxWidth:.infinity,alignment:.trailing)
                            block(r.body,size)
                        }
                    }
                    block(r.body,size)
                    block(r.short,accessory ? 11 : 12)
                    if !r.original.isEmpty { block(r.original,accessory ? 11 : 13) }
                    if mode == .prayer { line(r.compact,accessory ? 11 : 13) }
                    else { Image(systemName:"book").font(.caption2) }
                }
                if mode != .prayer {
                    ViewThatFits(in:.horizontal) {
                        Text(verbatim:r.source).font(.system(size:accessory ? 10:12,weight:.semibold)).fixedSize()
                        line(r.compact,11)
                    }.foregroundColor(accessory ? .primary : gold).layoutPriority(1)
                }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
            .padding(accessory ? 0 : small ? 2 : 5)
        }
    }
    private func prayerRow(_ i:Int, font:CGFloat) -> some View {
        let names = [["İmsak","Güneş","Öğle","İkindi","Akşam","Yatsı"],
                     ["Fajr","Sunrise","Dhuhr","Asr","Maghrib","Isha"],
                     ["الفجر","الشروق","الظهر","العصر","المغرب","العشاء"]]
        return HStack(spacing:3) {
            let name = i == 0 && entry.tomorrow ? localized("Yarın imsak","Fajr +1","فجر الغد") : names[lang][i]
            line(name,font)
            Spacer(minLength:1)
            line(Widget208.time(entry.times[i]),font).monospacedDigit().environment(\.layoutDirection,.leftToRight)
        }.foregroundColor(entry.next == i ? gold : Color.white)
    }
    private var content: some View {
        Group {
            if mode == .times && entry.times.count == 6 {
                GeometryReader { box in
                    let one = box.size.width < 215 || large
                    let rows = one ? 6 : 3
                    let font: CGFloat = min(large ? 22.0 : (one ? 14.0 : 16.0),box.size.height / CGFloat(rows) / 1.35)
                    HStack(spacing:14) {
                        ForEach(0..<(one ? 1 : 2),id:\.self) { col in
                            VStack(spacing:0) {
                                ForEach(0..<rows,id:\.self) { row in
                                    prayerRow(col*rows+row,font:font).frame(maxHeight:.infinity)
                                }
                            }
                        }
                    }
                }
            } else if let value = entry.reading {
                reading(value).accessibilityElement(children:.ignore)
                    .accessibilityLabel(Text(verbatim:value.body+" "+value.source))
            } else {
                Text(localized("Güncellemek için uygulamayı aç","Open the app to refresh","افتح التطبيق للتحديث"))
                    .font(.caption).minimumScaleFactor(0.8)
            }
        }.environment(\.layoutDirection,lang == 2 ? .rightToLeft : .leftToRight)
    }
    @ViewBuilder var body: some View {
        if #available(iOSApplicationExtension 17.0, *) {
            content.foregroundColor(accessory ? .primary : .white).containerBackground(for:.widget) { paper }
        } else if accessory { content }
        else { content.padding(small ? 10 : 14).foregroundColor(.white).background(paper) }
    }
}

@MainActor private struct Card208 {
    let kind:String
    let mode:Format208
    let title:String
    var configuration: some WidgetConfiguration {
        StaticConfiguration(kind:kind,provider:Provider208(mode:mode)) { entry in
            Face208(entry:entry,mode:mode)
        }
        .configurationDisplayName(Text(verbatim:title))
        .description(Text(verbatim:mode == .times ? localized("Bugünün altı vakti","Today’s six times","مواقيت اليوم") :
            localized("Her saat yenilenir","Changes hourly","يتجدد كل ساعة")))
        .supportedFamilies(mode == .times ? [.systemSmall,.systemMedium,.systemLarge] :
            [.systemSmall,.systemMedium,.systemLarge,.accessoryInline,.accessoryRectangular,.accessoryCircular])
    }
}
// WidgetKit constructs each registered kind with init(). Keep the shared
// configuration separate from the four independently discoverable widgets.
struct HuzurKisaAyetWidget: Widget {
    var body: some WidgetConfiguration {
        Card208(kind:"HuzurKisaAyetWidget",mode:.short,
                title:localized("Saatlik Ayet","Hourly verse","آية الساعة")).configuration
    }
}

struct HuzurGenisAyetWidget: Widget {
    var body: some WidgetConfiguration {
        Card208(kind:"HuzurGenisAyetWidget",mode:.full,
                title:localized("Geniş Ayet","Verse & translation","آية وترجمة")).configuration
    }
}

struct HuzurPrayer208: Widget {
    var body: some WidgetConfiguration {
        Card208(kind:"HuzurPrayer208",mode:.prayer,
                title:localized("Saatlik Dua","Hourly prayer","دعاء الساعة")).configuration
    }
}

struct HuzurTimes208: Widget {
    var body: some WidgetConfiguration {
        Card208(kind:"HuzurTimes208",mode:.times,
                title:localized("Namaz Vakitleri","Prayer times","مواقيت الصلاة")).configuration
    }
}

@main
struct HuzurWidgetBundle: WidgetBundle {
    var body: some Widget {
        HuzurKisaAyetWidget()
        HuzurGenisAyetWidget()
        HuzurPrayer208()
        HuzurTimes208()
    }
}
