function hhmm(hour, minute) {
    return String(hour).padStart(2, "0") + ":" + String(minute).padStart(2, "0");
}
// Search future instants in the requested zone. On clock-change days a local
// minute may occur twice or be skipped entirely.
function nextStart(time, now, zone, day) {
    const clock = new Intl.DateTimeFormat("en-GB", {
        timeZone: zone, hourCycle: "h23", hour: "2-digit", minute: "2-digit"
    });
    const calendar = new Intl.DateTimeFormat("en-CA", {
        timeZone: zone, year: "numeric", month: "2-digit", day: "2-digit", timeZoneName: "longOffset"
    });
    function localDate(ms) {
        const parts = Object.fromEntries(calendar.formatToParts(ms).map(part => [part.type, part.value]));
        return { date: [parts.year, parts.month, parts.day].join("-"), offset: parts.timeZoneName.slice(3) || "+00:00" };
    }
    let requestedDate;
    if (day && /^\d{4}-\d{2}-\d{2}$/.test(day)) {
        requestedDate = day;
    }
    else if (day) {
        const date = new Date(localDate(now).date + "T00:00:00Z");
        if (day === "tomorrow")
            date.setUTCDate(date.getUTCDate() + 1);
        requestedDate = date.toISOString().slice(0, 10);
    }
    const minute = 60_000;
    const nextMinute = (Math.floor(now / minute) + 1) * minute;
    const first = requestedDate ? Math.max(nextMinute, Date.parse(requestedDate + "T00:00:00Z") - 15 * 3600_000) : nextMinute;
    for (let ms = first; ms < first + 72 * 60 * minute; ms += minute) {
        if (clock.format(ms) !== time)
            continue;
        const local = localDate(ms);
        if (!requestedDate || local.date === requestedDate) {
            return local.date + "T" + time + ":00" + local.offset;
        }
    }
    return null;
}
export function reminderReply(text, context, onDate) {
    const now = Date.parse(context.clientNow ?? new Date().toISOString());
    const zone = context.timeZone ?? "UTC";
    const day = onDate ?? /\b(today|tomorrow)\b/i.exec(text)?.[1].toLowerCase();
    const daily = /every\s+day|daily/i.test(text);
    const weekly = /every\s+week|weekly/i.test(text);
    const title = /pill|blood pressure/i.test(text) ? "Take my pills" :
        text.replace(/^remind me(?: to)?\s*/i, "").replace(/\s*(?:every day|daily)?\s*at\s+\d.*$/i, "").trim().slice(0, 60) || "Reminder";
    const reply = {
        sentences: ["I prepared a reminder card for you.", "Please review and tap Save to add it."],
        action: { type: "reminder", title, start: null, recurrence: daily ? "daily" : weekly ? "weekly" : "none", times: null, days: null },
        needsClarification: null
    };
    const at = /\bat\s+(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?)?(?![\w:])/i.exec(text);
    const named = /\b(noon|midnight)\b/i.exec(text)?.[1].toLowerCase();
    if (!at && !named)
        return reply;
    const hour = at ? Number(at[1]) : named === "noon" ? 12 : 0;
    const minute = Number(at?.[2] || 0);
    if (hour > 23 || minute > 59)
        return reply;
    const meridiem = at?.[3]?.[0].toLowerCase() ??
        (/\bmorning\b/i.test(text) ? "a" : /\b(afternoon|evening|night)\b/i.test(text) ? "p" : undefined);
    if (meridiem && (hour === 0 || hour > 12))
        return reply;
    if (at && hour >= 1 && hour <= 12 && !meridiem && !(at[2] && at[1].startsWith("0"))) {
        const label = hour + ":" + String(minute).padStart(2, "0");
        const options = [];
        for (const period of ["AM", "PM"]) {
            const time = hhmm(hour % 12 + (period === "PM" ? 12 : 0), minute);
            const start = nextStart(time, now, zone, day);
            if (start)
                options.push({ label: label + " " + period, start });
        }
        if (options.length === 2) {
            reply.sentences = ["Do you mean " + label + " in the morning or in the evening?"];
            reply.needsClarification = { field: "start", reason: "ambiguous-ampm", options };
        }
        return reply;
    }
    const resolvedHour = meridiem ? hour % 12 + (meridiem === "p" ? 12 : 0) : hour;
    const time = hhmm(resolvedHour, minute);
    const start = nextStart(time, now, zone, day);
    if (start && reply.action) {
        reply.action.start = start;
        if (daily || weekly)
            reply.action.times = [time];
    }
    return reply;
}
