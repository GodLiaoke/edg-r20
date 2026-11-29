#include "HUDLiveFrame.h"
#include <cassert>
#include <iostream>

static void Upload() {
    for(auto *t:*ImGui::GetDrawData()->Textures) {
        if(t->Status==ImTextureStatus_WantCreate)t->SetTexID(1);
        if(t->Status==ImTextureStatus_WantCreate||t->Status==ImTextureStatus_WantUpdates)t->SetStatus(ImTextureStatus_OK);
    }
    for(auto *list:ImGui::GetDrawData()->CmdLists)
        for(const auto &cmd:list->CmdBuffer)if(cmd.ElemCount&&!cmd.UserCallback)assert(cmd.GetTexID());
}
int main() {
    ImGui::CreateContext();auto &io=ImGui::GetIO();io.IniFilename=nullptr;
    io.DisplaySize={1920,1080};io.DeltaTime=1.f/120;
    io.BackendFlags|=ImGuiBackendFlags_RendererHasTextures|ImGuiBackendFlags_RendererHasVtxOffset;
    io.Fonts->AddFontDefault();
    uint64_t generation=1;int reads=0,discarded=0;
    for(int frame=0;frame<2000;++frame) {
        ImGui::NewFrame();
        const float currentX=100.f+float(frame%1200);
        const bool shortRead=frame%77==0,changedTarget=frame%113==0;
        const bool valid=hudlive::Draw([&]{return generation;},[&](ImDrawList *list){
            ++reads;
            assert(list->VtxBuffer.empty());
            list->AddRectFilled({currentX,100},{currentX+10,120},IM_COL32_WHITE);
            if(changedTarget)++generation;
            return !shortRead;
        });
        auto *list=ImGui::GetBackgroundDrawList();
        if(shortRead||changedTarget){assert(!valid&&list->VtxBuffer.empty());++discarded;}
        else {assert(valid&&list->VtxBuffer.Size==4);assert(list->VtxBuffer[0].pos.x==currentX);}
        // Panels after a failed target read still use a valid native font atlas.
        list->AddText(io.Fonts->Fonts[0],13.f+(frame%4),{20,20},IM_COL32_WHITE,"12 7 live");
        ImGui::Render();Upload();
    }
    assert(reads==2000);
    ImGui::NewFrame();assert(ImGui::GetBackgroundDrawList()->VtxBuffer.empty());ImGui::Render();Upload();
    ImGui::NewFrame();
    assert(hudlive::Draw([&]{return generation;},[](ImDrawList *list){
        for(int i=0;i<18000;++i)list->AddRectFilled({float(i%100),float(i/100)},{float(i%100)+1,float(i/100)+1},IM_COL32_WHITE);
        return true;
    }));
    ImGui::Render();Upload();assert(ImGui::GetDrawData()->TotalVtxCount==72000);
    std::cout<<"LIVE FRAME PASS: 2000 display frames / 2000 current reads; "<<discarded<<" invalid frames discarded; no previous geometry reused\n";
    std::cout<<"NATIVE IMGUI PASS: same-frame font growth, empty target frame, 72000 vertices and target-generation changes\n";
    ImGui::DestroyContext();
}
