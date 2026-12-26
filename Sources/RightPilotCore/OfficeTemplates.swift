import Foundation

/// Minimal editable OOXML documents. Only fixed, original XML enters the packages.
/// Neither the requested filename nor any local author or timestamp is embedded.
public enum OfficeTemplates {
    private static let relationships = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let spreadsheet = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let drawing = "http://schemas.openxmlformats.org/drawingml/2006/main"

    public static let docx = package([
        Part("word/document.xml", "wordprocessingml.document.main", """
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:body><w:p/></w:body>
        </w:document>
        """)
    ])

    public static let xlsx = package([
        Part("xl/workbook.xml", "spreadsheetml.sheet.main", """
        <workbook xmlns="\(spreadsheet)" xmlns:r="\(relationships)">
          <sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets>
        </workbook>
        """, [("worksheet", "worksheets/sheet1.xml")]),
        Part("xl/worksheets/sheet1.xml", "spreadsheetml.worksheet", """
        <worksheet xmlns="\(spreadsheet)"><sheetData/></worksheet>
        """)
    ])

    public static let pptx: Data = {
        let namespaces = """
        xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="\(drawing)" xmlns:r="\(relationships)"
        """
        let blank = """
        <p:cSld><p:spTree>
          <p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>
          <p:grpSpPr/>
        </p:spTree></p:cSld>
        """
        return package([
            Part("ppt/presentation.xml", "presentationml.presentation.main", """
            <p:presentation \(namespaces)>
              <p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>
              <p:sldIdLst><p:sldId id="256" r:id="rId2"/></p:sldIdLst>
              <p:sldSz cx="12192000" cy="6858000"/>
              <p:notesSz cx="6858000" cy="9144000"/>
            </p:presentation>
            """, [("slideMaster", "slideMasters/slideMaster1.xml"), ("slide", "slides/slide1.xml"),
                  ("presProps", "presProps.xml"), ("theme", "theme/theme1.xml")]),
            Part("ppt/presProps.xml", "presentationml.presProps", "<p:presentationPr \(namespaces)/>"),
            Part("ppt/slides/slide1.xml", "presentationml.slide", """
            <p:sld \(namespaces)>\(blank)<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>
            """, [("slideLayout", "../slideLayouts/slideLayout1.xml")]),
            Part("ppt/slideLayouts/slideLayout1.xml", "presentationml.slideLayout", """
            <p:sldLayout \(namespaces) type="blank" preserve="1">
              \(blank)<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>
            </p:sldLayout>
            """, [("slideMaster", "../slideMasters/slideMaster1.xml")]),
            Part("ppt/slideMasters/slideMaster1.xml", "presentationml.slideMaster", """
            <p:sldMaster \(namespaces)>
              \(blank)
              <p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2"
                accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>
              <p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>
            </p:sldMaster>
            """, [("slideLayout", "../slideLayouts/slideLayout1.xml"), ("theme", "../theme/theme1.xml")]),
            Part("ppt/theme/theme1.xml", "theme", theme)
        ])
    }()

    private static var theme: String {
        let colors = [
            ("dk1", "101828"), ("lt1", "FFFFFF"), ("dk2", "334155"), ("lt2", "F1F5F9"),
            ("accent1", "0E7490"), ("accent2", "4338CA"), ("accent3", "C2410C"),
            ("accent4", "047857"), ("accent5", "7E22CE"), ("accent6", "BE123C"),
            ("hlink", "1D4ED8"), ("folHlink", "6D28D9")
        ].map { "<a:\($0.0)><a:srgbClr val=\"\($0.1)\"/></a:\($0.0)>" }.joined()
        let fonts = #"<a:latin typeface="Arial"/><a:ea typeface=""/><a:cs typeface=""/>"#
        // Each DrawingML style list needs three entries even on a blank slide.
        let solid = #"<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>"#
        let fills = String(repeating: solid, count: 3)
        let lines = [12700, 25400, 38100].map { "<a:ln w=\"\($0)\">\(solid)</a:ln>" }.joined()
        let effects = String(repeating: "<a:effectStyle><a:effectLst/></a:effectStyle>", count: 3)
        return """
        <a:theme xmlns:a="\(drawing)" name="RightPilot"><a:themeElements>
          <a:clrScheme name="RightPilot">\(colors)</a:clrScheme>
          <a:fontScheme name="RightPilot"><a:majorFont>\(fonts)</a:majorFont><a:minorFont>\(fonts)</a:minorFont></a:fontScheme>
          <a:fmtScheme name="RightPilot">
            <a:fillStyleLst>\(fills)</a:fillStyleLst><a:lnStyleLst>\(lines)</a:lnStyleLst>
            <a:effectStyleLst>\(effects)</a:effectStyleLst><a:bgFillStyleLst>\(fills)</a:bgFillStyleLst>
          </a:fmtScheme>
        </a:themeElements></a:theme>
        """
    }

    private struct Part {
        let path: String
        let kind: String
        let xml: String
        let links: [(String, String)]
        init(_ path: String, _ kind: String, _ xml: String, _ links: [(String, String)] = []) {
            self.path = path; self.kind = kind; self.xml = xml; self.links = links
        }
    }

    /// The first part is the package entry point. Relationship IDs follow declaration order.
    private static func package(_ parts: [Part]) -> Data {
        func links(_ targets: [(String, String)]) -> String {
            let body = targets.enumerated().map { index, target in
                "<Relationship Id=\"rId\(index + 1)\" Type=\"\(relationships)/\(target.0)\" Target=\"\(target.1)\"/>"
            }.joined()
            return "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\(body)</Relationships>"
        }
        let types = parts.map {
            "<Override PartName=\"/\($0.path)\" ContentType=\"application/vnd.openxmlformats-officedocument.\($0.kind)+xml\"/>"
        }.joined()
        var files = [
            ("[Content_Types].xml", """
            <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
              <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
              <Default Extension="xml" ContentType="application/xml"/>
              \(types)
            </Types>
            """),
            ("_rels/.rels", links([("officeDocument", parts[0].path)]))
        ]
        for part in parts {
            files.append((part.path, part.xml))
            if !part.links.isEmpty {
                let path = part.path as NSString
                files.append(("\(path.deletingLastPathComponent)/_rels/\(path.lastPathComponent).rels", links(part.links)))
            }
        }
        return storedZIP(files)
    }

    // These small, fixed packages use the ZIP "store" method (no compression, no ZIP64).
    // The local and central headers share version, flags, DOS date, CRC and length fields.
    private static func storedZIP(_ files: [(String, String)]) -> Data {
        var archive = Data(), directory = Data()
        for (path, xml) in files {
            let offset = archive.count, name = Data(path.utf8), bytes = Data(xml.utf8)
            var crc = UInt32.max
            for byte in bytes {
                crc ^= UInt32(byte)
                for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 0 ? 0 : 0xedb88320) }
            }
            var common = Data()
            common.words(20, 0, 0, 0, 0x21) // DOS 1980-01-01 00:00:00
            common.dword(~crc)
            common.dword(UInt32(bytes.count)); common.dword(UInt32(bytes.count))
            common.words(UInt16(name.count), 0)
            archive.dword(0x04034b50); archive.append(common)
            archive.append(name); archive.append(bytes)
            directory.dword(0x02014b50); directory.words(20); directory.append(common)
            directory.words(0, 0, 0); directory.dword(0); directory.dword(UInt32(offset))
            directory.append(name)
        }
        let start = archive.count
        archive.append(directory)
        archive.dword(0x06054b50); archive.words(0, 0, UInt16(files.count), UInt16(files.count))
        archive.dword(UInt32(directory.count)); archive.dword(UInt32(start)); archive.words(0)
        return archive
    }
}

private extension Data {
    mutating func words(_ values: UInt16...) {
        for value in values { Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) } }
    }
    mutating func dword(_ value: UInt32) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
