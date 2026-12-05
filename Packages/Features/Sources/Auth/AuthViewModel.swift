import Domain
import Foundation
import Observation

@Observable
@MainActor
public final class AuthViewModel {
    public enum Mode: Hashable, Sendable {
        case login
        case register
    }

    public var mode: Mode = .login {
        didSet { errorMessage = nil }
    }
    /// Solo se usa al registrarse.
    public var displayName = ""
    public var email = ""
    public var password = ""
    public private(set) var errorMessage: String?
    public private(set) var isSubmitting = false

    private let repository: any AuthRepository

    public init(repository: any AuthRepository) {
        self.repository = repository
    }

    /// Envía el formulario. Devuelve `true` si se puede entrar en la app.
    public func submit() async -> Bool {
        guard !isSubmitting else { return false }
        errorMessage = nil

        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if mode == .register, trimmedName.isEmpty {
            errorMessage = String(localized: "Escribe tu nombre.")
            return false
        }
        guard !trimmedEmail.isEmpty, !password.isEmpty else {
            errorMessage = String(localized: "Escribe tu correo y tu contraseña.")
            return false
        }

        isSubmitting = true
        defer { isSubmitting = false }

        do {
            switch mode {
            case .login:
                try await repository.signIn(email: trimmedEmail, password: password)
            case .register:
                try await repository.register(email: trimmedEmail, password: password, displayName: trimmedName)
            }
            password = ""
            return true
        } catch is CancellationError {
            return false
        } catch {
            errorMessage = message(for: error)
            return false
        }
    }

    private func message(for error: any Error) -> String {
        switch error as? AuthError {
        case .invalidCredentials:
            String(localized: "El correo o la contraseña no son correctos.")
        case .emailTaken:
            String(localized: "Ya existe una cuenta con ese correo.")
        case .invalidInput(let messages) where !messages.isEmpty:
            messages.joined(separator: "\n")
        case .tooManyRequests:
            String(localized: "Demasiados intentos. Espera un momento e inténtalo de nuevo.")
        case .offline:
            String(localized: "No hay conexión con el servidor. Revisa tu red e inténtalo de nuevo.")
        default:
            String(localized: "No se pudo continuar. Inténtalo de nuevo.")
        }
    }
}
