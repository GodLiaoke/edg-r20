//
//  EDGv4Channel.mm
//  EDG / ESPOverlay
//
//  v4 裸二进制加密通道的实现。
//
//  iOS 没有现成的 HKDF，这里用 CommonCrypto 的 HMAC-SHA512 手搓 RFC 5869：
//    PRK  = HMAC(salt, IKM)
//    T(1) = HMAC(PRK, info || 0x01)   → 取前 32 字节
//
//  AES-256-GCM 用 CommonCrypto 的 CCCryptorGCM*（iOS 13+）。
//

#import "EDGv4Channel.h"

#import <CommonCrypto/CommonCrypto.h>
#import <CommonCrypto/CommonHMAC.h>

#include <string.h>

// ---------------------------------------------------------------------------
//  GCM 的四个入口在 CommonCrypto 里是"导出但未公开"的：
//  符号真实存在于 libcommonCrypto.dylib（CCCryptorGCMAddIV / AddAAD /
//  Encrypt / Decrypt / Final），但 Xcode SDK 的 CommonCryptorSPI.h 不随
//  公开 SDK 发布。这里自己声明，运行时按名绑定即可，不需要私有头。
//  kCCModeGCM 的枚举值同样是私有常量，值为 11。
// ---------------------------------------------------------------------------
#ifndef kCCModeGCM
#define kCCModeGCM ((CCMode)11)
#endif

extern "C" {
CCCryptorStatus CCCryptorGCMAddIV(CCCryptorRef cryptorRef,
                                  const void *iv, size_t ivLen);
CCCryptorStatus CCCryptorGCMAddAAD(CCCryptorRef cryptorRef,
                                   const void *aData, size_t aDataLen);
CCCryptorStatus CCCryptorGCMEncrypt(CCCryptorRef cryptorRef,
                                    const void *dataIn, size_t dataInLength,
                                    void *dataOut);
CCCryptorStatus CCCryptorGCMDecrypt(CCCryptorRef cryptorRef,
                                    const void *dataIn, size_t dataInLength,
                                    void *dataOut);
CCCryptorStatus CCCryptorGCMFinal(CCCryptorRef cryptorRef,
                                  void *tagOut, size_t *tagLength);
}

// 主密钥：文档 §0 速查表里的 api_key（不是 apps.secret）。
static NSString *const kEDGv4MasterHex =
    @"ef60b1af85040f5c403ad712b1f2a1816b01c1461647b0f676b0f32cb5d1c2d9";

static NSString *const kEDGv4BaseURL = @"https://ios.ouovo.cc/api/";
static NSString *const kEDGv4AppID   = @"dfm-edg";
static NSString *const kEDGv4PinKey  = @"EDG.device.pin";

static const NSUInteger kIVLen  = 12;
static const NSUInteger kTagLen = 16;

#pragma mark - 基础工具

static NSData *EDGHexToData(NSString *hex) {
    const char *c = hex.UTF8String;
    NSUInteger n = hex.length / 2;
    NSMutableData *out = [NSMutableData dataWithLength:n];
    uint8_t *p = (uint8_t *)out.mutableBytes;
    for (NSUInteger i = 0; i < n; i++) {
        unsigned v = 0;
        sscanf(c + i * 2, "%2x", &v);
        p[i] = (uint8_t)v;
    }
    return out;
}

static NSString *EDGDataToHex(NSData *data) {
    const uint8_t *p = (const uint8_t *)data.bytes;
    NSMutableString *s = [NSMutableString stringWithCapacity:data.length * 2];
    for (NSUInteger i = 0; i < data.length; i++) {
        [s appendFormat:@"%02x", p[i]];
    }
    return s;
}

static NSData *EDGSHA256(NSData *in) {
    uint8_t digest[CC_SHA256_DIGEST_LENGTH] = {0};
    CC_SHA256(in.bytes, (CC_LONG)in.length, digest);
    return [NSData dataWithBytes:digest length:sizeof(digest)];
}

static NSData *EDGHMAC512(NSData *key, NSData *msg) {
    uint8_t mac[CC_SHA512_DIGEST_LENGTH] = {0};
    CCHmac(kCCHmacAlgSHA512, key.bytes, key.length, msg.bytes, msg.length, mac);
    return [NSData dataWithBytes:mac length:sizeof(mac)];
}

/// RFC 5869 HKDF-SHA512，输出 32 字节
static NSData *EDGHKDF512_32(NSData *ikm, NSData *salt, NSData *info) {
    NSData *prk = EDGHMAC512(salt, ikm);
    NSMutableData *t = [NSMutableData dataWithData:info];
    uint8_t one = 0x01;
    [t appendBytes:&one length:1];
    NSData *okm = EDGHMAC512(prk, t);
    return [okm subdataWithRange:NSMakeRange(0, 32)];
}

#pragma mark - AES-256-GCM
//
// 用公开的流式 CCCryptorGCM API，不依赖私有的 CommonCryptorSPI.h。
// 注意 kCCModeGCM 的语义：先 AddIV，再 AddAAD，然后 Encrypt/Decrypt，最后 Final 取 tag。

static NSData *EDGAESGCMSeal(NSData *key, NSData *iv, NSData *aad, NSData *plain,
                             NSError **error) {
    CCCryptorRef cryptor = NULL;
    CCCryptorStatus st = CCCryptorCreateWithMode(kCCEncrypt, kCCModeGCM, kCCAlgorithmAES,
                                                 ccNoPadding, NULL,
                                                 key.bytes, key.length,
                                                 NULL, 0, 0, 0, &cryptor);
    if (st != kCCSuccess || !cryptor) {
        if (error) *error = [NSError errorWithDomain:@"EDGv4" code:st
                                               userInfo:@{NSLocalizedDescriptionKey: @"GCM 初始化失败"}];
        return nil;
    }

    st = CCCryptorGCMAddIV(cryptor, iv.bytes, iv.length);
    if (st == kCCSuccess && aad.length) {
        st = CCCryptorGCMAddAAD(cryptor, aad.bytes, aad.length);
    }

    NSMutableData *ct = [NSMutableData dataWithLength:plain.length];
    if (st == kCCSuccess) {
        st = CCCryptorGCMEncrypt(cryptor, plain.bytes, plain.length,
                                 (void *)ct.mutableBytes);
    }

    uint8_t tag[kTagLen] = {0};
    size_t tagLen = sizeof(tag);
    if (st == kCCSuccess) {
        st = CCCryptorGCMFinal(cryptor, tag, &tagLen);
    }
    CCCryptorRelease(cryptor);

    if (st != kCCSuccess) {
        if (error) *error = [NSError errorWithDomain:@"EDGv4" code:st
                                               userInfo:@{NSLocalizedDescriptionKey: @"请求加密失败"}];
        return nil;
    }

    [ct appendBytes:tag length:tagLen];   // 密文 || tag
    return ct;
}

static NSData *EDGAESGCMOpen(NSData *key, NSData *iv, NSData *aad,
                             NSData *ct, NSData *tag, NSError **error) {
    CCCryptorRef cryptor = NULL;
    CCCryptorStatus st = CCCryptorCreateWithMode(kCCDecrypt, kCCModeGCM, kCCAlgorithmAES,
                                                 ccNoPadding, NULL,
                                                 key.bytes, key.length,
                                                 NULL, 0, 0, 0, &cryptor);
    if (st != kCCSuccess || !cryptor) {
        if (error) *error = [NSError errorWithDomain:@"EDGv4" code:st
                                               userInfo:@{NSLocalizedDescriptionKey: @"GCM 初始化失败"}];
        return nil;
    }

    st = CCCryptorGCMAddIV(cryptor, iv.bytes, iv.length);
    if (st == kCCSuccess && aad.length) {
        st = CCCryptorGCMAddAAD(cryptor, aad.bytes, aad.length);
    }

    NSMutableData *plain = [NSMutableData dataWithLength:ct.length];
    if (st == kCCSuccess) {
        st = CCCryptorGCMDecrypt(cryptor, ct.bytes, ct.length,
                                 (void *)plain.mutableBytes);
    }

    uint8_t gotTag[kTagLen] = {0};
    size_t gotLen = sizeof(gotTag);
    if (st == kCCSuccess) {
        st = CCCryptorGCMFinal(cryptor, gotTag, &gotLen);
    }
    CCCryptorRelease(cryptor);

    if (st != kCCSuccess) {
        if (error) *error = [NSError errorWithDomain:@"EDGv4" code:st
                                               userInfo:@{NSLocalizedDescriptionKey: @"响应解密失败（tag 不匹配）"}];
        return nil;
    }
    if (gotLen != tag.length || memcmp(gotTag, tag.bytes, tag.length) != 0) {
        if (error) *error = [NSError errorWithDomain:@"EDGv4" code:-5
                                               userInfo:@{NSLocalizedDescriptionKey: @"响应校验 tag 不一致"}];
        return nil;
    }

    return plain;
}

#pragma mark -

@interface EDGv4Channel ()
@property (nonatomic, copy) NSString *cachedPin;
@property (nonatomic, assign) NSTimeInterval lastOffset;
@end

@implementation EDGv4Channel

+ (instancetype)sharedChannel {
    static EDGv4Channel *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [EDGv4Channel new]; });
    return s;
}

- (NSString *)pin {
    if (self.cachedPin.length == 8) return self.cachedPin;

    NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:kEDGv4PinKey];
    if (saved.length == 8) {
        self.cachedPin = saved;
        return saved;
    }

    static const char *alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    char buf[9] = {0};
    for (int i = 0; i < 8; i++) {
        buf[i] = alphabet[arc4random_uniform(32)];
    }
    NSString *pin = [NSString stringWithUTF8String:buf];
    [[NSUserDefaults standardUserDefaults] setObject:pin forKey:kEDGv4PinKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    self.cachedPin = pin;
    return pin;
}

- (NSTimeInterval)serverTimeOffset {
    return self.lastOffset;
}

#pragma mark - 请求

- (nullable NSDictionary *)callRouteSync:(NSString *)route
                                  params:(NSDictionary<NSString *, id> *)params
                                   error:(NSError **)error {
    NSData *master = EDGHexToData(kEDGv4MasterHex);
    const int64_t ts = (int64_t)([[NSDate date] timeIntervalSince1970] + self.lastOffset);

    // 1) 参数规范化串：业务参数按 key 字典序 "k=v"，0x1F 连接。
    //    app_id / ts / pin / sig 不参与规范化。
    NSArray *keys = [params.allKeys sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSString *k in keys) {
        [pairs addObject:[NSString stringWithFormat:@"%@=%@", k, params[k]]];
    }
    NSString *canonical = [pairs componentsJoinedByString:@"\x1f"];
    NSString *paramHash = EDGDataToHex(EDGSHA256([canonical dataUsingEncoding:NSUTF8StringEncoding]));

    // 2) iv
    uint8_t ivBytes[kIVLen];
    arc4random_buf(ivBytes, sizeof(ivBytes));
    NSData *iv = [NSData dataWithBytes:ivBytes length:sizeof(ivBytes)];
    NSString *ivHex = EDGDataToHex(iv);

    // 3) sig
    NSString *pin = self.pin;
    NSString *msg = [NSString stringWithFormat:@"h4|%@|%@|%lld|%@|%@",
                     route, pin, ts, ivHex, paramHash];
    NSString *sig = EDGDataToHex(EDGHMAC512(master, [msg dataUsingEncoding:NSUTF8StringEncoding]));

    // 4) 明文 JSON
    NSMutableDictionary *payload = [params mutableCopy] ?: [NSMutableDictionary dictionary];
    payload[@"app_id"] = kEDGv4AppID;
    payload[@"ts"] = @(ts);
    payload[@"pin"] = pin;
    payload[@"sig"] = sig;

    NSError *jsonErr = nil;
    NSData *plain = [NSJSONSerialization dataWithJSONObject:payload options:0 error:&jsonErr];
    if (!plain) {
        if (error) *error = jsonErr;
        return nil;
    }

    // 5) 加密
    NSData *reqKey = EDGHKDF512_32(master, iv, [@"hm4/req" dataUsingEncoding:NSUTF8StringEncoding]);
    NSString *aadStr = [NSString stringWithFormat:@"hm4|%@|%lld", route, ts];
    NSData *sealed = EDGAESGCMSeal(reqKey, iv, [aadStr dataUsingEncoding:NSUTF8StringEncoding],
                                   plain, error);
    if (!sealed) return nil;

    NSMutableData *body = [NSMutableData dataWithData:iv];
    [body appendData:sealed];

    // 6) 发送
    NSURL *url = [NSURL URLWithString:[kEDGv4BaseURL stringByAppendingString:route]];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.HTTPBody = body;
    [req setValue:@"application/octet-stream" forHTTPHeaderField:@"Content-Type"];
    // 源站前置了 CDN，没有这个头会拿到 JS 挑战页而不是路由响应。
    // 名字和取值都是签发方分配的固定值，不能改。
    [req setValue:@"n7zuy6yCVJs5MG2zPA07zyFO"
        forHTTPHeaderField:@"X-EG-ed84fa2c"];
    req.timeoutInterval = 15;

    __block NSData *respData = nil;
    __block NSError *respErr = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [[[NSURLSession sharedSession] dataTaskWithRequest:req
                                    completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        respData = d;
        respErr = e;
        dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC));

    if (!respData) {
        if (error) *error = respErr ?: [NSError errorWithDomain:@"EDGv4" code:-2
                                                          userInfo:@{NSLocalizedDescriptionKey: @"网络不可用"}];
        return nil;
    }
    if (respData.length < kIVLen + kTagLen) {
        if (error) *error = [NSError errorWithDomain:@"EDGv4" code:-3
                                               userInfo:@{NSLocalizedDescriptionKey: @"响应过短"}];
        return nil;
    }

    // 7) 解密响应
    NSData *iv2 = [respData subdataWithRange:NSMakeRange(0, kIVLen)];
    NSData *ct  = [respData subdataWithRange:NSMakeRange(kIVLen, respData.length - kIVLen - kTagLen)];
    NSData *tag = [respData subdataWithRange:NSMakeRange(respData.length - kTagLen, kTagLen)];

    NSData *resKey = EDGHKDF512_32(master, iv2, [@"hm4/res" dataUsingEncoding:NSUTF8StringEncoding]);
    NSString *resAAD = [NSString stringWithFormat:@"hm4r|%@", ivHex];
    NSData *plain2 = EDGAESGCMOpen(resKey, iv2, [resAAD dataUsingEncoding:NSUTF8StringEncoding],
                                   ct, tag, error);
    if (!plain2) return nil;

    id obj = [NSJSONSerialization JSONObjectWithData:plain2 options:0 error:&jsonErr];
    if (![obj isKindOfClass:NSDictionary.class]) {
        if (error) *error = jsonErr ?: [NSError errorWithDomain:@"EDGv4" code:-4
                                                          userInfo:@{NSLocalizedDescriptionKey: @"响应不是 JSON 对象"}];
        return nil;
    }

    NSNumber *st = ((NSDictionary *)obj)[@"server_time"];
    if ([st isKindOfClass:NSNumber.class]) {
        self.lastOffset = st.doubleValue - [[NSDate date] timeIntervalSince1970];
    }
    return obj;
}

- (void)callRoute:(NSString *)route
           params:(NSDictionary<NSString *, id> *)params
       completion:(EDGv4Completion)completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *err = nil;
        NSDictionary *resp = [self callRouteSync:route params:params error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(resp, err);
        });
    });
}

@end
