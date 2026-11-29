#include "imgui_threaded_rendering.h"
#include "HUDDrawSnapshot.h"
#include "ImFont.h"
#ifndef BASELINE
#include "HUDWorkerFont.h"
#endif
#include <atomic>
#include <cassert>
#include <iostream>
#include <memory>
#include <string>
#include <thread>
#ifdef HUD_METAL_TEST
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include "imgui_impl_metal.h"
static id<MTLDevice> device;
static id<MTLCommandQueue> queue;
static id<MTLTexture> output;
#endif

static ImTextureID nextTexture = 100;
static void Upload(ImTextureData *tex) {
#ifdef HUD_METAL_TEST
    ImGui_ImplMetal_UpdateTexture(tex);
#else
    if (tex->Status == ImTextureStatus_WantCreate) {
        tex->SetTexID(++nextTexture); tex->SetStatus(ImTextureStatus_OK);
    } else if (tex->Status == ImTextureStatus_WantUpdates) {
        tex->SetStatus(ImTextureStatus_OK);
    } else if (tex->Status == ImTextureStatus_WantDestroy && tex->UnusedFrames > 0) {
        tex->SetTexID(ImTextureID_Invalid); tex->SetStatus(ImTextureStatus_Destroyed);
    }
#endif
}
static void UploadUI() {
    for (auto *tex : *ImGui::GetDrawData()->Textures) Upload(tex);
}
static void Submit(const ImDrawData &data) {
    for (const auto *list : data.CmdLists)
        for (const auto &cmd : list->CmdBuffer)
            if (cmd.ElemCount && !cmd.UserCallback)
                assert(cmd.GetTexID() != ImTextureID_Invalid);
#ifdef HUD_METAL_TEST
    // GPU submission stays on the display thread. The worker validates its
    // completed commands without using the main thread's Metal backend.
    if (!ImGui::GetCurrentContext()) return;
    @autoreleasepool {
        auto *pass=[MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture=output;
        pass.colorAttachments[0].loadAction=MTLLoadActionClear;
        pass.colorAttachments[0].storeAction=MTLStoreActionStore;
        ImGui_ImplMetal_NewFrame(pass);
        id<MTLCommandBuffer> buffer=[queue commandBuffer];
        id<MTLRenderCommandEncoder> encoder=[buffer renderCommandEncoderWithDescriptor:pass];
        ImGui_ImplMetal_RenderDrawData(const_cast<ImDrawData*>(&data),buffer,encoder);
        [encoder endEncoding]; [buffer commit]; [buffer waitUntilCompleted];
        assert(buffer.status==MTLCommandBufferStatusCompleted);
    }
#endif
}
static std::string MenuText() {
    std::string out;
    for (unsigned c=0x4e00; c<0x4e00+2500; ++c) {
        out += char(0xe0|(c>>12)); out += char(0x80|((c>>6)&63)); out += char(0x80|(c&63));
    }
    return out;
}
static void MenuFrame(const std::string &text, bool open) {
    ImGui::NewFrame();
    if (open) {
        ImGui::Begin("Menu");
        ImGui::TextUnformatted(text.c_str());
        ImGui::End();
    } else ImGui::GetForegroundDrawList()->AddText(ImVec2(10,10),0xffffffff,"ESP READY");
    ImGui::Render(); UploadUI(); Submit(*ImGui::GetDrawData());
}
static void BuildSnapshot(ImDrawListSharedData &shared, ImFont *font, ImTextureRef texture,
                          ImDrawDataSnapshot &snapshot, unsigned generation) {
    ImDrawList list(&shared);
    list._ResetForNewFrame();list._SetPixelDensity(1.f);
    list.PushClipRect(ImVec2(0,0),ImVec2(1194,834)); list.PushTexture(texture);
    const float size=8.0f+generation%53;
    font->CalcTextSizeA(size,FLT_MAX,0,"角色 物资 [已打开] 123");
    list.AddText(font,size,ImVec2(10,50),0xffffffff,"角色 物资 [已打开] 123");
    list.PopTexture(); list.PopClipRect(); list._PopUnusedDrawCmd();
    ImDrawData staged; staged.Valid=true; staged.DisplaySize=ImVec2(1194,834);
    staged.FramebufferScale=ImVec2(1,1); staged.CmdLists.push_back(&list);
    assert(hudsnapshot::Snapshot(snapshot,staged,generation+1));
}
static int Run(int argc,char **argv) {
    const std::string mode=argc>1?argv[1]:"retirement";
    ImGui::CreateContext();
#ifdef HUD_METAL_TEST
    device=MTLCreateSystemDefaultDevice(); assert(device);
    queue=[device newCommandQueue]; assert(queue);
    auto *descriptor=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:1194 height:834 mipmapped:NO];
    descriptor.usage=MTLTextureUsageRenderTarget;
    output=[device newTextureWithDescriptor:descriptor]; assert(output);
    assert(ImGui_ImplMetal_Init(device));
#endif
    auto &io=ImGui::GetIO(); io.IniFilename=nullptr; io.DisplaySize=ImVec2(1194,834);
    io.DeltaTime=1.0f/120; io.BackendFlags|=ImGuiBackendFlags_RendererHasTextures;
    ImFontConfig config;
    config.FontDataOwnedByAtlas=false; config.SizePixels=30; config.OversampleH=config.OversampleV=1;
    config.PixelSnapH=true;
    ImFont *uiFont=io.Fonts->AddFontFromMemoryTTF((void*)ImFont_data,ImFont_data_size,30,&config);
    MenuFrame("",false);
    {
        ImFontAtlas workerAtlas;
        ImDrawListSharedData shared;
        ImFont *workerFont=nullptr;
        ImTextureRef workerTexture;
#ifdef BASELINE
        const auto *source=ImGui::GetDrawListSharedData();
        shared.TexUvWhitePixel=source->TexUvWhitePixel; shared.TexUvLines=source->TexUvLines;
        shared.Font=source->Font; shared.FontAtlas=source->FontAtlas; shared.FontSize=source->FontSize;
        shared.FontScale=source->FontScale; shared.InitialFringeScale=source->InitialFringeScale;
        shared.CurveTessellationMaxError=source->CurveTessellationMaxError;
        shared.SetCircleTessellationMaxError(source->CircleTessellationMaxError);
        shared.InitialFlags=source->InitialFlags;
        workerFont=uiFont; workerTexture=io.Fonts->TexRef;
#else
        assert(hudfont::Prepare(workerAtlas,shared,*ImGui::GetDrawListSharedData(),ImFont_data,ImFont_data_size));
        Upload(workerAtlas.TexData);
        hudfont::ReleaseUploadedPixels(workerAtlas);
        assert(workerAtlas.TexData->Pixels==nullptr);
        workerFont=shared.Font; workerTexture=ImTextureRef(workerAtlas.TexData->GetTexID());
        assert(workerFont!=uiFont && workerFont->OwnerAtlas!=io.Fonts);
        ImFontBaked *heroGlyphs=workerFont->GetFontBaked(30.0f);
        assert(heroGlyphs);
        const ImWchar requiredHeroGlyphs[]={
            0x5a01, 0x9f99, 0x9a87, 0x722a, 0x8702, 0x533b,
            0x9732, 0x5a1c, 0x7267, 0x7f8a, 0x4eba, 0x7ea2,
            0x72fc, 0x4e4c, 0x9c81, 0x86ca, 0x6df1, 0x84dd,
            0x65e0, 0x540d, 0x75be, 0x98ce, 0x94f6, 0x7ffc,
            0x6bd4, 0x7279, 0x8776, 0x56de, 0x54cd, 0x6db2,
            0x6c2e, 0x65c5, 0x91ce, 0x706b, 0x8fc5, 0x731b,
        };
        for (ImWchar codepoint : requiredHeroGlyphs)
            assert(heroGlyphs->FindGlyphNoFallback(codepoint));
        std::cout<<"HERO GLYPHS PASS: all 18 official operator labels are present\n";
        std::cout<<"WORKER ATLAS: "<<workerAtlas.TexData->Width<<"x"<<workerAtlas.TexData->Height
                 <<" bytes="<<workerAtlas.TexData->GetSizeInBytes()<<"\n";
#endif
        const auto text=MenuText();
        if (mode=="late-growth") {
            // UI EndFrame already collected texture requests. The old worker
            // now loads glyphs into that same dynamic atlas, after collection.
            uiFont->CalcTextSizeA(30,FLT_MAX,0,text.c_str());
#ifdef BASELINE
            workerTexture=io.Fonts->TexRef;
#endif
            ImDrawDataSnapshot snapshot;
            BuildSnapshot(shared,workerFont,workerTexture,snapshot,22);
            UploadUI(); Submit(snapshot.DrawData);
        } else if (mode=="retirement") {
            // Keep a published frame while opening a menu grows the UI atlas.
            ImDrawDataSnapshot snapshot;
            BuildSnapshot(shared,workerFont,workerTexture,snapshot,22);
            MenuFrame(text,true); MenuFrame(text,true);
            Submit(snapshot.DrawData);
        } else {
#ifndef BASELINE
            std::atomic_bool started{false};
            auto *stable=workerAtlas.TexData;
            std::thread worker([&]{
                assert(ImGui::GetCurrentContext()==nullptr);
                started=true;
                for(unsigned i=0;i<3000;++i) {
                    ImDrawDataSnapshot snapshot;
                    BuildSnapshot(shared,workerFont,workerTexture,snapshot,i);
                    Submit(snapshot.DrawData);
                }
            });
            while(!started.load())std::this_thread::yield();
            for(unsigned i=0;i<500;++i)MenuFrame(text,i%2);
            worker.join();
            assert(workerAtlas.TexData==stable && stable->Status==ImTextureStatus_OK);
            assert(!stable->WantDestroyNextFrame && stable->Updates.empty());
            std::cout<<"CONCURRENCY PASS: 500 menu frames and 3000 worker snapshots; thread-local contexts; worker texture unchanged\n";
#endif
        }
        for (auto *tex : workerAtlas.TexList) {
            if (tex->GetTexID()!=ImTextureID_Invalid) {
                tex->WantDestroyNextFrame=true; tex->SetStatus(ImTextureStatus_WantDestroy);
                tex->UnusedFrames=1; Upload(tex);
            }
        }
        workerAtlas.Locked=false;
    }
#ifdef HUD_METAL_TEST
    ImGui_ImplMetal_Shutdown();
    output=nil; queue=nil; device=nil;
    std::cout<<"METAL PASS: real backend rendered and completed GPU commands\n";
#endif
    ImGui::DestroyContext();
    std::cout<<"TEXTURE PASS: "<<mode<<"; real ImDrawCmd::GetTexID assertions enabled\n";
    return 0;
}
int main(int argc,char **argv) {
#ifdef HUD_METAL_TEST
    @autoreleasepool { return Run(argc,argv); }
#else
    return Run(argc,argv);
#endif
}
