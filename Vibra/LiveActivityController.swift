import ActivityKit
import Dispatch
import Domain
import WidgetShared

/// Refleja en la Live Activity lo que la app tiene en reproducción. Se actualiza solo en local.
enum LiveActivityController {
    static func sync(with nowPlaying: NowPlaying?, artworkKey: String?) async {
        guard let nowPlaying else {
            await endAll()
            return
        }
        await show(NowPlayingAttributes.ContentState(nowPlaying, artworkKey: artworkKey))
    }

    /// Cierra la Live Activity cuando el proceso está a punto de terminar. Bloquea el hilo principal
    /// hasta `timeout`: al volver de `applicationWillTerminate` ya no queda tiempo para una tarea asíncrona.
    static func endBeforeTermination(timeout: Duration = .seconds(2)) {
        let done = DispatchSemaphore(value: 0)
        // Fuera del actor principal, que se queda bloqueado esperando.
        Task.detached {
            await endAll()
            done.signal()
        }
        _ = done.wait(timeout: DispatchTime.now() + .seconds(Int(timeout.components.seconds)))
    }

    // `@concurrent` mantiene cada `Activity`, que no es `Sendable`, fuera del actor principal.
    @concurrent
    private static func show(_ state: NowPlayingAttributes.ContentState) async {
        let content = ActivityContent(state: state, staleDate: nil)
        let activities = Activity<NowPlayingAttributes>.activities

        if activities.isEmpty {
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            // La Live Activity es opcional: si el sistema la rechaza, la app sigue igual.
            _ = try? Activity.request(attributes: NowPlayingAttributes(), content: content, pushType: nil)
        } else {
            for activity in activities {
                await activity.update(content)
            }
        }
    }

    @concurrent
    private static func endAll() async {
        for activity in Activity<NowPlayingAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
