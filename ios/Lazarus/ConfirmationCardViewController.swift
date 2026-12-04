// The Confirmation_Card: review and edit a suggested reminder or event, then save it with EventKit
// (voice-assistant 13.1, 13.4-13.6, 14.1-14.10, 15.1-15.7, 16.6-16.14, 18.1, 18.2).
//
// Present it modally inside a navigation controller:
//     let card = ConfirmationCardViewController(source: source, dependencies: dependencies)
//     present(card.wrappedInNavigationController(), animated: true)
// or `ConfirmationCardViewController.present(from:source:dependencies:)`.
// Nothing is written to EventKit until the user taps Save (or Retry). "Saved" appears only after the
// saver reports success for every Save_Item.
import UIKit
import LazarusKit

/// The Action_Source: the action and optional clarification taken from an Ask_Response or an
/// Explain_Response.
struct ConfirmationSource {
    let action: ActionItem
    let needsClarification: NeedsClarification?

    init(action: ActionItem, needsClarification: NeedsClarification?) {
        self.action = action
        self.needsClarification = needsClarification
    }

    /// Nil when the response has no action.
    init?(_ response: AskResponse) {
        guard let action = response.action else { return nil }
        self.init(action: action, needsClarification: response.needsClarification)
    }

    /// Nil when the response has no action.
    init?(_ response: ExplainResponse) {
        guard let action = response.action else { return nil }
        self.init(action: action, needsClarification: response.needsClarification)
    }
}

final class ConfirmationCardViewController: UIViewController, UITextFieldDelegate {

    // MARK: - Inputs

    private let source: ConfirmationSource
    private let saver: EventKitSaving
    private let now: () -> Date
    private let calendar: Calendar

    /// Invoked once when every item in the save plan has been committed to EventKit.
    var onSaved: (() -> Void)?

    // MARK: - State

    private var draft: ActionDraft
    private var clarificationResolved: Bool
    private var selectedOption: Int?

    private enum PickerTarget: Equatable {
        case starts
        case addTime
        case editTime(String)
    }
    private var pickerTarget: PickerTarget?
    private var pickerDate = Date()

    /// Message under the fields (duplicate time, past start, failures). Cleared by the next edit.
    private var statusMessage: String?
    private var hasFailure = false
    private var isSaving = false
    private var isSaved = false
    private var plan: [SaveItem] = []
    private var written: [Bool] = []

    private var writtenCount: Int { return written.filter { $0 }.count }
    private var isLocked: Bool { return isSaving || isSaved || writtenCount > 0 }
    private var hasUnresolvedClarification: Bool {
        return source.needsClarification != nil && !clarificationResolved
    }

    // MARK: - Views

    private let content = ScrollingStackView()
    private let headingLabel = UIFactory.makeLabel(style: .title2)
    private let titleCaption = UIFactory.makeLabel(text: Copy.fieldTitle, style: .headline)
    private let titleField = UIFactory.makeTextField(placeholder: Copy.fieldTitle)
    private let titleError = UIFactory.makeLabel(text: Copy.enterValidTitle, style: .callout, color: Palette.errorText)
    private let fieldsStack = UIStackView()
    private let statusLabel = UIFactory.makeLabel(style: .body)
    private let primaryButton = UIFactory.makeButton(title: Copy.save, style: .primary)
    private let closeButton = UIFactory.makeButton(title: Copy.cancel, style: .secondary)

    private static let allDays: [(Weekday, String)] = [
        (.mon, Copy.weekdayMon), (.tue, Copy.weekdayTue), (.wed, Copy.weekdayWed),
        (.thu, Copy.weekdayThu), (.fri, Copy.weekdayFri), (.sat, Copy.weekdaySat),
        (.sun, Copy.weekdaySun)
    ]
    private static let checkPrefix = "\u{2713} "

    // MARK: - Init

    init(source: ConfirmationSource,
         saver: EventKitSaving,
         now: @escaping () -> Date = { Date() },
         calendar: Calendar = Calendar.current) {
        self.source = source
        self.saver = saver
        self.now = now
        self.calendar = calendar
        self.draft = ActionDraft(action: source.action)   // 13.4: unchanged
        self.clarificationResolved = source.needsClarification == nil
        super.init(nibName: nil, bundle: nil)
    }

    convenience init(source: ConfirmationSource, dependencies: AppDependencies) {
        self.init(source: source, saver: dependencies.eventKitSaver)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// The card inside a navigation controller (navigation bar hidden), ready to present modally.
    func wrappedInNavigationController() -> UINavigationController {
        let navigation = UINavigationController(rootViewController: self)
        navigation.modalPresentationStyle = .fullScreen
        return navigation
    }

    static func present(from presenter: UIViewController,
                        source: ConfirmationSource,
                        dependencies: AppDependencies,
                        onSaved: (() -> Void)? = nil) {
        let card = ConfirmationCardViewController(source: source, dependencies: dependencies)
        card.onSaved = onSaved
        presenter.present(card.wrappedInNavigationController(), animated: true, completion: nil)
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        content.install(in: self)

        headingLabel.text = draft.type == .reminder ? Copy.reminderHeading : Copy.eventHeading
        headingLabel.accessibilityTraits = .header

        titleField.text = draft.title
        titleField.delegate = self
        titleField.returnKeyType = .done
        titleField.autocorrectionType = .default
        titleField.addTarget(self, action: #selector(titleChanged), for: .editingChanged)

        fieldsStack.axis = .vertical
        fieldsStack.alignment = .fill
        fieldsStack.distribution = .fill
        fieldsStack.spacing = 12
        fieldsStack.translatesAutoresizingMaskIntoConstraints = false

        primaryButton.addTarget(self, action: #selector(primaryTapped), for: .touchUpInside)
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        content.addArranged(headingLabel)
        content.addArranged(titleCaption)
        content.addArranged(titleField)
        content.addArranged(titleError)
        content.addArranged(fieldsStack)
        content.addArranged(statusLabel)
        content.addArranged(primaryButton)
        content.addArranged(closeButton)

        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory,
           isViewLoaded {
            rebuildFields()
        }
    }

    // MARK: - Refresh

    private func refresh() {
        rebuildFields()
        refreshChrome()
    }

    /// Title, status line, and buttons: everything outside the rebuilt fields.
    private func refreshChrome() {
        titleField.isEnabled = !isLocked
        titleError.isHidden = draft.hasValidTitle

        let saveEnabled = draft.isSaveEnabled(hasUnresolvedClarification: hasUnresolvedClarification)
        let text: String?
        if isSaved {
            text = Copy.saved
        } else if isSaving {
            text = Copy.saving
        } else if let message = statusMessage {
            text = message
        } else if !saveEnabled && writtenCount == 0 {
            text = draft.missingFieldsMessage(hasUnresolvedClarification: hasUnresolvedClarification)
        } else {
            text = nil
        }
        statusLabel.text = text
        statusLabel.isHidden = text == nil

        primaryButton.setTitle(hasFailure ? Copy.retry : Copy.save, for: .normal)
        primaryButton.isEnabled = !isSaving && !isSaved && (writtenCount > 0 || saveEnabled)

        closeButton.setTitle(writtenCount > 0 ? Copy.done : Copy.cancel, for: .normal)
        closeButton.isEnabled = !isSaving
    }

    private func announce(_ text: String?) {
        if let text = text {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }

    // MARK: - Fields

    private func rebuildFields() {
        for view in fieldsStack.arrangedSubviews {
            fieldsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        addClarificationSection()
        addStartsSection()
        addRepeatSection()
        addTimesSection()
        addDaysSection()
    }

    private func caption(_ text: String) -> UILabel {
        let label = UIFactory.makeLabel(text: text, style: .headline)
        label.accessibilityTraits = .header
        return label
    }

    private var largeText: Bool {
        return traitCollection.preferredContentSizeCategory.isAccessibilityCategory
    }

    /// A choice or action button. A selected choice shows a check mark in its title and the selected
    /// trait, so selection never relies on color alone.
    private func makeChoice(title: String, selected: Bool, tag: Int, action: Selector,
                            enabled: Bool = true, accessibilityLabel: String? = nil) -> WrappingButton {
        let button = UIFactory.makeButton(title: selected ? ConfirmationCardViewController.checkPrefix + title : title,
                                          style: selected ? .primary : .secondary,
                                          textStyle: .body)
        button.tag = tag
        button.isEnabled = enabled && !isLocked
        button.accessibilityLabel = accessibilityLabel ?? title
        if selected { button.accessibilityTraits.insert(.selected) }
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func addClarificationSection() {
        guard let clarification = source.needsClarification else { return }
        fieldsStack.addArrangedSubview(caption(Copy.chooseATime))
        for (index, option) in clarification.options.enumerated() {
            fieldsStack.addArrangedSubview(makeChoice(title: option.label,
                                                      selected: selectedOption == index,
                                                      tag: index,
                                                      action: #selector(optionTapped(_:))))
        }
    }

    private func addStartsSection() {
        fieldsStack.addArrangedSubview(caption(Copy.fieldStarts))
        let title = draft.start.map { startFormatter().string(from: $0) } ?? Copy.notSet
        let button = makeChoice(title: title, selected: false, tag: 0, action: #selector(startsTapped),
                                accessibilityLabel: Copy.fieldStarts + ", " + title)
        fieldsStack.addArrangedSubview(button)
        if pickerTarget == .starts && !isLocked {
            fieldsStack.addArrangedSubview(makePickerPanel(mode: .dateAndTime))
        }
    }

    private func addRepeatSection() {
        fieldsStack.addArrangedSubview(caption(Copy.fieldRepeat))
        if draft.recurrence == nil {
            fieldsStack.addArrangedSubview(UIFactory.makeLabel(text: Copy.notSet, style: .body,
                                                              color: Palette.textSecondary))
        }
        let choices: [(Recurrence, String)] = [(.none, Copy.repeatOneTime), (.daily, Copy.repeatDaily),
                                               (.weekly, Copy.repeatWeekly)]
        for (index, choice) in choices.enumerated() {
            fieldsStack.addArrangedSubview(makeChoice(title: choice.1,
                                                      selected: draft.recurrence == choice.0,
                                                      tag: index,
                                                      action: #selector(repeatTapped(_:))))
        }
    }

    private func addTimesSection() {
        if draft.recurrence == Recurrence.none { return }   // 15.7
        fieldsStack.addArrangedSubview(caption(Copy.fieldTimes))
        let canEdit = draft.recurrence == .daily || draft.recurrence == .weekly
        let times = draft.times ?? []
        if times.isEmpty {
            fieldsStack.addArrangedSubview(UIFactory.makeLabel(text: Copy.notSet, style: .body,
                                                              color: Palette.textSecondary))
        }
        guard canEdit else { return }
        for (index, hhmm) in times.enumerated() {
            let display = DisplayTime.format(hhmm)
            let timeButton = makeChoice(title: display, selected: false, tag: index,
                                        action: #selector(timeTapped(_:)))
            let removeButton = makeChoice(title: Copy.remove, selected: false, tag: index,
                                          action: #selector(removeTimeTapped(_:)),
                                          accessibilityLabel: Copy.remove + " " + display)
            let row = UIStackView(arrangedSubviews: [timeButton, removeButton])
            row.axis = largeText ? .vertical : .horizontal
            row.alignment = .fill
            row.distribution = largeText ? .fill : .fillEqually
            row.spacing = 8
            fieldsStack.addArrangedSubview(row)
        }
        fieldsStack.addArrangedSubview(makeChoice(title: Copy.addTime, selected: false, tag: 0,
                                                  action: #selector(addTimeTapped)))
        if let target = pickerTarget, !isLocked {
            switch target {
            case .addTime, .editTime:
                fieldsStack.addArrangedSubview(makePickerPanel(mode: .time))
            case .starts:
                break
            }
        }
    }

    private func addDaysSection() {
        if draft.recurrence == Recurrence.none { return }   // 15.7
        fieldsStack.addArrangedSubview(caption(Copy.fieldDays))
        let days = draft.days ?? []
        if draft.recurrence != .weekly {
            if days.isEmpty {
                fieldsStack.addArrangedSubview(UIFactory.makeLabel(text: Copy.notSet, style: .body,
                                                                  color: Palette.textSecondary))
            }
            return
        }
        let buttons: [WrappingButton] = ConfirmationCardViewController.allDays.enumerated().map { index, entry in
            makeChoice(title: entry.1, selected: days.contains(entry.0), tag: index,
                       action: #selector(dayTapped(_:)))
        }
        let perRow = largeText ? 1 : 4
        var start = 0
        while start < buttons.count {
            let slice = Array(buttons[start..<min(start + perRow, buttons.count)])
            let row = UIStackView(arrangedSubviews: slice)
            row.axis = .horizontal
            row.alignment = .fill
            row.distribution = .fillEqually
            row.spacing = 8
            // Pad a short last row so buttons keep the same width.
            if slice.count < perRow && perRow > 1 {
                for _ in slice.count..<perRow {
                    let filler = UIView()
                    filler.isAccessibilityElement = false
                    row.addArrangedSubview(filler)
                }
            }
            fieldsStack.addArrangedSubview(row)
            start += perRow
        }
        if days.isEmpty {
            fieldsStack.addArrangedSubview(UIFactory.makeLabel(text: Copy.notSet, style: .body,
                                                              color: Palette.textSecondary))
        }
    }

    // MARK: - Picker panel

    private func makePickerPanel(mode: UIDatePicker.Mode) -> UIView {
        let picker = UIDatePicker()
        picker.translatesAutoresizingMaskIntoConstraints = false
        picker.datePickerMode = mode
        picker.calendar = calendar
        picker.timeZone = calendar.timeZone
        picker.locale = Locale(identifier: "en_US")
        picker.date = pickerDate
        picker.addTarget(self, action: #selector(pickerChanged(_:)), for: .valueChanged)

        let ok = UIFactory.makeButton(title: Copy.ok, style: .primary, textStyle: .body)
        ok.addTarget(self, action: #selector(pickerConfirmed), for: .touchUpInside)
        let cancel = UIFactory.makeButton(title: Copy.cancel, style: .secondary, textStyle: .body)
        cancel.addTarget(self, action: #selector(pickerCancelled), for: .touchUpInside)
        let buttons = UIStackView(arrangedSubviews: [ok, cancel])
        buttons.axis = largeText ? .vertical : .horizontal
        buttons.alignment = .fill
        buttons.distribution = largeText ? .fill : .fillEqually
        buttons.spacing = 8

        let panel = UIStackView(arrangedSubviews: [picker, buttons])
        panel.axis = .vertical
        panel.alignment = .fill
        panel.spacing = 8
        return panel
    }

    private func openPicker(_ target: PickerTarget, initial: Date) {
        guard !isLocked else { return }
        view.endEditing(true)
        pickerTarget = target
        pickerDate = initial
        rebuildFields()
    }

    private func date(forTime hhmm: String?) -> Date {
        let base = now()
        if let hhmm = hhmm, hhmm.count == 5 {
            let parts = hhmm.split(separator: ":")
            if parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
               let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base) {
                return date
            }
        }
        return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: base) ?? base
    }

    private func hhmm(from date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    private func startFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }

    private static func parseStart(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }

    // MARK: - Edit actions

    /// Clears any message from an earlier action and failure state when the user edits.
    private func didEdit() {
        if writtenCount == 0 {
            statusMessage = nil
            hasFailure = false
        }
    }

    @objc private func titleChanged() {
        draft.title = titleField.text ?? ""
        didEdit()
        refreshChrome()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    @objc private func optionTapped(_ sender: UIButton) {
        guard let clarification = source.needsClarification, !isLocked,
              sender.tag >= 0, sender.tag < clarification.options.count,
              let start = ConfirmationCardViewController.parseStart(clarification.options[sender.tag].start)
        else { return }
        draft = SavePlan.applyClarification(draft, optionStart: start, calendar: calendar)   // 14.4, 14.5
        selectedOption = sender.tag
        clarificationResolved = true
        pickerTarget = nil
        didEdit()
        refresh()
    }

    @objc private func startsTapped() {
        openPicker(.starts, initial: draft.start ?? now())
    }

    @objc private func repeatTapped(_ sender: UIButton) {
        guard !isLocked else { return }
        let values: [Recurrence] = [.none, .daily, .weekly]
        guard sender.tag >= 0, sender.tag < values.count else { return }
        draft.recurrence = values[sender.tag]
        pickerTarget = nil
        didEdit()
        refresh()
    }

    @objc private func dayTapped(_ sender: UIButton) {
        guard !isLocked, sender.tag >= 0, sender.tag < ConfirmationCardViewController.allDays.count else { return }
        let day = ConfirmationCardViewController.allDays[sender.tag].0
        var days = draft.days ?? []
        if let index = days.firstIndex(of: day) {
            days.remove(at: index)
        } else {
            days.append(day)
        }
        let order = ConfirmationCardViewController.allDays.map { $0.0 }
        days.sort { (order.firstIndex(of: $0) ?? 0) < (order.firstIndex(of: $1) ?? 0) }
        draft.days = days
        didEdit()
        refresh()
    }

    @objc private func addTimeTapped() {
        openPicker(.addTime, initial: date(forTime: nil))
    }

    @objc private func timeTapped(_ sender: UIButton) {
        guard let times = draft.times, sender.tag >= 0, sender.tag < times.count else { return }
        openPicker(.editTime(times[sender.tag]), initial: date(forTime: times[sender.tag]))
    }

    @objc private func removeTimeTapped(_ sender: UIButton) {
        guard !isLocked, let times = draft.times, sender.tag >= 0, sender.tag < times.count else { return }
        draft.removeTime(times[sender.tag])
        pickerTarget = nil
        didEdit()
        refresh()
    }

    @objc private func pickerChanged(_ sender: UIDatePicker) {
        pickerDate = sender.date
    }

    @objc private func pickerCancelled() {
        pickerTarget = nil
        rebuildFields()
    }

    @objc private func pickerConfirmed() {
        guard let target = pickerTarget, !isLocked else { return }
        pickerTarget = nil
        didEdit()
        switch target {
        case .starts:
            // Only a confirmed picker value sets `start` (14.6); it also resolves a clarification (14.9).
            draft.start = pickerDate
            clarificationResolved = true
            selectedOption = nil
        case .addTime:
            if draft.addTime(hhmm(from: pickerDate)) == .duplicate {
                statusMessage = Copy.timeAlreadyListed
            }
        case .editTime(let old):
            if draft.replaceTime(old, with: hhmm(from: pickerDate)) == .duplicate {
                statusMessage = Copy.timeAlreadyListed
            }
        }
        refresh()
    }

    // MARK: - Save (16.6-16.14)

    @objc private func primaryTapped() {
        guard !isSaving, !isSaved else { return }
        view.endEditing(true)
        pickerTarget = nil

        if writtenCount == 0 {
            // First attempt, or a retry before anything was written: plan from the current draft.
            guard draft.isSaveEnabled(hasUnresolvedClarification: hasUnresolvedClarification) else {
                refresh()
                return
            }
            if SavePlan.isPastOneTime(draft, now: now()) {
                statusMessage = Copy.chooseFutureStart   // 16.6: zero writes
                hasFailure = false
                refresh()
                announce(statusMessage)
                return
            }
            plan = SavePlan.build(draft, calendar: calendar)
            written = [Bool](repeating: false, count: plan.count)
            if plan.isEmpty {
                fail(Copy.notSavedTryAgain)
                return
            }
        }

        let pending = plan.indices.filter { !written[$0] }
        statusMessage = nil
        isSaving = true
        refresh()
        announce(Copy.saving)
        saver.save(items: pending.map { plan[$0] }) { [weak self] result in
            self?.handle(result, pending: pending)
        }
    }

    private func handle(_ result: EventKitSaveResult, pending: [Int]) {
        isSaving = false
        switch result {
        case .accessDenied(let type):
            fail(type == .reminder ? Copy.notSavedAllowReminders : Copy.notSavedAllowCalendars)
        case .noDefaultContainer:
            fail(Copy.notSavedTryAgain)
        case .items(let outcomes):
            // A count mismatch is treated as every pending item failing.
            if outcomes.count == pending.count {
                for (position, index) in pending.enumerated() where outcomes[position] {
                    written[index] = true
                }
            }
            if written.allSatisfy({ $0 }) {
                isSaved = true
                hasFailure = false
                statusMessage = nil
                refresh()
                announce(Copy.saved)
                onSaved?()
                return
            }
            let failedTimes: [String] = plan.indices.filter { !written[$0] }.compactMap { plan[$0].hhmm }
            if writtenCount == 0 || failedTimes.isEmpty {
                fail(Copy.notSavedTryAgain)
            } else {
                fail(DisplayTime.partialFailureMessage(failedTimes: failedTimes))
            }
        }
    }

    private func fail(_ message: String) {
        isSaving = false
        hasFailure = true
        statusMessage = message
        refresh()
        announce(message)
    }

    // MARK: - Close (13.5, 13.6)

    @objc private func closeTapped() {
        guard !isSaving else { return }
        if let navigation = navigationController {
            navigation.dismiss(animated: true, completion: nil)
        } else {
            dismiss(animated: true, completion: nil)
        }
    }
}
