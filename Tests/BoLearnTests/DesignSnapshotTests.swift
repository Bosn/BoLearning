import BoLearnCore
import SwiftUI
import XCTest
@testable import BoLearn

final class DesignSnapshotTests: XCTestCase {
    @MainActor
    func testPalette() throws {
        for language in ["en", "zh-Hans", "ja", "ko"] {
            try Snapshot.write("palette-" + language, size: CGSize(width: 900, height: 420), language: language) { PaletteSheet() }
        }
        try Snapshot.write("palette-en-dark", size: CGSize(width: 900, height: 420), dark: true) { PaletteSheet() }
    }

    /// Each gallery section in English light and dark and in the three CJK languages, at 1000 × 800 points.
    @MainActor
    func testGallery() throws {
        let variants: [(name: String, dark: Bool, language: String)] = [
            ("en", false, "en"), ("en-dark", true, "en"), ("zh-Hans", false, "zh-Hans"), ("ja", false, "ja"), ("ko", false, "ko"),
        ]
        for section in DesignGallerySection.allCases {
            for variant in variants {
                let name: String = "gallery-" + section.rawValue + "-" + variant.name
                try Snapshot.write(name, size: CGSize(width: 1000, height: 800), dark: variant.dark, language: variant.language) {
                    GallerySnapshot(section: section)
                }
            }
        }
    }

    @MainActor
    func testCalloutTitlesAreLocalized() {
        let defaults = UserDefaults.standard
        let previous: String? = defaults.string(forKey: "uiLanguage")
        defer {
            if let previous { defaults.set(previous, forKey: "uiLanguage") } else { defaults.removeObject(forKey: "uiLanguage") }
        }
        for language in ["en", "zh-Hans", "ja", "ko"] {
            defaults.set(language, forKey: "uiLanguage")
            for kind in CalloutKind.allCases {
                let title: String = CalloutStyle(kind).title
                XCTAssertFalse(title.hasPrefix("design."), "\(language) \(kind)")
            }
        }
    }

    @MainActor
    func testInlineMarkdownFallsBackToPlainText() {
        XCTAssertEqual(String(MarkdownInline.attributed("Use `hash(key)` **now**").characters), "Use hash(key) now")
        XCTAssertEqual(String(MarkdownInline.attributed("Unclosed [link(").characters), "Unclosed [link(")
        XCTAssertEqual(InlineHeadingText.plain("*Growing* the table"), "Growing the table")
    }

    @MainActor
    func testSampleLessonCoversEveryBlockKind() {
        var kinds: Set<String> = []
        for part in [DesignSampleLesson.Part.reading, .reference, .checks] {
            for language in ["en", "zh-Hans", "ja", "ko"] {
                let blocks: [MarkdownBlock] = MarkdownDocument.parse(DesignSampleLesson.markdown(part, language: language))
                XCTAssertFalse(blocks.isEmpty)
                if language == "en" { collect(blocks, into: &kinds) }
            }
        }
        XCTAssertEqual(kinds, ["heading", "paragraph", "code", "list", "nested-list", "quote", "callout", "check", "table", "rule"])
    }

    private func collect(_ blocks: [MarkdownBlock], into kinds: inout Set<String>, inList: Bool = false) {
        for block in blocks {
            switch block {
            case .heading: kinds.insert("heading")
            case .paragraph: kinds.insert("paragraph")
            case .code: kinds.insert("code")
            case let .list(_, _, items):
                kinds.insert(inList ? "nested-list" : "list")
                for item in items { collect(item, into: &kinds, inList: true) }
            case let .quote(children): kinds.insert("quote"); collect(children, into: &kinds)
            case let .callout(_, _, children): kinds.insert("callout"); collect(children, into: &kinds)
            case let .check(_, answer): kinds.insert("check"); collect(answer, into: &kinds)
            case .table: kinds.insert("table")
            case .rule: kinds.insert("rule")
            }
        }
    }
}

/// One gallery section framed as it is reviewed: the first under the page header, the rest with page margins.
private struct GallerySnapshot: View {
    let section: DesignGallerySection

    var body: some View {
        if section == .surfaces {
            DesignGallery(sections: [.surfaces])
        } else {
            DesignGallerySectionView(section: section)
                .padding(Theme.Layout.pageMargin + Theme.Space.s)
                .frame(width: 1000, height: 800, alignment: .topLeading)
                .clipped()
        }
    }
}

private struct PaletteSheet: View {
    private let colors: [(String, Color)] = [
        ("jade", Theme.jade), ("ember", Theme.ember), ("success", Theme.success), ("caution", Theme.caution),
        ("danger", Theme.danger), ("review", Theme.review), ("ink", Theme.ink), ("secondary", Theme.inkSecondary),
        ("tertiary", Theme.inkTertiary), ("sunken", Theme.sunken),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text(verbatim: "Today 今天 今日 오늘").font(Theme.Fonts.display).foregroundStyle(Theme.ink)
            Text(verbatim: "Channels and select 通道与选择 チャネルと選択 채널과 선택").font(Theme.Fonts.title1).foregroundStyle(Theme.ink)
            Text(verbatim: "Section title 章节标题 セクション 섹션").font(Theme.Fonts.title2).foregroundStyle(Theme.ink)
            Text(verbatim: "Body text for the interface. 界面正文。 本文テキスト。 본문 텍스트.").font(Theme.Fonts.body)
                .foregroundStyle(Theme.inkSecondary)
            HStack(spacing: Theme.Space.s) { swatches }
            HStack(spacing: Theme.Space.s) { tints }
        }
        .padding(Theme.Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var swatches: some View {
        ForEach(colors, id: \.0) { item in
            VStack(spacing: Theme.Space.xs) {
                RoundedRectangle(cornerRadius: Theme.Radius.chip).fill(item.1).frame(width: 64, height: 44)
                Text(verbatim: item.0).font(Theme.Fonts.caption).foregroundStyle(Theme.inkSecondary)
            }
        }
    }

    private var tints: some View {
        ForEach(Array(Theme.courseTints.enumerated()), id: \.offset) { item in
            RoundedRectangle(cornerRadius: Theme.Radius.card).fill(Theme.soft(item.element))
                .overlay(Circle().fill(item.element).frame(width: 18, height: 18))
                .frame(width: 84, height: 56)
        }
    }
}
