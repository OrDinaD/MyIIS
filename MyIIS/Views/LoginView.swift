//
//  LoginView.swift
//  MyIIS
//
import SwiftUI

struct LoginView: View {
    var isWelcome = false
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
        VStack(spacing: 16) {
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
                    .onSubmit {
                        focusedField = nil
                        Task {
                            await viewModel.login()
                        }
                    }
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

            if let errorMessage = viewModel.errorMessage {
                VStack(spacing: 12) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.statusError)
                            .padding(.top, 2)

                        Text(errorMessage)
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .foregroundStyle(.primary)

                    Link(destination: URL(string: "https://iis.bsuir.by")!) {
                        Text(NSLocalizedString("login_open_website", value: "Войти на сайт", comment: ""))
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHint(NSLocalizedString("login_open_website_hint", value: "Откроет сайт ИИС в браузере", comment: ""))
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.statusError.opacity(0.1))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.statusError.opacity(0.2), lineWidth: 1)
                        }
                )

            }

            actionButtons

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

    private var actionButtons: some View {
        Button {
            focusedField = nil
            Task { await viewModel.login() }
        } label: {
            Text(NSLocalizedString("login_button", comment: ""))
                .font(.headline)
                .opacity(viewModel.isLoading ? 0 : 1)
                .frame(maxWidth: .infinity, minHeight: 32)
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
        Text(NSLocalizedString("login_disclaimer", comment: ""))
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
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
