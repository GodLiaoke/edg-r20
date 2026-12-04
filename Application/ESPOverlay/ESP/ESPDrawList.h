//
//  ESPDrawList.h
//  EDG / ESPOverlay
//
//  双模式绘制列表。
//
//  越狱模式：包住真正的 ImDrawList，所有调用原样转给 ImGui（行为完全不变）。
//  免越狱模式：m_native == nullptr，改转给 JFHost 的图元列表
//              （SpringBoard CAContext 那套，不需要 fork 子进程）。
//
//  这样 DrawESP.mm 里三十多处 drawList->AddXxx(...) 一行都不用改，
//  只要把函数参数的静态类型从 ImDrawList* 换成 ESPDrawList*。
//
#pragma once

#include "imgui.h"

#include <CoreGraphics/CoreGraphics.h>

extern "C" {
// JFHost 的图元接口（Aurorion 的宿主渲染层）。
// 用法：jfHostBegin() → 若干图元 → jfHostCommit()
void     jfHostBegin(void);
void     jfHostFillRect(CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, uint32_t abgr);
void     jfHostStrokeRect(CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, uint32_t abgr, CGFloat w);
void     jfHostStrokeLine(CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, uint32_t abgr, CGFloat w);
void     jfHostText(const char *utf8, CGFloat x, CGFloat y, CGFloat size,
                    uint32_t abgr, uint32_t shadowABGR, BOOL center);
void     jfHostPoly(const CGPoint *pts, int n, uint32_t abgr, BOOL fill, CGFloat w);
void     jfHostPolyline(const CGPoint *pts, int n, uint32_t abgr, CGFloat w);
void     jfHostCommit(void);

// 宿主渲染是否已就绪（窗口 + CAContext 都注册好了）
BOOL     jfHostReady(void);
// 宿主画布尺寸（点）。免越狱模式下用它代替 ImGui 的 DisplaySize。
CGFloat  jfHostWidth(void);
CGFloat  jfHostHeight(void);
}

class ESPDrawList {
public:
    explicit ESPDrawList(ImDrawList *native = nullptr) : m_native(native) {}

    bool nativeMode() const { return m_native != nullptr; }

    void AddLine(const ImVec2 &a, const ImVec2 &b, ImU32 col, float thickness = 1.0f) {
        if (m_native) { m_native->AddLine(a, b, col, thickness); return; }
        jfHostStrokeLine(a.x, a.y, b.x, b.y, (uint32_t)col, thickness);
    }

    void AddRect(const ImVec2 &a, const ImVec2 &b, ImU32 col,
                 float rounding = 0.0f, ImDrawFlags flags = 0, float thickness = 1.0f) {
        if (m_native) { m_native->AddRect(a, b, col, rounding, flags, thickness); return; }
        (void)rounding; (void)flags;
        jfHostStrokeRect(a.x, a.y, b.x, b.y, (uint32_t)col, thickness);
    }

    void AddRectFilled(const ImVec2 &a, const ImVec2 &b, ImU32 col,
                       float rounding = 0.0f, ImDrawFlags flags = 0) {
        if (m_native) { m_native->AddRectFilled(a, b, col, rounding, flags); return; }
        (void)rounding; (void)flags;
        jfHostFillRect(a.x, a.y, b.x, b.y, (uint32_t)col);
    }

    void AddText(const ImVec2 &pos, ImU32 col, const char *text) {
        if (m_native) { m_native->AddText(pos, col, text); return; }
        jfHostText(text, pos.x, pos.y, 13.0f, (uint32_t)col, 0, NO);
    }

    void AddText(ImFont *font, float font_size, const ImVec2 &pos, ImU32 col, const char *text) {
        if (m_native) { m_native->AddText(font, font_size, pos, col, text); return; }
        (void)font;
        jfHostText(text, pos.x, pos.y, font_size, (uint32_t)col, 0, NO);
    }

    void AddTriangle(const ImVec2 &a, const ImVec2 &b, const ImVec2 &c,
                     ImU32 col, float thickness = 1.0f) {
        if (m_native) { m_native->AddTriangle(a, b, c, col, thickness); return; }
        const CGPoint pts[3] = {{a.x, a.y}, {b.x, b.y}, {c.x, c.y}};
        jfHostPolyline(pts, 3, (uint32_t)col, thickness);
    }

    void AddTriangleFilled(const ImVec2 &a, const ImVec2 &b, const ImVec2 &c, ImU32 col) {
        if (m_native) { m_native->AddTriangleFilled(a, b, c, col); return; }
        const CGPoint pts[3] = {{a.x, a.y}, {b.x, b.y}, {c.x, c.y}};
        jfHostPoly(pts, 3, (uint32_t)col, YES, 1.0f);
    }

    /// 少数调用点会读 VtxBuffer 判断"这一帧画没画东西"。
    /// 免越狱模式下没有顶点缓冲，用 0 表示（上层按"无内容"处理即可）。
    size_t VertexCount() const {
        if (m_native) return m_native->VtxBuffer.Size;
        return 0;
    }

private:
    ImDrawList *m_native;
};
