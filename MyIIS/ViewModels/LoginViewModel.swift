import Combine
import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class LoginViewModel {

    var username: String = ""
    var password: String = ""

    var isLoading: Bool = false
    var errorMessage: String?

    private var authService: AuthenticationService
    private var cancellables = Set<AnyCancellable>()

    init(authService: AuthenticationService) {
        self.authService = authService

        authService.$isLoading
            .receive(on: RunLoop.main)
            .sink { [weak self] val in self?.isLoading = val }
            .store(in: &cancellables)

        authService.$errorMessage
            .receive(on: RunLoop.main)
            .sink { [weak self] msg in self?.errorMessage = msg }
            .store(in: &cancellables)
    }

    @MainActor
    convenience init() {
        self.init(authService: .shared)
    }

    func login() async {
        guard validateInput() else { return }
        await authService.login(username: username.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
    }

    func clearForm() {
        username = ""
        password = ""
    }

    private func validateInput() -> Bool {
        guard !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        guard !password.isEmpty else {
            return false
        }
        return true
    }
}
