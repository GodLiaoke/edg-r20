#include "ui/shell.h"
#include "ui/paint.h"
#include "ui/widgets.h"
#include "ui/theme_ornaments.h"
#include "imgui_internal.h"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cfloat>
#include <cstring>
namespace hb {
namespace { const char* pages[]={"人物","物资","容器","样式","自瞄","系统"};
const char* subtitles[]={"PLAYERS","ITEMS","CONTAINERS","STYLE","TBA AIM","SYSTEM"};
const int icons[]={paint::ICON_EYE,paint::ICON_GRID,paint::ICON_SHIELD,paint::ICON_TUNE,paint::ICON_AIM,paint::ICON_BOLT}; }
int VtxBegin(ImDrawList* dl){return dl->VtxBuffer.Size;}
void VtxApply(ImDrawList* dl,int start,ImVec2 pivot,float scale,ImVec2 shift,float alpha){
    for(int i=start;i<dl->VtxBuffer.Size;++i){auto& v=dl->VtxBuffer[i];v.pos={pivot.x+(v.pos.x-pivot.x)*scale+shift.x,pivot.y+(v.pos.y-pivot.y)*scale+shift.y};v.col=Fade(v.col,alpha);}
}
void Shell::ApplyFonts(ImFont* ui,ImFont* display,ImFont* caps){cx.fUi=cx.fSm=cx.fXs=cx.fLg=cx.fXl=ui;cx.fDisp=display?display:ui;cx.fCaps=caps?caps:ui;}
void Shell::Layout(ImVec2 display,ImVec2 position,ImVec2 size){
    originX=position.x;originY=position.y;W=1050.f;scale=std::max(.1f,size.x/W);H=size.y/scale;cx.sc=scale;cx.textScale=1.25f;cx.pool=pool;cx.poolN=kMaxWid;
    if(display.x!=lastSize.x||display.y!=lastSize.y){ResetInput();lastSize=display;}
}
void Shell::Label(float x,float y,const char* text,float size,int tone){paint::Text(cx.dl,cx.fUi,Fs(size),L(x,y,x,y).a,cx.C(tone==0?cx.sk.text:tone==1?cx.sk.text2:cx.sk.text3),text);}
bool Shell::Button(int id,Rc r,const char* text,bool selected){
    cx.Claim(id,r);auto& s=cx.St(id);s.hov.Target(cx.Hover(r)?1.f:0.f);s.hov.Update(cx.dt);
    paint::Fill(cx.dl,r.a,r.b,Px(10),Fade(cx.C(selected?cx.sk.accentSoft:cx.sk.field0),.7f+s.hov.V()*.3f));
    paint::Stroke(cx.dl,r.a,r.b,Px(10),cx.C(selected?cx.sk.accent:cx.sk.fieldStroke),Px(.8f));
    paint::TextC(cx.dl,cx.fUi,Fs(13),r.c(),cx.C(selected?cx.sk.accent:cx.sk.text2),text);
    return cx.released&&cx.IsActive(id)&&cx.Hover(r)&&!cx.scrolling;
}
void Shell::DrawChrome(){
    auto* dl=cx.dl;Rc box=L(0,0,W,H);
    paint::Shadow(dl,box.a,box.b,Px(18),IM_COL32(10,4,15,140),Px(8),Px(20),1);
    paint::Fill(dl,box.a,box.b,Px(18),IM_COL32(38,19,39,255));
    if(backdrop)dl->AddImageRounded(backdrop,box.a,box.b,{0,0},{1,1},IM_COL32_WHITE,Px(18));
    DrawYaeParticles(dl,box.a,box.b,t);
    paint::FillGrad(dl,box.a,box.b,Px(18),cx.C(cx.sk.win0),cx.C(cx.sk.win1));
    const ImU32 dark=IM_COL32(6,16,32,64),clear=dark&~IM_COL32_A_MASK;
    dl->AddRectFilledMultiColor(L(176,0,0,0).a,L(W,H,0,0).a,dark,clear,clear,dark);
    DrawYaeUi(CharacterUiPart::Chrome);
    paint::Stroke(dl,box.a,box.b,Px(18),cx.C(cx.sk.winStroke),Px(1));
    Label(202,25,"EDG",23);paint::TextTracked(dl,cx.fCaps,Fs(10),L(244,35,0,0).a,cx.C(cx.sk.text3),"EDWARD GAMING",Px(1.5f));
    Rc close=L(W-62,12,W-14,60);cx.Claim(1,close);DrawYaeUi(CharacterUiPart::WindowControl,{close,cx.Hover(close)?1.f:0.f,2});
    if(cx.released&&cx.IsActive(1)&&cx.Hover(close)&&!cx.scrolling)closed=true;
    dl->AddLine(L(200,H-38,0,0).a,L(W-24,H-38,0,0).a,cx.C(cx.sk.divider),Px(.7f));
    char rate[40];snprintf(rate,sizeof(rate),"%.0f FPS",ImGui::GetIO().Framerate);Label(W-106,H-28,rate,10,2);
    Label(202,H-28,"EDG",10,2);
}
void Shell::DrawSidebar(){
    auto* dl=cx.dl;Rc sidebar=L(0,0,176,H);paint::FillGrad(dl,sidebar.a,sidebar.b,Px(18),cx.C(cx.sk.sidebar0),cx.C(cx.sk.sidebar1));
    {const ImVec2 o=L(88,72,0,0).a;const float r=Px(24),w=Px(17);dl->AddQuadFilled(ImVec2(o.x,o.y-r),ImVec2(o.x+w,o.y),ImVec2(o.x,o.y+r),ImVec2(o.x-w,o.y),cx.C(cx.sk.accent));}
    paint::TextC(dl,cx.fUi,Fs(18),L(88,116,0,0).a,cx.C(cx.sk.text),"EDG");
    navPosition.Target(float(page));navPosition.Update(cx.dt);Rc mark=L(14,154+navPosition.V()*62,162,208+navPosition.V()*62);
    paint::Fill(dl,mark.a,mark.b,Px(12),cx.C(cx.sk.accentSoft));DrawYaeUi(CharacterUiPart::Nav,{mark});
    for(int i=0;i<6;++i){Rc r=L(14,154+i*62,162,208+i*62);cx.Claim(10+i,r);paint::DrawIcon(dl,icons[i],L(36,181+i*62,0,0).a,Px(18),cx.C(page==i?cx.sk.accent:cx.sk.text2),Px(1.4f));Label(60,170+i*62,pages[i],15,page==i?0:1);
        if(cx.released&&cx.IsActive(10+i)&&cx.Hover(r)&&!cx.scrolling){page=i;cx.activeId=-1;}}
    if(H>620)DrawYaeUi(CharacterUiPart::Sidebar);
}
void Shell::DrawBinding(const Binding& b,int index,Rc r){
    const int id=40+index*3;auto* dl=cx.dl;double old=b.Get();
    Card(cx,id,r,false);hits.push_back({&b,r,id});Rc inner=r.In(Px(18),Px(10));
    if(b.kind==ControlKind::Toggle){
        paint::TextV(dl,cx.fUi,Fs(14),{inner.a.x,inner.c().y},cx.C(cx.sk.text2),b.label);
        cx.Claim(id,r);
        bool v=old!=0;Toggle(cx,id,Rc(inner.b.x-Px(46),inner.c().y-Px(13),inner.b.x,inner.c().y+Px(13)),v);
        if(cx.released&&cx.IsActive(id)&&cx.Hover(r)&&!cx.scrolling) v=!(old!=0);
        if(v!=(old!=0))b.Set(v);
    } else if(b.kind==ControlKind::Integer&&std::strcmp(b.key,"AimPart")==0){
        paint::TextV(dl,cx.fUi,Fs(14),{inner.a.x,inner.a.y+Px(7)},cx.C(cx.sk.text2),b.label);
        int v=std::clamp((int)std::lround(old),0,4);const char* parts[]={"头部","颈部","胸部","腹部","骨盆"};
        Segment(cx,id,Rc(inner.a.x,inner.a.y+Px(28),inner.b.x,inner.b.y),v,parts,5);if(v!=(int)std::lround(old))b.Set(v);
    } else if(b.kind==ControlKind::Rate){
        paint::TextV(dl,cx.fUi,Fs(14),{inner.a.x,inner.a.y+Px(8)},cx.C(cx.sk.text2),b.label);
        int v=old<75?0:old<105?1:2;const char* rates[]={"60 Hz","90 Hz","120 Hz"};
        Segment(cx,id,Rc(inner.a.x,inner.a.y+Px(28),inner.b.x,inner.b.y),v,rates,3);if(60+30*v!=old)b.Set(60+30*v);
    } else if(b.kind==ControlKind::Color){
        paint::TextV(dl,cx.fUi,Fs(14),{inner.a.x,inner.a.y+Px(7)},cx.C(cx.sk.text2),b.label);
        if(r.a.y<L(0,133,0,0).a.y || r.b.y>L(0,H-46,0,0).a.y) return;
        ImGui::PushID(index);ImGui::SetCursorScreenPos({inner.a.x,inner.a.y+Px(25)});ImGui::SetNextItemWidth(inner.w());
        ImVec4 col=ImGui::ColorConvertU32ToFloat4((ImU32)old);
        if(ImGui::ColorEdit4("##color",&col.x,ImGuiColorEditFlags_NoInputs|ImGuiColorEditFlags_AlphaBar|ImGuiColorEditFlags_AlphaPreviewHalf))b.Set(ImGui::ColorConvertFloat4ToU32(col));
        ImGui::PopID();
    } else {
        float v=(float)old;Slider(cx,id,Rc(inner.a.x,inner.a.y,inner.b.x,inner.a.y+Px(24)),Rc(inner.a.x,inner.b.y-Px(12),inner.b.x,inner.b.y-Px(8)),v,b.minimum,b.maximum,b.label,"",b.kind==ControlKind::Integer?0:2);
        if((double)v!=old)b.Set(v);
    }
}
void Shell::DrawAimPreview(const Binding* bindings,size_t count){
    int selected=0;for(size_t i=0;i<count;++i)if(std::strcmp(bindings[i].key,"AimPart")==0){selected=std::clamp((int)std::lround(bindings[i].Get()),0,4);break;}
    const char* names[]={"头部","颈部","胸部","腹部","骨盆"};auto* dl=cx.dl;
    Rc panel=L(W-278,133,W-20,H-46);paint::Fill(dl,panel.a,panel.b,Px(14),Fade(cx.C(cx.sk.field0),.82f));paint::Stroke(dl,panel.a,panel.b,Px(14),cx.C(cx.sk.fieldStroke),Px(.8f));
    paint::TextC(dl,cx.fUi,Fs(15),{panel.c().x,panel.a.y+Px(27)},cx.C(cx.sk.text),"瞄准部位");
    paint::TextC(dl,cx.fUi,Fs(11),{panel.c().x,panel.a.y+Px(50)},cx.C(cx.sk.text3),names[selected]);
    Rc body(panel.a.x+Px(32),panel.a.y+Px(68),panel.b.x-Px(32),panel.b.y-Px(22));
    const ImU32 line=Fade(cx.C(cx.sk.text2),.88f);const float stroke=Px(3.2f);const ImVec2 head=AimPreviewDot(body,0),neck=AimPreviewDot(body,1),chest=AimPreviewDot(body,2),abdomen=AimPreviewDot(body,3),pelvis=AimPreviewDot(body,4);
    dl->AddCircle(head,Px(24),line,32,stroke);dl->AddLine({neck.x,head.y+Px(24)},neck,line,stroke);dl->AddLine(neck,pelvis,line,stroke);
    const float shoulder=body.w()*.24f,hip=body.w()*.14f;const ImVec2 shoulderL{chest.x-shoulder,chest.y-Px(5)},shoulderR{chest.x+shoulder,chest.y-Px(5)},hipL{pelvis.x-hip,pelvis.y},hipR{pelvis.x+hip,pelvis.y};
    dl->AddLine(shoulderL,shoulderR,line,stroke);dl->AddLine(shoulderL,{body.a.x+Px(8),abdomen.y+Px(30)},line,stroke);dl->AddLine(shoulderR,{body.b.x-Px(8),abdomen.y+Px(30)},line,stroke);
    dl->AddLine(hipL,{body.a.x+body.w()*.28f,body.b.y},line,stroke);dl->AddLine(hipR,{body.a.x+body.w()*.72f,body.b.y},line,stroke);
    dl->AddCircleFilled(AimPreviewDot(body,selected),Px(8.5f),IM_COL32(255,48,72,255),24);dl->AddCircle(AimPreviewDot(body,selected),Px(13),IM_COL32(255,162,174,210),24,Px(2));
}
void Shell::DrawControls(){
    auto* dl=cx.dl;Label(204,83,pages[page],24);paint::TextTracked(dl,cx.fCaps,Fs(9),L(274,98,0,0).a,cx.C(cx.sk.text3),subtitles[page],Px(1.4f));
    float top=133;
    const bool aimPage=page==4;const float controlRight=aimPage?W-292:W-20;
    Rc clip=L(198,top,controlRight,H-46);const bool popup=ImGui::IsPopupOpen(nullptr,ImGuiPopupFlags_AnyPopupId);size_t count;const Binding* bindings=Bindings(count);
    std::vector<int> selected;for(size_t i=0;i<count;++i)if(bindings[i].page==page)selected.push_back((int)i);
    const int columns=W<850?1:2;
    const float gap=14,colWidth=(controlRight-204-gap*(columns-1))/columns;const float row=page==1||page==3||page==4?98:70;
    const float content=((selected.size()+columns-1)/columns)*row;const float maxScroll=std::max(0.f,content-(H-top-52));
    if(!popup&&clip.Has(cx.mouse)){
        scroll[page]-=ImGui::GetIO().MouseWheel*42;
        if(cx.down&&!cx.pressed&&pressAt.x>=clip.a.x&&pressAt.x<=clip.b.x&&pressAt.y>=clip.a.y&&pressAt.y<=clip.b.y){
            const float dx=cx.mouse.x-pressAt.x,dy=cx.mouse.y-pressAt.y;
            const bool ownedSlider=cx.activeId>=40 && ((cx.activeId-40)/3)<(int)count && bindings[(cx.activeId-40)/3].kind!=ControlKind::Toggle;
            // ImGui claims the window's MoveId even for a NoMove background tap.
            const bool nativeWidgetActive=ImGui::IsAnyItemActive() && ImGui::GetActiveID()!=ImGui::GetCurrentWindow()->MoveId;
            if(!ownedSlider&&!nativeWidgetActive&&(dragging||(std::abs(dy)>Px(9)&&std::abs(dy)>std::abs(dx)*1.2f))){
                dragging=true;cx.scrolling=true;cx.activeId=-1;scroll[page]-=ImGui::GetIO().MouseDelta.y/scale;
            }
        }
    }
    scroll[page]=std::clamp(scroll[page],0.f,maxScroll);
    dl->PushClipRect(clip.a,clip.b,true);
    const bool inter=cx.interactive;cx.interactive=inter&&!popup&&clip.Has(cx.mouse)&&!dragging;
    for(size_t n=0;n<selected.size();++n){float x=204+(n%columns)*(colWidth+gap),y=top+(n/columns)*row-scroll[page];Rc r=L(x,y,x+colWidth,y+row-12);
        if(r.b.y>=clip.a.y&&r.a.y<=clip.b.y)DrawBinding(bindings[selected[n]],selected[n],r);}
    cx.interactive=inter;dl->PopClipRect();
    if(aimPage)DrawAimPreview(bindings,count);
    if(maxScroll>0){float h=clip.h()*clip.h()/(content*scale),y=clip.a.y+(clip.h()-h)*scroll[page]/maxScroll;dl->AddRectFilled({clip.b.x-Px(3),y},{clip.b.x,y+h},Fade(cx.C(cx.sk.accent),.5f),Px(2));}
}
void Shell::Draw(ImDrawList* dl,float dt,bool interactive){
    if(!interactive)ResetInput();
    cx.dl=dl;cx.sk=ThemeAt(kYaeTheme).skin;cx.dt=std::clamp(dt,0.f,.05f);t+=cx.dt;cx.t=t;cx.mouse=interactive?ImGui::GetIO().MousePos:ImVec2(-FLT_MAX,-FLT_MAX);cx.down=interactive&&ImGui::IsMouseDown(0);cx.pressed=interactive&&ImGui::IsMouseClicked(0);cx.released=interactive&&ImGui::IsMouseReleased(0);cx.hotId=-1;closed=false;hits.clear();
    if(cx.pressed){cx.activeId=-1;cx.scrolling=false;pressAt=cx.mouse;dragging=false;}
    cx.interactive=interactive&&!ImGui::IsPopupOpen(nullptr,ImGuiPopupFlags_AnyPopupId);
    ImGui::PushStyleVar(ImGuiStyleVar_DisabledAlpha,1.f);
    ImGui::BeginDisabled(!interactive);
    DrawChrome();DrawSidebar();DrawControls();
    ImGui::EndDisabled();ImGui::PopStyleVar();
    if(cx.released){cx.activeId=-1;cx.scrolling=false;dragging=false;}
}
}
