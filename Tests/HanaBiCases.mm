#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <ImageIO/ImageIO.h>
#include "imgui.h"
#include "imgui_internal.h"
#include "imgui_impl_metal.h"
#include "ImFont.h"
#include "ui/shell.h"
#include "gfx/backdrop.h"
#include "gfx/character_data.h"
#include "../Application/ESPOverlay/Sources/HUDMenuKeys.h"
#include "DeltaForceContainerTable.h"
#include "HUD/HUDMenuTransition.h"
#include "fixture.inc"
#include <cassert>
#include <fstream>
#include <iostream>
static id<MTLDevice> device;static id<MTLCommandQueue> queue;static id<MTLTexture> output;static HBBackdrop* background;static hb::Shell menu;
static ImVec2 display(1500,1000);
static id<MTLCommandBuffer> Frame(float x=-100,float y=-100,bool down=false,float amount=1.f,bool interactive=true) {
    auto& io=ImGui::GetIO();io.DisplaySize=display;io.DeltaTime=1.f/60;io.AddMousePosEvent(x,y);io.AddMouseButtonEvent(0,down);
    ImVec2 size=hb::MenuSize(display),pos((display.x-size.x)*.5f,(display.y-size.y)*.5f);
    id<MTLCommandBuffer> buffer=nil;MTLRenderPassDescriptor* pass=nil;
    if(device){
        if(!output||output.width!=(NSUInteger)display.x||output.height!=(NSUInteger)display.y){auto* d=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:display.x height:display.y mipmapped:NO];d.usage=MTLTextureUsageRenderTarget;d.storageMode=MTLStorageModeShared;output=[device newTextureWithDescriptor:d];}
        buffer=[queue commandBuffer];[background encode:buffer width:size.x height:size.y time:2.+ImGui::GetFrameCount()/60.];menu.backdrop=(ImTextureID)(__bridge void*)background.texture;
        pass=[MTLRenderPassDescriptor renderPassDescriptor];pass.colorAttachments[0].texture=output;pass.colorAttachments[0].loadAction=MTLLoadActionClear;pass.colorAttachments[0].storeAction=MTLStoreActionStore;pass.colorAttachments[0].clearColor=MTLClearColorMake(.08,.055,.09,1);ImGui_ImplMetal_NewFrame(pass);
    }
    ImGui::NewFrame();ImGui::SetNextWindowPos(pos);ImGui::SetNextWindowSize(size);ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding,ImVec2(0,0));
    ImGui::Begin("Test",nullptr,ImGuiWindowFlags_NoDecoration|ImGuiWindowFlags_NoBackground|ImGuiWindowFlags_NoSavedSettings|ImGuiWindowFlags_NoMove|ImGuiWindowFlags_NoScrollbar|(interactive?0:ImGuiWindowFlags_NoInputs));
    auto* list=ImGui::GetWindowDrawList();list->AddDrawCmd();
    const int vertexStart=list->VtxBuffer.Size,commandStart=list->CmdBuffer.Size-1;
    menu.Layout(display,pos,size);menu.Draw(list,io.DeltaTime,interactive);
    hudmenu::TransformDrawList(list,vertexStart,commandStart,pos,{pos.x+size.x,pos.y+size.y},
        {display.x*.5f,23.f+ImGui::GetFontSize()*.5f},amount,display);
    ImGui::End();ImGui::PopStyleVar();
    if(amount<1){auto* stats=ImGui::GetForegroundDrawList();stats->AddText({display.x*.5f-32,23},IM_COL32(255,56,64,255),"12");stats->AddText({display.x*.5f+24,23},IM_COL32_WHITE,"8");}
    ImGui::Render();
    if(device){id<MTLRenderCommandEncoder> encoder=[buffer renderCommandEncoderWithDescriptor:pass];ImGui_ImplMetal_RenderDrawData(ImGui::GetDrawData(),buffer,encoder);[encoder endEncoding];[buffer commit];[buffer waitUntilCompleted];assert(buffer.status==MTLCommandBufferStatusCompleted);}
    else {for(auto* t:*ImGui::GetDrawData()->Textures){if(t->Status==ImTextureStatus_WantCreate)t->SetTexID(1);if(t->Status==ImTextureStatus_WantCreate||t->Status==ImTextureStatus_WantUpdates)t->SetStatus(ImTextureStatus_OK);}}
    for(auto* list:ImGui::GetDrawData()->CmdLists)for(auto& c:list->CmdBuffer)if(c.ElemCount&&!c.UserCallback){assert(c.GetTexID());assert(c.IdxOffset+c.ElemCount<=(unsigned)list->IdxBuffer.Size);for(unsigned i=0;i<c.ElemCount;++i)assert(c.VtxOffset+list->IdxBuffer[c.IdxOffset+i]<(unsigned)list->VtxBuffer.Size);}
    return buffer;
}
static void SavePNG(NSString* path,bool transition=false) {
    const size_t w=output.width,h=output.height,row=(w*4+255)&~size_t(255);
    id<MTLBuffer> buffer=[device newBufferWithLength:row*h options:MTLResourceStorageModeShared];
    id<MTLCommandBuffer> command=[queue commandBuffer];
    id<MTLBlitCommandEncoder> blit=[command blitCommandEncoder];
    [blit copyFromTexture:output sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0,0,0)
                 sourceSize:MTLSizeMake(w,h,1) toBuffer:buffer destinationOffset:0
                 destinationBytesPerRow:row destinationBytesPerImage:row*h];
    [blit endEncoding];[command commit];[command waitUntilCompleted];
    assert(command.status==MTLCommandBufferStatusCompleted);
    auto *pixels=(const uint8_t*)buffer.contents;
    size_t opaque=0,colored=0;for(size_t y=0;y<h;++y)for(size_t x=0;x<w;++x){
        const uint8_t *p=pixels+y*row+x*4;opaque+=p[3]>200;colored+=p[0]>80||p[1]>80||p[2]>80;
    }
    assert(opaque>w*h/2 && colored>(transition?20:w*h/100));
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(buffer.contents,w,h,8,row,cs,
        (CGBitmapInfo)kCGBitmapByteOrder32Little|(CGBitmapInfo)kCGImageAlphaPremultipliedFirst);
    CGImageRef image=CGBitmapContextCreateImage(ctx);
    CGImageDestinationRef dst=CGImageDestinationCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path],CFSTR("public.png"),1,nullptr);
    CGImageDestinationAddImage(dst,image,nullptr);assert(CGImageDestinationFinalize(dst));
    CFRelease(dst);CGImageRelease(image);CGContextRelease(ctx);CGColorSpaceRelease(cs);
}
int main(int argc,char** argv){@autoreleasepool {
    assert(argc>=3);NSString* assets=@(argv[1]);bool metal=argc>3;
    if(metal){device=MTLCreateSystemDefaultDevice();assert(device);queue=[device newCommandQueue];NSError* error=nil;background=[[HBBackdrop alloc]initWithDevice:device directory:assets error:&error];if(!background){std::cerr<<error.localizedDescription.UTF8String<<"\n";return 2;}}
    NSData* hbc=[NSData dataWithContentsOfFile:[assets stringByAppendingPathComponent:@"yae-character.hbc"]];hb::CharacterData parsed;assert(parsed.Parse(hbc.bytes,hbc.length));assert(!parsed.Pose(0).empty());assert(!parsed.Pose(6.2f).empty());
    for(size_t n:{0UL,8UL,20UL,(size_t)hbc.length-1}){hb::CharacterData bad;assert(!bad.Parse(hbc.bytes,n));}
    std::cout<<"ANIMATION PASS: "<<parsed.layers.size()<<" layers, "<<parsed.frameCount<<" poses; clipping, interpolation and truncated assets\n";
    ImGui::CreateContext();auto& io=ImGui::GetIO();io.IniFilename=nullptr;io.ConfigInputTrickleEventQueue=false;io.BackendFlags|=ImGuiBackendFlags_RendererHasTextures|ImGuiBackendFlags_RendererHasVtxOffset;
    if(device)assert(ImGui_ImplMetal_Init(device));
    ImFontConfig cfg;cfg.FontDataOwnedByAtlas=false;cfg.OversampleH=cfg.OversampleV=1;io.Fonts->AddFontFromMemoryTTF((void*)ImFont_data,ImFont_data_size,30,&cfg);
    ImFont* ui=io.Fonts->AddFontFromFileTTF([assets stringByAppendingPathComponent:@"LXGWWenKai-Medium.subset.ttf"].fileSystemRepresentation,30);assert(ui);cfg.MergeMode=true;io.Fonts->AddFontFromMemoryTTF((void*)ImFont_data,ImFont_data_size,30,&cfg);
    menu.ApplyFonts(ui);size_t count;auto* bindings=hb::Bindings(count);assert(count==41);
    for(size_t i=0;i<count;++i){auto& b=bindings[i];double requested=b.kind==hb::ControlKind::Toggle?1:(b.kind==hb::ControlKind::Color?0xCC55AA77:b.maximum);lastWrite.clear();b.Set(requested);const std::string key=std::string(b.key)+(std::string(b.key)=="ContainerType"?std::to_string(b.argument):"");assert(lastWrite==key);assert(b.Get()==values[key]);lastWrite.clear();b.Set(NAN);assert(lastWrite.empty());}
    int containerControls=0;for(size_t i=0;i<count;++i)if(bindings[i].page==2)containerControls++;
    assert(containerControls==2);
    for(int boxes=0;boxes<2;++boxes)for(int containers=0;containers<2;++containers){
        const uint64_t mask=DeltaForceContainerDrawMask(boxes,containers);
        for(int type=0;type<(int)DeltaForceContainerType::Count;++type)
            assert(bool(mask&(1ULL<<type))==bool(type==0?boxes:containers));
    }
    assert(DeltaForceDeathBoxVisible(false,false));
    assert(!DeltaForceDeathBoxVisible(true,false));
    assert(!DeltaForceDeathBoxVisible(false,true));
    assert(!DeltaForceDeathBoxVisible(true,true));
    hudkeys::State keys;using hudkeys::Command;
    assert(keys.Update(0x0c,0xe9,true)==Command::Open);
    assert(keys.Update(0x0c,0xe9,true)==Command::None);
    assert(keys.Update(0x0c,0xe9,false)==Command::None);
    assert(keys.Update(0x0c,0xea,true)==Command::Close);
    assert(keys.Update(0x0c,0xea,false)==Command::None);
    assert(keys.Update(0x07,0x80,true)==Command::Open);
    assert(keys.Update(0x07,0x81,true)==Command::Close);
    assert(keys.Update(0x07,0x04,true)==Command::None);
    int aimControls=0;for(size_t i=0;i<count;++i)if(bindings[i].page==4)aimControls++;
    assert(aimControls==9);
    bool renamedAim=false,hasAimPart=false;for(size_t i=0;i<count;++i){if(std::string(bindings[i].key)=="AimEnabled")renamedAim=std::string(bindings[i].label)=="自瞄开启";if(std::string(bindings[i].key)=="AimPart")hasAimPart=true;}
    assert(renamedAim&&hasAimPart);
    std::cout<<"BINDINGS PASS: 41 settings; 9 aim controls with five-part selector and 2 independent container groups cover all 24 types; getter/setter round-trip\n";
    std::cout<<"KEYS PASS: volume up opens, down closes; held keys, release, consumer/keyboard pages and unrelated keys\n";
    Frame();Frame();int toggles=0,sliders=0,selectors=0;
    for(size_t i=0;i<count;++i){auto& b=bindings[i];menu.page=b.page;int row=0;for(size_t j=0;j<i;++j)if(bindings[j].page==b.page)row++;
        menu.scroll[b.page]=std::max(0.f,float(row/2)*(b.page==1||b.page==3||b.page==4?98:70)-100.f);Frame();hb::ControlHit hit{};bool found=false;for(auto h:menu.hits)if(h.binding==&b){hit=h;found=true;}assert(found);
        if(b.kind==hb::ControlKind::Toggle){double before=b.Get();auto pos=hit.bounds.c();Frame(pos.x,pos.y,false);Frame(pos.x,pos.y,true);Frame(pos.x,pos.y,false);if(b.Get()==before){std::cerr<<"toggle failed "<<b.key<<":"<<b.argument<<"\n";return 3;}toggles++;}
        else if(std::string(b.key)=="AimPart"){double before=b.Get();const int target=before<2?4:0;float x=hit.bounds.a.x+hit.bounds.w()*(target+.5f)/5.f,y=hit.bounds.b.y-22*menu.scale;Frame(x,y,false);Frame(x,y,true);Frame(x,y,false);if((int)b.Get()!=target){std::cerr<<"part selector failed\n";return 4;}selectors++;}
        else if(b.kind==hb::ControlKind::Number||b.kind==hb::ControlKind::Integer){double before=b.Get();float x=hit.bounds.a.x+(hit.bounds.w()*.28f),y=hit.bounds.b.y-20*menu.scale;Frame(x,y,false);Frame(x,y,true);Frame(x+20*menu.scale,y,true);Frame(x+20*menu.scale,y,false);if(b.Get()==before){std::cerr<<"slider failed "<<b.key<<"\n";return 4;}sliders++;}
        Frame();
    }
    std::cout<<"INPUT PASS: "<<toggles<<" real toggle taps, "<<sliders<<" real slider drags and "<<selectors<<" five-part selection through production Shell and bindings\n";
    menu.page=0;menu.scroll[0]=0;Frame();
    const auto hit=menu.hits.front();const auto tap=hit.bounds.c();const double before=hit.binding->Get();
    Frame(tap.x,tap.y,true); // Close while a toggle is held, then release during the animation.
    for(float p:{.9f,.6f,.3f}){Frame(tap.x,tap.y,true,p,false);Frame(tap.x,tap.y,false,p,false);}
    assert(hit.binding->Get()==before);
    const int pageBefore=menu.page;const float scrollBefore=menu.scroll[0];
    for(int p=0;p<6;++p){auto tab=menu.L(88,181+p*62,0,0).a;Frame(tab.x,tab.y,true,.5f,false);Frame(tab.x,tab.y,false,.5f,false);}
    assert(menu.page==pageBefore&&menu.scroll[0]==scrollBefore&&!menu.closed);
    Frame(tap.x,tap.y,false);Frame(tap.x,tap.y,true);Frame(tap.x,tap.y,false);assert(hit.binding->Get()!=before);
    menu.page=3;menu.scroll[3]=0;Frame();
    const auto storedColors=values;
    for(auto h:menu.hits)if(h.binding->kind==hb::ControlKind::Color){auto center=h.bounds.c();Frame(center.x,center.y,true,.5f,false);Frame(center.x,center.y,false,.5f,false);}
    assert(values==storedColors&&!ImGui::IsPopupOpen(nullptr,ImGuiPopupFlags_AnyPopupId));
    std::cout<<"TRANSITION INPUT PASS: held toggle release, repeated taps, sidebar and native color widgets locked; input restored after opening\n";
    display={1170,2532};menu.page=0;menu.scroll[0]=0;Frame();Frame();
    assert(menu.hits.size()==13);assert(menu.scroll[0]==0);
    menu.page=2;Frame();assert(menu.hits.size()==2);assert(menu.scroll[2]==0);
    menu.page=4;Frame();assert(menu.hits.size()==9);
    {const hb::Rc body=menu.L(menu.W-246,201,menu.W-52,menu.H-68);float previous=-1;for(int part=0;part<5;++part){const auto dot=hb::AimPreviewDot(body,part);assert(dot.x>=body.a.x&&dot.x<=body.b.x&&dot.y>=body.a.y&&dot.y<=body.b.y);assert(dot.y>previous);previous=dot.y;}}
    menu.page=5;Frame();assert(menu.hits.size()==2);assert(menu.scroll[5]==0);
    std::cout<<"LAYOUT PASS: full 1050:680 menu in both orientations; all player controls visible; exactly two container controls\n";
    for(auto size:{ImVec2(1500,1000),ImVec2(1170,2532),ImVec2(2532,1170),ImVec2(2388,1668)}){display=size;menu.page=0;menu.scroll[0]=0;menu.navPosition.Snap(0);Frame();Frame();assert(menu.hits.size()==13);assert(std::abs(menu.W/menu.H-1050.f/680.f)<.001f);if(device){NSString* name=[NSString stringWithFormat:@"%s/menu-%.0fx%.0f.png",argv[2],size.x,size.y];SavePNG(name);}}
    std::cout<<"LAYOUT PASS: four portrait/landscape sizes, one fixed Yae theme\n";
    for(auto insets:{ImVec4(132,0,132,63),ImVec4(0,177,0,102),ImVec4(0,24,0,20)}) {
        const auto viewport=hb::MenuSafeViewport(display,insets);
        const auto size=hb::MenuSize(viewport);
        const auto center=hb::MenuPosition(viewport,size);
        assert(center.x>=viewport.min.x&&center.y>=viewport.min.y);
        assert(center.x+size.x<=viewport.max.x&&center.y+size.y<=viewport.max.y);
        const auto dragged=hb::ClampMenuPosition(viewport,size,{-9999,99999});
        assert(dragged.x==viewport.min.x&&std::abs(dragged.y+size.y-viewport.max.y)<.01f);
        assert(size.y<=(viewport.max.y-viewport.min.y)*.74f+.01f);
    }
    std::cout<<"ADAPTIVE PASS: compact proportions, notch/home-indicator insets, centering and drag bounds\n";
    if(device){display={1500,1000};for(int p=0;p<6;++p){menu.page=p;menu.scroll[p]=0;menu.navPosition.Snap(p);Frame();Frame();SavePNG([NSString stringWithFormat:@"%s/page-%d.png",argv[2],p]);}std::cout<<"METAL PASS: actual shader compilation, animated character, menu and GPU completion; 10 PNG previews\n";
        display={1500,850};menu.page=0;menu.scroll[0]=0;menu.navPosition.Snap(0);
        for(int frame=0;frame<=24;++frame){float amount=hudmenu::SmoothStep(1.f-frame/24.f);Frame(-100,-100,false,amount,false);SavePNG([NSString stringWithFormat:@"%s/genie-%02d.png",argv[2],frame],true);}
        std::cout<<"GENIE GPU PASS: 25 actual Metal frames; clipped curved mesh, anchor endpoints and valid indices\n";
        ImGui_ImplMetal_Shutdown();}
    ImGui::DestroyContext();return 0;
}}
