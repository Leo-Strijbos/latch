import SwiftUI
import AppKit
import AVFoundation

struct MainView: View {
    @StateObject private var focusLock = FocusLockController()
    @State private var notes: [NoteFile]
    @State private var selectedNoteID: String
    @State private var noteText: String
    @State private var slashMenuPosition: CGPoint?
    @State private var noteBeingRenamed: NoteFile?
    @State private var renameText = ""
    @State private var isCursorOnTitleLine = false
    @AppStorage("typing.sound.name") private var typingSoundName = "Custom"

    init() {
        let loadedNotes = NoteStore.listNotes()
        let selectedNote = loadedNotes.first
        _notes = State(initialValue: loadedNotes)
        _selectedNoteID = State(initialValue: selectedNote?.id ?? "")
        _noteText = State(initialValue: NoteStore.load(selectedNote))
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            FocusBackground()

            HStack(spacing: 0) {
                if !focusLock.isLocked {
                    NoteSidebar(
                        notes: notes,
                        selectedNoteID: selectedNoteID,
                        onSelect: selectNote,
                        onCreate: createNote,
                        onRename: beginRename,
                        onDelete: deleteNote
                    )
                    .frame(width: 230)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                }

                MarkdownEditor(
                    text: $noteText,
                    onSlash: { point in
                        slashMenuPosition = point
                    },
                    onTitleLineFocusChange: { isFocused in
                        isCursorOnTitleLine = isFocused

                        if !isFocused {
                            renameSelectedNoteFromHeadingIfNeeded()
                        }
                    },
                    onKeyPress: {
                        KeyboardClickPlayer.shared.play(soundName: typingSoundName)
                    }
                )
                .padding(.horizontal, focusLock.isLocked ? 84 : 58)
                .padding(.vertical, 64)
                .onChange(of: noteText) { _, newValue in
                    NoteStore.scheduleSave(noteID: selectedNoteID, text: newValue)

                    if !isCursorOnTitleLine {
                        renameSelectedNoteFromHeadingIfNeeded()
                    }
                }
                .opacity(notes.isEmpty ? 0 : 1)
                .overlay {
                    if notes.isEmpty {
                        EmptyNotesView()
                    }
                }
            }

            if let slashMenuPosition {
                SlashMenu { item in
                    insert(item)
                    self.slashMenuPosition = nil
                }
                .position(slashMenuPosition)
            }

            LockButton(controller: focusLock)
                .padding(24)

            if !focusLock.isLocked {
                SoundPickerButton(soundName: $typingSoundName)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .background(FocusWindowAccessor { window in
            focusLock.window = window
        })
        .alert("Rename Note", isPresented: Binding(
            get: { noteBeingRenamed != nil },
            set: { if !$0 { noteBeingRenamed = nil } }
        )) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                finishRename()
            }
            Button("Cancel", role: .cancel) {
                noteBeingRenamed = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusNoteAppDidResignActive)) { _ in
            focusLock.returnToFocusIfNeeded()
        }
        .onChange(of: focusLock.isLocked) { _, isLocked in
            if isLocked {
                NoteStore.save(noteID: selectedNoteID, text: noteText)
                slashMenuPosition = nil
            }
        }
        .onAppear {
            if !["Off", "Custom"].contains(typingSoundName) {
                typingSoundName = "Custom"
            }
            AppPaths.ensureCustomSoundsDirectory()
        }
    }

    private func insert(_ item: SlashItem) {
        if noteText.hasSuffix("/") {
            noteText.removeLast()
        }

        if !noteText.isEmpty, !noteText.hasSuffix("\n") {
            noteText.append("\n")
        }

        noteText.append(item.markdown)
    }

    private func selectNote(_ note: NoteFile) {
        guard note.id != selectedNoteID else { return }

        NoteStore.save(noteID: selectedNoteID, text: noteText)
        selectedNoteID = note.id
        noteText = NoteStore.load(note)
        slashMenuPosition = nil
        isCursorOnTitleLine = false
    }

    private func createNote() {
        NoteStore.save(noteID: selectedNoteID, text: noteText)
        let note = NoteStore.createNote()
        notes = NoteStore.listNotes()
        selectedNoteID = note.id
        noteText = NoteStore.load(note)
        slashMenuPosition = nil
        isCursorOnTitleLine = false
    }

    private func beginRename(_ note: NoteFile) {
        noteBeingRenamed = note
        renameText = note.title
    }

    private func finishRename() {
        guard let noteBeingRenamed else { return }

        NoteStore.save(noteID: selectedNoteID, text: noteText)
        let renamed = NoteStore.rename(noteBeingRenamed, to: renameText)
        notes = NoteStore.listNotes()
        selectedNoteID = renamed.id
        noteText = NoteStore.load(renamed)
        self.noteBeingRenamed = nil
    }

    private func deleteNote(_ note: NoteFile) {
        NoteStore.delete(note)
        notes = NoteStore.listNotes()

        if note.id == selectedNoteID || notes.allSatisfy({ $0.id != selectedNoteID }) {
            let fallback = notes.first
            selectedNoteID = fallback?.id ?? ""
            noteText = NoteStore.load(fallback)
            isCursorOnTitleLine = false
        }
    }

    private func renameSelectedNoteFromHeadingIfNeeded() {
        guard let currentNote = notes.first(where: { $0.id == selectedNoteID }),
              let headingTitle = firstHeadingTitle(in: noteText),
              headingTitle != currentNote.title else {
            return
        }

        NoteStore.save(noteID: selectedNoteID, text: noteText)
        let renamed = NoteStore.rename(currentNote, to: headingTitle)
        notes = NoteStore.listNotes()
        selectedNoteID = renamed.id
    }

    private func firstHeadingTitle(in text: String) -> String? {
        guard let firstLine = text.components(separatedBy: .newlines).first,
              firstLine.hasPrefix("# ") else {
            return nil
        }

        let title = String(firstLine.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }
}

private struct FocusBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(nsColor: .white),
                Color(red: 0.94, green: 0.97, blue: 1.0),
                Color(red: 0.98, green: 0.98, blue: 0.96)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
        .overlay(.ultraThinMaterial.opacity(0.78))
    }
}

private struct LockButton: View {
    @ObservedObject var controller: FocusLockController
    @State private var isHovering = false
    private var tooltip: String {
        controller.isLocked ? "Hold for 3 seconds to unlock" : "Press to lock"
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.white.opacity(0.62))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(.white.opacity(0.9), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.12), radius: 24, x: 0, y: 14)

            Circle()
                .trim(from: 0, to: controller.unlockProgress)
                .stroke(Color.black.opacity(0.58), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 40, height: 40)

            Image(systemName: controller.isLocked ? "lock.fill" : "lock.open.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.74))
        }
        .frame(width: 58, height: 58)
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .trailing) {
            if isHovering {
                Text(tooltip)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.72))
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(.white.opacity(0.82), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.1), radius: 12, x: 0, y: 8)
                    .offset(x: -68)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .background(TooltipView(text: tooltip))
        .help(tooltip)
        .accessibilityHint(Text(tooltip))
        .accessibilityAddTraits(.isButton)
        .onHover { isHovering = $0 }
        .onTapGesture {
            if !controller.isLocked {
                controller.lock()
            }
        }
        .onLongPressGesture(
            minimumDuration: 3,
            maximumDistance: 24,
            pressing: { isPressing in
                if isPressing {
                    controller.beginUnlockHold()
                } else {
                    controller.cancelUnlockHold()
                }
            },
            perform: {
                controller.completeUnlockHold()
            }
        )
    }
}

private struct TooltipView: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.toolTip = text
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        nsView.toolTip = text
    }
}

private struct SoundPickerButton: View {
    @Binding var soundName: String
    @State private var isHovering = false

    private var isSoundOn: Bool {
        soundName != "Off"
    }

    var body: some View {
        Button {
            soundName = isSoundOn ? "Off" : "Custom"
            KeyboardClickPlayer.shared.play(soundName: soundName, force: true)
        } label: {
            Image(systemName: isSoundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.62))
                .frame(width: 34, height: 34)
                .background(.white.opacity(0.56), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(.white.opacity(0.82), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .help(isSoundOn ? "Typing sound on" : "Typing sound off")
        .onHover { isHovering = $0 }
        .overlay(alignment: .trailing) {
            if isHovering {
                Text(isSoundOn ? "Typing sound on" : "Typing sound off")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.72))
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(.white.opacity(0.82), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.1), radius: 12, x: 0, y: 8)
                    .offset(x: -44)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
    }
}

private struct NoteSidebar: View {
    let notes: [NoteFile]
    let selectedNoteID: String
    let onSelect: (NoteFile) -> Void
    let onCreate: () -> Void
    let onRename: (NoteFile) -> Void
    let onDelete: (NoteFile) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Notes")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.54))

                Spacer()

                Button(action: onCreate) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .help("Create note")
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)

            ScrollView {
                VStack(spacing: 3) {
                    ForEach(notes) { note in
                        NoteRow(
                            note: note,
                            isSelected: note.id == selectedNoteID,
                            onSelect: { onSelect(note) },
                            onRename: { onRename(note) },
                            onDelete: { onDelete(note) }
                        )
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 16)
            }
        }
        .background(.ultraThinMaterial.opacity(0.72))
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(.white.opacity(0.46))
                .frame(width: 1)
        }
    }
}

private struct NoteRow: View {
    let note: NoteFile
    let isSelected: Bool
    let onSelect: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onSelect) {
                Text(note.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(Color.black.opacity(isSelected ? 0.82 : 0.62))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 8)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button("Rename", action: onRename)
                Button("Delete", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.46))
                    .frame(width: 26, height: 26)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.white.opacity(0.56) : Color.clear)
        }
    }
}

private struct EmptyNotesView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "note.text")
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(Color.black.opacity(0.34))

            Text("No notes")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.34))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SlashItem: Identifiable {
    let id: String
    let title: String
    let icon: String
    let markdown: String
}

private struct SlashMenu: View {
    let onInsert: (SlashItem) -> Void

    private let items: [SlashItem] = [
        SlashItem(id: "heading", title: "Heading", icon: "textformat.size", markdown: "# "),
        SlashItem(id: "todo", title: "To-do", icon: "checklist", markdown: "- [ ] "),
        SlashItem(id: "quote", title: "Quote", icon: "quote.opening", markdown: "> "),
        SlashItem(id: "code", title: "Code", icon: "curlybraces", markdown: "```\n\n```")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(items) { item in
                Button {
                    onInsert(item)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.icon)
                            .frame(width: 18)

                        Text(item.title)
                            .font(.system(size: 14, weight: .medium))
                    }
                    .foregroundStyle(Color.black.opacity(0.78))
                    .frame(width: 150, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.8), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.14), radius: 24, x: 0, y: 12)
    }
}

private struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    let onSlash: (CGPoint) -> Void
    let onTitleLineFocusChange: (Bool) -> Void
    let onKeyPress: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .noBorder
        scrollView.autohidesScrollers = true

        let textView = KeyboardTextView()
        textView.onKeyPress = onKeyPress
        textView.minSize = NSSize(width: 0, height: scrollView.contentSize.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true

        textView.delegate = context.coordinator
        textView.string = text
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 0, height: 24)
        textView.font = NSFont.monospacedSystemFont(ofSize: 22, weight: .regular)
        textView.textColor = NSColor.black.withAlphaComponent(0.82)
        textView.insertionPointColor = NSColor.black.withAlphaComponent(0.78)
        textView.typingAttributes = [
            .font: NSFont.monospacedSystemFont(ofSize: 22, weight: .regular),
            .foregroundColor: NSColor.black.withAlphaComponent(0.82)
        ]
        scrollView.documentView = textView

        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let textView = nsView.documentView as? NSTextView else {
            return
        }

        if textView.string != text {
            textView.string = text
        }

        if let textView = textView as? KeyboardTextView {
            textView.onKeyPress = onKeyPress
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        private let parent: MarkdownEditor

        init(_ parent: MarkdownEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }

            parent.text = textView.string

            if textView.string.hasSuffix("/") {
                parent.onSlash(currentCaretPoint(in: textView))
            }

            parent.onTitleLineFocusChange(isCursorOnTitleLine(in: textView))
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }

            parent.onTitleLineFocusChange(isCursorOnTitleLine(in: textView))
        }

        private func currentCaretPoint(in textView: NSTextView) -> CGPoint {
            guard let window = textView.window,
                  let contentView = window.contentView else {
                return CGPoint(x: 180, y: 180)
            }

            var actualRange = NSRange(location: 0, length: 0)
            let caretScreenRect = textView.firstRect(
                forCharacterRange: textView.selectedRange(),
                actualRange: &actualRange
            )
            let caretWindowRect = window.convertFromScreen(caretScreenRect)
            let caretInContent = contentView.convert(caretWindowRect, from: nil)
            let bounds = contentView.bounds
            let menuSize = CGSize(width: 174, height: 168)
            let edgeMargin: CGFloat = 22
            let cursorMargin: CGFloat = 12

            let proposedX = caretInContent.maxX + cursorMargin + menuSize.width / 2
            let proposedYFromBottom = caretInContent.minY - cursorMargin - menuSize.height / 2
            let clampedX = min(max(proposedX, edgeMargin + menuSize.width / 2), bounds.width - edgeMargin - menuSize.width / 2)
            let clampedYFromBottom = min(max(proposedYFromBottom, edgeMargin + menuSize.height / 2), bounds.height - edgeMargin - menuSize.height / 2)

            return CGPoint(x: clampedX, y: bounds.height - clampedYFromBottom)
        }

        private func isCursorOnTitleLine(in textView: NSTextView) -> Bool {
            let nsString = textView.string as NSString
            let cursorLocation = min(textView.selectedRange().location, nsString.length)
            let firstLineRange = nsString.lineRange(for: NSRange(location: 0, length: 0))
            var titleLineEnd = NSMaxRange(firstLineRange)

            if titleLineEnd > 0 {
                let lastCharacter = nsString.character(at: titleLineEnd - 1)
                if lastCharacter == 10 || lastCharacter == 13 {
                    titleLineEnd -= 1
                }
            }

            return cursorLocation <= titleLineEnd
        }
    }
}

private final class KeyboardTextView: NSTextView {
    var onKeyPress: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if handleListIndentation(for: event) || handleListContinuation(for: event) {
            return
        }

        if !event.isARepeat, shouldClick(for: event) {
            onKeyPress?()
        }

        super.keyDown(with: event)
    }

    override func insertTab(_ sender: Any?) {
        if indentCurrentBulletLine() {
            return
        }

        super.insertTab(sender)
    }

    override func insertBacktab(_ sender: Any?) {
        if unindentCurrentBulletLine() {
            return
        }

        super.insertBacktab(sender)
    }

    private func handleListIndentation(for event: NSEvent) -> Bool {
        let modifierMask = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard event.charactersIgnoringModifiers == "\t",
              !modifierMask.contains(.command),
              !modifierMask.contains(.control),
              !modifierMask.contains(.option) else {
            return false
        }

        if modifierMask.contains(.shift) {
            return unindentCurrentBulletLine()
        }

        return indentCurrentBulletLine()
    }

    private func indentCurrentBulletLine() -> Bool {
        guard let bulletLine = currentBulletLine() else {
            return false
        }

        onKeyPress?()
        insertText("    ", replacementRange: NSRange(location: bulletLine.lineRange.location, length: 0))
        return true
    }

    private func unindentCurrentBulletLine() -> Bool {
        guard let bulletLine = currentBulletLine(), bulletLine.leadingIndentLength > 0 else {
            return false
        }

        onKeyPress?()
        let length = min(4, bulletLine.leadingIndentLength)
        insertText("", replacementRange: NSRange(location: bulletLine.lineRange.location, length: length))
        return true
    }

    private func currentBulletLine() -> (lineRange: NSRange, leadingIndentLength: Int)? {
        guard selectedRange().length == 0 else {
            return nil
        }

        let nsString = string as NSString
        let cursorLocation = min(selectedRange().location, nsString.length)
        let lineRange = nsString.lineRange(for: NSRange(location: cursorLocation, length: 0))
        let line = nsString.substring(with: lineRange).trimmingCharacters(in: .newlines)
        let leadingIndentLength = line.prefix { character in
            character == " " || character == "\t"
        }.count
        let unindentedLine = line.dropFirst(leadingIndentLength)
        guard unindentedLine.hasPrefix("- ") else {
            return nil
        }

        return (lineRange, leadingIndentLength)
    }

    private func handleListContinuation(for event: NSEvent) -> Bool {
        guard event.keyCode == 36 || event.keyCode == 76,
              event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
              selectedRange().length == 0 else {
            return false
        }

        let nsString = string as NSString
        let cursorLocation = min(selectedRange().location, nsString.length)
        let lineRange = nsString.lineRange(for: NSRange(location: cursorLocation, length: 0))
        let line = nsString.substring(with: lineRange).trimmingCharacters(in: .newlines)
        guard line.hasPrefix("- ") else {
            return false
        }

        onKeyPress?()

        if line.trimmingCharacters(in: .whitespaces) == "-" {
            replaceCharacters(in: lineRange, with: "")
        } else {
            insertText("\n- ", replacementRange: selectedRange())
        }

        return true
    }

    private func shouldClick(for event: NSEvent) -> Bool {
        let modifierMask = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifierMask.contains(.command) || modifierMask.contains(.control) || modifierMask.contains(.option) {
            return false
        }

        return true
    }
}

private struct NoteFile: Identifiable, Equatable {
    let id: String
    let url: URL

    var title: String {
        url.deletingPathExtension().lastPathComponent
    }
}

private enum AppPaths {
    static var latchDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Latch", isDirectory: true)
    }

    static var legacyFocusNoteDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("FocusNote", isDirectory: true)
    }

    static var notesDirectory: URL? {
        latchDirectory?
            .appendingPathComponent("Notes", isDirectory: true)
    }

    static var customSoundsDirectory: URL? {
        latchDirectory?
            .appendingPathComponent("Sounds", isDirectory: true)
    }

    static func ensureCustomSoundsDirectory() {
        guard let customSoundsDirectory else { return }

        do {
            try FileManager.default.createDirectory(at: customSoundsDirectory, withIntermediateDirectories: true)
        } catch {
            assertionFailure("Unable to create custom sounds directory: \(error)")
        }
    }
}

private struct FocusWindowAccessor: NSViewRepresentable {
    let onResolve: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()

        DispatchQueue.main.async {
            onResolve(view.window)
        }

        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            onResolve(nsView.window)
        }
    }
}

final class FocusLockController: ObservableObject {
    @Published var isLocked = false
    @Published var unlockProgress = 0.0

    weak var window: NSWindow? {
        didSet {
            if isLocked {
                applyFocusPresentation()
            }
        }
    }

    private var holdStart: Date?
    private var timer: Timer?
    private let holdDuration = 3.0

    func lock() {
        isLocked = true
        unlockProgress = 0
        applyFocusPresentation()
    }

    func beginUnlockHold() {
        guard isLocked, holdStart == nil else { return }

        holdStart = Date()
        timer?.invalidate()

        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tickUnlockHold()
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func cancelUnlockHold() {
        guard isLocked else { return }
        holdStart = nil
        timer?.invalidate()
        timer = nil

        withAnimation(.easeOut(duration: 0.18)) {
            unlockProgress = 0
        }
    }

    func returnToFocusIfNeeded() {
        guard isLocked else { return }

        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func completeUnlockHold() {
        guard isLocked else { return }
        unlock()
    }

    private func tickUnlockHold() {
        guard let holdStart else { return }

        let elapsed = Date().timeIntervalSince(holdStart)
        unlockProgress = min(elapsed / holdDuration, 1)

        if elapsed >= holdDuration {
            unlock()
        }
    }

    private func unlock() {
        isLocked = false
        holdStart = nil
        timer?.invalidate()
        timer = nil
        unlockProgress = 0

        NSApp.presentationOptions = []
        window?.level = .normal

        if window?.styleMask.contains(.fullScreen) == true {
            window?.toggleFullScreen(nil)
        }
    }

    private func applyFocusPresentation() {
        NSApp.activate(ignoringOtherApps: true)

        if window?.styleMask.contains(.fullScreen) == false {
            window?.toggleFullScreen(nil)
        }

        window?.level = .screenSaver
        window?.collectionBehavior.insert(.fullScreenPrimary)
        window?.makeKeyAndOrderFront(nil)

        NSApp.presentationOptions = [
            .autoHideDock,
            .autoHideMenuBar,
            .disableProcessSwitching,
            .disableHideApplication,
            .disableSessionTermination
        ]
    }
}

@MainActor
private enum NoteStore {
    private static var pendingSaves: [String: Timer] = [:]
    private static var pendingText: [String: String] = [:]

    private static var notesDirectory: URL? {
        AppPaths.notesDirectory
    }

    private static var migrationMarkerURL: URL? {
        AppPaths.latchDirectory?
            .appendingPathComponent(".notesMigrationComplete")
    }

    static func listNotes() -> [NoteFile] {
        ensureNotesDirectory()
        migrateLegacyNoteIfNeeded()

        return existingNotes()
    }

    static func existingNotes() -> [NoteFile] {
        guard let notesDirectory,
              let contents = try? FileManager.default.contentsOfDirectory(
                  at: notesDirectory,
                  includingPropertiesForKeys: [.contentModificationDateKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return []
        }

        return contents
            .filter { $0.pathExtension.lowercased() == "md" }
            .sorted { lhs, rhs in
                let lhsDate = ((try? lhs.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate) ?? .distantPast
                let rhsDate = ((try? rhs.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate) ?? .distantPast
                return lhsDate > rhsDate
            }
            .map { NoteFile(id: $0.lastPathComponent, url: $0) }
    }

    static func load(_ note: NoteFile?) -> String {
        guard let note,
              let contents = try? String(contentsOf: note.url, encoding: .utf8) else {
            return ""
        }

        return contents
    }

    static func scheduleSave(noteID: String, text: String) {
        guard !noteID.isEmpty else { return }

        pendingText[noteID] = text
        pendingSaves[noteID]?.invalidate()

        let timer = Timer(timeInterval: 0.35, repeats: false) { _ in
            Task { @MainActor in
                save(noteID: noteID, text: pendingText[noteID] ?? text)
            }
        }
        pendingSaves[noteID] = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    static func save(noteID: String, text: String) {
        guard !noteID.isEmpty else { return }

        pendingSaves[noteID]?.invalidate()
        pendingSaves[noteID] = nil
        pendingText[noteID] = nil

        guard let fileURL = url(for: noteID) else { return }

        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
        } catch {
            assertionFailure("Unable to save note: \(error)")
        }
    }

    static func createNote(named requestedName: String = "Untitled") -> NoteFile {
        ensureNotesDirectory()

        guard let fileURL = availableURL(for: requestedName) else {
            return NoteFile(id: "Untitled.md", url: URL(fileURLWithPath: "Untitled.md"))
        }

        let title = fileURL.deletingPathExtension().lastPathComponent
        let initialText = "# \(title)\n\n"

        do {
            try initialText.write(to: fileURL, atomically: true, encoding: .utf8)
        } catch {
            assertionFailure("Unable to create note: \(error)")
        }

        return NoteFile(id: fileURL.lastPathComponent, url: fileURL)
    }

    static func rename(_ note: NoteFile, to requestedName: String) -> NoteFile {
        let trimmed = requestedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let destination = availableURL(for: trimmed, allowing: note.url) else {
            return note
        }

        do {
            try FileManager.default.moveItem(at: note.url, to: destination)
        } catch {
            assertionFailure("Unable to rename note: \(error)")
            return note
        }

        return NoteFile(id: destination.lastPathComponent, url: destination)
    }

    static func delete(_ note: NoteFile) {
        pendingSaves[note.id]?.invalidate()
        pendingSaves[note.id] = nil
        pendingText[note.id] = nil

        do {
            try FileManager.default.removeItem(at: note.url)
        } catch {
            assertionFailure("Unable to delete note: \(error)")
        }

    }

    private static func ensureNotesDirectory() {
        guard let notesDirectory else { return }

        do {
            try FileManager.default.createDirectory(at: notesDirectory, withIntermediateDirectories: true)
        } catch {
            assertionFailure("Unable to create notes directory: \(error)")
        }
    }

    private static func migrateLegacyNoteIfNeeded() {
        guard let notesDirectory else { return }

        if migrationMarkerExists {
            return
        }

        migrateLegacyNotesFolderIfNeeded()
        migrateLegacySoundsFolderIfNeeded()

        if !existingNotes().isEmpty {
            markMigrationComplete()
            return
        }

        let legacyURL = AppPaths.legacyFocusNoteDirectory?
            .appendingPathComponent("Focus Note.md")
        let destinationURL = notesDirectory.appendingPathComponent("Focus Note.md")

        guard let legacyURL,
              FileManager.default.fileExists(atPath: legacyURL.path),
              !FileManager.default.fileExists(atPath: destinationURL.path) else {
            markMigrationComplete()
            return
        }

        do {
            try FileManager.default.moveItem(at: legacyURL, to: destinationURL)
            markMigrationComplete()
        } catch {
            do {
                try FileManager.default.copyItem(at: legacyURL, to: destinationURL)
                try? FileManager.default.removeItem(at: legacyURL)
                markMigrationComplete()
            } catch {
                assertionFailure("Unable to migrate note: \(error)")
            }
        }
    }

    private static func migrateLegacyNotesFolderIfNeeded() {
        guard let legacyNotesDirectory = AppPaths.legacyFocusNoteDirectory?.appendingPathComponent("Notes", isDirectory: true),
              let notesDirectory,
              FileManager.default.fileExists(atPath: legacyNotesDirectory.path),
              let legacyNotes = try? FileManager.default.contentsOfDirectory(
                at: legacyNotesDirectory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
              ) else {
            return
        }

        ensureNotesDirectory()

        for legacyNote in legacyNotes where legacyNote.pathExtension.lowercased() == "md" {
            let destination = notesDirectory.appendingPathComponent(legacyNote.lastPathComponent)
            if !FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.moveItem(at: legacyNote, to: destination)
            }
        }
    }

    private static func migrateLegacySoundsFolderIfNeeded() {
        guard let legacySoundsDirectory = AppPaths.legacyFocusNoteDirectory?.appendingPathComponent("Sounds", isDirectory: true),
              let soundsDirectory = AppPaths.customSoundsDirectory,
              FileManager.default.fileExists(atPath: legacySoundsDirectory.path),
              let legacySounds = try? FileManager.default.contentsOfDirectory(
                at: legacySoundsDirectory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
              ) else {
            return
        }

        AppPaths.ensureCustomSoundsDirectory()

        for legacySound in legacySounds {
            let destination = soundsDirectory.appendingPathComponent(legacySound.lastPathComponent)
            if !FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.copyItem(at: legacySound, to: destination)
            }
        }
    }

    private static var migrationMarkerExists: Bool {
        guard let migrationMarkerURL else { return true }
        return FileManager.default.fileExists(atPath: migrationMarkerURL.path)
    }

    private static func markMigrationComplete() {
        guard let migrationMarkerURL else { return }

        do {
            try FileManager.default.createDirectory(
                at: migrationMarkerURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if !FileManager.default.fileExists(atPath: migrationMarkerURL.path) {
                try Data().write(to: migrationMarkerURL)
            }
        } catch {
            assertionFailure("Unable to mark migration complete: \(error)")
        }
    }

    private static func url(for noteID: String) -> URL? {
        notesDirectory?.appendingPathComponent(noteID)
    }

    private static func availableURL(for requestedName: String, allowing existingURL: URL? = nil) -> URL? {
        guard let notesDirectory else { return nil }

        let baseName = sanitizedFilename(from: requestedName)
        var candidate = notesDirectory.appendingPathComponent(baseName).appendingPathExtension("md")
        var index = 2

        while FileManager.default.fileExists(atPath: candidate.path), candidate != existingURL {
            candidate = notesDirectory.appendingPathComponent("\(baseName) \(index)").appendingPathExtension("md")
            index += 1
        }

        return candidate
    }

    private static func sanitizedFilename(from name: String) -> String {
        let invalidCharacters = CharacterSet(charactersIn: "/\\?%*|\"<>:")
        let pieces = name
            .components(separatedBy: invalidCharacters)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return pieces.isEmpty ? "Untitled" : pieces
    }
}

@MainActor
private final class KeyboardClickPlayer {
    static let shared = KeyboardClickPlayer()

    private var lastPlay = Date.distantPast
    private var soundData: [String: Data] = [:]
    private var activePlayers: [AVAudioPlayer] = []

    func play(soundName: String, force: Bool = false) {
        guard soundName != "Off" else { return }
        guard force || Date().timeIntervalSince(lastPlay) > 0.026 else { return }

        lastPlay = Date()
        activePlayers.removeAll { !$0.isPlaying }

        guard let data = data(for: soundName),
              let player = try? AVAudioPlayer(data: data) else {
            return
        }

        player.enableRate = true
        player.rate = force ? 1.0 : Float.random(in: 0.82...1.18)
        player.volume = force ? 1.0 : Float.random(in: 0.64...1.0)
        if !force {
            player.currentTime = Double.random(in: 0.0...min(0.012, player.duration * 0.28))
        }
        player.prepareToPlay()
        player.play()
        activePlayers.append(player)
    }

    private func data(for name: String) -> Data? {
        if let data = soundData[name] {
            return data
        }

        let data: Data?
        if name == "Mechanical" {
            data = Self.makeMechanicalClickSoundData()
        } else if name == "Custom" {
            data = Self.makeCustomClickSoundData()
                ?? Self.makeBundledClickSoundData()
                ?? Self.makeMechanicalClickSoundData()
        } else {
            data = Self.makeMechanicalClickSoundData()
        }

        soundData[name] = data
        return data
    }

    private static func makeMechanicalClickSoundData() -> Data {
        let sampleRate = 44_100
        let duration = 0.026
        let sampleCount = Int(Double(sampleRate) * duration)
        var pcmData = Data()
        pcmData.reserveCapacity(sampleCount * 2)

        for sampleIndex in 0..<sampleCount {
            let t = Double(sampleIndex) / Double(sampleRate)
            let envelope = exp(-t * 145.0)
            let click = sin(2.0 * .pi * 2_850.0 * t) * envelope
            let knock = sin(2.0 * .pi * 420.0 * t) * exp(-t * 90.0) * 0.42
            let noise = Double((sampleIndex * 1_103_515_245 + 12_345) & 0xffff) / 32_768.0 - 1.0
            let value = max(-1.0, min(1.0, (click * 0.72 + knock + noise * envelope * 0.16) * 0.72))
            var intSample = Int16(value * Double(Int16.max))
            pcmData.append(contentsOf: withUnsafeBytes(of: &intSample) { Array($0) })
        }

        var wav = Data()
        appendString("RIFF", to: &wav)
        appendUInt32(UInt32(36 + pcmData.count), to: &wav)
        appendString("WAVE", to: &wav)
        appendString("fmt ", to: &wav)
        appendUInt32(16, to: &wav)
        appendUInt16(1, to: &wav)
        appendUInt16(1, to: &wav)
        appendUInt32(UInt32(sampleRate), to: &wav)
        appendUInt32(UInt32(sampleRate * 2), to: &wav)
        appendUInt16(2, to: &wav)
        appendUInt16(16, to: &wav)
        appendString("data", to: &wav)
        appendUInt32(UInt32(pcmData.count), to: &wav)
        wav.append(pcmData)

        return wav
    }

    private static func makeBundledClickSoundData() -> Data? {
        let candidates = [
            ("Click", "wav"),
            ("Click", "aiff"),
            ("Click", "aif"),
            ("Click", "caf"),
            ("Click", "mp3"),
            ("Click", "m4a")
        ]

        for candidate in candidates {
            if let url = Bundle.main.url(forResource: candidate.0, withExtension: candidate.1),
               let data = try? Data(contentsOf: url) {
                return data
            }
        }

        return nil
    }

    private static func makeCustomClickSoundData() -> Data? {
        guard let soundsDirectory = AppPaths.customSoundsDirectory else {
            return nil
        }

        AppPaths.ensureCustomSoundsDirectory()

        let candidates = ["Click.wav", "Click.aiff", "Click.aif", "Click.caf", "Click.mp3", "Click.m4a"]
        for candidate in candidates {
            let url = soundsDirectory.appendingPathComponent(candidate)
            if FileManager.default.fileExists(atPath: url.path),
               let data = try? Data(contentsOf: url) {
                return data
            }
        }

        return nil
    }

    private static func appendString(_ string: String, to data: inout Data) {
        data.append(contentsOf: string.utf8)
    }

    private static func appendUInt16(_ value: UInt16, to data: inout Data) {
        var littleEndian = value.littleEndian
        data.append(contentsOf: withUnsafeBytes(of: &littleEndian) { Array($0) })
    }

    private static func appendUInt32(_ value: UInt32, to data: inout Data) {
        var littleEndian = value.littleEndian
        data.append(contentsOf: withUnsafeBytes(of: &littleEndian) { Array($0) })
    }
}

#if DEBUG
#Preview {
    MainView()
}
#endif
