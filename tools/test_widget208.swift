// Concatenated with the actual Foundation-only WidgetKit model on macOS.
func readCatalog(_ file:String) throws -> Catalog208 {
    try JSONDecoder().decode(Catalog208.self,from:Data(contentsOf:URL(fileURLWithPath:file)))
}
let pool = try readCatalog("ios/HuzurWidget/widget208.json")
let all = try readCatalog("assets/data/hourly_verses.json").verses + pool.verses
let duas = pool.prayers!
precondition(pool.verses.count >= 200 && Set(all.map { $0.ayahKey }).count == all.count)
precondition(duas.count >= 300)
for (index,code) in ["tr","en","ar"].enumerated() {
    precondition(Widget208.pick(code) == index)
    for verse in all {
        let text = Widget208.verse(verse,lang:index)
        precondition(!text.body.isEmpty && text.source.contains(text.compact))
    }
    let lines = duas.map { Widget208.dua($0,lang:index) }
    precondition(Set(lines.map { $0.body }).count == lines.count)
    precondition(lines.allSatisfy { $0.compact.count <= 14 && !$0.compact.isEmpty && $0.body.hasPrefix($0.short) })
    precondition(Set((0..<duas.count).map { Widget208.slot($0,-7,duas.count) }).count == duas.count)
}
let now = Date()
let times = [300,420,720,900,1140,1230]
let today = Widget208.day(now)
precondition(Widget208.time(times[0]) == "05:00")
precondition(Widget208.schedule([today:times], for:now) == times)
for invalid in [[], [2,3], [0,0,0,0,0,1440], [1,0,2,3,4,5]] {
    precondition(Widget208.schedule([today:invalid], for:now).isEmpty)
}
precondition(Widget208.schedule([today:times], for:now.addingTimeInterval(172800)).isEmpty)
let calendar = Calendar(identifier:.gregorian)
let late = calendar.date(from: DateComponents(year:2027,month:12,day:31,hour:20,minute:30))!
let dawn = calendar.date(from: DateComponents(year:2028,month:1,day:1,hour:0,minute:0))!
let days = ["20271231":times, "20280101":[301,421,721,901,1141,1231]]
precondition(Widget208.highlight(days,at:late.addingTimeInterval(-1)).next == 5)
let after = Widget208.highlight(days,at:late)
precondition(after.tomorrow && after.next == 0 && after.times.first == 301)
precondition(!Widget208.highlight(days,at:dawn).tomorrow)
precondition(Widget208.highlight(["20271231":times],at:late).next == nil)
precondition(Widget208.highlight(days,at:dawn.addingTimeInterval(86400)).times.isEmpty)
print("Widget208 OK",all.count,duas.count)
