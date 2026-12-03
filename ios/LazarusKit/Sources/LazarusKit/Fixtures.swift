// Synthetic `POST /v1/explain-image` response bodies for Fixture_Mode and the Kit_Package tests
// (docs/api-contract.md v1, §6.3 and §12; Requirement 13).
// Every name, number, and sentence here is synthetic (13.10). Every body carries `source: "fixture"` (13.8).
// The valid bodies follow the Response_Validator rules: no URL_Text, Markdown, emoji, or the whole word
// "safe"; keyPoints of at most 11 words; at most 3 sentences of at most 25 words; advice of at most 2 sentences.
import Foundation

public enum Fixtures {

    /// The §12 USPS scam text example response, with the contract's content unchanged (Requirement 15.10).
    public static let uspsExample = Data(uspsExampleJSON.utf8)

    /// "USPS scam text": `kind` `"message"`, risk high / delivery, mentions 7726 and ReportFraud.ftc.gov (13.3).
    /// This is the §12 example itself, so the demo default and the contract cannot drift apart.
    public static let uspsScam = uspsExample

    /// "Amoxicillin 500 mg bottle": `kind` `"medicine"`, `risk` null, a daily reminder with
    /// `start` and `times` null so the user picks them on the card (13.4).
    public static let amoxicillin = Data(amoxicillinJSON.utf8)

    /// "Foreign menu": `kind` `"menu"`, `risk` null, explained in English (13.5).
    public static let foreignMenu = Data(foreignMenuJSON.utf8)

    /// "Malformed response": a JSON object that fails the Response_Validator (13.6).
    /// `kind` is not one of the nine values, `sentences` is a string instead of an array, and the
    /// `needsClarification` and `risk` keys are missing. `requestId` is a valid string, so the
    /// Unknown_Result keeps `req_fixture_malformed`.
    public static let malformed = Data(malformedJSON.utf8)

    // MARK: - JSON

    static let uspsExampleJSON = """
    {
      "requestId": "req_ex1",
      "source": "fixture",
      "kind": "message",
      "title": "Text claiming to be from USPS",
      "keyPoints": ["Says a package is held for an unpaid fee", "Asks you to tap a link to pay", "Sent from an unknown number"],
      "sentences": ["This text shows common signs of a delivery scam.", "Do not tap the link or reply to it.", "Forward it to 7726, then report it at ReportFraud.ftc.gov."],
      "action": null,
      "needsClarification": null,
      "risk": { "level": "high", "category": "delivery", "advice": "Forward the text to 7726, then report it at ReportFraud.ftc.gov. Track packages only on the USPS website you type in yourself." }
    }
    """

    static let amoxicillinJSON = """
    {
      "requestId": "req_fixture_amoxicillin",
      "source": "fixture",
      "kind": "medicine",
      "title": "Amoxicillin 500 mg capsules",
      "keyPoints": ["Take 1 capsule by mouth once daily", "Take with a full glass of water", "Refills printed: 0"],
      "sentences": ["The label says to take one capsule by mouth once a day with water.", "The label does not print a time, so please choose one on the card.", "If you have questions about this medicine, ask your pharmacist or doctor."],
      "action": { "type": "reminder", "title": "Take Amoxicillin 500 mg", "start": null, "recurrence": "daily", "times": null, "days": null },
      "needsClarification": null,
      "risk": null
    }
    """

    static let foreignMenuJSON = """
    {
      "requestId": "req_fixture_menu",
      "source": "fixture",
      "kind": "menu",
      "title": "Restaurant menu in Spanish",
      "keyPoints": ["Grilled chicken with rice", "Vegetable soup of the day", "Fruit salad for dessert"],
      "sentences": ["This looks like a restaurant menu written in Spanish.", "It lists grilled chicken with rice, a vegetable soup, and a fruit salad.", "If you have food allergies, ask the staff about the ingredients."],
      "action": null,
      "needsClarification": null,
      "risk": null
    }
    """

    static let malformedJSON = """
    {
      "requestId": "req_fixture_malformed",
      "source": "fixture",
      "kind": "warning",
      "title": "Sample malformed response",
      "keyPoints": [],
      "sentences": "This field should be an array.",
      "action": null
    }
    """
}
