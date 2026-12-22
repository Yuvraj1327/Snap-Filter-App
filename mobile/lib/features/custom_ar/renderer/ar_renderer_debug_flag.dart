/// The development 3D-renderer screen exists only in builds made with `--dart-define=AR_RENDERER_DEBUG=true`.
/// It is never part of the production camera UI.
const bool arRendererDebugEnabled = bool.fromEnvironment('AR_RENDERER_DEBUG');
