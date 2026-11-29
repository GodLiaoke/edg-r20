#pragma once

#include "imgui.h"
#include <algorithm>
#include <cmath>

namespace hudmenu {

inline float Clamp01(float value) {
    return std::clamp(value, 0.0f, 1.0f);
}

inline float SmoothStep(float value) {
    value = Clamp01(value);
    return value * value * (3.0f - 2.0f * value);
}

struct Transition {
    static constexpr float Duration = 0.38f;
    float value = 0.0f;
    bool targetOpen = false;

    void SetOpen(bool open) { targetOpen = open; }
    bool Tick(float deltaTime) {
        const float step = (std::isfinite(deltaTime)?std::clamp(deltaTime,0.0f,0.25f):0.0f) / Duration;
        value = targetOpen ? std::min(1.0f, value + step)
                           : std::max(0.0f, value - step);
        return Visible();
    }
    bool Visible() const { return targetOpen || value > 0.0001f; }
    bool Interactive() const { return targetOpen && value >= 0.9999f; }
    float Amount() const { return SmoothStep(value); }
};

struct TransformedPoint {
    ImVec2 position;
    float alpha;
};

// A tapered vertical collapse modeled after the macOS minimize gesture. The
// upper edge reaches the stats anchor first while the lower edge trails behind.
inline TransformedPoint TransformPoint(ImVec2 point,
                                       ImVec2 boundsMin,
                                       ImVec2 boundsMax,
                                       ImVec2 target,
                                       float amount) {
    const float p = Clamp01(amount);
    const float height = std::max(1.0f, boundsMax.y - boundsMin.y);
    const float vertical = Clamp01((point.y - boundsMin.y) / height);
    const ImVec2 center((boundsMin.x + boundsMax.x) * 0.5f,
                        (boundsMin.y + boundsMax.y) * 0.5f);
    const float funnel = SmoothStep(1.0f - vertical);
    const float taper = 1.0f - 0.96f * SmoothStep((1.0f-p)/0.6f) * funnel;
    const float bend = 1.0f - 0.80f * SmoothStep((1.0f-p)/0.65f) * funnel;
    const float width = p * taper;
    const float spine = p * bend;
    return {{target.x + (center.x - target.x) * spine +
                         (point.x - center.x) * width,
             target.y + (point.y - target.y) * p},
            Clamp01(p * 5.0f)};
}

inline ImU32 FadeColor(ImU32 color, float alpha) {
    const unsigned int sourceAlpha = (color >> IM_COL32_A_SHIFT) & 0xffU;
    const unsigned int outputAlpha =
        (unsigned int)std::lround(sourceAlpha * Clamp01(alpha));
    return (color & ~(0xffU << IM_COL32_A_SHIFT)) |
           (outputAlpha << IM_COL32_A_SHIFT);
}

namespace detail {
inline ImDrawVert Interpolate(const ImDrawVert &a, const ImDrawVert &b, float t) {
    ImDrawVert v;
    v.pos = {a.pos.x+(b.pos.x-a.pos.x)*t,a.pos.y+(b.pos.y-a.pos.y)*t};
    v.uv = {a.uv.x+(b.uv.x-a.uv.x)*t,a.uv.y+(b.uv.y-a.uv.y)*t};
    v.col = 0;
    for (int shift=0;shift<32;shift+=8) {
        const float from=(a.col>>shift)&255, to=(b.col>>shift)&255;
        v.col |= (ImU32)std::lround(from+(to-from)*t)<<shift;
    }
    return v;
}
// A triangle clipped to a rectangle and a horizontal strip has at most 9 points.
struct Polygon { ImDrawVert v[12]; int count=0; };
inline Polygon Clip(const Polygon &input, int axis, float edge, bool keepAbove) {
    Polygon output;
    if (!input.count) return output;
    auto coordinate=[axis](const ImDrawVert &v){return axis ? v.pos.y : v.pos.x;};
    ImDrawVert previous=input.v[input.count-1];
    float previousDistance=coordinate(previous)-edge;
    bool previousInside=keepAbove ? previousDistance>=0 : previousDistance<=0;
    for (int i=0;i<input.count;++i) {
        const ImDrawVert current=input.v[i];
        const float distance=coordinate(current)-edge;
        const bool inside=keepAbove ? distance>=0 : distance<=0;
        if (inside!=previousInside) {
            IM_ASSERT(output.count<12);
            output.v[output.count++]=Interpolate(previous,current,
                previousDistance/(previousDistance-distance));
        }
        if (inside) { IM_ASSERT(output.count<12); output.v[output.count++]=current; }
        previous=current;previousDistance=distance;previousInside=inside;
    }
    return output;
}
struct Mesh { ImVector<ImDrawVert> vertices; ImVector<ImDrawIdx> indices; ImVector<ImDrawCmd> commands; };
} // namespace detail

inline void TransformDrawList(ImDrawList *list,
                              int vertexStart,
                              int commandStart,
                              ImVec2 boundsMin,
                              ImVec2 boundsMax,
                              ImVec2 target,
                              float amount,
                              ImVec2 displaySize) {
    if (!list || amount>=1.0f || commandStart>=list->CmdBuffer.Size) return;
    IM_ASSERT(vertexStart>=0 && commandStart>=0);
    IM_ASSERT(list->Flags & ImDrawFlags_UseVtxOffset);
    // Reuse allocations. Only the menu is remeshed, only while transitioning.
    // Clip before warping: a curved scissor cannot be represented by ClipRect.
    static thread_local detail::Mesh mesh;
    mesh.vertices.resize(0);mesh.indices.resize(0);mesh.commands.resize(0);
    for (int i=0;i<vertexStart;++i) mesh.vertices.push_back(list->VtxBuffer[i]);
    for (unsigned i=0;i<list->CmdBuffer[commandStart].IdxOffset;++i) mesh.indices.push_back(list->IdxBuffer[i]);
    for (int i=0;i<commandStart;++i) mesh.commands.push_back(list->CmdBuffer[i]);
    const float bandHeight=std::max(1.0f,(boundsMax.y-boundsMin.y)/48.0f);
    for (int ci=commandStart;ci<list->CmdBuffer.Size;++ci) {
        const ImDrawCmd &source=list->CmdBuffer[ci];
        ImDrawCmd command=source;
        command.IdxOffset=mesh.indices.Size;command.VtxOffset=mesh.vertices.Size;
        command.ElemCount=0;command.ClipRect={0,0,displaySize.x,displaySize.y};
        mesh.commands.push_back(command);
        if (source.UserCallback) continue;
        const ImVec4 clip=source.ClipRect;
        for (unsigned i=0;i+2<source.ElemCount;i+=3) {
            detail::Polygon polygon;
            polygon.count=3;
            for (int v=0;v<3;++v)
                polygon.v[v]=list->VtxBuffer[source.VtxOffset+list->IdxBuffer[source.IdxOffset+i+v]];
            polygon=detail::Clip(polygon,0,clip.x,true);
            polygon=detail::Clip(polygon,0,clip.z,false);
            polygon=detail::Clip(polygon,1,clip.y,true);
            polygon=detail::Clip(polygon,1,clip.w,false);
            if (polygon.count<3) continue;
            float low=polygon.v[0].pos.y,high=low;
            for (int v=1;v<polygon.count;++v) { low=std::min(low,polygon.v[v].pos.y);high=std::max(high,polygon.v[v].pos.y); }
            const int first=(int)std::floor((low-boundsMin.y)/bandHeight);
            const int last=(int)std::floor((high-boundsMin.y)/bandHeight);
            for (int band=first;band<=last;++band) {
                auto strip=detail::Clip(polygon,1,boundsMin.y+band*bandHeight,true);
                strip=detail::Clip(strip,1,boundsMin.y+(band+1)*bandHeight,false);
                if (strip.count<3) continue;
                if (mesh.vertices.Size-mesh.commands.back().VtxOffset+strip.count>60000) {
                    command.IdxOffset=mesh.indices.Size;command.VtxOffset=mesh.vertices.Size;
                    mesh.commands.push_back(command);
                }
                const unsigned start=mesh.vertices.Size-mesh.commands.back().VtxOffset;
                for (int v=0;v<strip.count;++v) {
                    auto vertex=strip.v[v];
                    auto transformed=TransformPoint(vertex.pos,boundsMin,boundsMax,target,amount);
                    vertex.pos=transformed.position;vertex.col=FadeColor(vertex.col,transformed.alpha);
                    mesh.vertices.push_back(vertex);
                }
                for (int v=1;v+1<strip.count;++v) {
                    mesh.indices.push_back((ImDrawIdx)start);
                    mesh.indices.push_back((ImDrawIdx)(start+v));
                    mesh.indices.push_back((ImDrawIdx)(start+v+1));
                    mesh.commands.back().ElemCount+=3;
                }
            }
        }
    }
    list->VtxBuffer.swap(mesh.vertices);list->IdxBuffer.swap(mesh.indices);list->CmdBuffer.swap(mesh.commands);
    list->_CmdHeader.VtxOffset=list->CmdBuffer.back().VtxOffset;
    list->_VtxCurrentIdx=list->VtxBuffer.Size-list->_CmdHeader.VtxOffset;
    list->_VtxWritePtr=list->VtxBuffer.Data+list->VtxBuffer.Size;
    list->_IdxWritePtr=list->IdxBuffer.Data+list->IdxBuffer.Size;
}

} // namespace hudmenu
