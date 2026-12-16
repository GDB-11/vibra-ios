import AppIntents
import WidgetShared

struct VibraWidgetsIntentsPackage: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] {
        [WidgetSharedIntentsPackage.self]
    }
}
