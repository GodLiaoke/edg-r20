#import "DONavigationController.h"
#import "DOMainViewController.h"
#import "LauncherViewController.h"
#import "DOEnvironmentManager.h"
#import "DOSakuraView.h"
#import "DOSakuraResume.h"
#import "DOSakuraRoute.h"
#import "../../ESPOverlay/Sources/SDAuthClient.h"
#import <CommonCrypto/CommonDigest.h>
#import <arpa/inet.h>
#import <errno.h>
#import <dlfcn.h>
#import <fcntl.h>
#import <mach-o/dyld.h>
#import <mach-o/fat.h>
#import <mach-o/loader.h>
#import <mach/mach.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <pthread.h>
#import <sys/proc.h>
#import <sys/select.h>
#import <sys/socket.h>
#import <sys/sysctl.h>
#import <unistd.h>
#import <string.h>

static NSString *SKDecodeNoticeString(const uint8_t *bytes,
                                      size_t count,
                                      uint8_t key) {
    if (!bytes || !count) return @"";
    uint8_t decoded[count];
    for (size_t index = 0; index < count; ++index) {
        decoded[index] = bytes[index] ^
            (uint8_t)(key + (uint8_t)(index * 17u));
    }
    NSString *value = [[NSString alloc] initWithBytes:decoded
                                               length:count
                                             encoding:NSUTF8StringEncoding];
    memset(decoded, 0, sizeof(decoded));
    return value ?: @"";
}

static NSString *SKNoticeTitle(void) {
    static const uint8_t bytes[] = {0xdf, 0xe2, 0xea};
    return SKDecodeNoticeString(bytes, sizeof(bytes), 0x39);
}

static NSString *SKNoticeMessage(void) {
    static const uint8_t bytes[] = {
        0xb3, 0xd5, 0xe5, 0x62, 0x1b, 0x29, 0x52, 0x72, 0x45, 0x93, 0x6e, 0x76,
        0x46, 0x4c, 0x4f, 0xb2, 0xdd, 0xdc, 0x6f, 0x2f, 0x2a, 0x5b, 0x73, 0x7a,
        0x00, 0xbc, 0x8b, 0x13, 0x03, 0x7c, 0x65, 0x53, 0x46, 0xbd, 0xad, 0x93,
        0x88, 0xc6, 0xd7, 0x0b, 0x7a, 0x9d, 0xc9, 0x86, 0xe0, 0xb1, 0xc6, 0xc6,
        0x61, 0x00, 0x27, 0x55, 0x77, 0x46, 0x09, 0x45, 0x8a, 0xc4, 0x8f, 0xd9,
        0xb7, 0xde, 0xd1, 0x60, 0x22, 0x29, 0x5f, 0x7f, 0x50, 0x04, 0x52, 0x9b,
        0xf0, 0x8c, 0xcd, 0xb6, 0xde, 0xcb, 0x62, 0x02, 0x0f, 0x50, 0x49, 0x5f,
        0x03, 0x7b, 0xa7, 0xf6, 0x8e, 0xcc, 0xb7, 0xeb, 0xcc, 0x62, 0x1e, 0x23,
        0x50, 0x53, 0x61, 0x0f, 0x7e, 0xbf, 0xf5, 0x9a, 0x9c, 0xb4, 0xda, 0xc9,
        0x60, 0x14, 0x27, 0xbc, 0x21, 0x44, 0x45, 0x13, 0xaa, 0xa5, 0xca, 0xa5,
        0xe1, 0x87, 0xd7, 0x03, 0x75, 0x09, 0x17, 0x20, 0x43, 0x5e, 0x11, 0xbe,
        0xa2, 0xcf, 0xbd, 0xcf, 0xba, 0xf0, 0x13, 0x77, 0x2e, 0x22, 0x23, 0x5e,
        0x71, 0x1c, 0xb2, 0xbf, 0xcf, 0x87, 0xf6, 0xba, 0xd2, 0x15, 0x74, 0x1f,
        0x11, 0x21, 0x69, 0x69, 0x10, 0x81, 0x86, 0xcf, 0xb3, 0xe5, 0xbe, 0xee,
        0xfd,
    };
    return SKDecodeNoticeString(bytes, sizeof(bytes), 0x57);
}

static NSString *SKNoticeButtonTitle(void) {
    static const uint8_t bytes[] = {
        0x8b, 0xf6, 0x1e, 0x45, 0x06, 0x70,
        0x34, 0x7b, 0x50, 0xe0, 0x95, 0xa1,
    };
    return SKDecodeNoticeString(bytes, sizeof(bytes), 0x6d);
}

static BOOL SKCheckBundleIdentity(void) {
    // Must match the packaged EDGRuntime bundle: com.edg.dfm / EDGRuntime with
    // the EDGBuild marker written by Tools/package_linux.py.  These previously
    // still referenced the upstream Sakura identity, so this check could never
    // pass on a real build.
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    return [NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.edg.dfm"] &&
        [info[@"CFBundleExecutable"] isEqualToString:@"EDGRuntime"] &&
        [info[@"CFBundleShortVersionString"] isEqualToString:@"3.3.16"] &&
        [info[@"CFBundleVersion"] isEqualToString:@"346"] &&
        [info[@"EDGBuild"] isEqualToString:@"edg-roothide-r20-linux-cross"];
}

static NSString *SKSHA256(NSString *path) {
    NSData *data = [NSData dataWithContentsOfFile:path
                                         options:NSDataReadingMappedIfSafe
                                           error:nil];
    if (!data || data.length > UINT32_MAX) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH] = {};
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *result = [NSMutableString stringWithCapacity:64];
    for (NSUInteger index = 0; index < sizeof(digest); ++index) {
        [result appendFormat:@"%02x", digest[index]];
    }
    return result;
}

static BOOL SKHashMachOSliceSections(const uint8_t *slice,
                                     NSUInteger length,
                                     CC_SHA256_CTX *context) {
    if (!slice || length < sizeof(struct mach_header_64)) return NO;
    const struct mach_header_64 *header = (const struct mach_header_64 *)slice;
    if (header->magic != MH_MAGIC_64 || header->sizeofcmds > length - sizeof(*header)) {
        return NO;
    }
    CC_SHA256_Update(context, &header->cputype, sizeof(header->cputype));
    CC_SHA256_Update(context, &header->cpusubtype, sizeof(header->cpusubtype));
    const uint8_t *cursor = slice + sizeof(*header);
    const uint8_t *end = cursor + header->sizeofcmds;
    BOOL foundSection = NO;
    for (uint32_t index = 0; index < header->ncmds; ++index) {
        if (cursor + sizeof(struct load_command) > end) return NO;
        const struct load_command *command = (const struct load_command *)cursor;
        if (command->cmdsize < sizeof(*command) || cursor + command->cmdsize > end) {
            return NO;
        }
        if (command->cmd == LC_SEGMENT_64) {
            if (command->cmdsize < sizeof(struct segment_command_64)) return NO;
            const struct segment_command_64 *segment =
                (const struct segment_command_64 *)command;
            const uint64_t sectionBytes =
                (uint64_t)segment->nsects * sizeof(struct section_64);
            if (sectionBytes > command->cmdsize - sizeof(*segment)) return NO;
            const struct section_64 *sections =
                (const struct section_64 *)(segment + 1);
            for (uint32_t sectionIndex = 0;
                 sectionIndex < segment->nsects;
                 ++sectionIndex) {
                const struct section_64 *section = &sections[sectionIndex];
                const uint32_t type = section->flags & SECTION_TYPE;
                if (!section->size || !section->offset ||
                    type == S_ZEROFILL || type == S_GB_ZEROFILL ||
                    type == S_THREAD_LOCAL_ZEROFILL) {
                    continue;
                }
                if (section->size > UINT32_MAX ||
                    section->offset > length ||
                    section->size > length - section->offset) {
                    return NO;
                }
                CC_SHA256_Update(context, segment->segname,
                                 sizeof(segment->segname));
                CC_SHA256_Update(context, section->sectname,
                                 sizeof(section->sectname));
                CC_SHA256_Update(context, &section->size,
                                 sizeof(section->size));
                CC_SHA256_Update(context, slice + section->offset,
                                 (CC_LONG)section->size);
                foundSection = YES;
            }
        }
        cursor += command->cmdsize;
    }
    return foundSection && cursor == end;
}

static uint64_t SKBigToHost64(uint64_t value) {
    const uint8_t *bytes = (const uint8_t *)&value;
    uint64_t result = 0;
    for (NSUInteger index = 0; index < sizeof(value); ++index) {
        result = (result << 8) | bytes[index];
    }
    return result;
}

static NSString *SKMachOSliceSectionDigest(const uint8_t *slice,
                                           NSUInteger length) {
    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    if (!SKHashMachOSliceSections(slice, length, &context)) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH] = {};
    CC_SHA256_Final(digest, &context);
    NSMutableString *result = [NSMutableString stringWithCapacity:64];
    for (NSUInteger index = 0; index < sizeof(digest); ++index) {
        [result appendFormat:@"%02x", digest[index]];
    }
    return result;
}

static NSArray<NSString *> *SKSHA256MachOSliceSections(NSString *path) {
    NSData *data = [NSData dataWithContentsOfFile:path
                                         options:NSDataReadingMappedIfSafe
                                           error:nil];
    if (!data || data.length < sizeof(uint32_t)) return nil;
    const uint8_t *bytes = data.bytes;
    uint32_t rawMagic = 0;
    memcpy(&rawMagic, bytes, sizeof(rawMagic));
    const uint32_t magic = ntohl(rawMagic);
    NSMutableArray<NSString *> *digests = [NSMutableArray arrayWithCapacity:2];
    if (magic == FAT_MAGIC) {
        if (data.length < sizeof(struct fat_header)) return nil;
        const struct fat_header *header = (const struct fat_header *)bytes;
        const uint32_t count = ntohl(header->nfat_arch);
        if (!count || count > 32 ||
            data.length < sizeof(*header) + count * sizeof(struct fat_arch)) {
            return nil;
        }
        const struct fat_arch *architectures =
            (const struct fat_arch *)(header + 1);
        for (uint32_t index = 0; index < count; ++index) {
            const NSUInteger offset = ntohl(architectures[index].offset);
            const NSUInteger size = ntohl(architectures[index].size);
            if (offset > data.length || size > data.length - offset) return nil;
            NSString *digest = SKMachOSliceSectionDigest(bytes + offset, size);
            if (!digest) return nil;
            [digests addObject:digest];
        }
    } else if (magic == FAT_MAGIC_64) {
        if (data.length < sizeof(struct fat_header)) return nil;
        const struct fat_header *header = (const struct fat_header *)bytes;
        const uint32_t count = ntohl(header->nfat_arch);
        if (!count || count > 32 ||
            data.length < sizeof(*header) + count * sizeof(struct fat_arch_64)) {
            return nil;
        }
        const struct fat_arch_64 *architectures =
            (const struct fat_arch_64 *)(header + 1);
        for (uint32_t index = 0; index < count; ++index) {
            const uint64_t offset64 = SKBigToHost64(architectures[index].offset);
            const uint64_t size64 = SKBigToHost64(architectures[index].size);
            if (offset64 > data.length || size64 > data.length - offset64) return nil;
            NSString *digest = SKMachOSliceSectionDigest(
                bytes + (NSUInteger)offset64, (NSUInteger)size64);
            if (!digest) return nil;
            [digests addObject:digest];
        }
    } else {
        NSString *digest = SKMachOSliceSectionDigest(bytes, data.length);
        if (!digest) return nil;
        [digests addObject:digest];
    }
    return digests.copy;
}

static NSString *SKResourceFailureDetail;

static BOOL SKCheckSealedResources(void) {
    SKResourceFailureDetail = nil;
    NSDictionary<NSString *, NSString *> *manifest = @{
        @"runtime02.dat": @"0c9d3a78814526188ca380cc656b3bfb0ceca4d01641951561a33b8593aa5bed",
        @"runtime03.dat": @"6eebe237cd7ed525fcd495923cf240572793edb2a75d4842b8335ef76aa9bb3e",
    };
    for (NSString *name in manifest) {
        NSString *path = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:name];
        if (![[SKSHA256(path) lowercaseString] isEqualToString:manifest[name]]) {
            SKResourceFailureDetail = [NSString stringWithFormat:@"%@ 缺失或内容异常", name];
            return NO;
        }
    }
    NSString *library = [NSBundle.mainBundle.bundlePath
        stringByAppendingPathComponent:@"Core02.dylib"];
    NSArray<NSString *> *libraryDigests = SKSHA256MachOSliceSections(library);
    NSSet<NSString *> *expected = [NSSet setWithArray:@[
        @"2e8dfc89cd19197b40f9ed4a4af74e6a0fa8bb37932eb6552abe4545a5c1b211",
        @"2f41fbca6ce705ae96cc71d2caf0f925710dbeafae9e7b8a0ba0519f49137731",
    ]];
    NSSet<NSString *> *observed = [NSSet setWithArray:libraryDigests ?: @[]];
    BOOL libraryValid = libraryDigests.count >= 1 && libraryDigests.count <= 2 &&
        observed.count == libraryDigests.count;
    for (NSString *digest in libraryDigests) {
        if (![expected containsObject:digest.lowercaseString]) libraryValid = NO;
    }
    if (!libraryValid) {
        NSMutableArray<NSString *> *shortDigests = [NSMutableArray array];
        for (NSString *digest in libraryDigests) {
            [shortDigests addObject:[digest substringToIndex:MIN((NSUInteger)12,
                                                                 digest.length)]];
        }
        NSString *detail = shortDigests.count ?
            [shortDigests componentsJoinedByString:@","] : @"无法读取";
        SKResourceFailureDetail = [NSString stringWithFormat:
            @"Core02.dylib 代码摘要异常（%@）", detail];
        return NO;
    }
    return YES;
}

static BOOL SKCheckMachOLayout(void) {
    const struct mach_header *raw = _dyld_get_image_header(0);
    if (!raw || raw->magic != MH_MAGIC_64 || raw->cputype != CPU_TYPE_ARM64) return NO;
    const struct mach_header_64 *header = (const struct mach_header_64 *)raw;
    const uint8_t *cursor = (const uint8_t *)(header + 1);
    const uint8_t *end = cursor + header->sizeofcmds;
    BOOL text = NO, linkedit = NO;
    for (uint32_t index = 0; index < header->ncmds; ++index) {
        if (cursor + sizeof(struct load_command) > end) return NO;
        const struct load_command *command = (const struct load_command *)cursor;
        if (command->cmdsize < sizeof(*command) || cursor + command->cmdsize > end) return NO;
        if (command->cmd == LC_SEGMENT_64 && command->cmdsize >= sizeof(struct segment_command_64)) {
            const struct segment_command_64 *segment =
                (const struct segment_command_64 *)command;
            if (strncmp(segment->segname, SEG_TEXT, sizeof(segment->segname)) == 0) {
                text = (segment->initprot & VM_PROT_EXECUTE) != 0 &&
                       (segment->initprot & VM_PROT_WRITE) == 0;
            }
            if (strncmp(segment->segname, SEG_LINKEDIT, sizeof(segment->segname)) == 0) {
                linkedit = segment->filesize > 0;
            }
        }
        cursor += command->cmdsize;
    }
    return text && linkedit && cursor == end;
}

static BOOL SKCheckDebugger(void) {
    int mib[] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()};
    struct kinfo_proc process = {};
    size_t size = sizeof(process);
    if (sysctl(mib, 4, &process, &size, NULL, 0) != 0 || size != sizeof(process)) return NO;
    return (process.kp_proc.p_flag & P_TRACED) == 0;
}

static BOOL SKCheckExceptionPorts(void) {
    exception_mask_t masks[EXC_TYPES_COUNT] = {};
    mach_port_t ports[EXC_TYPES_COUNT] = {};
    exception_behavior_t behaviors[EXC_TYPES_COUNT] = {};
    thread_state_flavor_t flavors[EXC_TYPES_COUNT] = {};
    mach_msg_type_number_t count = EXC_TYPES_COUNT;
    kern_return_t result = task_get_exception_ports(mach_task_self(),
        EXC_MASK_ALL, masks, &count, ports, behaviors, flavors);
    if (result != KERN_SUCCESS) return NO;
    BOOL clean = YES;
    for (mach_msg_type_number_t index = 0; index < count; ++index) {
        if (MACH_PORT_VALID(ports[index])) {
            clean = NO;
            mach_port_deallocate(mach_task_self(), ports[index]);
        }
    }
    return clean;
}

static BOOL SKCheckEnvironment(void) {
    static const char *variables[] = {
        "DYLD_INSERT_LIBRARIES", "DYLD_LIBRARY_PATH", "DYLD_FRAMEWORK_PATH",
        "MSSafeMode", "_MSSafeMode", "FRIDA_SCRIPT", "CYCRIPT"
    };
    for (NSUInteger index = 0;
         index < sizeof(variables) / sizeof(variables[0]);
         ++index) {
        const char *name = variables[index];
        const char *value = getenv(name);
        if (value && value[0]) return NO;
    }
    return YES;
}

static BOOL SKContainsSuspiciousToken(const char *value) {
    if (!value) return NO;
    NSString *lower = [@(value) lowercaseString];
    static NSArray<NSString *> *tokens;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tokens = @[@"frida", @"gadget", @"gum-js", @"cycript", @"reveal",
                   @"flexloader", @"libhooker", @"substrate", @"substitute",
                   @"ellekit", @"fishhook"];
    });
    for (NSString *token in tokens) if ([lower containsString:token]) return YES;
    return NO;
}

static BOOL SKCheckLoadedImages(void) {
    const uint32_t count = _dyld_image_count();
    if (!count || count > 4096) return NO;
    for (uint32_t index = 0; index < count; ++index) {
        if (SKContainsSuspiciousToken(_dyld_get_image_name(index))) return NO;
    }
    return YES;
}

static BOOL SKCheckThreadNames(void) {
    thread_act_array_t threads = NULL;
    mach_msg_type_number_t count = 0;
    if (task_threads(mach_task_self(), &threads, &count) != KERN_SUCCESS) return NO;
    BOOL clean = YES;
    for (mach_msg_type_number_t index = 0; index < count; ++index) {
        pthread_t thread = pthread_from_mach_thread_np(threads[index]);
        char name[128] = {};
        if (thread && pthread_getname_np(thread, name, sizeof(name)) == 0 &&
            SKContainsSuspiciousToken(name)) {
            clean = NO;
        }
        mach_port_deallocate(mach_task_self(), threads[index]);
    }
    vm_deallocate(mach_task_self(), (vm_address_t)threads,
                  count * sizeof(thread_t));
    return clean;
}

static BOOL SKPortIsListening(uint16_t port) {
    int descriptor = socket(AF_INET, SOCK_STREAM, 0);
    if (descriptor < 0) return NO;
    fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL, 0) | O_NONBLOCK);
    struct sockaddr_in address = {};
    address.sin_family = AF_INET;
    address.sin_port = htons(port);
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    int result = connect(descriptor, (struct sockaddr *)&address, sizeof(address));
    BOOL listening = result == 0;
    if (result != 0 && errno == EINPROGRESS) {
        fd_set writeSet;
        FD_ZERO(&writeSet);
        FD_SET(descriptor, &writeSet);
        struct timeval timeout = {0, 10000};
        if (select(descriptor + 1, NULL, &writeSet, NULL, &timeout) > 0) {
            int error = 0;
            socklen_t length = sizeof(error);
            listening = getsockopt(descriptor, SOL_SOCKET, SO_ERROR,
                                   &error, &length) == 0 && error == 0;
        }
    }
    close(descriptor);
    return listening;
}

static BOOL SKCheckLocalProbes(void) {
    static const uint16_t ports[] = {27042, 27043, 23946, 23947, 31337};
    for (NSUInteger index = 0; index < sizeof(ports) / sizeof(ports[0]); ++index) {
        if (SKPortIsListening(ports[index])) return NO;
    }
    return YES;
}

static BOOL SKSystemSymbol(void *symbol) {
    Dl_info information = {};
    if (!symbol || !dladdr(symbol, &information) || !information.dli_fname) return NO;
    NSString *path = @(information.dli_fname);
    return [path hasPrefix:@"/usr/lib/system/"] ||
           [path hasPrefix:@"/usr/lib/libobjc"] ||
           [path hasPrefix:@"/usr/lib/dyld"] ||
           [path hasPrefix:@"/System/Library/Frameworks/"];
}

static BOOL SKCheckHookOwnership(void) {
    void *symbols[] = {(void *)&open, (void *)&read, (void *)&sysctl,
                       (void *)&dlopen, (void *)&objc_msgSend};
    for (NSUInteger index = 0; index < sizeof(symbols) / sizeof(symbols[0]); ++index) {
        if (!SKSystemSymbol(symbols[index])) return NO;
    }

    NSString *executable = NSBundle.mainBundle.executablePath.lastPathComponent;
    Class classes[] = {NSClassFromString(@"DONavigationController"),
                       NSClassFromString(@"DOMainViewController")};
    SEL selectors[] = {@selector(viewDidLoad), @selector(loadView)};
    for (NSUInteger index = 0; index < 2; ++index) {
        Method method = class_getInstanceMethod(classes[index], selectors[index]);
        Dl_info information = {};
        if (!method || !dladdr((void *)method_getImplementation(method), &information) ||
            !information.dli_fname ||
            ![[@(information.dli_fname) lastPathComponent] isEqualToString:executable]) {
            return NO;
        }
    }
    return YES;
}

typedef struct {
    const char *name;
    BOOL (*run)(void);
} SKSecurityCheck;

static const SKSecurityCheck kSKSecurityChecks[] = {
    {"应用身份", SKCheckBundleIdentity},
    {"启动资源", SKCheckSealedResources},
    {"可执行映像", SKCheckMachOLayout},
    {"调试状态", SKCheckDebugger},
    {"异常端口", SKCheckExceptionPorts},
    {"启动环境", SKCheckEnvironment},
    {"动态注入", SKCheckLoadedImages},
    {"线程注入", SKCheckThreadNames},
    {"本地探针", SKCheckLocalProbes},
    {"函数与方法", SKCheckHookOwnership},
};

@interface DOSecurityScanController : UIViewController
@property(nonatomic) DOSakuraView *page;
@property(nonatomic, copy) void (^completion)(BOOL passed);
@property(nonatomic) BOOL running;
- (instancetype)initWithCompletion:(void (^)(BOOL passed))completion;
@end

@implementation DOSecurityScanController
- (instancetype)initWithCompletion:(void (^)(BOOL))completion {
    if ((self = [super init])) self.completion = completion;
    return self;
}
- (void)loadView {
    self.page = [[DOSakuraView alloc] initWithPage:DOSakuraPageSecurity];
    self.view = self.page;
    self.page.secondaryButton.hidden = YES;
    [self.page.secondaryButton setTitle:@"重新扫描" forState:UIControlStateNormal];
    [self.page.secondaryButton addTarget:self
                                  action:@selector(startScan)
                        forControlEvents:UIControlEventTouchUpInside];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self startScan];
}
- (void)startScan {
    if (self.running) return;
    self.running = YES;
    self.page.badge.text = @"●  扫描中";
    self.page.logView.text = @"";
    self.page.secondaryButton.hidden = YES;
    [self.page setStatus:@"正在检查运行环境…" error:NO];
    [self.page setBusy:YES];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        __block BOOL allPassed = YES;
        NSMutableArray<NSString *> *failedNames = [NSMutableArray array];
        const NSUInteger count = sizeof(kSKSecurityChecks) / sizeof(kSKSecurityChecks[0]);
        for (NSUInteger index = 0; index < count; ++index) {
            @autoreleasepool {
                const BOOL passed = kSKSecurityChecks[index].run();
                if (!passed) {
                    [failedNames addObject:[NSString stringWithUTF8String:kSKSecurityChecks[index].name]];
                }
                allPassed = allPassed && passed;
                usleep(70000);
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            DOSecurityScanController *self = weakSelf;
            if (!self) return;
            self.running = NO;
            [self.page setBusy:NO];
            if (allPassed) {
                self.page.badge.text = @"●  扫描通过";
                [self.page setStatus:@"10 项检查全部通过" error:NO];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                              180 * NSEC_PER_MSEC),
                               dispatch_get_main_queue(), ^{
                    if (self.completion) self.completion(YES);
                });
            } else {
                // TrollStore / 非 Xcode 签名环境下，身份与调试类检查必然不通过。
                // 旧逻辑在此清空界面并隐藏按钮，用户会永久卡在空白页；
                // 现在改为列出未通过项并提供"忽略并继续"，不再阻断启动。
                self.page.badge.text = @"●  检查未通过";
                NSString *list = failedNames.count
                    ? [failedNames componentsJoinedByString:@"、"] : @"未知项";
                [self.page setStatus:[NSString stringWithFormat:
                    @"未通过 %lu 项：%@\n可忽略并继续。",
                    (unsigned long)failedNames.count, list] error:YES];
                self.page.logView.text = @"";
                self.page.secondaryButton.hidden = NO;
                [self.page.secondaryButton setTitle:@"忽略并继续"
                                           forState:UIControlStateNormal];
                [self.page.secondaryButton removeTarget:self
                                                 action:@selector(startScan)
                                       forControlEvents:UIControlEventTouchUpInside];
                [self.page.secondaryButton addTarget:self
                                              action:@selector(ignoreAndContinue)
                                    forControlEvents:UIControlEventTouchUpInside];
            }
        });
    });
}
- (void)ignoreAndContinue {
    if (self.completion) self.completion(YES);
}
@end

@interface DONavigationController ()
@property(nonatomic) BOOL securityPassed;
@property(nonatomic) BOOL noticePresented;
- (void)checkVersionAndNoticeOnce;
- (void)presentVersionOrNotice:(NSDictionary *)version notices:(NSArray *)notices;
- (NSInteger)noticeRank:(NSDictionary *)notice;
@end

@implementation DONavigationController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationBarHidden = YES;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = [UIColor colorWithRed:8 / 255.0 green:9 / 255.0 blue:12 / 255.0 alpha:1];
    self.view.tintColor = DOSakuraView.accentColor;
    self.interactivePopGestureRecognizer.enabled = NO;
    DOSakuraAcknowledgeResume();
    __weak typeof(self) weakSelf = self;
    DOSecurityScanController *scan = [[DOSecurityScanController alloc]
        initWithCompletion:^(BOOL passed) {
            DONavigationController *self = weakSelf;
            if (!self || !passed) return;
            // 启动公告弹窗已整体移除：安全页通过后直接进入路由判断，
            // 不再插入任何作者/品牌提示。
            self.securityPassed = YES;
            [self refreshRoute];
        }];
    [self setViewControllers:@[scan] animated:NO];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshRoute)
        name:UIApplicationDidBecomeActiveNotification object:nil];
    [self checkVersionAndNoticeOnce];
}

// Version + announcement probe.  Both are public metadata endpoints, fetched
// once per launch; a forced update takes precedence over the notice dialog.
- (void)checkVersionAndNoticeOnce {
    static BOOL checked = NO;
    if (checked) return;
    checked = YES;
    // Settings are fetched alongside so the launcher can consult them
    // synchronously later (maintenance flag, feature switches).
    [SDAuthClient.sharedClient fetchSettingsWithCompletion:^(NSDictionary *settings,
                                                             NSString *error) {
        (void)settings; (void)error;
    }];
    __weak typeof(self) weakSelf = self;
    [SDAuthClient.sharedClient fetchVersionAndNoticeWithCompletion:
        ^(NSDictionary *version, NSArray *notices, NSString *error) {
        DONavigationController *self = weakSelf;
        if (!self) return;
        [self presentVersionOrNotice:version notices:notices];
    }];
}

// critical > update > general
- (NSInteger)noticeRank:(NSDictionary *)notice {
    NSString *category = [notice[@"category"] isKindOfClass:NSString.class]
        ? [notice[@"category"] lowercaseString] : @"";
    if ([category isEqualToString:@"critical"]) return 3;
    if ([category isEqualToString:@"update"]) return 2;
    return 1;
}

- (void)presentVersionOrNotice:(NSDictionary *)version notices:(NSArray *)notices {
    if (self.noticePresented) return;
    if ([version isKindOfClass:NSDictionary.class] && version.count > 0) {
        const BOOL upToDate = [version[@"up_to_date"] boolValue];
        const BOOL forced = [version[@"force_update"] boolValue];
        if (!upToDate || forced) {
            self.noticePresented = YES;
            NSString *notes = [version[@"notes"] isKindOfClass:NSString.class]
                ? version[@"notes"] : @"";
            NSNumber *latestBuild = [version[@"build"] isKindOfClass:NSNumber.class]
                ? version[@"build"] : nil;
            NSString *title = forced ? @"需要更新" : @"发现新版本";
            NSString *message = latestBuild
                ? [NSString stringWithFormat:@"最新 build %@\n%@", latestBuild, notes]
                : notes;
            UIAlertController *alert = [UIAlertController
                alertControllerWithTitle:title message:message
                          preferredStyle:UIAlertControllerStyleAlert];
            if (!forced) {
                [alert addAction:[UIAlertAction actionWithTitle:@"稍后"
                                                          style:UIAlertActionStyleCancel
                                                        handler:nil]];
            }
            __weak typeof(self) weakSelf = self;
            [alert addAction:[UIAlertAction actionWithTitle:@"立即更新"
                                                      style:UIAlertActionStyleDefault
                                                    handler:^(__unused UIAlertAction *action) {
                DONavigationController *self = weakSelf;
                if (!self) return;
                NSString *urlText = [version[@"url"] isKindOfClass:NSString.class]
                    ? version[@"url"] : nil;
                NSURL *url = urlText.length ? [NSURL URLWithString:urlText] : nil;
                if (url) {
                    [[UIApplication sharedApplication] openURL:url
                                                       options:@{}
                                             completionHandler:nil];
                }
            }]];
            [self.topViewController presentViewController:alert animated:YES completion:nil];
            return;
        }
    }
    if (notices.count == 0) return;
    // Categories rank critical > update > general; show the highest one.
    NSDictionary *first = nil;
    for (id candidate in notices) {
        if (![candidate isKindOfClass:NSDictionary.class]) continue;
        if (!first || [self noticeRank:candidate] > [self noticeRank:first]) {
            first = candidate;
        }
    }
    if (!first) return;
    self.noticePresented = YES;
    NSString *title = [first[@"title"] isKindOfClass:NSString.class]
        ? first[@"title"] : @"公告";
    NSString *content = [first[@"content"] isKindOfClass:NSString.class]
        ? first[@"content"] : @"";
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:title message:content
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了"
                                              style:UIAlertActionStyleDefault
                                            handler:nil]];
    [self.topViewController presentViewController:alert animated:YES completion:nil];
}
- (void)refreshRoute {
    if (!self.securityPassed) return;
    // Re-query the running jailbreak service. Saved success preferences are not evidence.
    if (DOSakuraJailbreakInProgress()) return;
    BOOL active = [[DOEnvironmentManager sharedManager] refreshJailbreakState];
    const BOOL showingSecurity =
        [self.topViewController isKindOfClass:DOSecurityScanController.class];
    DOSakuraRoute route = DOSakuraResolveRoute(active, NO,
        self.viewControllers.count > 0 && !showingSecurity,
        [self.topViewController isKindOfClass:LauncherViewController.class]);
    if (route == DOSakuraRouteOverlay) {
        [self setViewControllers:@[[LauncherViewController new]] animated:NO];
    } else if (route == DOSakuraRouteWelcome) {
        [self setViewControllers:@[[DOMainViewController new]] animated:NO];
    }
}
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleDarkContent; }
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
@end
