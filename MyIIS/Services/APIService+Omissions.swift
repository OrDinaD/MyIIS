import Foundation

extension APIService {
    /// Заявки на пропуски по ОРВИ (ОРН)
    func getOmissionApplications() async throws -> [OmissionApplication] {
        if APIService.isDemoMode { return DemoMockData.omissionApplications }
        let endpoint = baseURL.appendingPathComponent("omissions-by-student-application")
        let request = URLRequest(url: endpoint)
        logRequestDetails(request)
        do {
            return try await performRequest(request)
        } catch let apiError as APIError {
            switch apiError {
            case .serverError(let statusCode, _) where statusCode == 404:
                return []
            default:
                throw apiError
            }
        }
    }

    /// Неуважительные пропуски за весь период обучения.
    func getDisrespectfulOmissions(allowsOfflineFallback: Bool = true) async throws -> [DisrespectfulOmission] {
        if APIService.isDemoMode { return [] }
        let request = URLRequest(
            url: baseURL.appendingPathComponent("disrespectful-omissions-by-student"),
            cachePolicy: allowsOfflineFallback ? .useProtocolCachePolicy : .reloadIgnoringLocalCacheData
        )
        logRequestDetails(request)
        return try await performRequest(request, allowsOfflineFallback: allowsOfflineFallback)
    }

    /// Информация о справках и пропусках по уважительной причине
    func getOmissionsByStudent(term: Int? = nil, allowsOfflineFallback: Bool = true) async throws -> OmissionsByStudentResponse {
        if APIService.isDemoMode { return DemoMockData.omissionsByStudent }
        let endpoint = baseURL.appendingPathComponent("omissions-by-student")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        if let term {
            components?.queryItems = [URLQueryItem(name: "term", value: String(term))]
        }
        guard let url = components?.url else {
            throw APIError.invalidURL
        }
        let request = URLRequest(
            url: url,
            cachePolicy: allowsOfflineFallback ? .useProtocolCachePolicy : .reloadIgnoringLocalCacheData
        )
        logRequestDetails(request)
        return try await performRequest(request, allowsOfflineFallback: allowsOfflineFallback)
    }
}
