// STATUS: syntax-checked on the host against the Filament 1.75.1 headers; NOT compiled for iOS or linked. See the header.

#import "FilamentRenderBridge.h"

#include <filament/Camera.h>
#include <filament/ColorGrading.h>
#include <filament/Engine.h>
#include <filament/IndirectLight.h>
#include <filament/LightManager.h>
#include <filament/Options.h>
#include <filament/Renderer.h>
#include <filament/Scene.h>
#include <filament/SwapChain.h>
#include <filament/ToneMapper.h>
#include <filament/TransformManager.h>
#include <filament/View.h>
#include <filament/Viewport.h>

#include <gltfio/AssetLoader.h>
#include <gltfio/FilamentAsset.h>
#include <gltfio/MaterialProvider.h>
#include <gltfio/ResourceLoader.h>
#include <gltfio/TextureProvider.h>
#include <gltfio/materials/uberarchive.h>

#include <math/mat4.h>
#include <math/vec3.h>
#include <utils/Entity.h>
#include <utils/EntityManager.h>

#include <cstring>

using namespace filament;
using namespace filament::gltfio;
using filament::math::mat4f;

namespace {
// Same constants as the Android renderer (FilamentRenderer.kt) so both platforms look alike.
constexpr double kNear = 0.02;
constexpr double kFar = 20.0;
constexpr float kSunLux = 60000.0f;
constexpr float kIblLux = 20000.0f;
constexpr double kDefaultFovY = 63.0;

mat4f matrixFrom(const float* m16) {
    mat4f m;
    std::memcpy(&m, m16, sizeof(float) * 16); // both are column-major
    return m;
}
} // namespace

@implementation FilamentRenderBridge {
    Engine* _engine;
    Renderer* _renderer;
    Scene* _scene;
    View* _view;
    Camera* _camera;
    utils::Entity _cameraEntity;
    utils::Entity _sun;
    IndirectLight* _ibl;
    ColorGrading* _grading;
    SwapChain* _swapChain;
    MaterialProvider* _materials;
    TextureProvider* _stb;
    AssetLoader* _assets;
    ResourceLoader* _resources;

    FilamentAsset* _model;        // on screen (or hidden)
    FilamentAsset* _pending;      // decoding textures
    NSData* _pendingData;         // the asset points into these bytes until releaseSourceData()
    NSString* _modelId;
    NSString* _pendingId;
    BOOL _pendingRecenter;
    BOOL _recenter;
    BOOL _visible;
    BOOL _modelInScene;

    mat4f _adjust;
    mat4f _pose;
    BOOL _hasPose;

    NSUInteger _width;
    NSUInteger _height;
    double _fovY;
    float _lightScale;
    BOOL _tornDown;
}

+ (NSString *)filamentVersion {
    return @"1.75.1";
}

- (instancetype)init {
    if ((self = [super init])) {
        _adjust = mat4f();
        _pose = mat4f();
        _visible = YES;
        _fovY = kDefaultFovY;
        _lightScale = 1.0f;
    }
    return self;
}

- (void)dealloc {
    [self tearDown];
}

#pragma mark - Set up

- (nullable NSString *)setUpWithLayer:(CAMetalLayer *)layer
                                width:(NSUInteger)width
                               height:(NSUInteger)height
                          backendName:(NSString *_Nullable *_Nullable)backendName {
    if (_engine) return nil;
    _width = width;
    _height = height;

    _engine = Engine::Builder().backend(backend::Backend::METAL).build();
    if (!_engine) return @"renderer_init_failed";
    if (backendName) *backendName = @"METAL";

    _renderer = _engine->createRenderer();
    Renderer::ClearOptions clear;
    clear.clear = true; // fully transparent every frame: the camera preview shows through
    clear.clearColor = {0.0, 0.0, 0.0, 0.0};
    _renderer->setClearOptions(clear);

    _scene = _engine->createScene();
    _cameraEntity = utils::EntityManager::get().create();
    _camera = _engine->createCamera(_cameraEntity);
    _camera->setExposure(16.0f, 1.0f / 125.0f, 100.0f);

    _view = _engine->createView();
    _view->setScene(_scene);
    _view->setCamera(_camera);
    _view->setBlendMode(View::BlendMode::TRANSLUCENT);
    _view->setAntiAliasing(View::AntiAliasing::FXAA);
    View::MultiSampleAntiAliasingOptions msaa;
    msaa.enabled = true;
    msaa.sampleCount = 4;
    _view->setMultiSampleAntiAliasingOptions(msaa);
    _view->setDithering(View::Dithering::NONE);
    // The camera image is already tone-mapped; keep the model linear against it (same as Android).
    LinearToneMapper tone;
    _grading = ColorGrading::Builder().toneMapper(&tone).build(*_engine);
    _view->setColorGrading(_grading);
    _view->setViewport({0, 0, (uint32_t)width, (uint32_t)height});

    _sun = utils::EntityManager::get().create();
    LightManager::Builder(LightManager::Type::DIRECTIONAL)
        .color({1.0f, 1.0f, 1.0f})
        .intensity(kSunLux)
        .direction({0.35f, -0.6f, -0.7f})
        .castShadows(false)
        .build(*_engine, _sun);
    _scene->addEntity(_sun);

    // A neutral ambient term as pre-scaled spherical harmonics (3 bands): sh[0] is the average irradiance, a faint +Y top light.
    math::float3 sh[9] = {};
    sh[0] = {1.0f, 1.0f, 1.0f};
    sh[1] = {0.25f, 0.25f, 0.25f};
    _ibl = IndirectLight::Builder().irradiance(3, sh).intensity(kIblLux).build(*_engine);
    _scene->setIndirectLight(_ibl);

    _materials = createUbershaderProvider(_engine, UBERARCHIVE_DEFAULT_DATA, UBERARCHIVE_DEFAULT_SIZE);
    _assets = AssetLoader::create({_engine, _materials});
    [self createResourceLoader];

    _swapChain = _engine->createSwapChain((__bridge void*)layer, SwapChain::CONFIG_TRANSPARENT);
    if (!_assets || !_resources || !_swapChain || !_materials) {
        [self tearDown];
        return @"renderer_init_failed";
    }
    [self applyCamera];
    [self applyLights];
    return nil;
}

- (void)resizeWidth:(NSUInteger)width height:(NSUInteger)height {
    if (!_view || width == 0 || height == 0) return;
    _width = width;
    _height = height;
    _view->setViewport({0, 0, (uint32_t)width, (uint32_t)height});
    [self applyCamera];
}

- (void)applyCamera {
    if (!_camera) return;
    double aspect = _height > 0 ? (double)_width / (double)_height : 1.0;
    _camera->setProjection(_fovY, aspect, kNear, kFar, Camera::Fov::VERTICAL);
}

- (void)applyLights {
    if (!_engine) return;
    auto& lm = _engine->getLightManager();
    auto instance = lm.getInstance(_sun);
    if (instance) lm.setIntensity(instance, kSunLux * _lightScale);
    if (_ibl) _ibl->setIntensity(kIblLux * _lightScale);
}

- (void)setFovY:(double)degrees lightIntensity:(float)scale {
    if (degrees >= 10.0 && degrees <= 120.0) _fovY = degrees;
    if (scale >= 0.0f && scale <= 10.0f) _lightScale = scale;
    [self applyCamera];
    [self applyLights];
}

#pragma mark - Models

- (nullable NSString *)beginLoadModelWithId:(NSString *)modelId data:(NSData *)data recenter:(BOOL)recenter {
    if (!_assets || !_resources) return @"renderer_not_ready";
    [self cancelPendingLoad];
    [self unloadModel];
    FilamentAsset* asset = _assets->createAsset(static_cast<const uint8_t*>(data.bytes), (uint32_t)data.length);
    if (!asset) return @"model_invalid";
    if (!_resources->asyncBeginLoad(asset)) {
        _assets->destroyAsset(asset);
        return @"model_load_failed";
    }
    _pending = asset;
    _pendingData = data;
    _pendingId = modelId;
    _pendingRecenter = recenter;
    return nil;
}

- (BOOL)hasPendingLoad {
    return _pending != nullptr;
}

- (BOOL)pumpLoadWithInfo:(NSDictionary *_Nullable *_Nullable)info {
    if (!_pending || !_resources) return NO;
    _resources->asyncUpdateLoad();
    if (_resources->asyncGetLoadProgress() < 1.0f) return NO;

    _pending->releaseSourceData();
    _pendingData = nil;
    _model = _pending;
    _modelId = _pendingId;
    _recenter = _pendingRecenter;
    _pending = nullptr;
    _pendingId = nil;
    _modelInScene = NO;
    [self applyVisibility];
    [self applyModelMatrix];

    if (info) {
        Aabb box = _model->getBoundingBox();
        math::float3 c = box.center();
        math::float3 h = box.extent();
        *info = @{
            @"id": _modelId ?: @"",
            @"entities": @(_model->getEntityCount()),
            @"renderables": @(_model->getRenderableEntityCount()),
            @"center": @[@(c.x), @(c.y), @(c.z)],
            @"halfExtent": @[@(h.x), @(h.y), @(h.z)],
        };
    }
    return YES;
}

- (void)cancelPendingLoad {
    if (!_pending) return;
    _resources->asyncCancelLoad();
    _assets->destroyAsset(_pending);
    _pending = nullptr;
    _pendingData = nil;
    _pendingId = nil;
    // WORKAROUND for Filament 1.75.1: StbProvider::cancelDecoding() marks cancelled textures as popped without counting them, so
    // after a cancelled load asyncGetLoadProgress() can never reach 1.0 again. A fresh loader and provider have fresh counters.
    [self createResourceLoader];
}

/// (Re)creates the texture provider and the resource loader. Safe to call with existing ones: they are destroyed first.
- (void)createResourceLoader {
    delete _resources;
    delete _stb;
    _stb = createStbProvider(_engine);
    ResourceConfiguration rc = {};
    rc.engine = _engine;
    rc.normalizeSkinningWeights = false;
    _resources = new ResourceLoader(rc);
    _resources->addTextureProvider("image/png", _stb);
    _resources->addTextureProvider("image/jpeg", _stb);
}

- (void)unloadModel {
    if (!_model) return;
    if (_modelInScene) _scene->removeEntities(_model->getEntities(), _model->getEntityCount());
    _assets->destroyAsset(_model);
    _model = nullptr;
    _modelId = nil;
    _modelInScene = NO;
}

- (void)setModelVisible:(BOOL)visible {
    _visible = visible;
    [self applyVisibility];
}

- (void)applyVisibility {
    if (!_model || !_scene) return;
    if (_visible && !_modelInScene) {
        _scene->addEntities(_model->getEntities(), _model->getEntityCount());
        _modelInScene = YES;
    } else if (!_visible && _modelInScene) {
        _scene->removeEntities(_model->getEntities(), _model->getEntityCount());
        _modelInScene = NO;
    }
}

- (void)setRecenter:(BOOL)recenter {
    _recenter = recenter;
    [self applyModelMatrix];
}

- (void)setAdjustMatrix:(const float *)matrix16 {
    _adjust = matrixFrom(matrix16);
    [self applyModelMatrix];
}

- (void)setHeadPoseMatrix:(nullable const float *)matrix16 {
    if (matrix16) {
        _pose = matrixFrom(matrix16);
        _hasPose = YES;
    } else {
        _hasPose = NO;
    }
    [self applyModelMatrix];
}

/// final = headPose * adjust * pivot (the same order as the Android renderer).
- (void)applyModelMatrix {
    if (!_model || !_engine) return;
    mat4f m = _adjust;
    if (_hasPose) m = _pose * m;
    if (_recenter) {
        math::float3 c = _model->getBoundingBox().center();
        m = m * mat4f::translation(math::float3{-c.x, -c.y, -c.z});
    }
    auto& tm = _engine->getTransformManager();
    auto instance = tm.getInstance(_model->getRoot());
    if (instance) tm.setTransform(instance, m);
}

#pragma mark - Frames

- (BOOL)renderFrameAtNanos:(uint64_t)nanos {
    if (!_renderer || !_swapChain || !_view) return NO;
    if (_renderer->beginFrame(_swapChain, nanos)) {
        _renderer->render(_view);
        _renderer->endFrame();
        return YES;
    }
    return NO;
}

#pragma mark - Tear down

- (void)tearDown {
    if (_tornDown) return;
    _tornDown = YES;
    [self cancelPendingLoad];
    [self unloadModel];
    if (_engine) {
        if (_swapChain) _engine->destroy(_swapChain);
        delete _resources;
        if (_assets) AssetLoader::destroy(&_assets);
        if (_materials) {
            _materials->destroyMaterials();
            delete _materials;
        }
        delete _stb;
        if (_scene) _scene->setIndirectLight(nullptr);
        if (_scene && _sun) _scene->remove(_sun);
        if (_ibl) _engine->destroy(_ibl);
        if (_sun) {
            _engine->getLightManager().destroy(_sun);
            _engine->destroy(_sun);
            utils::EntityManager::get().destroy(_sun);
        }
        if (_view) {
            _view->setColorGrading(nullptr);
            _engine->destroy(_view);
        }
        if (_grading) _engine->destroy(_grading);
        if (_scene) _engine->destroy(_scene);
        if (_renderer) _engine->destroy(_renderer);
        if (_cameraEntity) {
            _engine->destroyCameraComponent(_cameraEntity);
            _engine->destroy(_cameraEntity);
            utils::EntityManager::get().destroy(_cameraEntity);
        }
        _engine->flushAndWait();
        Engine::destroy(&_engine);
    }
    _engine = nullptr;
    _swapChain = nullptr;
    _resources = nullptr;
    _assets = nullptr;
    _materials = nullptr;
    _stb = nullptr;
    _ibl = nullptr;
    _view = nullptr;
    _grading = nullptr;
    _scene = nullptr;
    _renderer = nullptr;
    _camera = nullptr;
}

@end
