#pragma once
#include "ui/ui_ctx.h"
#include "ui/bindings.h"
#include "characters/character_ui.h"
#include <vector>
#include <algorithm>
namespace hb {
void DrawYaeParticles(ImDrawList* list,ImVec2 origin,ImVec2 maximum,float time);
struct MenuViewport { ImVec2 min, max; };
inline MenuViewport MenuSafeViewport(ImVec2 display, ImVec4 insets={}) {
    const float w=std::max(1.f,display.x),h=std::max(1.f,display.y);
    const float left=std::clamp(insets.x,0.f,w-1.f),top=std::clamp(insets.y,0.f,h-1.f);
    return {{left,top},{std::max(left+1.f,w-std::max(0.f,insets.z)),std::max(top+1.f,h-std::max(0.f,insets.w))}};
}
inline ImVec2 MenuSize(MenuViewport viewport) {
    const float scale=std::min((viewport.max.x-viewport.min.x)*.84f/1050.f,
                               (viewport.max.y-viewport.min.y)*.74f/680.f);
    return {1050.f*scale,680.f*scale};
}
inline ImVec2 MenuSize(ImVec2 display) {
    return MenuSize(MenuSafeViewport(display));
}
inline ImVec2 MenuPosition(MenuViewport viewport,ImVec2 size) {
    return {(viewport.min.x+viewport.max.x-size.x)*.5f,(viewport.min.y+viewport.max.y-size.y)*.5f};
}
inline ImVec2 ClampMenuPosition(MenuViewport viewport,ImVec2 size,ImVec2 position) {
    return {std::clamp(position.x,viewport.min.x,viewport.max.x-size.x),
            std::clamp(position.y,viewport.min.y,viewport.max.y-size.y)};
}
struct ControlHit { const Binding* binding; Rc bounds; int widget; };
inline ImVec2 AimPreviewDot(Rc bounds,int part) {
    constexpr float x[5]={.50f,.50f,.50f,.50f,.50f};
    constexpr float y[5]={.12f,.235f,.36f,.49f,.61f};
    const int selected=std::clamp(part,0,4);
    return {bounds.a.x+bounds.w()*x[selected],bounds.a.y+bounds.h()*y[selected]};
}
struct Shell {
    float W=1050,H=680,scale=1,originX=0,originY=0,t=0,sceneMix=1;
    UiCtx cx; WState pool[kMaxWid]; Smooth navPosition;
    int page=0; bool closed=false; float scroll[6]={};
    ImVec2 lastSize{}, pressAt{}; bool dragging=false;
    ImTextureID backdrop=0;
    std::vector<ControlHit> hits;
    void ApplyFonts(ImFont* ui,ImFont* display=nullptr,ImFont* caps=nullptr);
    void Layout(ImVec2 display,ImVec2 position,ImVec2 size);
    void Draw(ImDrawList* dl,float dt,bool interactive=true);
    Rc L(float x0,float y0,float x1,float y1) const {return Rc(originX+x0*scale,originY+y0*scale,originX+x1*scale,originY+y1*scale);}
    float Px(float v) const {return v*scale;}
    float Fs(float v) const {return cx.Fs(v);}
    void Label(float x,float y,const char* text,float size=14,int tone=0);
    bool Button(int id,Rc r,const char* text,bool selected=false);
    void DrawYaeUi(CharacterUiPart part,const CharacterUiArgs& args={});
    void DrawChrome(); void DrawSidebar(); void DrawControls();
    void DrawBinding(const Binding& binding,int index,Rc r);
    void DrawAimPreview(const Binding* bindings,size_t count);
    void ResetInput() { cx.activeId=-1;cx.scrolling=false;dragging=false; }
};
}
