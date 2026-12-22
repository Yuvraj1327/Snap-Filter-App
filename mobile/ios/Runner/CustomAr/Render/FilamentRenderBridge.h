// STATUS: written, syntax-checked against the real Filament 1.75.1 headers on the host, NOT compiled for iOS or linked (no Xcode
// on the development machine). See docs/FILAMENT_3D_RENDERER.md.
//
// The Objective-C face of the C++ Filament engine, so Swift can drive it. No UIKit here (only QuartzCore): the plugin owns the
// view and hands over its CAMetalLayer.
//
// THREADING: every method must be called from ONE serial queue (the plugin's render queue). Filament's Engine is not thread-safe.

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>

NS_ASSUME_NONNULL_BEGIN

@interface FilamentRenderBridge : NSObject

/// The Filament release this bridge was written against (also pinned in the Podfile).
+ (NSString *)filamentVersion;

/// Creates the Engine (Metal backend), Renderer, Scene, View, Camera, lights, the ubershader material provider and the loaders.
/// Returns an error code (`renderer_init_failed`) on failure, nil on success.
- (nullable NSString *)setUpWithLayer:(CAMetalLayer *)layer width:(NSUInteger)width height:(NSUInteger)height backendName:(NSString *_Nullable *_Nullable)backendName;

/// The drawable size changed (pixels).
- (void)resizeWidth:(NSUInteger)width height:(NSUInteger)height;

/// Parses a GLB and starts the asynchronous texture decode. Returns nil on success or an error code (`model_invalid`,
/// `model_load_failed`). Any previous model and pending load are released first.
- (nullable NSString *)beginLoadModelWithId:(NSString *)modelId data:(NSData *)data recenter:(BOOL)recenter;

/// True while a load started by `beginLoad...` has not finished.
- (BOOL)hasPendingLoad;

/// Advances the asynchronous load (call once per frame while pending). Returns YES when it just finished; `info` then holds
/// the entity counts and the bounding box.
- (BOOL)pumpLoadWithInfo:(NSDictionary *_Nullable *_Nullable)info;

/// Cancels a pending load and frees its resources.
- (void)cancelPendingLoad;

/// Removes and destroys the current model.
- (void)unloadModel;

- (void)setModelVisible:(BOOL)visible;

/// Pivot about the model's bounding-box centre.
- (void)setRecenter:(BOOL)recenter;

/// The user transform: 16 floats, column-major, METRES. The caller validates it.
- (void)setAdjustMatrix:(const float *)matrix16;

/// The head pose: 16 floats in METRES, or NULL to clear it.
- (void)setHeadPoseMatrix:(nullable const float *)matrix16;

- (void)setFovY:(double)degrees lightIntensity:(float)scale;

/// Draws one frame. Returns whether a frame was submitted.
- (BOOL)renderFrameAtNanos:(uint64_t)nanos;

/// Destroys every Filament object in reverse order and the engine. Safe to call twice.
- (void)tearDown;

@end

NS_ASSUME_NONNULL_END
