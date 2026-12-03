import BoLearnCore
import SwiftUI

/// The editable outline: the course, its skills, then a card per chapter with its lessons and knowledge points.
struct OutlineEditorCards: View {
    @Binding var course: Course
    @Binding var collapsed: Set<UUID>

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            EditorCourseCard(course: $course)
            EditorSkillsCard(course: $course)
            ForEach($course.chapters) { $chapter in
                EditorChapterCard(chapter: $chapter, number: number(of: chapter.id), chapters: $course.chapters,
                                  branches: course.branches, collapsed: $collapsed)
                    .id(chapter.id)
            }
            Button {
                course.chapters.append(Chapter(title: L("app.chapter")))
            } label: {
                Label(L("app.addChapter"), systemImage: "plus")
            }
            .buttonStyle(.boSecondary)
        }
    }

    private func number(of id: UUID) -> Int {
        (course.chapters.firstIndex { $0.id == id } ?? 0) + 1
    }
}

extension Binding where Value == String? {
    /// An optional text as an editable string; clearing the field stores nil.
    var createOptionalText: Binding<String> {
        Binding<String>(get: { wrappedValue ?? "" }, set: { wrappedValue = $0.isEmpty ? nil : $0 })
    }
}

/// Move up, move down and remove for one item of a list.
struct OutlineOrderControls<Item: Identifiable>: View {
    let id: Item.ID
    @Binding var list: [Item]

    var body: some View {
        let index: Int = list.firstIndex { $0.id == id } ?? 0
        HStack(spacing: Theme.Space.xs) {
            InlineOrderButton("arrow.up", "app.moveUp") { move(index, to: index - 1) }
                .disabled(index == 0)
            InlineOrderButton("arrow.down", "app.moveDown") { move(index, to: index + 1) }
                .disabled(index >= list.count - 1)
            InlineOrderButton("trash", "app.remove") { list.removeAll { $0.id == id } }
        }
    }

    private func move(_ from: Int, to: Int) {
        guard list.indices.contains(from), list.indices.contains(to) else { return }
        list.swapAt(from, to)
    }
}

/// Title, goal, summary and completion criteria.
private struct EditorCourseCard: View {
    @Binding var course: Course

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            CreateCardHeader(L("creator.editor.course"))
            CreateField(label: L("app.title"), text: $course.title, lines: 1...2, font: Theme.Fonts.title3)
            CreateField(label: L("app.goal"), text: $course.goal, lines: 1...4)
            CreateField(label: L("creator.editor.summary"), text: $course.summary.createOptionalText, lines: 1...4)
            criteria
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
    }

    private var criteria: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs + 2) {
            Text(L("creator.done.title"))
                .font(Theme.Fonts.caption.weight(.medium))
                .foregroundStyle(Theme.inkSecondary)
            ForEach(course.criteria.indices, id: \.self) { index in
                HStack(spacing: Theme.Space.s) {
                    CreateTextWell(placeholder: L("creator.editor.criterionPlaceholder"), text: criterion(index),
                                   lines: 1...3, label: L("creator.done.title"))
                    InlineOrderButton("trash", "app.remove") {
                        if course.criteria.indices.contains(index) { course.criteria.remove(at: index) }
                    }
                }
            }
            Button {
                course.criteria.append("")
            } label: {
                Label(L("creator.editor.addCriterion"), systemImage: "plus")
            }
            .buttonStyle(.boGhost)
            .padding(.leading, -(Theme.Space.s + 2))
        }
    }

    private func criterion(_ index: Int) -> Binding<String> {
        Binding<String>(
            get: { course.criteria.indices.contains(index) ? course.criteria[index] : "" },
            set: { if course.criteria.indices.contains(index) { course.criteria[index] = $0 } })
    }
}

/// Skills with their target level and the five level descriptions. Each skill starts folded.
private struct EditorSkillsCard: View {
    @Binding var course: Course
    @State private var folded: Set<UUID>

    init(course: Binding<Course>) {
        _course = course
        _folded = State(initialValue: Set(course.wrappedValue.branches.map(\.id)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            CreateCardHeader(L("creator.skills.title"))
            ForEach($course.branches) { $branch in
                skill($branch)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
    }

    private func skill(_ branch: Binding<SkillBranch>) -> some View {
        let value: SkillBranch = branch.wrappedValue
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                OutlineDisclosureTitle(title: value.title, id: value.id, font: Theme.Fonts.bodyStrong, collapsed: $folded)
                Picker(L("app.targetLevel"), selection: branch.targetLevel) {
                    ForEach(1...5, id: \.self) { Text(levelName($0)).tag($0) }
                }
                .pickerStyle(.menu)
                .fixedSize()
            }
            if !folded.contains(value.id) {
                CreateField(label: L("app.title"), text: branch.title, lines: 1...2)
                ForEach(value.levels.indices, id: \.self) { index in
                    CreateField(label: levelName(index + 1), text: level(branch, index), lines: 1...3)
                }
            }
        }
        .padding(Theme.Space.m)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous).fill(Theme.sunken))
    }

    private func level(_ branch: Binding<SkillBranch>, _ index: Int) -> Binding<String> {
        Binding<String>(
            get: { branch.wrappedValue.levels.indices.contains(index) ? branch.wrappedValue.levels[index] : "" },
            set: { if branch.wrappedValue.levels.indices.contains(index) { branch.wrappedValue.levels[index] = $0 } })
    }
}

/// One chapter: title, outcome, key ideas and its lessons.
private struct EditorChapterCard: View {
    @Binding var chapter: Chapter
    let number: Int
    @Binding var chapters: [Chapter]
    let branches: [SkillBranch]
    @Binding var collapsed: Set<UUID>

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.s) {
                Eyebrow(LF("creator.editor.chapter", number))
                Spacer(minLength: Theme.Space.s)
                OutlineOrderControls(id: chapter.id, list: $chapters)
            }
            OutlineDisclosureTitle(title: chapter.title, id: chapter.id,
                                   font: Theme.display(20, weight: .semibold, for: chapter.title), collapsed: $collapsed)
            if !collapsed.contains(chapter.id) {
                fields
                lessons
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.l + 2)
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            CreateField(label: L("app.title"), text: $chapter.title, lines: 1...2)
            CreateField(label: L("creator.editor.outcome"), text: $chapter.outcome.createOptionalText,
                        placeholder: L("creator.editor.outcomePlaceholder"), lines: 1...3)
            CreateField(label: L("creator.editor.keyIdeas"), text: $chapter.summary, lines: 1...4)
        }
    }

    private var lessons: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ForEach($chapter.lessons) { $lesson in
                EditorLessonCard(lesson: $lesson, number: lessonNumber(lesson.id), lessons: $chapter.lessons,
                                 branches: branches, collapsed: $collapsed)
                    .id(lesson.id)
            }
            Button {
                chapter.lessons.append(Lesson(title: L("app.lesson")))
            } label: {
                Label(L("app.addLesson"), systemImage: "plus")
            }
            .buttonStyle(.boGhost)
            .padding(.leading, -(Theme.Space.s + 2))
        }
        .padding(.top, Theme.Space.xs)
    }

    private func lessonNumber(_ id: UUID) -> String {
        let index: Int = chapter.lessons.firstIndex { $0.id == id } ?? 0
        return LF("creator.outline.lessonNumber", number, index + 1)
    }
}

/// One lesson in a well: title, objective, kind, minutes, difficulty and points.
private struct EditorLessonCard: View {
    @Binding var lesson: Lesson
    let number: String
    @Binding var lessons: [Lesson]
    let branches: [SkillBranch]
    @Binding var collapsed: Set<UUID>

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(verbatim: number)
                    .font(Theme.Fonts.caption.monospacedDigit())
                    .foregroundStyle(Theme.inkTertiary)
                OutlineDisclosureTitle(title: lesson.title, id: lesson.id, font: Theme.Fonts.bodyStrong, collapsed: $collapsed)
                OutlineOrderControls(id: lesson.id, list: $lessons)
            }
            if !collapsed.contains(lesson.id) {
                CreateField(label: L("app.title"), text: $lesson.title, lines: 1...2)
                CreateField(label: L("creator.editor.objective"), text: $lesson.objective.createOptionalText,
                            placeholder: L("creator.editor.objectivePlaceholder"), lines: 1...3)
                EditorLessonMeta(lesson: $lesson)
                EditorPoints(lesson: $lesson, branches: branches)
            }
        }
        .padding(Theme.Space.m + 2)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.well, style: .continuous).fill(Theme.sunken))
    }
}

/// Kind, estimated minutes and difficulty of one lesson.
private struct EditorLessonMeta: View {
    @Binding var lesson: Lesson

    private var kind: Binding<LessonKind> {
        Binding<LessonKind>(get: { lesson.kind ?? .concept }, set: { lesson.kind = $0 })
    }

    private var minutes: Binding<Int> {
        Binding<Int>(get: { lesson.estimatedMinutes ?? CurriculumLint.defaultLessonMinutes },
                     set: { lesson.estimatedMinutes = $0 })
    }

    var body: some View {
        ChipFlow(spacing: Theme.Space.l) {
            labelled(L("creator.editor.kind")) {
                Picker(L("creator.editor.kind"), selection: kind) {
                    ForEach(LessonKind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
            labelled(L("creator.editor.minutes")) {
                Stepper(value: minutes, in: 5...90, step: 5) {
                    Text(LF("creator.minutes", minutes.wrappedValue))
                        .font(Theme.Fonts.body.monospacedDigit())
                        .foregroundStyle(lesson.estimatedMinutes == nil ? Theme.inkTertiary : Theme.ink)
                }
                .fixedSize()
            }
            labelled(L("creator.editor.difficulty")) { difficulty }
        }
    }

    private var difficulty: some View {
        Picker(L("creator.editor.difficulty"), selection: $lesson.difficultyLevel) {
            Text(L("creator.editor.unset")).tag(Int?.none)
            ForEach(1...5, id: \.self) { level in
                Text(OutlineEditorNames.difficulty(level)).tag(Int?.some(level))
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }

    private func labelled<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(title)
                .font(Theme.Fonts.caption.weight(.medium))
                .foregroundStyle(Theme.inkSecondary)
            control()
        }
    }
}

/// The knowledge points of one lesson: priority, title and skill.
private struct EditorPoints: View {
    @Binding var lesson: Lesson
    let branches: [SkillBranch]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(L("creator.editor.points"))
                .font(Theme.Fonts.caption.weight(.medium))
                .foregroundStyle(Theme.inkSecondary)
            ForEach($lesson.points) { $point in
                row($point)
            }
            Button {
                if let id = branches.first?.id {
                    lesson.points.append(KnowledgePoint(title: L("app.point"), priority: 1, branchID: id))
                }
            } label: {
                Label(L("app.addPoint"), systemImage: "plus")
            }
            .buttonStyle(.boGhost)
            .padding(.leading, -(Theme.Space.s + 2))
        }
    }

    private func row(_ point: Binding<KnowledgePoint>) -> some View {
        let id: UUID = point.wrappedValue.id
        return HStack(spacing: Theme.Space.s) {
            Picker(L("app.priority"), selection: point.priority) {
                ForEach(0...3, id: \.self) { Text(OutlineEditorNames.priority($0)).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            CreateTextWell(placeholder: L("app.point"), text: point.title, lines: 1...2)
            Picker(L("app.branch"), selection: point.branchID) {
                ForEach(branches) { Text(verbatim: $0.title).tag($0.id) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: 170)
            InlineOrderButton("trash", "app.remove") {
                lesson.points.removeAll { $0.id == id }
            }
        }
    }
}

/// Names for the editor's menus.
enum OutlineEditorNames {
    static func difficulty(_ level: Int) -> String {
        switch level {
        case 1: return L("creator.difficulty.1")
        case 2: return L("creator.difficulty.2")
        case 3: return L("creator.difficulty.3")
        case 4: return L("creator.difficulty.4")
        default: return L("creator.difficulty.5")
        }
    }

    static func priority(_ value: Int) -> String {
        switch value {
        case 0: return L("creator.priority.0")
        case 1: return L("creator.priority.1")
        case 2: return L("creator.priority.2")
        default: return L("creator.priority.3")
        }
    }
}
