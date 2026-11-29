#pragma once
#include "imgui_internal.h"
#include <cstdint>

namespace hudlive {
inline ImFontConfig FontConfig() {
    ImFontConfig c;
    c.FontDataOwnedByAtlas=false;
    c.OversampleH=c.OversampleV=1;
    c.PixelSnapH=true;
    c.SizePixels=30.f;
    c.EllipsisChar=(ImWchar)0x0085;
    c.GlyphOffset.y=1.f;
    return c;
}
inline void Discard(ImDrawList *list) {
    // Restore the native background-list state after a failed read. Later HUD
    // panels in this frame can still draw; no geometry survives from the target.
    list->_ResetForNewFrame();
    list->_SetPixelDensity(ImGui::GetIO().DisplayFramebufferScale.x);
    list->PushTexture(ImGui::GetIO().Fonts->TexRef);
    const auto *viewport=ImGui::GetMainViewport();
    list->PushClipRect(viewport->Pos,
        ImVec2(viewport->Pos.x+viewport->Size.x,viewport->Pos.y+viewport->Size.y),false);
}
template<class Generation, class ReadAndDraw>
bool Draw(Generation generation, ReadAndDraw build) {
    ImDrawList *list=ImGui::GetBackgroundDrawList();
    const uint64_t before=generation();
    const bool valid=build(list);
    if (!valid || generation()!=before) { Discard(list); return false; }
    return true;
}
}
