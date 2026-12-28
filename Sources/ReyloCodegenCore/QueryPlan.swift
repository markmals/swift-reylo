/// One query file, checked and ready to render: every name, type, and binding the generated
/// Swift relies on.
struct QueryPlan: Sendable {
    /// What a successful run returns.
    enum Cardinality: String, Sendable {
        case one
        case atMostOne = "at_most_one"
        case many
        case none
    }

    /// The absolute path of the `.sql` file, for diagnostics.
    let path: String
    /// The file's name, such as `get_note.sql`, which runtime errors name.
    let fileName: String
    let typeName: String
    let kind: String
    let comment: String?
    /// The statement with `?` placeholders, exactly as Reylo analyzed it.
    let sql: String
    let cardinality: Cardinality
    let parameters: [Member]
    let columns: [Member]
    /// For each placeholder in order, the index of the parameter it binds.
    let bindOrder: [Int]

    private static let kinds: Set<String> = ["select", "insert", "update", "delete", "other"]

    init(entry: QueryEntry, path: String) throws(Diagnostics) {
        let fileName = String(path.split(separator: "/").last ?? Substring(path))
        var problems: [String] = []
        let descriptor = entry.descriptor

        problems += descriptor.diagnostics.map(\.message)
        if descriptor.schema != ReyloEngine.typeDefinitions {
            problems.append(
                "Reylo describes it with \(descriptor.schema), not the "
                    + "\(ReyloEngine.typeDefinitions) this generator reads"
            )
        }
        if descriptor.dialect.name != "sqlite" {
            problems.append("Reylo analyzed it as \(descriptor.dialect.name), not SQLite")
        }
        let kind = descriptor.kind ?? ""
        if !Self.kinds.contains(kind) {
            problems.append(
                "Reylo reports the statement kind \"\(kind)\", which is not one of \(Self.kinds.sorted())"
            )
        }
        let cardinality = Cardinality(rawValue: descriptor.result.cardinality)
        if descriptor.result.kind != "table" || cardinality == nil {
            problems.append(
                "Reylo reports a result of kind \"\(descriptor.result.kind)\" with cardinality "
                    + "\"\(descriptor.result.cardinality)\", which the generator does not read"
            )
        }

        let typeName =
            fileName.hasSuffix(".sql")
            ? Naming.typeName(fileStem: String(fileName.dropLast(".sql".count))) : nil
        if typeName == nil {
            problems.append(
                "the file name cannot name a Swift type; name it with letters, digits, `_` and "
                    + "`-`, starting with a letter, and not a Swift keyword or Swift, Foundation, "
                    + "GRDB, or Reylo"
            )
        }

        let parameters = Self.members(descriptor.params, role: .parameter, problems: &problems)
        let columns = Self.members(descriptor.result.columns, role: .column, problems: &problems)
        if cardinality == Cardinality.none, !descriptor.result.columns.isEmpty {
            problems.append("Reylo reports columns for a statement that returns no rows")
        }
        if cardinality != nil, cardinality != Cardinality.none, descriptor.result.columns.isEmpty {
            problems.append("Reylo reports rows without columns")
        }

        let bindOrder = Self.bindOrder(entry, problems: &problems)

        guard problems.isEmpty, let typeName, let cardinality, let bindOrder else {
            throw Diagnostics(problems.map { Diagnostic($0, file: path) })
        }
        self.path = path
        self.fileName = fileName
        self.typeName = typeName
        self.kind = kind
        self.comment = descriptor.comment
        self.sql = descriptor.sql
        self.cardinality = cardinality
        self.parameters = parameters
        self.columns = columns
        self.bindOrder = bindOrder
    }

    private static func members(
        _ slots: [JSONValue],
        role: Member.Role,
        problems: inout [String]
    ) -> [Member] {
        var members: [Member] = []
        var names: [String: String] = [:]
        for slot in slots {
            do throws(MemberProblem) {
                let member = try Member(slot: slot, role: role)
                if let other = names[member.swiftName] {
                    problems.append(
                        "\(role.describe(other)) and \(role.describe(member.sqlName)) both become "
                            + "`\(member.swiftName)` in Swift; alias one with AS"
                    )
                }
                names[member.swiftName] = member.sqlName
                members.append(member)
            } catch {
                problems.append(error.message)
            }
        }
        return members
    }

    /// Checks Reylo's placeholder metadata against itself and returns the bind order.
    ///
    /// SQLite binds by position, and a parameter the SQL repeats appears once per placeholder:
    /// `:now` written twice binds the same parameter at two positions.
    private static func bindOrder(_ entry: QueryEntry, problems: inout [String]) -> [Int]? {
        let descriptor = entry.descriptor
        guard entry.bind.by == "position", let order = entry.bind.order else {
            problems.append("Reylo binds its parameters by \(entry.bind.by), not by position")
            return nil
        }
        let slots = entry.text.slots
        let indices = descriptor.params.indices
        var consistent =
            order.allSatisfy(indices.contains)
            && Set(order) == Set(indices)
            && slots.map(\.index) == order
            && slots.allSatisfy { $0.token == "?" }
            && entry.text.strings.count == slots.count + 1
        if consistent, let binds = descriptor.binds {
            let names = order.map { descriptor.params[$0].object?["name"]?.string ?? "" }
            consistent = binds == names
        }
        let rebuilt = zip(entry.text.strings, slots.map(\.token) + [""]).map { $0 + $1 }.joined()
        guard consistent, rebuilt == descriptor.sql else {
            problems.append("Reylo's placeholders, bind order, and SQL do not agree")
            return nil
        }
        return order
    }
}

/// A parameter or a column: its SQL name, Swift name, and Swift type.
struct Member: Hashable, Sendable {
    enum Role: Sendable {
        case parameter
        case column

        /// The fields a `Param` or a `Field` may carry in Reylo 0.13.0.
        var fields: Set<String> {
            switch self {
            case .parameter: ["name", "type", "nullable", "optional", "comment"]
            case .column:
                [
                    "name", "type", "nullable", "optional", "default", "comment", "title",
                    "read_only", "write_only", "ext",
                ]
            }
        }

        func describe(_ name: String) -> String {
            switch self {
            case .parameter: "parameter :\(name)"
            case .column: "column \(name)"
            }
        }

        func cast(_ name: String, to type: String) -> String {
            switch self {
            case .parameter: "`:\(name)::\(type)`"
            case .column: "`cast(… as \(type)) as \(name)`"
            }
        }
    }

    let sqlName: String
    let swiftName: String
    let type: ValueType
    let nullable: Bool
    let comment: String?

    init(slot: JSONValue, role: Role) throws(MemberProblem) {
        guard let object = slot.object, let name = object["name"]?.string,
            let type = object["type"]
        else {
            throw MemberProblem(
                message: "Reylo sent a \(role) without a name or type: \(slot.compact)"
            )
        }
        let unknown = Set(object.keys).subtracting(role.fields).sorted()
        guard unknown.isEmpty else {
            throw MemberProblem(
                message:
                    "\(role.describe(name)) has \(unknown.map { "`\($0)`" }.joined(separator: ", ")), "
                    + "which Reylo \(ReyloEngine.version) does not define"
            )
        }
        guard object["optional"] == nil else {
            throw MemberProblem(
                message: "\(role.describe(name)) is optional, which the generator does not support"
            )
        }
        guard let swiftName = Naming.memberName(name) else {
            throw MemberProblem(
                message: "\(role.describe(name)) cannot name a Swift property; give it a "
                    + "snake_case or lowerCamelCase name that is not a Swift keyword"
                    + (role == .column ? ", with AS" : "")
            )
        }
        do throws(TypeProblem) {
            self.type = try ValueType(reylo: type) { role.cast(name, to: $0) }
        } catch {
            throw MemberProblem(message: "\(role.describe(name)) \(error.reason)")
        }
        self.sqlName = name
        self.swiftName = swiftName
        self.nullable = object["nullable"]?.bool == true
        self.comment = object["comment"]?.string
    }
}

struct MemberProblem: Error {
    let message: String
}
