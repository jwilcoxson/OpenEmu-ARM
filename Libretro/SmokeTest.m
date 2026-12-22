// Runs an OpenEmu core bundle outside OpenEmu, the way its helper does: paths, a game thread at the
// core's frame rate, and for OpenGL cores a CGL 3.2 core context with a depth/stencil framebuffer
// handed over as the render delegate. Reports lit pixels in the frame and round-trips a save state.
//   SmokeTest <core.oecoreplugin> <system id> <scratch dir> <bios dir> <game> <seconds> [snapshot.png]
#import <Foundation/Foundation.h>
#import <OpenEmuBase/OEGameCore.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl3.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface TestOwner : NSObject
@property(copy) NSString *supportDirectoryPath, *biosDirectoryPath;
@end
@implementation TestOwner
@end

// Stands in for OpenEmu's GL renderer: owns the context and the framebuffer cores draw into.
@interface TestGL : NSObject <OERenderDelegate>
@property(readonly) CGLContextObj context;
@property(readonly) GLuint fbo;
@end
@implementation TestGL {
    GLuint _texture, _depth;
}
- (instancetype)initWithSize:(OEIntSize)size
{
    if (!(self = [super init])) return nil;
    CGLPixelFormatAttribute attrs[] = {
        kCGLPFAAccelerated, kCGLPFAAllowOfflineRenderers,
        kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute)kCGLOGLPVersion_3_2_Core,
        kCGLPFADepthSize, (CGLPixelFormatAttribute)24, (CGLPixelFormatAttribute)0,
    };
    // Virtual machines (CI) have no accelerated OpenGL; Apple's software renderer has the same version.
    CGLPixelFormatAttribute software[] = {
        kCGLPFARendererID, (CGLPixelFormatAttribute)kCGLRendererGenericFloatID,
        kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute)kCGLOGLPVersion_3_2_Core,
        kCGLPFADepthSize, (CGLPixelFormatAttribute)24, (CGLPixelFormatAttribute)0,
    };
    CGLPixelFormatObj format = NULL;
    GLint count = 0;
    if (getenv("SMOKE_SOFTWARE_GL") || CGLChoosePixelFormat(attrs, &format, &count) || !format) {
        puts("Using the software OpenGL renderer");
        if (CGLChoosePixelFormat(software, &format, &count) || !format) return nil;
    }
    if (CGLCreateContext(format, NULL, &_context)) return nil;
    CGLReleasePixelFormat(format);
    CGLSetCurrentContext(_context);
    glGenTextures(1, &_texture);
    glBindTexture(GL_TEXTURE_2D, _texture);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, size.width, size.height, 0, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, NULL);
    glGenRenderbuffers(1, &_depth);
    glBindRenderbuffer(GL_RENDERBUFFER, _depth);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8, size.width, size.height);
    glGenFramebuffers(1, &_fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, _fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, _texture, 0);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT, GL_RENDERBUFFER, _depth);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) return nil;
    // SMOKE_CLEAR starts the frame magenta, to tell "the core drew black" from "nothing was drawn".
    if (getenv("SMOKE_CLEAR")) glClearColor(1, 0, 1, 1); else glClearColor(0, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    return self;
}
- (id)presentationFramebuffer { return @(_fbo); }
- (void)willExecute { CGLSetCurrentContext(_context); glBindFramebuffer(GL_FRAMEBUFFER, _fbo); }
- (void)didExecute { glFlush(); }
- (void)presentDoubleBufferedFBO {}
- (void)willRenderFrameOnAlternateThread {}
- (void)didRenderFrameOnAlternateThread {}
- (void)suspendFPSLimiting {}
- (void)resumeFPSLimiting {}
@end

static void writePNG(const uint32_t *pixels, size_t width, size_t height, NSString *path)
{
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate((void *)pixels, width, height, 8, width * 4, space,
                                             kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    CGImageDestinationRef dest = CGImageDestinationCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path],
                                                                 (__bridge CFStringRef)UTTypePNG.identifier, 1, NULL);
    CGImageDestinationAddImage(dest, image, NULL);
    CGImageDestinationFinalize(dest);
    CFRelease(dest); CGImageRelease(image); CGContextRelease(ctx); CGColorSpaceRelease(space);
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        if (argc < 7) { fputs("usage: SmokeTest core system scratch bios game seconds [snapshot.png]\n", stderr); return 2; }
        NSBundle *bundle = [NSBundle bundleWithPath:@(argv[1])];
        NSError *error = nil;
        if (![bundle loadAndReturnError:&error]) { NSLog(@"%@", error); return 1; }
        NSString *className = bundle.infoDictionary[@"OEGameCoreClass"];
        TestOwner *owner = [TestOwner new];
        owner.supportDirectoryPath = @(argv[3]);
        owner.biosDirectoryPath = @(argv[4]);
        OEGameCore *core = [[[bundle classNamed:className] alloc] init];
        core.owner = (id)owner;
        core.systemIdentifier = @(argv[2]);
        // SMOKE_HEADER_FILE gives the core the 256-byte disc header OpenEmu would pass it.
        if (getenv("SMOKE_HEADER_FILE")) {
            NSData *disc = [NSData dataWithContentsOfFile:@(getenv("SMOKE_HEADER_FILE"))];
            NSMutableString *hex = [NSMutableString string];
            for (NSUInteger i = 0; i < MIN(256u, disc.length); i++) [hex appendFormat:@"%02X", ((const uint8_t *)disc.bytes)[i]];
            core.ROMHeader = hex;
        }
        NSString *game = @(argv[5]);
        double seconds = atof(argv[6]);
        NSString *snapshot = argc > 7 ? @(argv[7]) : nil;

        if (![core loadFileAtPath:game error:&error]) { NSLog(@"Load failed: %@", error); return 1; }
        BOOL gl = core.gameCoreRendering == OEGameCoreRenderingOpenGL3;
        OEIntSize size = core.bufferSize;
        printf("%s: %s, buffer %dx%d, %.2f Hz, %.0f Hz audio\n", className.UTF8String, gl ? "OpenGL" : "software",
               size.width, size.height, 1 / core.frameInterval > 1 ? 1 / core.frameInterval : core.frameInterval,
               core.audioSampleRate);

        __block TestGL *renderer = nil;
        NSMutableData *video = [NSMutableData dataWithLength:(NSUInteger)size.width * size.height * 4];
        __block uint32_t *pixels = NULL;
        __block BOOL restored = NO;
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        // OpenEmu runs the core on its own game thread, with the GL context current there.
        [NSThread detachNewThreadWithBlock:^{
            if (gl) {
                renderer = [[TestGL alloc] initWithSize:size];
                if (!renderer) { puts("Could not create an OpenGL context"); exit(1); }
                core.renderDelegate = renderer;
            } else {
                pixels = (uint32_t *)[core getVideoBufferWithHint:video.mutableBytes];
            }
            double fps = core.frameInterval > 1 ? core.frameInterval : 1 / core.frameInterval;
            int frames = (int)(seconds * fps);
            for (int i = 0; i < frames; i++) {
                if (gl) [renderer willExecute];
                [core executeFrame];
                if (gl) [renderer didExecute];
                usleep((useconds_t)(1e6 / fps));
            }
            if (gl) {
                // GL rows run bottom up; flip into a top-down image like OpenEmu's display does.
                OEIntRect r = core.screenRect;
                NSMutableData *raw = [NSMutableData dataWithLength:(NSUInteger)r.size.width * r.size.height * 4];
                [renderer willExecute];
                // Undo state a core may leave behind that would redirect or reshape the read.
                glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
                glPixelStorei(GL_PACK_ALIGNMENT, 4);
                glPixelStorei(GL_PACK_ROW_LENGTH, 0);
                glBindFramebuffer(GL_READ_FRAMEBUFFER, renderer.fbo);
                glReadBuffer(GL_COLOR_ATTACHMENT0);
                glReadPixels(r.origin.x, r.origin.y, r.size.width, r.size.height, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, raw.mutableBytes);
                uint32_t *dst = video.mutableBytes;
                const uint32_t *src = raw.bytes;
                for (int y = 0; y < r.size.height; y++)
                    memcpy(dst + y * size.width, src + (r.size.height - 1 - y) * r.size.width, r.size.width * 4);
                pixels = dst;
            }
            NSData *state = [core serializeStateWithError:nil];
            restored = state.length && [core deserializeState:state withError:nil];
            [core stopEmulation];
            dispatch_semaphore_signal(done);
        }];
        dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);

        OEIntRect r = core.screenRect;
        NSUInteger lit = 0;
        for (int y = 0; y < r.size.height; y++)
            for (int x = 0; x < r.size.width; x++)
                if (pixels[y * size.width + x] & 0xffffff) lit++;
        uint32_t center = pixels[(r.size.height / 2) * size.width + r.size.width / 2];
        printf("Frame %dx%d: %lu lit pixels, center %06x; save state %s\n", r.size.width, r.size.height,
               (unsigned long)lit, center & 0xffffff, restored ? "restored" : "FAILED");
        if (snapshot) {
            NSMutableData *crop = [NSMutableData dataWithLength:(NSUInteger)r.size.width * r.size.height * 4];
            for (int y = 0; y < r.size.height; y++)
                memcpy((uint32_t *)crop.mutableBytes + y * r.size.width, pixels + y * size.width, r.size.width * 4);
            writePNG(crop.bytes, r.size.width, r.size.height, snapshot);
        }
        puts("Stopped cleanly");
        if (!restored) return 3;
        // SMOKE_EXPECT_PICTURE: fail on a blank frame, for content known to draw.
        if (getenv("SMOKE_EXPECT_PICTURE") && !lit) { puts("Expected a picture, got a blank frame"); return 4; }
        return 0;
    }
}
