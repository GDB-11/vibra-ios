import AppIntents

/// Atajos que aparecen sin que el usuario configure nada. Cada frase debe incluir el nombre de la app.
nonisolated struct VibraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayIntent(),
            phrases: [
                "Reproducir en \(.applicationName)",
                "Reanudar \(.applicationName)",
                "Continuar la música en \(.applicationName)"
            ],
            shortTitle: "Reproducir",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: PauseIntent(),
            phrases: [
                "Pausar \(.applicationName)",
                "Pausar la música en \(.applicationName)"
            ],
            shortTitle: "Pausar",
            systemImageName: "pause.fill"
        )
        AppShortcut(
            intent: PlayTrackIntent(),
            phrases: [
                "Reproducir una canción en \(.applicationName)",
                "Reproducir \(\.$track) en \(.applicationName)",
                "Pon \(\.$track) en \(.applicationName)"
            ],
            shortTitle: "Reproducir canción",
            systemImageName: "music.note"
        )
    }
}
