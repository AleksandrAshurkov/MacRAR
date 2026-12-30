import AppKit

// The app's own commands, run against real archives made by tests/run-engine.sh
var checks = 0
func check(_ value: @autoclosure () -> Bool, _ label: String) {
    checks += 1
    guard value() else { print("FAIL: \(label)"); exit(1) }
    print("PASS: \(label)")
}
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let fm = FileManager.default
func path(_ name: String) -> String { root.appendingPathComponent(name).path }
func info(_ name: String, password: String? = nil) -> ArchiveInfo {
    guard case .ok(let info) = RarRunner.list(path(name), password: password) else { print("FAIL: cannot list \(name)"); exit(1) }
    return info
}
func same(_ a: [String], _ b: [String]) -> Bool { a.map { Array($0.utf8) }.sorted { $0.lexicographicallyPrecedes($1) } == b.map { Array($0.utf8) }.sorted { $0.lexicographicallyPrecedes($1) } }
func names(_ name: String) -> [String] { info(name).entries.filter { !$0.isDirectory }.map(\.name) }
func files(_ dir: String) -> [String] { ((try? fm.contentsOfDirectory(atPath: path(dir))) ?? []).map { $0.precomposedStringWithCanonicalMapping }.sorted() }
let short = "мойфайл.txt".precomposedStringWithCanonicalMapping
let split = "другой.txt".decomposedStringWithCanonicalMapping

// Deleting removes exactly the selected items
check(RarRunner.runStages([Ops.deleteStage(info: info("names.zip"), names: ["a*.txt"], password: nil)]).ok, "delete a name with *")
check(same(names("names.zip"), ["ab.txt", "ac.txt", "sub/ab.txt", "d/x.txt", "dd/z.txt", short, split]), "only the literal a*.txt is gone")
_ = RarRunner.runStages([Ops.deleteStage(info: info("names.zip"), names: ["ab.txt", "d"], password: nil)])
check(same(names("names.zip"), ["ac.txt", "sub/ab.txt", "dd/z.txt", short, split]), "same name in a subfolder and similar folders survive")
_ = RarRunner.runStages([Ops.deleteStage(info: info("names.zip"), names: [short, split], password: nil)])
check(same(names("names.zip"), ["ac.txt", "sub/ab.txt", "dd/z.txt"]), "composed and decomposed Cyrillic names are deleted")

check(RarRunner.runStages([Ops.addStage(info: info("names.zip"), items: [path("plain.txt")], password: nil)]).ok
      && names("names.zip").contains("plain.txt"), "add to an archive without a password")

// Extracting one Cyrillic name does not bring others of the same length
let one = "отчёт.txt".precomposedStringWithCanonicalMapping
let r = RarRunner.runStages(Ops.extractStages(info: info("same-length.zip"), names: [one], dest: path("one"), password: nil, mode: .rename))
check(r.ok && files("one") == [one], "one selected Cyrillic file gives one file")
let missing = RarRunner.runStages(Ops.extractStages(info: info("same-length.zip"), names: ["нет.txt"], dest: path("none"), password: nil, mode: .rename))
check(Ops.nothingExtracted(missing, names: ["нет.txt"]), "a missing name is reported, not treated as success")

// Passwords
let pw = "йод-ёлка".precomposedStringWithCanonicalMapping
var o = CompressOptions(archivePath: path("secret.7z"))
o.format = .sevenZip; o.password = pw
for step in o.buildSteps(items: [path("plain.txt")]) { check(RarRunner.run(step.tool, step.args).ok, "create an archive with a Cyrillic password") }
check(names("secret.7z") == ["plain.txt"], "encrypted archive lists")
func test(_ archive: String, _ p: String) -> RarResult { RarRunner.run(.sevenZip, ["t", RarRunner.passwordArg7z(p), "--", path(archive)]) }
check(test("secret.7z", pw).ok, "opens with the password as typed")
check(test("foreign.7z", pw).ok, "opens an archive made by another program")
check(test("old.7z", pw).wrongPassword && RarRunner.legacyPassword(pw).map { test("old.7z", $0).ok } == true, "archives made by older versions open with the old form")
check(RarRunner.legacyPassword("plain") == nil && RarRunner.legacyPassword(pw.decomposedStringWithCanonicalMapping) == nil, "no endless retry")

// Damaged tar.gz: the first program in the chain sees the wrong checksum
func testTar(_ n: String) -> RarResult {
    RarRunner.runStages([(.sevenZip, ["x", "-so", "-p", "--", path(n)]), (.sevenZip, ["t", "-si", "-ttar", "-bb1"])])
}
check(testTar("good.tar.gz").code == 0, "healthy tar.gz passes the test")
let bad = testTar("bad.tar.gz")
check(!bad.ok && !bad.errorSummary.isEmpty, "damaged tar.gz fails the test with a message")
check(!info("bad.tar.gz").entries.isEmpty, "damaged tar.gz still lists")
var jobResult: RarResult?
let job = RarJob()
job.start(stages: Ops.extractStages(info: info("bad.tar.gz"), names: nil, dest: path("bad"), password: nil, mode: .rename)) { jobResult = $0 }
let deadline = Date().addingTimeInterval(20)
while jobResult == nil && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
check(jobResult?.ok == false, "extracting a damaged tar.gz is an error in the progress job too")
check(RarRunner.runStages(Ops.extractStages(info: info("good.tar.gz"), names: ["first.bin"], dest: path("part"), password: nil, mode: .rename)).code == 0, "one file from a healthy tar.gz is not an error")

// Cancelling stops both programs
var cancelledResult: RarResult?
let slow = RarJob()
slow.start(stages: [(.sevenZip, ["x", "-so", "-p", "--", path("good.tar.gz")]), (.sevenZip, ["a", "-mx=9", "-si", path("cancel.7z")])]) { cancelledResult = $0 }
slow.cancel()
let stop = Date().addingTimeInterval(20)
while cancelledResult == nil && Date() < stop { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
check(cancelledResult?.cancelled == true && cancelledResult?.ok == false, "cancelled job ends")

// Source files are never removed by the archiver itself
for f in [ArchiveFormat.rar5, .sevenZip, .zip, .tar, .tgz, .txz, .tbz2] {
    var c = CompressOptions(archivePath: path("x." + f.ext)); c.format = f; c.deleteAfter = true
    check(!c.buildSteps(items: ["/x"]).contains { $0.args.contains("-sdel") || $0.args.contains("-df") }, "\(f.ext): archiver gets no delete switch")
}
var t = CompressOptions(archivePath: path("missing/dir/x.tar.gz")); t.format = .tgz; t.deleteAfter = true
let source = path("source")
let steps = t.buildSteps(items: [source])
check(RarRunner.run(steps[0].tool, steps[0].args).ok, "tar step succeeds")
try? "".write(toFile: path("missing"), atomically: true, encoding: .utf8)   // a file where the folder should be
check(!RarRunner.run(steps[1].tool, steps[1].args).ok, "compression step fails")
steps.forEach { $0.cleanup?() }
check(fm.fileExists(atPath: source + "/doc.txt"), "sources survive a failed second step")
var trashed: [String] = []
let mover: (String) throws -> Void = { if $0.hasSuffix("locked") { throw CocoaError(.fileWriteNoPermission) }; trashed.append($0) }
check(Ops.trashSources([source], archive: path("a.zip"), clean: false, trash: mover) == [source] && trashed.isEmpty, "warnings keep the sources")
check(Ops.trashSources([source], archive: source + "/a.zip", clean: true, trash: mover) == [source] && trashed.isEmpty, "an archive inside the source folder is safe")
check(Ops.trashSources([source, "/x/locked"], archive: path("a.zip"), clean: true, trash: mover) == ["/x/locked"] && trashed == [source], "sources go to the Trash only after success")
print("All \(checks) engine checks passed")
