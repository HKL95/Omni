import Foundation

func check(_ ok: Bool, _ what: String, line: Int = #line) { if !ok { print("FAIL line \(line): \(what)"); exit(1) } }
let work = FileManager.default.temporaryDirectory.appendingPathComponent("omni-music-" + UUID().uuidString)
try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: work) }
struct Maker {
    var data = [UInt8]()
    mutating func put(_ value: Int, _ size: Int, at: Int, big: Bool = false) {
        while data.count < at + size { data.append(0) }
        for index in 0..<size { data[at + (big ? size - 1 - index : index)] = UInt8(truncatingIfNeeded: value >> (index * 8)) }
    }
    mutating func put(_ bytes: [UInt8], at: Int) { while data.count < at + bytes.count { data.append(0) }; data.replaceSubrange(at..<(at + bytes.count), with: bytes) }
}

// One frame by hand: scale 2, first predictor (2048 = 1.0): 1·2+0, then 3·2+2, then -1·2+8.
var past = (one: 0, two: 0)
let ones = [2048, 0] + Array(repeating: 0, count: 14)
check(Array(StrataStreamedMusic.decode([0x01, 0x13, 0xF0, 0, 0, 0, 0, 0], ones, &past).prefix(4)) == [2, 8, 6, 6] && past.one == 6 && past.two == 6, "adpcm")
past = (0, 0); check(StrataStreamedMusic.decode([0x0F, 0x77, 0x77, 0x77, 0x77, 0x77, 0x77, 0x77], ones, &past).max() == 32767, "clipped")

/// A stream whose two sides count up by 1 and by 2 a sample, in several blocks with a short last one.
func stream(big: Bool, blocks: Int, last: Int) -> [UInt8] {
    var make = Maker(); let size = 64, info = 0x40, data = 0x200
    make.put(Array("FSTM".utf8), at: 0); make.put(0xFEFF, 2, at: 4, big: big); make.put(2, 2, at: 0x10, big: big)
    for (index, part) in [(0x4000, info), (0x4002, data)].enumerated() { make.put(part.0, 2, at: 0x14 + index * 12, big: big); make.put(part.1, 4, at: 0x18 + index * 12, big: big) }
    make.put(Array("INFO".utf8), at: info); make.put(2, 1, at: info + 0x20); make.put(2, 1, at: info + 0x22)
    for (at, value) in [(0x1C, 0x60), (0x24, 32000), (0x2C, ((blocks - 1) * size + last) / 8 * 14), (0x30, blocks), (0x34, size), (0x3C, last), (0x44, 32)] { make.put(value, 4, at: info + at, big: big) }
    let table = info + 8 + 0x60
    for side in 0..<2 {
        make.put(0x20 + side * 0x40, 4, at: table + 8 + side * 8, big: big); make.put(0x10, 4, at: table + 0x24 + side * 0x40, big: big)
        make.put(2048, 2, at: table + 0x30 + side * 0x40, big: big)
    }
    var at = data + 0x20
    for block in 0..<blocks { for side in 0..<2 {
        let length = block == blocks - 1 ? last : size
        for frame in 0..<(length / 8) { make.put([0x00] + Array(repeating: side == 0 ? 0x11 : 0x22, count: 7), at: at + frame * 8) }
        at += block == blocks - 1 ? 32 : size
    } }
    make.put(0, 1, at: at); return make.data
}
func sides(_ url: URL) throws -> (rate: Int, left: [Int], right: [Int]) {
    let bytes = StrataBytes(raw: [UInt8](try Data(contentsOf: url)))
    check(bytes.u32(40)! == bytes.raw.count - 44 && bytes.u32(4)! == bytes.raw.count - 8, "wav sizes")
    let all = (0..<(bytes.raw.count - 44) / 2).map { bytes.s16(44 + $0 * 2)! }
    return (bytes.u32(24)!, stride(from: 0, to: all.count, by: 2).map { all[$0] }, stride(from: 1, to: all.count, by: 2).map { all[$0] })
}
let wav = work.appendingPathComponent("out.wav")
for big in [false, true] {
    let url = work.appendingPathComponent("a.bfstm"); try Data(stream(big: big, blocks: 3, last: 24)).write(to: url)
    let music = StrataStreamedMusic(StrataFileSlice(url)!)!
    check(music.samples == 266 && music.rate == 32000, "bfstm facts")
    try music.write(wav, limit: 60); let out = try sides(wav)
    check(out.rate == 32000 && out.left == Array(1...266) && out.right == (1...266).map { $0 * 2 }, "bfstm sound, also over block borders")
    try music.write(wav, limit: 0.005); check(try sides(wav).left == Array(1...160), "cut short")
}
var wave = Maker(); wave.put(Array("BWAV".utf8), at: 0); wave.put(0xFEFF, 2, at: 4); wave.put(2, 2, at: 0x0E)
for side in 0..<2 { let at = 0x10 + side * 0x4C; for (offset, value, size) in [(0, 1, 2), (4, 48000, 4), (0x0C, 40, 4), (0x10, 2048, 2), (0x34, 0x100 + side * 0x40, 4)] { wave.put(value, size, at: at + offset) }
    for frame in 0..<3 { wave.put([0x00] + Array(repeating: side == 0 ? 0x11 : 0xFF, count: 7), at: 0x100 + side * 0x40 + frame * 8) } }
let bwav = work.appendingPathComponent("a.bwav"); try Data(wave.data).write(to: bwav)
try StrataStreamedMusic(StrataFileSlice(bwav)!)!.write(wav, limit: 60)
let heard = try sides(wav); check(heard.left == Array(1...40) && heard.right == (1...40).map { -$0 }, "bwav sound")

// A packed game: /readme.txt, /audio/stream/title.bfstm.
func pack(_ files: [(folder: Int, name: String, data: [UInt8])]) -> [UInt8] {
    var folders = Maker(), table = Maker(), body = Maker(), places: [Int] = [], ends: [Int: Int] = [:]
    let none = 0xFFFFFFFF, list = [(name: "", at: 0), (name: "audio", at: 24), (name: "stream", at: 24 + 32)]
    var at = 0; for file in files { places.append(at); at += 32 + (file.name.utf8.count + 3) / 4 * 4 }
    for (index, folder) in list.enumerated() {
        folders.put(index == 0 ? 0 : list[index - 1].at, 4, at: folder.at); folders.put(none, 4, at: folder.at + 4)
        folders.put(index + 1 < list.count ? list[index + 1].at : none, 4, at: folder.at + 8)
        folders.put(files.firstIndex { $0.folder == index }.map { places[$0] } ?? none, 4, at: folder.at + 12)
        folders.put(folder.name.utf8.count, 4, at: folder.at + 20); folders.put(Array(folder.name.utf8), at: folder.at + 24)
    }
    folders.put(0, 1, at: 24 + 32 + 24 + 7)
    for (index, file) in files.enumerated() {
        let later = files.indices.first { $0 > index && files[$0].folder == file.folder }
        table.put(later.map { places[$0] } ?? none, 4, at: places[index] + 4); table.put(body.data.count, 8, at: places[index] + 8); table.put(file.data.count, 8, at: places[index] + 16)
        table.put(file.name.utf8.count, 4, at: places[index] + 28); table.put(Array(file.name.utf8), at: places[index] + 32); body.put(file.data, at: body.data.count)
    }
    _ = ends; ends = [:]
    var all = Maker(); let first = 0x50, second = first + folders.data.count, third = second + table.data.count
    for (offset, value) in [(0, 0x50), (0x18, first), (0x20, folders.data.count), (0x38, second), (0x40, table.data.count), (0x48, third)] { all.put(value, 8, at: offset) }
    all.put(folders.data, at: first); all.put(table.data, at: second); all.put(body.data, at: third); return all.data
}
let image = work.appendingPathComponent("romfs.img"), title = stream(big: false, blocks: 2, last: 24)
let packed = pack([(0, "readme.txt", Array("hello".utf8)), (2, "sfx.bfstm", [1, 2, 3]), (2, "Bgm_Title.bfstm", title)]); try Data(packed).write(to: image)
let list = StrataRomFS.entries(image)!
check(Set(list.map(\.path)) == ["readme.txt", "audio/stream/sfx.bfstm", "audio/stream/Bgm_Title.bfstm"], "contents \(list)")
let entry = list.first { $0.path.hasSuffix("Title.bfstm") }!
try StrataStreamedMusic(StrataFileSlice(image, base: entry.offset, size: entry.size)!)!.write(wav, limit: 60)
check(try sides(wav).left == Array(1...154), "music from inside the image")
// Damage never crashes it.
var random = SystemRandomNumberGenerator()
for round in 0..<600 {
    var bytes = round % 2 == 0 ? packed : title
    for _ in 0..<6 { bytes[Int.random(in: 0..<min(bytes.count, 0x180), using: &random)] = UInt8.random(in: 0...255, using: &random) }
    if round % 5 == 0 { bytes = Array(bytes.prefix(Int.random(in: 0..<bytes.count, using: &random))) }
    try Data(bytes).write(to: image)
    for item in (StrataRomFS.entries(image) ?? []).prefix(5) { _ = StrataFileSlice(image, base: item.offset, size: item.size).flatMap { StrataStreamedMusic($0) } }
    if let file = StrataFileSlice(image), let music = StrataStreamedMusic(file) { try? music.write(wav, limit: 0.5) }
}
check(StrataTrackScore.best([("d/romfs.img!/audio/stream/se_door.bfstm", 200_000), ("d/romfs.img!/audio/stream/Bgm_Title.bfstm", 3_000_000), ("d/romfs.img!/audio/stream/Bgm_Cave.bfstm", 5_000_000)], limit: 3).first == "d/romfs.img!/audio/stream/Bgm_Title.bfstm", "theme first")

// Online: the right album, never another game.
typealias Song = StrataMusicMatch.Song
func song(_ track: String, _ album: String, _ genre: String = "Soundtrack", _ artist: String = "x") -> Song { Song(trackName: track, collectionName: album, artistName: artist, primaryGenreName: genre, previewUrl: "https://audio-ssl.itunes.apple.com/\(abs(track.hashValue)).m4a") }
func pick(_ name: String, _ songs: [Song]) -> String? {
    for query in StrataMusicMatch.queries(name) { if let hit = StrataMusicMatch.best(songs, term: query.term, series: query.series).first { return hit.title } }
    return nil
}
check(StrataMusicMatch.tidy("Hollow Knight™ (USA) [v1.5.78]") == "Hollow Knight", "tidy")
check(pick("Hades", [song("No Escape", "Hades II (Original Soundtrack)"), song("Hades", "Greek Gods", "Metal"), song("The House of Hades", "Hades (Original Soundtrack)"), song("Main Theme", "Hades: Original Soundtrack")]) == "Main Theme · Hades: Original Soundtrack", "hades")
check(pick("Hades II", [song("No Escape", "Hades 2 (Original Soundtrack)")]) != nil, "numerals")
check(pick("Celeste", [song("Celeste", "Pop Hits", "Pop"), song("Love", "Celeste", "Pop")]) == nil, "a singer is not a game")
check(pick("The Legend of Zelda: Link's Awakening", [song("The Legend of Zelda Main Theme", "Game Classics", "Soundtrack"), song("Ballad", "Legend of Zelda Piano", "Classical")]) == "The Legend of Zelda Main Theme · Game Classics", "series theme")
check(pick("Hollow Knight", [song("Title Theme (Piano Cover)", "Hollow Knight Piano Collections"), song("Hollow Knight", "Hollow Knight (Original Soundtrack)")]) == "Hollow Knight · Hollow Knight (Original Soundtrack)", "the original before a cover")
check(StrataMusicMatch.best([Song(trackName: "Main Theme", collectionName: "Hades Soundtrack", previewUrl: "https://evil.example/a.m4a")], term: "Hades", series: false).isEmpty, "only Apple's address")
check(pick("Hades", [song("Main Theme (feat. Ashley)", "Hades (Original Soundtrack)"), song("Main Theme (Instrumental)", "Hades (Original Soundtrack)")])!.contains("Instrumental"), "without singing")
var numbered = song("Main Theme", "Hades (Original Soundtrack)"); numbered.trackId = 42
check(StrataMusicMatch.best([numbered], term: "Hades", series: false).first?.song == "42", "song number")
numbered.isStreamable = false; check(StrataMusicMatch.best([numbered], term: "Hades", series: false).first.map { $0.song == nil } == true, "only streamable songs")
check(StrataMusicMatch.queries("™").isEmpty && StrataMusicMatch.address("Hades & more", country: "US")!.absoluteString.contains("Hades%20%26%20more%20soundtrack"), "query")
check(StrataMusicMatch.best([song("Hollow Knight Main Theme (Piano Cover)", "Piano Dreams", "Classical")], term: "Hollow Knight", series: false).isEmpty, "a cover isn't the soundtrack")
check(!StrataMusicMatch.best([song("Hollow Knight Theme (Piano Cover)", "Piano Dreams", "Classical")], term: "Hollow Knight", series: false, loose: true).isEmpty, "but better than nothing")
check(StrataMusicMatch.best([song("Hades", "Metal Hits", "Metal")], term: "Hades", series: false, loose: true).isEmpty, "never just any song")
// The name without its edition, subtitle or special characters
func terms(_ name: String) -> [String] { StrataMusicMatch.queries(name).map { $0.term + ($0.series ? "*" : "") } }
check(terms("Nier Automata: the end of yorha edition") == ["Nier Automata the end of yorha edition", "Nier Automata"], "\(terms("Nier Automata: the end of yorha edition"))")
check(terms("NieR:Automata The End of YoRHa Edition") == ["NieR Automata The End of YoRHa Edition", "NieR Automata", "NieR*"], "\(terms("NieR:Automata The End of YoRHa Edition"))")
check(terms("Skyrim ~ 10th Anniversary Edition").contains("Skyrim"), "\(terms("Skyrim ~ 10th Anniversary Edition"))")
check(terms("The Witcher 3: Wild Hunt – Game of the Year Edition") == ["The Witcher 3 Wild Hunt Game of the Year Edition", "The Witcher 3 Wild Hunt", "The Witcher 3"], "\(terms("The Witcher 3: Wild Hunt – Game of the Year Edition"))")
check(terms("Hades") == ["Hades"] && terms("Mario Kart 8 Deluxe") == ["Mario Kart 8 Deluxe"], "\(terms("Mario Kart 8 Deluxe"))")
check(pick("NieR:Automata The End of YoRHa Edition", [song("Significance", "NieR:Automata (Original Soundtrack)")]) == "Significance · NieR:Automata (Original Soundtrack)", "core name")
check(pick("Hyrule~Tales", [song("Intro Song", "Hyrule Original Soundtrack"), song("Song", "Hyrule Warriors Soundtrack")]) == "Intro Song · Hyrule Original Soundtrack", "the series' own soundtrack, not another part")
check(StrataMusicMatch.order(["a", "b", "a", "c"], after: "b", shuffled: false) == ["c", "a"] && StrataMusicMatch.order(["a", "b"], after: "b", shuffled: true) == ["a"] && StrataMusicMatch.order(["a"], after: "a", shuffled: false).isEmpty, "order")
// Removed tracks stay away, also under a new address; the user's own words take what comes
let gone = "o/Main Theme · Hades\nhttps://a.apple.com/1.m4a\n42"
check(StrataMusicMatch.kept([gone, "o/Main theme · Hades\nhttps://b.apple.com/2.m4a\n43", "o/Other · X\nhttps://a.apple.com/3.m4a\n42", "o/Other · Y\nhttps://a.apple.com/4.m4a\n44", "d/a.mp3"], without: [gone]) == ["o/Other · Y\nhttps://a.apple.com/4.m4a\n44", "d/a.mp3"], "removed for good")
check(!StrataMusicMatch.same("d/a.mp3", "d/b.mp3") && StrataMusicMatch.same("d/a.mp3", "d/a.mp3"), "files by name")
check(StrataMusicMatch.playable([song("Love", "Celeste", "Pop"), song("Love", "Celeste", "Pop"), Song(trackName: "No sound")]).map { $0.title } == ["Love · Celeste"], "as typed")
check(StrataMusicMatch.address(typed: "a b", country: "US")!.absoluteString.contains("term=a%20b&"), "typed words alone")
// Freely licensed
let json = #"{"results":[{"title":"Hades","url":"https://x.org/1.mp3","filetype":"mp3"},{"title":"Tetris Theme","creator":"Ann","url":"https://x.org/2.ogg","filetype":"ogg"},{"title":"Tetris Theme (Remix)","creator":"Bo","url":"https://x.org/3.mp3","filetype":"mp32","duration":90000,"license":"by","license_version":"4.0","mature":false},{"title":"Tetris theme","url":"http://x.org/4.mp3"}]}"#
let free = try! JSONDecoder().decode(StrataMusicMatch.FreeAnswer.self, from: Data(json.utf8)).results
check(StrataMusicMatch.best(free: free, term: "Tetris").map { $0.title } == ["Tetris Theme (Remix) · Bo · CC BY 4.0"], "playable, named and credited")
check(StrataMusicMatch.best(free: free, term: "Hades").isEmpty, "one common word is not enough")
// The best part: each value is half a second
func levels(_ parts: (Double, Float)...) -> [Float] { parts.flatMap { Array(repeating: $0.1, count: Int($0.0 * 2)) } }
check(StrataMusicHighlight.start(levels((200, 0.3)), length: 30) == 0, "an even track begins at its beginning")
let intro = StrataMusicHighlight.start(levels((3, 0), (40, 0.05), (80, 0.5), (20, 0.1)), length: 30)
check(intro >= 41 && intro <= 43, "a quiet intro is skipped: \(intro)")
let chorus = StrataMusicHighlight.start(levels((40, 0.3), (40, 0.6), (40, 0.3)), length: 30)
check(chorus >= 38 && chorus <= 41, "the chorus: \(chorus)")
check(StrataMusicHighlight.start(levels((2, 0), (28, 0.4)), length: 30) == 2 && StrataMusicHighlight.start(levels((30, 0.4)), length: 30) == 0, "a short clip only loses its silence")
check(StrataMusicHighlight.start([], length: 30) == 0 && StrataMusicHighlight.start([0, 0], length: 30) == 0 && StrataMusicHighlight.start([.nan, 1], length: 30) >= 0, "nothing to hear")
for length in [15.0, 60, 120] { check(StrataMusicHighlight.start(levels((90, 0.1), (60, 0.5), (3, 0.9)), length: length) + min(length, 120) <= 153.5, "it fits") }
// Going on with a song: where it was, also after it repeated, and from its start close to the end
func place(_ from: Double, _ elapsed: Double) -> Double { StrataMusicHighlight.place(from: from, start: 40, length: 30, elapsed: elapsed) }
check(place(40, 10) == 50 && place(40, 40) == 50 && place(55, 5) == 60 && place(55, 20) == 45 && place(40, 26) == 40 && place(40, -5) == 40, "place")
check(StrataMusicHighlight.place(from: 0, start: 0, length: 0, elapsed: 9) == 0, "no length")
// The other sources, with answers as they really look
let deezer = try! JSONDecoder().decode(StrataMusicMatch.DeezerAnswer.self, from: Data(#"""
{"data":[{"id":1495381112,"readable":true,"title":"Main Theme","link":"https:\/\/www.deezer.com\/track\/1495381112","duration":199,"preview":"https:\/\/cdnt-preview.dzcdn.net\/a.mp3?hdnea=exp=1~acl=x","artist":{"id":1,"name":"Christopher Larkin"},"album":{"id":2,"title":"Hollow Knight (Original Soundtrack)"}},
{"id":2,"title":"Silent","link":"https://www.deezer.com/track/2","preview":"","artist":{"name":"X"},"album":{"title":"Y"}},
{"id":3,"title":"Main Theme","preview":"https://evil.example/a.mp3","artist":{"name":"X"},"album":{"title":"Hollow Knight OST"}}],"total":3}
"""#.utf8)).data
let tune = StrataOnlineTrack(StrataOnlineTrack.text(StrataMusicMatch.best(deezer, term: "Hollow Knight", series: false)[0]))!
check(StrataMusicMatch.playable(deezer).count == 1 && tune.source == .deezer && tune.deezerSong == "1495381112" && tune.appleSong == nil && tune.page?.host == "www.deezer.com", "deezer")
check(tune.credit == "Hollow Knight (Original Soundtrack) · Christopher Larkin · Deezer preview", "credited: \(tune.credit)")
check(StrataMusicMatch.deezerTrack("1/../x") == nil && StrataMusicMatch.deezerTrack("15")!.absoluteString == "https://api.deezer.com/track/15", "only numbers")
let docs = try! JSONDecoder().decode(StrataMusicMatch.ArchiveAnswer.self, from: Data(#"{"response":{"docs":[{"identifier":"chip-01","title":"Chip Album","creator":["Ann","Bo"],"licenseurl":"http://creativecommons.org/licenses/by-nc/4.0/"},{"identifier":"bare"}]}}"#.utf8)).response.docs
let listed = try! JSONDecoder().decode(StrataMusicMatch.ArchiveFiles.self, from: Data(#"{"files":[{"name":"01 a b.mp3","title":"Theme","format":"VBR MP3","size":"3000000"},{"name":"01 a b_64kb.mp3","title":"Theme","size":"900000"},{"name":"two_x.mp3","size":"900000"},{"name":"big.mp3","size":"90000000"},{"name":"c.ogg","size":"900000"},{"name":"d.mp3"}]}"#.utf8)).files
let archived = StrataMusicMatch.hits(docs[0], listed).map { StrataOnlineTrack(StrataOnlineTrack.text($0))! }
check(archived.map { $0.title } == ["Theme · Chip Album", "two x · Chip Album"] && archived[0].source == .archive, "archive: \(archived.map { $0.title })")
check(archived[0].credit == "Chip Album · Ann, Bo · CC BY-NC 4.0 · Internet Archive" && archived[0].address!.absoluteString == "https://archive.org/download/chip-01/01%20a%20b.mp3", "archive credit")
check(StrataMusicMatch.archiveAddress("Zelda: OR (x)")!.absoluteString.contains("zelda%20or%20x") && StrataMusicMatch.archiveAddress("™") == nil, "words can't change the question")
// Lines of earlier versions
let early = StrataOnlineTrack("o/Main theme · Hades\nhttps://a.apple.com/1.m4a\n42")!, plainFree = StrataOnlineTrack("o/Tetris Theme · Bo · CC BY 4.0\nhttps://x.org/a.mp3")!
check(early.source == .apple && early.appleSong == "42" && early.page == nil && early.credit == "Hades · Apple preview" && plainFree.credit == "Bo · CC BY 4.0 · Openverse" && StrataOnlineTrack("b/x.mp3") == nil, "earlier lines")
check(StrataOnlineTrack.same("o/A\nhttps://a.apple.com/1.m4a\n42", "o/A\nhttps://b.apple.com/9.m4a\n42\nhttps://music.apple.com/x\nBo") && !StrataOnlineTrack.same("o/A\nhttps://x.org/a.mp3", "o/B\nhttps://x.org/b.mp3"), "the same track")
check(!StrataMusicMatch.same("o/A\nhttps://x.org/a.mp3\n\nhttps://x.org", "o/B\nhttps://x.org/b.mp3\n\nhttps://x.org"), "no number is no match")
print("PASS: music.")
