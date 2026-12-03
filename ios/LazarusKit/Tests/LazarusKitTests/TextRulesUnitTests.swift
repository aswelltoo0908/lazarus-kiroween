import Foundation
import XCTest
@testable import LazarusKit
// Unit tests for the glossary terms in the visual-intelligence requirements
// (Word_Count, Sentence_Count, URL_Text, Markdown_Marker, Emoji_Character) and the whole word "safe".
// Requirements 6.10, 6.12.
final class TextRulesUnitTests: XCTestCase {

    // MARK: Word_Count

    func testWordCountEmptyAndWhitespaceOnly() {
        XCTAssertEqual(TextRules.wordCount(""), 0)
        XCTAssertEqual(TextRules.wordCount("   "), 0)
        XCTAssertEqual(TextRules.wordCount("\n\t \n"), 0)
    }

    func testWordCountIgnoresRepeatedLeadingAndTrailingWhitespace() {
        XCTAssertEqual(TextRules.wordCount("one"), 1)
        XCTAssertEqual(TextRules.wordCount("one  two   three"), 3)
        XCTAssertEqual(TextRules.wordCount("   one two  "), 2)
        XCTAssertEqual(TextRules.wordCount("one\ntwo\tthree\r\nfour"), 4)
        XCTAssertEqual(TextRules.wordCount("\n  Forward it to 7726.  \n"), 4)
    }

    func testWordCountTreatsPunctuationAndDomainsAsPartOfWords() {
        XCTAssertEqual(TextRules.wordCount("Report it at ReportFraud.ftc.gov."), 4)
        XCTAssertEqual(TextRules.wordCount("Don't reply - call them."), 5)
    }

    // MARK: Sentence_Count

    func testSentenceCountEmptyIsZeroAndNonEmptyIsAtLeastOne() {
        XCTAssertEqual(TextRules.sentenceCount(""), 0)
        XCTAssertEqual(TextRules.sentenceCount("No terminator here"), 1)
        XCTAssertEqual(TextRules.sentenceCount("Take 1 tablet daily"), 1)
    }

    func testSentenceCountCountsTerminatorsBeforeWhitespaceOrEnd() {
        XCTAssertEqual(TextRules.sentenceCount("Done."), 1)
        XCTAssertEqual(TextRules.sentenceCount("Stop. Wait! Why?"), 3)
        XCTAssertEqual(TextRules.sentenceCount("Stop.\nWait!\tWhy?"), 3)
        XCTAssertEqual(TextRules.sentenceCount("One. Trailing text"), 1)
        XCTAssertEqual(TextRules.sentenceCount("One. Two.  "), 2)
    }

    func testSentenceCountIgnoresDotsInsideDomainsAndNumbers() {
        XCTAssertEqual(TextRules.sentenceCount("Report it at ReportFraud.ftc.gov."), 1)
        XCTAssertEqual(TextRules.sentenceCount("Forward it to 7726. Report it at ReportFraud.ftc.gov."), 2)
        XCTAssertEqual(TextRules.sentenceCount("Take 2.5 mg each day"), 1)
    }

    func testSentenceCountRunsOfTerminatorsCountOnce() {
        // Only the last character of "..." and "?!" is followed by whitespace or the end.
        XCTAssertEqual(TextRules.sentenceCount("Wait... really?!"), 2)
        XCTAssertEqual(TextRules.sentenceCount("Really?!"), 1)
    }

    func testSentencesSplitsAtTheSameBoundaries() {
        XCTAssertEqual(TextRules.sentences(""), [])
        XCTAssertEqual(TextRules.sentences("Stop. Wait! Why?"), ["Stop.", "Wait!", "Why?"])
        XCTAssertEqual(TextRules.sentences("  One.   Two  "), ["One.", "Two"])
        XCTAssertEqual(TextRules.sentences("Forward it to 7726. Report it at ReportFraud.ftc.gov."),
                       ["Forward it to 7726.", "Report it at ReportFraud.ftc.gov."])
        let advice = "Do not tap the link. Forward it to 7726."
        XCTAssertEqual(TextRules.sentences(advice).count, TextRules.sentenceCount(advice))
    }

    // MARK: URL_Text

    func testURLTextSchemesAreCaseInsensitive() {
        XCTAssertTrue(TextRules.containsURLText("Visit http://example.test now"))
        XCTAssertTrue(TextRules.containsURLText("Visit https://example.test now"))
        XCTAssertTrue(TextRules.containsURLText("Visit HTTP://EXAMPLE.TEST now"))
        XCTAssertTrue(TextRules.containsURLText("Visit HtTpS://example.test now"))
        XCTAssertTrue(TextRules.containsURLText("prefixhttps://x"))
    }

    func testURLTextAnyTokenContainingSlash() {
        XCTAssertTrue(TextRules.containsURLText("a/b"))
        XCTAssertTrue(TextRules.containsURLText("Go to usps.com/track today"))
        XCTAssertTrue(TextRules.containsURLText("Pay and/or reply"))
        XCTAssertTrue(TextRules.containsURLText("/"))
    }

    func testURLTextExcludesPlainDomainsNumbersAndSchemeWords() {
        XCTAssertFalse(TextRules.containsURLText("Report it at ReportFraud.ftc.gov."))
        XCTAssertFalse(TextRules.containsURLText("Forward it to 7726."))
        XCTAssertFalse(TextRules.containsURLText("Call 1-877-382-4357."))
        XCTAssertFalse(TextRules.containsURLText("The http link is fake"))
        XCTAssertFalse(TextRules.containsURLText("https:example"))
        XCTAssertFalse(TextRules.containsURLText(""))
    }

    // MARK: Markdown_Marker

    func testMarkdownInlineMarkers() {
        XCTAssertTrue(TextRules.containsMarkdownMarker("This is **bold**"))
        XCTAssertTrue(TextRules.containsMarkdownMarker("This is __bold__"))
        XCTAssertTrue(TextRules.containsMarkdownMarker("Run `code` now"))
        XCTAssertTrue(TextRules.containsMarkdownMarker("A [link](x) here"))
    }

    func testMarkdownLinePrefixesOnFirstLine() {
        XCTAssertTrue(TextRules.containsMarkdownMarker("# Title"))
        XCTAssertTrue(TextRules.containsMarkdownMarker("#hashtag"))
        XCTAssertTrue(TextRules.containsMarkdownMarker("- item"))
        XCTAssertTrue(TextRules.containsMarkdownMarker("* item"))
        XCTAssertTrue(TextRules.containsMarkdownMarker("> quote"))
        XCTAssertTrue(TextRules.containsMarkdownMarker("| a | b |"))
    }

    func testMarkdownLinePrefixesOnLaterLines() {
        XCTAssertTrue(TextRules.containsMarkdownMarker("Intro\n# Title"))
        XCTAssertTrue(TextRules.containsMarkdownMarker("Intro\n- item"))
        XCTAssertTrue(TextRules.containsMarkdownMarker("Intro\r\n* item"))
        XCTAssertTrue(TextRules.containsMarkdownMarker("Intro\n> quote"))
        XCTAssertTrue(TextRules.containsMarkdownMarker("Intro\n|cell"))
    }

    func testMarkdownNonMarkers() {
        XCTAssertFalse(TextRules.containsMarkdownMarker("Plain advice. Forward it to 7726."))
        XCTAssertFalse(TextRules.containsMarkdownMarker("-5 degrees"))
        XCTAssertFalse(TextRules.containsMarkdownMarker("*note"))
        XCTAssertFalse(TextRules.containsMarkdownMarker(">quote"))
        XCTAssertFalse(TextRules.containsMarkdownMarker("Use 2 - 3 tablets"))
        XCTAssertFalse(TextRules.containsMarkdownMarker("Price is 5 * 2 # total"))
        XCTAssertFalse(TextRules.containsMarkdownMarker("A single_underscore and *star"))
        XCTAssertFalse(TextRules.containsMarkdownMarker("[bracket] (paren)"))
        XCTAssertFalse(TextRules.containsMarkdownMarker(""))
    }

    // MARK: Emoji_Character

    func testEmojiPresentationScalars() {
        XCTAssertTrue(TextRules.containsEmoji("Watch out 😀"))
        XCTAssertTrue(TextRules.containsEmoji("📦 package"))
        XCTAssertTrue(TextRules.containsEmoji("⚠️ warning"))
    }

    func testEmojiScalarFollowedByVariationSelector() {
        XCTAssertTrue(TextRules.containsEmoji("I \u{2764}\u{FE0F} you"))
        XCTAssertTrue(TextRules.containsEmoji("Press 7\u{FE0F}\u{20E3}"))
    }

    func testNonPresentationScalarsWithoutVariationSelectorAreNotEmoji() {
        XCTAssertFalse(TextRules.containsEmoji("I \u{2764} you"))
        XCTAssertFalse(TextRules.containsEmoji("Forward it to 7726."))
        XCTAssertFalse(TextRules.containsEmoji("#1 * note"))
        XCTAssertFalse(TextRules.containsEmoji("\u{00A9} 2026"))
        XCTAssertFalse(TextRules.containsEmoji("Report it at ReportFraud.ftc.gov."))
        XCTAssertFalse(TextRules.containsEmoji(""))
    }

    func testVariationSelectorAfterNonEmojiScalarIsNotEmoji() {
        XCTAssertFalse(TextRules.containsEmoji("a\u{FE0F}"))
        XCTAssertFalse(TextRules.containsEmoji("\u{FE0F}"))
    }

    // MARK: Whole word "safe"

    func testWholeWordSafeMatchesAnyCase() {
        XCTAssertTrue(TextRules.containsWholeWordSafe("safe"))
        XCTAssertTrue(TextRules.containsWholeWordSafe("Safe"))
        XCTAssertTrue(TextRules.containsWholeWordSafe("SAFE"))
        XCTAssertTrue(TextRules.containsWholeWordSafe("This looks safe."))
        XCTAssertTrue(TextRules.containsWholeWordSafe("Is it SaFe?"))
        XCTAssertTrue(TextRules.containsWholeWordSafe("\"Safe\" link"))
        XCTAssertTrue(TextRules.containsWholeWordSafe("safe-looking text"))
    }

    func testWholeWordSafeRejectsLongerWords() {
        XCTAssertFalse(TextRules.containsWholeWordSafe("unsafe"))
        XCTAssertFalse(TextRules.containsWholeWordSafe("This is UNSAFE"))
        XCTAssertFalse(TextRules.containsWholeWordSafe("safety"))
        XCTAssertFalse(TextRules.containsWholeWordSafe("Safety first"))
        XCTAssertFalse(TextRules.containsWholeWordSafe("safeguard"))
        XCTAssertFalse(TextRules.containsWholeWordSafe("safe2"))
        XCTAssertFalse(TextRules.containsWholeWordSafe("saf"))
        XCTAssertFalse(TextRules.containsWholeWordSafe(""))
    }

    func testWholeWordSafeFoundAfterNonMatchingOccurrence() {
        XCTAssertTrue(TextRules.containsWholeWordSafe("unsafe but safe"))
        XCTAssertFalse(TextRules.containsWholeWordSafe("unsafe and safety"))
    }
}
