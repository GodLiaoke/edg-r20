#include "HUD/HUDMenuTransition.h"
#include "imgui_internal.h"
#include <cassert>
#include <cmath>
#include <iostream>
#include <cstring>

static void MeshCases() {
    ImDrawListSharedData data;
    data.SetCircleTessellationMaxError(0.30f);
    for(float amount:{0.f,.01f,.25f,.5f,.75f,1.f}) {
        ImDrawList list(&data);list._ResetForNewFrame();list._SetPixelDensity(1.f);list.Flags=ImDrawFlags_UseVtxOffset;
        list.PushClipRect({0,0},{1200,800});list.PushTexture((ImTextureID)1);
        list.AddRectFilled({5,5},{15,15},IM_COL32_WHITE);
        list.AddDrawCmd();
        const int vertexStart=list.VtxBuffer.Size,commandStart=list.CmdBuffer.Size-1;
        ImDrawVert prefix[4];memcpy(prefix,list.VtxBuffer.Data,sizeof(prefix));
        list.PushClipRect({300,150},{900,650},true);
        // Large textured triangles cross the clip and all tessellation bands.
        for(int i=0;i<500;++i)list.AddImage((ImTextureID)2,{100,100},{1100,700});
        list.PopClipRect();
        const int before=list.VtxBuffer.Size;
        hudmenu::TransformDrawList(&list,vertexStart,commandStart,{100,100},{1100,700},{600,32},amount,{1200,800});
        assert(memcmp(prefix,list.VtxBuffer.Data,sizeof(prefix))==0);
        bool largeOffset=false;
        for(const auto& cmd:list.CmdBuffer) {
            assert(cmd.IdxOffset+cmd.ElemCount<=(unsigned)list.IdxBuffer.Size);
            assert(cmd.ClipRect.x<=cmd.ClipRect.z && cmd.ClipRect.y<=cmd.ClipRect.w);
            largeOffset|=cmd.VtxOffset>65535;
            for(unsigned i=0;i<cmd.ElemCount;++i)assert(cmd.VtxOffset+list.IdxBuffer[cmd.IdxOffset+i]<(unsigned)list.VtxBuffer.Size);
        }
        for(int i=vertexStart;i<list.VtxBuffer.Size;++i) {
            const auto& v=list.VtxBuffer[i];assert(std::isfinite(v.pos.x)&&std::isfinite(v.pos.y));
            if(amount<1) {
                assert(v.uv.x>=.1999f&&v.uv.x<=.8001f);
                assert(v.uv.y>=.0832f&&v.uv.y<=.9168f);
                const float low=32+(150-32)*amount,high=32+(650-32)*amount;
                assert(v.pos.y>=low-.01f&&v.pos.y<=high+.01f);
            }
        }
        if(amount<1)assert(largeOffset&&list.VtxBuffer.Size>before);
        else assert(list.VtxBuffer.Size==before);
        // Appending after remeshing must preserve ImGui's internal cursors.
        list.AddRectFilled({20,20},{30,30},IM_COL32_WHITE);
        ImDrawData drawData;ImGui::AddDrawListToDrawDataEx(&drawData,&drawData.CmdLists,&list);
    }
    std::cout<<"MESH PASS: curved strips, exact pre-warp clip/UVs, finite endpoints, 16-bit index rollover, unchanged prefix and append cursors\n";
}

int main() {
    MeshCases();
    hudmenu::Transition transition;
    assert(!transition.Visible() && !transition.Interactive());
    transition.SetOpen(true);
    for(int i=0;i<38;++i) transition.Tick(.01f);
    assert(transition.Visible() && transition.Interactive());
    assert(std::abs(transition.value-1.f)<.0001f);

    transition.SetOpen(false);
    transition.Tick(.1f);
    const float reversingAt=transition.value;
    assert(reversingAt>0.f && reversingAt<1.f && !transition.Interactive());
    transition.SetOpen(true);
    transition.Tick(.02f);
    assert(transition.value>reversingAt);
    transition.SetOpen(false);
    for(int i=0;i<40;++i) transition.Tick(.01f);
    assert(!transition.Visible() && transition.value==0.f);

    for(float fps:{30.f,60.f,120.f}) {
        hudmenu::Transition t;t.SetOpen(true);int frames=0;
        while(!t.Interactive()){t.Tick(1.f/fps);assert(++frames<100);}
        assert(std::abs(frames/fps-hudmenu::Transition::Duration)<=1.f/fps+.0001f);
        for(int n=0;n<100;++n){t.SetOpen(n%2);t.Tick(1.f/fps);assert(t.value>=0&&t.value<=1);}
    }

    const ImVec2 low(100,100),high(1100,700),target(600,32);
    const ImVec2 sample(350,480);
    auto hidden=hudmenu::TransformPoint(sample,low,high,target,0.f);
    auto shown=hudmenu::TransformPoint(sample,low,high,target,1.f);
    assert(hidden.position.x==target.x && hidden.position.y==target.y && hidden.alpha==0.f);
    assert(std::abs(shown.position.x-sample.x)<.001f);
    assert(std::abs(shown.position.y-sample.y)<.001f && shown.alpha==1.f);
    auto top=hudmenu::TransformPoint({350,100},low,high,target,.5f);
    auto bottom=hudmenu::TransformPoint({350,700},low,high,target,.5f);
    assert(std::abs(top.position.x-target.x)<std::abs(bottom.position.x-target.x));
    assert(top.position.y<bottom.position.y);
    assert(std::isfinite(top.position.x)&&std::isfinite(top.position.y));
    std::cout<<"MENU TRANSITION PASS: 0.38s at 30/60/120Hz, reversible input, curved collapse to top-stats anchor\n";
    return 0;
}
