import Sessions
import SessionUI

/// B3 connects Calendar's adapter to this surface after creating the single session owner.
public enum SessionFeatureHost {
    public static func connectPreparation(screen: SessionScreen, reading: any SessionsReading,
                                          source: (any SessionPreparationSource)?) {
        screen.connectPreparation(source, commands: sessionPreparation(for: reading))
    }
}
