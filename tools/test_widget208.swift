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
print("Widget208 OK",all.count,duas.count)
