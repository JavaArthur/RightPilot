import Foundation

// Use the system ZIP reader to check the actual files emitted by FileCreator,
// including CRCs and offsets. This test helper is never linked into the app.
let root = FileManager.default.temporaryDirectory.appendingPathComponent("RightPilot-Office-\(UUID())")
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: root) }

func unpack(_ template: Template) throws -> URL {
    let url = try FileCreator.create(in: root, name: "空白.\(template.suffix)", template: template)
    let folder = root.appendingPathComponent(template.suffix, isDirectory: true)
    let reader = Process()
    reader.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    reader.arguments = ["-qn", url.path, "-d", folder.path]
    try reader.run()
    reader.waitUntilExit()
    guard reader.terminationStatus == 0 else { throw PilotError.invalid("Invalid ZIP for \(template)") }
    return folder
}

func read(_ folder: URL, _ part: String) throws -> XMLDocument {
    try XMLDocument(contentsOf: folder.appendingPathComponent(part), options: [.nodeLoadExternalEntitiesNever])
}

func check(_ title: String, _ body: () throws -> Bool) throws {
    guard try body() else { throw PilotError.invalid("FAIL \(title)") }
    print("PASS \(title)")
}

func validatePackage(_ folder: URL, main: String) throws -> Bool {
    let manifest = try read(folder, "[Content_Types].xml")
    let entries = try manifest.nodes(forXPath: "//*[local-name()='Override']/@PartName").compactMap(\.stringValue)
    guard entries.contains("/" + main) else { return false }
    for entry in entries { _ = try read(folder, String(entry.dropFirst())) }
    let files = try FileManager.default.subpathsOfDirectory(atPath: folder.path)
    guard files.contains("_rels/.rels") else { return false }
    for file in files where file.hasSuffix(".rels") {
        let relationships = try read(folder, file)
        let directory = folder.appendingPathComponent(file).deletingLastPathComponent().deletingLastPathComponent()
        let links = try relationships.nodes(forXPath: "//*[local-name()='Relationship']/@Target").compactMap(\.stringValue)
        if file == "_rels/.rels" && links != [main] { return false }
        for target in links {
            let destination = directory.appendingPathComponent(target).standardizedFileURL.path
            guard entries.contains(where: { folder.standardizedFileURL.path + $0 == destination }) else { return false }
        }
    }
    return true
}

let word = try unpack(.docx)
try check("DOCX package and relationships") { try validatePackage(word, main: "word/document.xml") }
try check("DOCX has an empty editable paragraph") {
    let document = try read(word, "word/document.xml")
    return try document.nodes(forXPath: "//*[local-name()='body']/*[local-name()='p' and not(*)]").count == 1
}
let excel = try unpack(.xlsx)
try check("XLSX package and relationships") { try validatePackage(excel, main: "xl/workbook.xml") }
try check("XLSX has one empty worksheet") {
    let workbook = try read(excel, "xl/workbook.xml")
    let sheet = try read(excel, "xl/worksheets/sheet1.xml")
    return try workbook.nodes(forXPath: "//*[local-name()='sheet']").count == 1
        && sheet.nodes(forXPath: "//*[local-name()='sheetData' and not(*)]").count == 1
}
let slides = try unpack(.pptx)
try check("PPTX package, layout, master and theme relationships") { try validatePackage(slides, main: "ppt/presentation.xml") }
try check("PPTX has one blank slide") {
    let presentation = try read(slides, "ppt/presentation.xml")
    let slide = try read(slides, "ppt/slides/slide1.xml")
    return try presentation.nodes(forXPath: "//*[local-name()='sldId']").count == 1
        && slide.nodes(forXPath: "//*[local-name()='spTree' and not(*[local-name()='sp'])]").count == 1
}
print("6 office checks passed")
