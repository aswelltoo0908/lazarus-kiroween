import { reminderReply } from "./reminders.js";
import { dateInZone } from "./turn.js";
function answer(sentence) {
    return { kind: "answer", reply: { sentences: [sentence], action: null, needsClarification: null }, actionDate: null };
}
function writing(result) {
    return { kind: "writing", reply: { result } };
}
// The bundled examples are deterministic. Live providers handle free-form requests.
const libraryTranslations = {
    french: "La bibliothèque ferme à cinq heures.", spanish: "La biblioteca cierra a las cinco.",
    german: "Die Bibliothek schließt um fünf Uhr.", italian: "La biblioteca chiude alle cinque.",
    chinese: "图书馆五点关门。", japanese: "図書館は5時に閉まります。", korean: "도서관은 다섯 시에 문을 닫습니다."
};
const languageNames = { fr: "french", es: "spanish", de: "german", it: "italian", zh: "chinese", ja: "japanese", ko: "korean" };
const email = "Dear Professor,\n\nCould you clarify what you expect in the annotations for the two sources in our field report? I want to make sure I include the right information.\n\nThank you.";
const shortEmail = "Dear Professor,\n\nWhat should the annotations for our two sources include?\n\nThank you.";
function photoDate(input) {
    if (input.context.photo?.kind !== "bill")
        return null;
    const line = input.context.photo.keyPoints.find(s => /due date/i.test(s));
    const match = line && /\b([A-Z][a-z]+ \d{1,2}, \d{4})\b/.exec(line);
    const ms = match ? Date.parse(match[1] + " 00:00:00 UTC") : NaN;
    return Number.isFinite(ms) ? new Date(ms).toISOString().slice(0, 10) : null;
}
function shiftDay(day, days) {
    const date = new Date(day + "T00:00:00Z");
    date.setUTCDate(date.getUTCDate() + days);
    return date.toISOString().slice(0, 10);
}
function calendarTitle(text) {
    const put = /\b(?:put|add)\s+(.+?)\s+(?:on|to|in)\s+(?:my |the )?calendar\b/i.exec(text);
    const schedule = /^(?:please )?(?:schedule\s+|create (?:a |an )?(?:calendar )?event (?:for )?)(.+?)(?=\s+(?:tomorrow|today|at\s+\d|\d{4}-\d{2}-\d{2})\b|[.!?]?$)/i.exec(text);
    return (put?.[1] || schedule?.[1])?.trim().slice(0, 60);
}
function reminder(input, revision, eventTitle) {
    const previous = revision ? input.context.action : null;
    let day = revision ? input.context.actionDate : null;
    const text = input.text.toLowerCase().replace(/\bnine\b/g, "9").replace(/\beight\b/g, "8");
    const bill = !revision && input.context.photo?.kind === "bill" && /\bbill\b|\bdue\b|\bbefore\b/.test(text);
    const relative = /\b(today|tomorrow)\b/.exec(text);
    if (relative)
        day = shiftDay(dateInZone(input.clientNow, input.timeZone), relative[1] === "tomorrow" ? 1 : 0);
    if (bill && !relative) {
        day = photoDate(input);
        if (!day)
            return answer("What is the due date printed on the bill?");
        if (/\b(day|days)\s+before\b/.test(text)) {
            const days = /\b(\d+) days? before\b/.exec(text);
            const offset = days ? Number(days[1]) : 1;
            if (offset > 3650)
                return answer("What calendar date would you like to use for that reminder?");
            day = shiftDay(day, -offset);
        }
    }
    const explicitDay = /\b\d{4}-\d{2}-\d{2}\b/.exec(text);
    if (explicitDay && Number.isFinite(Date.parse(explicitDay[0] + "T00:00:00Z")))
        day = explicitDay[0];
    const clockText = explicitDay ? text.replace(explicitDay[0], "") : text;
    const lastQuestion = input.context.history[input.context.history.length - 1]?.text || "";
    const priorClock = /^Do you mean (\d{1,2}:\d{2}) in the morning or in the evening\?/i.exec(lastQuestion);
    const period = /^(?:in the |the )?(morning|evening|am|pm)\b/i.exec(text)?.[1];
    const clock = /\b(\d{1,2}(?::\d{2})?)\s*(am|pm|a\.m\.|p\.m\.)?\b/i.exec(clockText);
    const dayPeriod = /\b(morning|evening|afternoon|night)\b/.exec(text)?.[1];
    const picked = clock ? clock[1] + (clock[2] || (dayPeriod === "morning" ? " AM" : dayPeriod ? " PM" : "")) :
        priorClock && period ? priorClock[1] + (/^(am|morning)$/.test(period) ? " AM" : " PM") : null;
    const previousTime = previous?.start && day && !picked ? new Intl.DateTimeFormat("en-US", { timeZone: input.timeZone, hour: "numeric", minute: "2-digit", hour12: true }).format(new Date(previous.start)) : null;
    const request = revision && (picked || previousTime) ? "Remind me at " + (picked || previousTime) : text;
    const reply = reminderReply(request, { clientNow: input.clientNow, timeZone: input.timeZone }, day || undefined);
    if (reply.action) {
        if (previous) {
            reply.action = { ...previous, start: reply.action.start,
                times: previous.recurrence && previous.recurrence !== "none" && reply.action.start ? [reply.action.start.slice(11, 16)] : null };
        }
        else if (eventTitle) {
            reply.action.type = "event";
            reply.action.title = eventTitle;
        }
        else if (bill)
            reply.action.title = "Pay utility bill";
        if (day && day < dateInZone(input.clientNow, input.timeZone)) {
            return { kind: "answer", reply: { ...reply, sentences: ["That date has passed. What future date should I use?"] }, actionDate: null };
        }
        if (!reply.needsClarification) {
            const kind = reply.action.type === "event" ? "calendar event" : "reminder";
            reply.sentences = reply.action.start ? ["Your " + kind + " draft is ready to review."] :
                [day ? "What time on " + day + " should I use?" : "What time should I put on the " + kind + "?"];
        }
    }
    return { kind: "answer", reply, actionDate: day || reply.action?.start?.slice(0, 10) || null };
}
export function mockTextTurn(input) {
    const { text, context, hint } = input;
    const history = context.history;
    const previousReply = history[history.length - 1]?.text || "";
    const previousUser = [...history].reverse().find(h => h.role === "user")?.text || "";
    const eventTitle = calendarTitle(text);
    if (eventTitle)
        return reminder(input, false, eventTitle);
    const clarifyingLanguage = previousReply === "Which language would you like me to translate it into?" &&
        !/\b(?:remind|calendar|explain|email|write|why|what)\b/i.test(text);
    const translate = /\btranslat(?:e|ion)\b/i.test(text) || clarifyingLanguage;
    if (translate || hint === "translate" && !/\b(?:remind|email|shorten)\b/i.test(text)) {
        const explicit = /\b(?:into|in|to)\s+([A-Za-z][A-Za-z -]*?)(?=\s*[:.,!?“"]|$)/i.exec(text)?.[1]?.trim();
        const target = (explicit || (clarifyingLanguage ? text : input.target) || "").toLowerCase().replace(/[.?!]+$/, "");
        const language = languageNames[target.split("-")[0]] || target;
        if (!language)
            return answer("Which language would you like me to translate it into?");
        const source = [text, clarifyingLanguage && previousUser, context.draft].filter(Boolean).join(" ");
        if (/\blibrary closes at (?:five|5)\b/i.test(source) && libraryTranslations[language])
            return writing(libraryTranslations[language]);
        return answer("Offline translation supports the library closing time example. Live mode can translate your own text.");
    }
    if (context.action && /\b(cancel|discard|forget|drop)\b.*\b(it|that|reminder|event|draft)\b/i.test(text)) {
        return { kind: "answer", reply: { sentences: ["I discarded the " + context.action.type + " draft."], action: null, needsClarification: null },
            actionDate: null, clearAction: true };
    }
    const clockOrDay = /\b(?:\d{1,4}|nine|eight|morning|evening|am|pm|today|tomorrow)\b/i.test(text);
    const timeEdit = /^(?:please )?(?:change|move|switch|reschedule|make it|set it|at |on |in the |the |\d|nine|eight|am\b|pm\b|morning|evening|tomorrow|today)/i.test(text);
    const revision = Boolean(context.action && timeEdit && clockOrDay && !/shorten|shorter|words?|sentence/i.test(text));
    if (revision || /\bremind(?:er| me)\b/i.test(text) || hint === "reminder" && !/\b(?:write|compose|email)\b/i.test(text))
        return reminder(input, revision);
    const lecture = context.photo?.keyPoints.some(line => /two annotated sources/i.test(line));
    if (/\b(email|professor|draft a message)\b/i.test(text) && lecture)
        return writing(email);
    if (/\b(shorten|shorter|concise)\b/i.test(text) && context.draft) {
        if (context.draft === email && /second sentence/i.test(text)) {
            return writing(email.replace("I want to make sure I include the right information.", "I want to get it right."));
        }
        if (context.draft === email || context.draft.startsWith(email.split("?")[0]))
            return writing(shortEmail);
        return answer("Live mode can shorten this draft. For an offline example, try the field report email.");
    }
    if (/\b(?:polish|rewrite|summarize|write|draft)\b/i.test(text) || hint && ["tone", "rewrite", "summarize"].includes(hint)) {
        if (/extension|deadline/i.test(text))
            return writing("Dear Professor,\n\nCould I have a short extension on the assignment?\n\nThank you for considering my request.");
        return answer("Live mode can work on your own text. Try asking for a deadline extension as an offline example.");
    }
    if (/\b(scam|scams|suspicious)\b/i.test(text) || hint === "scam") {
        if (context.photo?.risk)
            return answer(context.photo.risk.advice);
        return answer("What message or screenshot would you like me to check?");
    }
    if (context.photo && /(?:photo|assignment|report|requirement|balance|due|second|menu|broth)/i.test(text)) {
        return answer((/\bsecond\b/i.test(text) && context.photo.keyPoints[1]) || context.photo.sentences.join(" "));
    }
    if (/\b(?:1\s*gb|low memory)\b/i.test(text) && /photos?|images?/i.test(text)) {
        return answer("Even a small photo file can expand into millions of pixels and use up an older phone's memory.");
    }
    if (/how does lazarus avoid that/i.test(text) && /millions of pixels/.test(previousReply)) {
        return answer("Lazarus sends a smaller JPEG and asks the server to analyze it, so the phone does less work.");
    }
    return answer("Offline mode has sample conversations. In live mode you can ask an open-ended question.");
}
export function mockPhotoTurn(input, observation) {
    const { kind, title, keyPoints, sentences, risk } = observation;
    if (kind !== "unclear" && (calendarTitle(input.text) || /\b(email|compose|translate|remind|polish|rewrite|summarize)\b/i.test(input.text) ||
        input.hint && !["scam"].includes(input.hint))) {
        const turn = mockTextTurn({ ...input, context: { ...input.context, photo: { kind, title, keyPoints, sentences, risk } } });
        return { ...turn, observation };
    }
    return { kind: "photo", observation };
}
