import SwiftUI
import UniformTypeIdentifiers
import RedInkCore
import RedInkDesk
import RedInkImport

/// Two PDFs in, one paper on the shelf. The student picks the question paper
/// and its mark scheme, the importer reads both, and everything the grammar
/// could not settle is shown here — as a list to read, not a silent drop.
struct ImportPaperSheet: View {
    @Environment(Desk.self) private var desk
    @Environment(\.dismiss) private var dismiss

    var onImported: (String) -> Void

    @State private var qpFile: PickedFile?
    @State private var msFile: PickedFile?
    @State private var picking: Role?
    @State private var outcome: Outcome?
    @State private var failure: String?

    enum Role: String, CaseIterable, Identifiable {
        case questionPaper, markScheme
        var id: String { rawValue }

        var title: String {
            switch self {
            case .questionPaper: return "Question paper"
            case .markScheme: return "Mark scheme"
            }
        }
    }

    /// A PDF the student picked, copied out of the security sandbox so the
    /// parser can read it more than once and on its own schedule.
    struct PickedFile: Identifiable {
        let id = UUID()
        let name: String
        let url: URL

        static func copy(from picked: URL) -> PickedFile? {
            let accessed = picked.startAccessingSecurityScopedResource()
            defer { if accessed { picked.stopAccessingSecurityScopedResource() } }
            let name = picked.lastPathComponent
            let scratch = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("pdf")
            do {
                try FileManager.default.copyItem(at: picked, to: scratch)
                return PickedFile(name: name, url: scratch)
            } catch {
                return nil
            }
        }
    }

    struct Outcome {
        var paper: WrittenPaper
        var issues: [PaperIssue]
        var unmatchedSchemeRows: [String]
        var partsWithoutScheme: [String]
        var pageCount: Int

        var errorCount: Int { issues.filter { $0.severity == .error }.count }
        var warningCount: Int { issues.filter { $0.severity == .warning }.count }
    }

    var body: some View {
        NavigationStack {
            List {
                if let outcome {
                    review(outcome)
                } else {
                    pickingSection
                    if failure != nil { failureNote }
                }
            }
            .listStyle(.plain)
            .onPaper()
            .navigationTitle(outcome == nil ? "Import a paper" : "Check it")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                if outcome != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Start over") {
                            outcome = nil
                            failure = nil
                        }
                    }
                }
            }
        }
        .fileImporter(isPresented: Binding(
            get: { picking != nil },
            set: { if !$0 { picking = nil } }
        ), allowedContentTypes: [.pdf], allowsMultipleSelection: false) { result in
            let role = picking
            picking = nil
            guard case .success(let urls) = result, let url = urls.first, let role else { return }
            guard let file = PickedFile.copy(from: url) else {
                failure = "\(url.lastPathComponent) could not be read."
                return
            }
            switch role {
            case .questionPaper: qpFile = file
            case .markScheme: msFile = file
            }
            if qpFile != nil, msFile != nil {
                build()
            }
        }
    }

    // MARK: - Picking

    private var pickingSection: some View {
        Section {
            ForEach(Role.allCases) { role in
                Button {
                    picking = role
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(role.title).font(PaperType.action).foregroundStyle(Ink.inkBlue)
                            Text(fileLabel(for: role)).font(PaperType.body)
                                .foregroundStyle(Ink.pencil)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: fileImage(for: role))
                            .foregroundStyle(fileLabel(for: role).starts(with: "Pick") ? Ink.pencil : Ink.awarded)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            MarginalLabel(text: "Pick the two PDFs").padding(.horizontal, Spacing.page)
        } footer: {
            Text("The paper supplies the questions and the marks; the scheme supplies what earns them. Both come from the exam board's site.")
                .font(PaperType.body)
                .foregroundStyle(Ink.pencil)
                .padding(.horizontal, Spacing.page)
        }
    }

    private func fileLabel(for role: Role) -> String {
        switch role {
        case .questionPaper: return qpFile.map { $0.name } ?? "Pick the PDF"
        case .markScheme: return msFile.map { $0.name } ?? "Pick the PDF"
        }
    }

    private func fileImage(for role: Role) -> String {
        let picked: Bool
        switch role {
        case .questionPaper: picked = qpFile != nil
        case .markScheme: picked = msFile != nil
        }
        return picked ? "checkmark.circle.fill" : "doc"
    }

    private var failureNote: some View {
        Section {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Label("That did not read", systemImage: "exclamationmark.triangle")
                    .font(PaperType.action)
                    .foregroundStyle(Ink.notAwarded)
                Text(failure ?? "")
                    .font(PaperType.body)
                    .foregroundStyle(Ink.graphite)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Building

    private func build() {
        guard let qpFile, let msFile else { return }
        failure = nil
        let qpName = qpFile.name
        let msName = msFile.name
        let qpURL = qpFile.url
        let msURL = msFile.url
        Task {
            let built: Outcome? = await Task.detached(priority: .userInitiated) {
                guard let qpDoc = try? PDFWordReader.extract(from: qpURL, name: qpName) else { return nil }
                guard let msDoc = try? PDFWordReader.extract(from: msURL, name: msName) else { return nil }
                let qp = QuestionPaperParser.parse(qpDoc)
                let scheme = MarkSchemeParser.parse(msDoc)
                let assembled = PaperAssembler.assemble(questionPaper: qp, scheme: scheme,
                                                        qpFileName: qpName, msFileName: msName)
                return Outcome(paper: assembled.paper,
                               issues: PaperValidator.validate(assembled.paper),
                               unmatchedSchemeRows: assembled.unmatchedSchemeRows,
                               partsWithoutScheme: assembled.partsWithoutScheme,
                               pageCount: qpDoc.pageCount)
            }.value
            if let built {
                outcome = built
            } else {
                failure = "One of the two files could not be opened as a PDF. Check which is which and try again."
            }
        }
    }

    // MARK: - Review

    @ViewBuilder
    private func review(_ outcome: Outcome) -> some View {
        Section {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("\(outcome.paper.syllabus)/\(outcome.paper.component)")
                    .font(PaperType.figures)
                    .foregroundStyle(Ink.inkBlue)
                Text(outcome.paper.title)
                    .font(PaperType.stemSecondary)
                    .foregroundStyle(Ink.graphite)
                Text("\(outcome.paper.questions.count) questions · \(outcome.paper.allParts.count) parts · \(outcome.paper.totalMarks) marks · \(outcome.pageCount) printed pages")
                    .font(PaperType.body)
                    .foregroundStyle(Ink.pencil)
            }
            .padding(.vertical, 4)
        }

        if outcome.errorCount > 0 || outcome.warningCount > 0 {
            Section {
                ForEach(Array(outcome.issues.enumerated()), id: \.offset) { _, issue in
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                        Text(issue.severity == .error ? "✗" : "!")
                            .font(PaperType.figures)
                            .foregroundStyle(issue.severity == .error ? Ink.notAwarded : Ink.unresolved)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(issue.location).font(PaperType.figures).foregroundStyle(Ink.graphite)
                            Text(issue.message).font(PaperType.body).foregroundStyle(Ink.pencil)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            } header: {
                MarginalLabel(text: "\(outcome.errorCount) to fix · \(outcome.warningCount) to check").padding(.horizontal, Spacing.page)
            } footer: {
                Text("Errors mean the marks cannot be trusted yet — the parts named above will not score fairly. The paper still lands on the shelf so you can see them.")
                    .font(PaperType.body)
                    .foregroundStyle(Ink.pencil)
                    .padding(.horizontal, Spacing.page)
            }
        }

        if !outcome.unmatchedSchemeRows.isEmpty || !outcome.partsWithoutScheme.isEmpty {
            Section {
                ForEach(outcome.unmatchedSchemeRows, id: \.self) { row in
                    rowNote(row, "a scheme row with no question behind it")
                }
                ForEach(outcome.partsWithoutScheme, id: \.self) { row in
                    rowNote(row, "a question the scheme never answers — its marks come from the paper alone")
                }
            } header: {
                MarginalLabel(text: "Rows that did not pair up").padding(.horizontal, Spacing.page)
            }
        }

        Section {
            Button {
                let message = desk.papers.importAssembled(
                    outcome.paper,
                    qpSourceURL: qpFile?.url,
                    msSourceURL: msFile?.url
                )
                onImported(message ?? "Added \(outcome.paper.title).")
                dismiss()
            } label: {
                Text(outcome.errorCount == 0 ? "Add to the shelf" : "Add anyway — I have read the problems")
            }
            .buttonStyle(InkButtonStyle())
            .listRowInsets(EdgeInsets(top: 7, leading: Spacing.page, bottom: 7, trailing: Spacing.page))
            .listRowSeparator(.hidden)
            .paperRow()
        }
    }

    private func rowNote(_ ref: String, _ what: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Text("?").font(PaperType.figures).foregroundStyle(Ink.unresolved)
            VStack(alignment: .leading, spacing: 2) {
                Text(ref).font(PaperType.figures).foregroundStyle(Ink.graphite)
                Text(what).font(PaperType.body).foregroundStyle(Ink.pencil)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
