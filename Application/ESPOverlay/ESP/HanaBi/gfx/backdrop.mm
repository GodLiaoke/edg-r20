#import "gfx/backdrop.h"
#include "gfx/character_data.h"
#include <simd/simd.h>
#include <climits>
#include <memory>
#define STB_IMAGE_STATIC
#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_PNG
#define STBI_ONLY_JPEG
#define STBI_NO_STDIO
#define STBI_MAX_DIMENSIONS 8192
#include "gfx/third_party/stb_image.h"
namespace {
// Keep the upstream straight-alpha RGBA bytes, including RGB under transparent
// texels. ImageIO thumbnails may expose ARGB storage that the texture loader
// interprets as BGRA; an explicit RGBA upload avoids that format ambiguity.
bool DecodeTexture(NSData* data,std::vector<uint8_t>& pixels,NSUInteger& width,NSUInteger& height) {
    if(!data.length||data.length>INT_MAX)return false;
    const auto* bytes=static_cast<const stbi_uc*>(data.bytes);
    int w=0,h=0,channels=0;
    if(!stbi_info_from_memory(bytes,(int)data.length,&w,&h,&channels)||w<=0||h<=0||
       w>8192||h>8192||uint64_t(w)*uint64_t(h)>16*1024*1024)return false;
    std::unique_ptr<stbi_uc,decltype(&stbi_image_free)> decoded(
        stbi_load_from_memory(bytes,(int)data.length,&w,&h,&channels,4),stbi_image_free);
    if(!decoded)return false;
    const double fit=std::min(1.,2048./std::max(w,h));
    width=std::max(NSUInteger(1),NSUInteger(w*fit));
    height=std::max(NSUInteger(1),NSUInteger(h*fit));
    pixels.resize(width*height*4);
    if(width==NSUInteger(w)&&height==NSUInteger(h)) {
        memcpy(pixels.data(),decoded.get(),pixels.size());
        return true;
    }
    // Bound memory as before, without converting alpha or the mask channels.
    for(NSUInteger y=0;y<height;++y) {
        const double sy=(y+.5)*h/height-.5;
        const int y0=std::max(0,int(std::floor(sy))),y1=std::min(y0+1,h-1);
        const double fy=sy-std::floor(sy);
        for(NSUInteger x=0;x<width;++x) {
            const double sx=(x+.5)*w/width-.5;
            const int x0=std::max(0,int(std::floor(sx))),x1=std::min(x0+1,w-1);
            const double fx=sx-std::floor(sx);
            for(int c=0;c<4;++c) {
                const auto* p=decoded.get();
                const double top=p[(size_t(y0)*w+x0)*4+c]*(1-fx)+p[(size_t(y0)*w+x1)*4+c]*fx;
                const double bottom=p[(size_t(y1)*w+x0)*4+c]*(1-fx)+p[(size_t(y1)*w+x1)*4+c]*fx;
                pixels[(y*width+x)*4+c]=uint8_t(std::lround(top*(1-fy)+bottom*fy));
            }
        }
    }
    return true;
}
struct HBParams {simd_float4 frame,wave,size;};
NSString* const HBShader=@R"(
#include <metal_stdlib>
using namespace metal;
struct V {float x,y,u,v;}; struct P {float4 position [[position]];float2 uv;};
struct Params {float4 frame,wave,size;};
vertex P vertex_main(uint i [[vertex_id]],const device V* vs [[buffer(0)]],constant Params& p [[buffer(1)]]){
 V v=vs[i];float cover=max(p.size.x/3840.0,p.size.y/2160.0);float2 xy=(float2(v.x,v.y)-float2(1920,1080))*cover;
 return {float4(xy.x/p.size.x*2,-xy.y/p.size.y*2,0,1),float2(v.u,v.v)};
}
float hash2(float2 p){return fract(sin(dot(p,float2(127.1,311.7)))*43758.5453);}
float noise2(float2 p){float2 i=floor(p),f=fract(p);f=f*f*(3-2*f);return mix(mix(hash2(i),hash2(i+float2(1,0)),f.x),mix(hash2(i+float2(0,1)),hash2(i+1),f.x),f.y);}
fragment float4 fragment_main(P i [[stage_in]],constant Params& p [[buffer(1)]],texture2d<float> image [[texture(0)]],texture2d<float> masks [[texture(1)]]){
 constexpr sampler sampleBorder(filter::linear,address::clamp_to_zero);
 if(p.frame.w<0)return image.sample(sampleBorder,i.uv);
 float t=p.frame.z;float4 mask=masks.sample(sampleBorder,i.uv);float2 direction=float2(-sin(p.wave.x),cos(p.wave.x));
 float phase=t*p.wave.z+dot(i.uv,direction)*p.wave.y;float2 uv=i.uv+sin(phase)*float2(direction.y,-direction.x)*p.wave.w*p.wave.w*mask.r;
 if(p.frame.w>.5&&p.frame.w<1.5){float clock=t*.75,cell=floor(clock),k=smoothstep(.8,1.0,-cos(fract(clock)*3.14159265)*.5+.5);
 float2 start=sin(1.9*cell)+sin(2.5*cell+float2(1,2));float2 end=sin(1.9*(cell+1))+sin(2.5*(cell+1)+float2(1,2));
 float2 gaze=(mix(start,end,k)+float2(sin(clock),cos(clock))*.5)*float2(2.5,.5)*.001;uv+=gaze*mask.g;uv+=float2(sin(uv.y*80+t*.15),cos(uv.x*80-t*.15))*.00035*mask.b;}
 float4 color=image.sample(sampleBorder,uv);if(p.frame.w>.5&&p.frame.w<1.5)color.rgb*=1+sin(t)*.10*mask.b;
 if(p.frame.w>1.5){float flame=noise2(uv*float2(10,20)+float2(-t*.05,t*.35));color.rgb+=float3(.19,.045,.095)*smoothstep(.3,.75,flame)*mask.a;}return color;
})";
}
@implementation HBBackdrop {
    id<MTLDevice> _device;id<MTLRenderPipelineState> _pipeline;id<MTLTexture> _texture,_background;
    id<MTLCommandQueue> _uploadQueue;
    NSMutableArray<id<MTLTexture>> *_images,*_masks;hb::CharacterData _data;
}
- (id<MTLTexture>)texture{return _texture;}
- (id<MTLTexture>)loadImage:(NSData*)data error:(NSError**)error {
    std::vector<uint8_t> pixels;NSUInteger width=0,height=0;
    if(!DecodeTexture(data,pixels,width,height)) {
        if(error)*error=[NSError errorWithDomain:@"HanaBi" code:2 userInfo:@{NSLocalizedDescriptionKey:@"人物纹理解码失败"}];
        return nil;
    }
    auto* descriptor=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:width height:height mipmapped:NO];
    descriptor.storageMode=MTLStorageModePrivate;descriptor.usage=MTLTextureUsageShaderRead;
    id<MTLTexture> texture=[_device newTextureWithDescriptor:descriptor];
    const NSUInteger row=(width*4+255)&~NSUInteger(255);
    id<MTLBuffer> staging=[_device newBufferWithLength:row*height options:MTLResourceStorageModeShared];
    id<MTLCommandBuffer> command=[_uploadQueue commandBuffer];
    id<MTLBlitCommandEncoder> blit=command?[command blitCommandEncoder]:nil;
    if(!texture||!staging||!blit) {
        [blit endEncoding];
        if(error)*error=[NSError errorWithDomain:@"HanaBi" code:3 userInfo:@{NSLocalizedDescriptionKey:@"人物纹理分配失败"}];
        return nil;
    }
    for(NSUInteger y=0;y<height;++y)memcpy((uint8_t*)staging.contents+y*row,pixels.data()+y*width*4,width*4);
    [blit copyFromBuffer:staging sourceOffset:0 sourceBytesPerRow:row sourceBytesPerImage:row*height
             sourceSize:MTLSizeMake(width,height,1) toTexture:texture destinationSlice:0 destinationLevel:0 destinationOrigin:MTLOriginMake(0,0,0)];
    [blit endEncoding];[command commit];[command waitUntilCompleted];
    if(command.status!=MTLCommandBufferStatusCompleted) {if(error)*error=command.error;return nil;}
    return texture;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device directory:(NSString*)directory error:(NSError**)error {
    if(!(self=[super init]))return nil;_device=device;_uploadQueue=[device newCommandQueue];
    NSData* hbc=[NSData dataWithContentsOfFile:[directory stringByAppendingPathComponent:@"yae-character.hbc"]];
    if(!hbc||!_data.Parse(hbc.bytes,hbc.length)){if(error)*error=[NSError errorWithDomain:@"HanaBi" code:1 userInfo:@{NSLocalizedDescriptionKey:@"八重神子动画资源校验失败"}];return nil;}
    _background=[self loadImage:[NSData dataWithContentsOfFile:[directory stringByAppendingPathComponent:@"yae-bg-4k.jpg"]] error:error];if(!_background)return nil;
    _images=[NSMutableArray new];_masks=[NSMutableArray new];
    for(auto& l:_data.layers){id<MTLTexture> image=[self loadImage:[NSData dataWithBytes:l.image.data() length:l.image.size()] error:error];id<MTLTexture> mask=[self loadImage:[NSData dataWithBytes:l.mask.data() length:l.mask.size()] error:error];
        if(!image||!mask)return nil;[_images addObject:image];[_masks addObject:mask];std::vector<uint8_t>().swap(l.image);std::vector<uint8_t>().swap(l.mask);}
    id<MTLLibrary> library=[device newLibraryWithSource:HBShader options:nil error:error];if(!library)return nil;
    MTLRenderPipelineDescriptor* p=[MTLRenderPipelineDescriptor new];p.vertexFunction=[library newFunctionWithName:@"vertex_main"];p.fragmentFunction=[library newFunctionWithName:@"fragment_main"];
    auto* c=p.colorAttachments[0];c.pixelFormat=MTLPixelFormatBGRA8Unorm;c.blendingEnabled=YES;c.sourceRGBBlendFactor=MTLBlendFactorSourceAlpha;c.destinationRGBBlendFactor=MTLBlendFactorOneMinusSourceAlpha;c.sourceAlphaBlendFactor=MTLBlendFactorOne;c.destinationAlphaBlendFactor=MTLBlendFactorOneMinusSourceAlpha;
    _pipeline=[device newRenderPipelineStateWithDescriptor:p error:error];if(!_pipeline)return nil;return self;
}
- (void)encode:(id<MTLCommandBuffer>)buffer width:(NSUInteger)width height:(NSUInteger)height time:(double)time {
    if(!buffer||!width||!height)return;
    double fit=std::min(1.,1536./std::max(width,height));width=std::max((NSUInteger)1,(NSUInteger)(width*fit));height=std::max((NSUInteger)1,(NSUInteger)(height*fit));
    if(!_texture||_texture.width!=width||_texture.height!=height){MTLTextureDescriptor* d=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:width height:height mipmapped:NO];d.usage=MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead;d.storageMode=MTLStorageModePrivate;_texture=[_device newTextureWithDescriptor:d];}
    if(!_texture)return;
    MTLRenderPassDescriptor* pass=[MTLRenderPassDescriptor renderPassDescriptor];pass.colorAttachments[0].texture=_texture;pass.colorAttachments[0].loadAction=MTLLoadActionClear;pass.colorAttachments[0].storeAction=MTLStoreActionStore;pass.colorAttachments[0].clearColor=MTLClearColorMake(.15,.07,.15,1);
    id<MTLRenderCommandEncoder> encoder=[buffer renderCommandEncoderWithDescriptor:pass];if(!encoder)return;[encoder setRenderPipelineState:_pipeline];[encoder setCullMode:MTLCullModeNone];
    HBParams p={{3840,2160,(float)time,-1},{0,0,0,0},{(float)width,(float)height,0,0}};
    hb::CharacterVertex quad[]={{0,0,0,0},{3840,0,1,0},{0,2160,0,1},{3840,0,1,0},{3840,2160,1,1},{0,2160,0,1}};
    [encoder setVertexBytes:quad length:sizeof(quad) atIndex:0];[encoder setVertexBytes:&p length:sizeof(p) atIndex:1];[encoder setFragmentBytes:&p length:sizeof(p) atIndex:1];[encoder setFragmentTexture:_background atIndex:0];[encoder setFragmentTexture:_background atIndex:1];[encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6];
    for(const auto& mesh:_data.Pose((float)time)){const auto& l=_data.layers[mesh.layer];id<MTLBuffer> v=[_device newBufferWithBytes:mesh.vertices.data() length:mesh.vertices.size()*sizeof(hb::CharacterVertex) options:MTLResourceStorageModeShared];if(!v)continue;
        p.frame.w=(float)l.kind;memcpy(&p.wave,l.wave.data(),16);[encoder setVertexBuffer:v offset:0 atIndex:0];[encoder setVertexBytes:&p length:sizeof(p) atIndex:1];[encoder setFragmentBytes:&p length:sizeof(p) atIndex:1];[encoder setFragmentTexture:_images[mesh.layer] atIndex:0];[encoder setFragmentTexture:_masks[mesh.layer] atIndex:1];[encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:mesh.vertices.size()];}
    [encoder endEncoding];
}
@end
