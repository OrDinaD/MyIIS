import Foundation

enum DepartmentsMockData {
    static let departments: [DepartmentNode] = decodeBundledDepartments() ?? []

    static var phoneBookEntries: [PhoneBookEntry] {
        flattenPhoneBookEntries(from: departments)
    }

    private static func decodeBundledDepartments() -> [DepartmentNode]? {
        guard let url = Bundle.main.url(forResource: "departments_mock", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }

        return decode([DepartmentNode].self, from: data)
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            LogService.shared.log("Failed to decode departments mock data: \(error)")
            return nil
        }
    }

    private static func flattenPhoneBookEntries(from nodes: [DepartmentNode]) -> [PhoneBookEntry] {
        nodes.flatMap { node in
            var entries = [phoneBookEntry(from: node)]
            if let children = node.children {
                entries.append(contentsOf: flattenPhoneBookEntries(from: children))
            }
            return entries
        }
    }

    private static func phoneBookEntry(from node: DepartmentNode) -> PhoneBookEntry {
        let employees = node.data.employees?.enumerated().map { index, employee in
            PhoneBookEmployee(
                employeeId: node.data.id * 1_000 + index,
                fio: employee.fio,
                degree: nil,
                rank: nil,
                jobPosition: nil,
                department: node.data.name,
                photoLink: nil,
                email: nil,
                urlId: nil
            )
        } ?? []

        let phones = Array(Set(node.data.employees?.flatMap { $0.phoneNumbers ?? [] } ?? [])).sorted()

        return PhoneBookEntry(
            auditory: node.data.abbrev ?? node.data.name,
            phones: phones,
            employees: employees,
            departments: [
                PhoneBookDepartment(
                    name: node.data.name,
                    abbrev: node.data.abbrev ?? node.data.name
                )
            ],
            note: node.data.code,
            buildingAddress: nil
        )
    }
}
