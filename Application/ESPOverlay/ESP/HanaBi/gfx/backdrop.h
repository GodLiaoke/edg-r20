#pragma once
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
@interface HBBackdrop : NSObject
@property(nonatomic,readonly) id<MTLTexture> texture;
- (instancetype)initWithDevice:(id<MTLDevice>)device directory:(NSString*)directory error:(NSError**)error;
- (void)encode:(id<MTLCommandBuffer>)buffer width:(NSUInteger)width height:(NSUInteger)height time:(double)time;
@end
