//
//  LoginView.swift
//  MyIIS
//
import SwiftUI

struct LoginView: View {
    var isWelcome = false
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var authService: AuthenticationService
    @State private var showsPasswordRecovery = false
    @State private var viewModel = LoginViewModel()
    @State private var isPasswordVisible = false
    @FocusState private var focusedField: Field?

    private enum Field {
        case username
        case password
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                header
                loginCard
                disclaimer
            }
            .padding(.horizontal, 20)
            .padding(.vertical, isWelcome ? 20 : 44)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .background {
            if !isWelcome {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .disabled(viewModel.isLoading)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { isPasswordVisible = false }
        }
        .onChange(of: viewModel.username) { _, _ in viewModel.errorMessage = nil }
        .onChange(of: viewModel.password) { _, _ in viewModel.errorMessage = nil }
        .sheet(isPresented: $showsPasswordRecovery) {
            PasswordRecoveryView(
                authService: authService,
                username: viewModel.username.isEmpty ? authService.recoveryUsername : viewModel.username
            )
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            Text("MyIIS")
                .font(.title.bold())
                .foregroundStyle(.primary)
            Text(NSLocalizedString("login_title", comment: ""))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var loginCard: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                TextField(NSLocalizedString("login_username_placeholder", comment: ""), text: $viewModel.username)
                    .textFieldStyle(.plain)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .keyboardType(.default)
                    .textContentType(.username)
                    .focused($focusedField, equals: .username)
                    .submitLabel(.next)
                    .onSubmit {
                        focusedField = .password
                    }
                    .padding(.horizontal, 18)
                    .frame(minHeight: 56)
                    .accessibilityLabel(NSLocalizedString("login_username_label", comment: ""))
                    .accessibilityIdentifier("usernameField")

                Divider().padding(.leading, 18)

                HStack(spacing: 12) {
                    Group {
                        if isPasswordVisible {
                            TextField(
                                NSLocalizedString("login_password_placeholder", comment: ""),
                                text: $viewModel.password
                            )
                        } else {
                            SecureField(
                                NSLocalizedString("login_password_placeholder", comment: ""),
                                text: $viewModel.password
                            )
                        }
                    }
                    .textFieldStyle(.plain)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.password)
                    .focused($focusedField, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { submitLogin() }
                    .accessibilityLabel(NSLocalizedString("login_password_label", comment: ""))
                    .accessibilityIdentifier("passwordField")

                    Button {
                        isPasswordVisible.toggle()
                        focusedField = .password
                    } label: {
                        Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(
                        isPasswordVisible
                            ? NSLocalizedString("login_password_hide", value: "Скрыть пароль", comment: "")
                            : NSLocalizedString("login_password_show", value: "Показать пароль", comment: "")
                    )
                    .accessibilityIdentifier("passwordVisibilityButton")
                }
                .padding(.leading, 18)
                .padding(.trailing, 6)
                .padding(.vertical, 4)
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))

            Text(viewModel.errorMessage ?? " ")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.statusError)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .accessibilityHidden(viewModel.errorMessage == nil)
                .accessibilityIdentifier("loginError")

            signInButton

            Button {
                focusedField = nil
                viewModel.password = ""
                showsPasswordRecovery = true
            } label: {
                Text(NSLocalizedString(
                    authService.isPasswordExpired ? "password_recovery_title" : "password_recovery_forgot",
                    comment: ""
                ))
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("passwordRecoveryButton")
        }
    }

    private func submitLogin() {
        focusedField = nil
        isPasswordVisible = false
        Task { await viewModel.login() }
    }

    private var signInButton: some View {
        Button(action: submitLogin) {
            Text(NSLocalizedString("login_button", comment: ""))
                .font(.headline)
                .opacity(viewModel.isLoading ? 0 : 1)
                .frame(maxWidth: .infinity, minHeight: 24)
                .overlay {
                    if viewModel.isLoading {
                        ProgressView().tint(.white)
                    }
                }
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .controlSize(.large)
        .disabled(viewModel.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.password.isEmpty)
        .accessibilityIdentifier("loginButton")
    }

    private var disclaimer: some View {
        VStack(spacing: 0) {
            Text(NSLocalizedString("login_disclaimer", comment: ""))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Link(destination: NetworkSecurityPolicy.iisBaseURL) {
                Label("iis.bsuir.by", systemImage: "arrow.up.right")
                    .font(.footnote.weight(.medium))
                    .frame(minHeight: 44)
            }
        }
    }
}

#if DEBUG
struct LoginView_Previews: PreviewProvider {
    static var previews: some View {
        LoginView()
            .environmentObject(AuthenticationService.shared)
    }
}
#endif
