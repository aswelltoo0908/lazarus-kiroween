// Unit tests for the spec #2 (voice-assistant) fixed strings in Copy (task 1.1).
// Requirements 2.2, 2.4, 18.4, 18.5. Expected strings are typed from
// .kiro/specs/voice-assistant/requirements.md, not read from Copy, so copy drift fails here.
// ResultPresentationTests.testCopyFixedStringsHaveNoForbiddenWords screens every string in
// Copy.allFixedStrings for "Apple", "Siri", and the whole word "safe" (18.5); the tests below check
// that each spec #2 string is in that list.
import Foundation
import XCTest
@testable import LazarusKit

final class CopyVoiceAssistantTests: XCTestCase {

    /// Each Copy constant the spec #2 screens use, paired with its required text.
    /// Constants reused from spec #1 are included to pin the reuse.
    private var required: [(actual: String, text: String)] {
        return [
            // Onboarding and tab bar (1.2, 2.4)
            (Copy.getStarted, "Get Started"),
            (Copy.onboardingTitle, "Welcome to Lazarus"),
            (Copy.tabVisual, "Visual"),
            (Copy.tabVoice, "Voice"),
            (Copy.tabWrite, "Write"),
            (Copy.settings, "Settings"),
            (Copy.testDataMode, "Test data mode"),
            // Voice tab (4, 5, 6.9, 7, 8, 17.2)
            (Copy.talk, "Talk"),
            (Copy.done, "Done"),
            (Copy.orTypeYourQuestion, "Or type your question"),
            (Copy.ask, "Ask"),
            (Copy.listening, "Listening\u{2026}"),
            (Copy.checking, "Checking\u{2026}"),
            (Copy.youSaidPrefix, "You said: "),
            (Copy.stopReading, "Stop Reading"),
            (Copy.readAloud, "Read Aloud"),
            (Copy.testDataLabel, "Test data"),
            (Copy.reviewReminder, "Review Reminder"),
            (Copy.reviewEvent, "Review Event"),
            (Copy.voicePresetLabel, "Try: Remind me every day at 8"),
            (Copy.voicePresetText, "Remind me every day at 8"),
            (Copy.listeningStoppedAtLimit, "Listening stopped after 60 seconds. Tap Ask to send."),
            (Copy.didNotCatchThat, "I did not catch that. Tap Talk to try again."),
            (Copy.voiceInputOff, "Voice input is off. Turn on Microphone and Speech Recognition for Lazarus in Settings, or type your question."),
            (Copy.voiceInputNotAvailable, "Voice input is not available right now. Type your question, or use the microphone key on the keyboard."),
            (Copy.voiceInputStopped, "Voice input stopped. Check the text and tap Ask, or tap Talk to try again."),
            (Copy.typeOrSayQuestionFirst, "Type or say a question first."),
            (Copy.askUnknownSentence, "Sorry, I could not answer that. Please try asking again."),
            // Write tab (10, 12, 17.3)
            (Copy.pasteOrTypeYourText, "Paste or type your text"),
            (Copy.rewrite, "Rewrite"),
            (Copy.summarize, "Summarize"),
            (Copy.translate, "Translate"),
            (Copy.changeTone, "Change Tone"),
            (Copy.tonePolite, "Polite"),
            (Copy.toneFormal, "Formal"),
            (Copy.toneFriendly, "Friendly"),
            (Copy.toneConcise, "Concise"),
            (Copy.toneHeading, "Tone"),
            (Copy.targetLanguageHeading, "Translate to"),
            (Copy.languageEnglish, "English"),
            (Copy.languageSpanish, "Spanish"),
            (Copy.languageChineseSimplified, "Chinese, Simplified"),
            (Copy.languageTagalog, "Tagalog"),
            (Copy.languageVietnamese, "Vietnamese"),
            (Copy.languageKorean, "Korean"),
            (Copy.languageFrench, "French"),
            (Copy.send, "Send"),
            (Copy.writing, "Writing\u{2026}"),
            (Copy.copy, "Copy"),
            (Copy.copied, "Copied"),
            (Copy.writePresetLabel, "Try: Maya's email"),
            (Copy.writePresetText, "I need an extension. The deadline is unfair. Reply today."),
            (Copy.pasteOrTypeTextFirst, "Paste or type some text first."),
            (Copy.textTooLong, "This text is too long. Please shorten it to 4,000 characters or fewer."),
            (Copy.writeUnknownMessage, "Sorry, I could not write that. Please try again."),
            // Confirmation_Card (13, 14, 15, 16)
            (Copy.reminderHeading, "Reminder"),
            (Copy.eventHeading, "Event"),
            (Copy.fieldTitle, "Title"),
            (Copy.fieldStarts, "Starts"),
            (Copy.fieldRepeat, "Repeat"),
            (Copy.fieldTimes, "Times"),
            (Copy.fieldDays, "Days"),
            (Copy.notSet, "Not set"),
            (Copy.chooseATime, "Choose a time:"),
            (Copy.repeatOneTime, "One time"),
            (Copy.repeatDaily, "Daily"),
            (Copy.repeatWeekly, "Weekly"),
            (Copy.weekdayMon, "Mon"),
            (Copy.weekdayTue, "Tue"),
            (Copy.weekdayWed, "Wed"),
            (Copy.weekdayThu, "Thu"),
            (Copy.weekdayFri, "Fri"),
            (Copy.weekdaySat, "Sat"),
            (Copy.weekdaySun, "Sun"),
            (Copy.addTime, "Add Time"),
            (Copy.remove, "Remove"),
            (Copy.save, "Save"),
            (Copy.saving, "Saving\u{2026}"),
            (Copy.saved, "Saved"),
            (Copy.cancel, "Cancel"),
            (Copy.retry, "Retry"),
            (Copy.missingFieldsPrefix, "To save, fill in: "),
            (Copy.missingFieldsSeparator, ", "),
            (Copy.enterValidTitle, "Enter a title of 1 to 60 characters."),
            (Copy.timeAlreadyListed, "That time is already on the list."),
            (Copy.chooseFutureStart, "Choose a start time in the future."),
            (Copy.notSavedAllowReminders, "Not saved. Allow Reminders for Lazarus in Settings, then tap Retry."),
            (Copy.notSavedAllowCalendars, "Not saved. Allow Calendars for Lazarus in Settings, then tap Retry."),
            (Copy.notSavedTryAgain, "Not saved. Tap Retry to try again."),
            (Copy.notSavedForPrefix, "Not saved for "),
            (Copy.notSavedForSuffix, ". Tap Retry to save these."),
            // Synthetic fixture text (17.6, 17.8)
            (Copy.askFixtureTestAnswer, "This is a test answer from Lazarus."),
            (Copy.askFixtureSwitchToLive, "Switch to Live Backend in Settings to get real answers."),
            (Copy.writeFixtureGenericResult, "This is a test result from Lazarus.\n\nSwitch to Live Backend in Settings to get a real result.")
        ]
    }

    func testStringsMatchRequirementsAndAreScreened() {
        let screened = Set(Copy.allFixedStrings)
        for entry in required {
            XCTAssertEqual(entry.actual, entry.text)
            XCTAssertTrue(screened.contains(entry.actual), "Not in allFixedStrings: \(entry.text)")
        }
    }

    // 2.2: one sentence for each tab, each naming its tab.
    func testOnboardingHasOneSentencePerTabNamingTheTab() {
        let screened = Set(Copy.allFixedStrings)
        let sentences: [(text: String, tab: String)] = [
            (Copy.onboardingVisual, "Visual"),
            (Copy.onboardingVoice, "Voice"),
            (Copy.onboardingWrite, "Write"),
            (Copy.onboardingSettings, "Settings")
        ]
        for sentence in sentences {
            XCTAssertEqual(TextRules.sentenceCount(sentence.text), 1, sentence.text)
            XCTAssertTrue(sentence.text.contains(sentence.tab), sentence.text)
            XCTAssertTrue(screened.contains(sentence.text), "Not in allFixedStrings: \(sentence.text)")
        }
    }

    // 14.10 and 16.13: the pieces build the requirement examples. The 16.13 joiner reuses the
    // spec #1 `timesSeparator`.
    func testMessagePiecesBuildTheRequiredExamples() {
        let missing = [Copy.fieldStarts, Copy.fieldTimes].joined(separator: Copy.missingFieldsSeparator)
        XCTAssertEqual(Copy.missingFieldsPrefix + missing, "To save, fill in: Starts, Times")

        XCTAssertEqual(Copy.notSavedForPrefix + "8:00 PM" + Copy.notSavedForSuffix,
                       "Not saved for 8:00 PM. Tap Retry to save these.")
        let failedTimes = ["8:00 AM", "8:00 PM"].joined(separator: Copy.timesSeparator)
        XCTAssertEqual(Copy.notSavedForPrefix + failedTimes + Copy.notSavedForSuffix,
                       "Not saved for 8:00 AM and 8:00 PM. Tap Retry to save these.")
    }
}
