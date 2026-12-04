#import "DrawGameView.h"
#import <AVFoundation/AVFoundation.h>
#import <notify.h>
#include "imgui.h"
#include "HUDRecovery.h"
#include "ESPDiagnostics.h"
#include "imgui_internal.h"
#import "imgui_impl_metal.h"
#include "DrawESP.h"
#include "../Kernel/DSMemory.h"
#include "../ESPFeatureSettings.h"
#include "../DeltaForceContainerTable.h"
#import "ImFont.h"
#include "HUDLiveFrame.h"
#include "HUDMenuTransition.h"
#include "HUDFrameRate.h"
#import "HUDTouchBridge.h"
#include <memory>
#include "HanaBi/ui/shell.h"
#import "HanaBi/gfx/backdrop.h"
static std::unique_ptr<hb::Shell> gHanaBiMenu;
static ImFont *gHanaBiFont = nullptr;
static ImFont *gHanaBiDisplayFont = nullptr;
#include "Protection/ProtectedStrings.h"

#include <algorithm>
#include <atomic>
#include <cfloat>
#include <cmath>
#include <cstdio>
#include <cstdint>
#include <deque>
#include <memory>
#include <mutex>
#include <array>
#include <vector>

#define EspStatsNotification SJZ_NSSTR("com.df.runtime.surface.stats")

void try_init(void);
extern uintptr_t libbase;

struct HUDImGuiTouchSample {
    float normalizedX;
    float normalizedY;
    bool touching;
    int pointerId;
    int orientation;
    uint64_t generation;
};

static std::mutex gHUDImGuiTouchMutex;
static std::deque<HUDImGuiTouchSample> gHUDImGuiTouchQueue;
static int gHUDImGuiActivePointer = 0;
static std::atomic_bool gHUDImGuiResetPending{false};
static std::atomic_uint_fast64_t gHUDImGuiTouchGeneration{1};
static std::atomic_bool gHUDReadinessCompletionInFlight{false};
static hudrecovery::Recovery gHUDRecovery;
static bool gHUDMenuOpen = false;
static hudmenu::Transition gHUDMenuTransition;
static std::atomic_int gHUDMenuRequest{0};
extern "C" void HUDOpenMenu(void) { gHUDMenuRequest.store(1, std::memory_order_release); }
extern "C" void HUDCloseMenu(void) { gHUDMenuRequest.store(2, std::memory_order_release); }
static ImVec2 gHUDMenuPosition(0.0f, 0.0f);
static ImVec2 gHUDMenuSize(0.0f, 0.0f);
static ImVec2 gHUDMenuLastDisplaySize(0.0f, 0.0f);
static bool gHUDMenuPositionInitialized = false;

static const char *kHUDRuntimeReadyState = "com.df.runtime.node.ready";
static const char *kHUDDSReadyState = "com.df.runtime.node.ds-ready";
static const char *kHUDRenderReadyState = "com.df.runtime.node.render-ready";
static const char *kHUDVisibleState = "com.df.runtime.surface.visible-state";

static uint64_t HUDGetRuntimeState(const char *name) {
    int token = 0;
    uint64_t state = 0;
    if (notify_register_check(name, &token) != NOTIFY_STATUS_OK) return 0;
    notify_get_state(token, &state);
    notify_cancel(token);
    return state;
}

static void HUDSetRuntimeState(const char *name, uint64_t state) {
    int token = 0;
    if (notify_register_check(name, &token) != NOTIFY_STATUS_OK) return;
    notify_set_state(token, state);
    notify_post(name);
    notify_cancel(token);
}

static void HUDPublishReadyAfterFrame(id<MTLCommandBuffer> commandBuffer) {
    if (!commandBuffer || !DSMemoryIsReady() ||
        HUDGetRuntimeState(kHUDRuntimeReadyState) == 1) return;
    bool expected = false;
    if (!gHUDReadinessCompletionInFlight.compare_exchange_strong(
            expected, true, std::memory_order_acq_rel)) {
        return;
    }
    [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> completed) {
        const BOOL frameCompleted =
            completed.status == MTLCommandBufferStatusCompleted;
        const BOOL dsReady = DSMemoryIsReady() &&
            HUDGetRuntimeState(kHUDDSReadyState) == 1;
        const BOOL windowVisible = HUDGetRuntimeState(kHUDVisibleState) == 1;
        if (frameCompleted && dsReady && windowVisible) {
            HUDSetRuntimeState(kHUDRenderReadyState, 1);
            HUDSetRuntimeState(kHUDRuntimeReadyState, 1);
        }
        gHUDReadinessCompletionInFlight.store(false, std::memory_order_release);
    }];
}

enum HUDLandscapeTouchMapping {
    HUDLandscapeTouchMappingUnknown = 0,
    HUDLandscapeTouchMappingNormal,
    HUDLandscapeTouchMappingFlipped,
};

static HUDLandscapeTouchMapping gHUDLandscapeLeftTouchMapping =
    HUDLandscapeTouchMappingUnknown;
static HUDLandscapeTouchMapping gHUDLandscapeRightTouchMapping =
    HUDLandscapeTouchMappingUnknown;
static int gHUDLastDrainedTouchOrientation = UIInterfaceOrientationUnknown;

static inline bool HUDIsValidTouchOrientation(int orientation) {
    switch ((UIInterfaceOrientation)orientation) {
        case UIInterfaceOrientationPortrait:
        case UIInterfaceOrientationPortraitUpsideDown:
        case UIInterfaceOrientationLandscapeLeft:
        case UIInterfaceOrientationLandscapeRight:
            return true;
        default:
            return false;
    }
}

extern "C" void HUDImGuiSubmitTouch(float normalizedX,
                                      float normalizedY,
                                      bool touching,
                                      int pointerId,
                                      int orientation) {
    if (!std::isfinite(normalizedX) || !std::isfinite(normalizedY)) return;

    normalizedX = std::max(0.0f, std::min(normalizedX, 1.0f));
    normalizedY = std::max(0.0f, std::min(normalizedY, 1.0f));
    pointerId = std::max(pointerId, 1);
    if (!HUDIsValidTouchOrientation(orientation)) {
        orientation = UIInterfaceOrientationPortrait;
    }

    std::lock_guard<std::mutex> lock(gHUDImGuiTouchMutex);
    const uint64_t generation =
        gHUDImGuiTouchGeneration.load(std::memory_order_relaxed);
    if (touching) {
        if (gHUDImGuiActivePointer != 0 &&
            gHUDImGuiActivePointer != pointerId) {
            gHUDImGuiTouchQueue.push_back({normalizedX,
                                           normalizedY,
                                           false,
                                           gHUDImGuiActivePointer,
                                           orientation,
                                           generation});
        }
        gHUDImGuiActivePointer = pointerId;
    } else {
        if (gHUDImGuiActivePointer == 0) return;
        pointerId = gHUDImGuiActivePointer;
        gHUDImGuiActivePointer = 0;
    }

    if (gHUDImGuiTouchQueue.size() >= 128) {
        gHUDImGuiTouchQueue.pop_front();
    }
    gHUDImGuiTouchQueue.push_back({normalizedX,
                                   normalizedY,
                                   touching,
                                   pointerId,
                                   orientation,
                                   generation});
}

extern "C" void HUDImGuiResetTouch(void) {
    {
        std::lock_guard<std::mutex> lock(gHUDImGuiTouchMutex);
        gHUDImGuiTouchQueue.clear();
        gHUDImGuiActivePointer = 0;
        gHUDImGuiTouchGeneration.fetch_add(1, std::memory_order_release);
    }
    gHUDImGuiResetPending.store(true, std::memory_order_release);
}

static ImVec2 HUDImGuiPointForSample(const HUDImGuiTouchSample &sample,
                                     const ImVec2 &displaySize,
                                     bool flippedLandscape = false) {
    const float x = sample.normalizedX;
    const float y = sample.normalizedY;
    switch ((UIInterfaceOrientation)sample.orientation) {
        case UIInterfaceOrientationLandscapeLeft:
            return flippedLandscape
                ? ImVec2(y * displaySize.x, (1.0f - x) * displaySize.y)
                : ImVec2((1.0f - y) * displaySize.x, x * displaySize.y);
        case UIInterfaceOrientationLandscapeRight:
            return flippedLandscape
                ? ImVec2((1.0f - y) * displaySize.x, x * displaySize.y)
                : ImVec2(y * displaySize.x, (1.0f - x) * displaySize.y);
        case UIInterfaceOrientationPortraitUpsideDown:
            return ImVec2((1.0f - x) * displaySize.x,
                          (1.0f - y) * displaySize.y);
        case UIInterfaceOrientationPortrait:
        default:
            return ImVec2(x * displaySize.x, y * displaySize.y);
    }
}

static bool HUDImGuiPointHitsMenu(const ImVec2 &point) {
    if (!gHUDMenuTransition.Interactive() || !gHUDMenuPositionInitialized) return false;
    return point.x >= gHUDMenuPosition.x &&
           point.y >= gHUDMenuPosition.y &&
           point.x <= gHUDMenuPosition.x + gHUDMenuSize.x &&
           point.y <= gHUDMenuPosition.y + gHUDMenuSize.y;
}

static HUDLandscapeTouchMapping *HUDLandscapeMappingForOrientation(int orientation) {
    switch ((UIInterfaceOrientation)orientation) {
        case UIInterfaceOrientationLandscapeLeft:
            return &gHUDLandscapeLeftTouchMapping;
        case UIInterfaceOrientationLandscapeRight:
            return &gHUDLandscapeRightTouchMapping;
        default:
            return nullptr;
    }
}

static void HUDImGuiDrainTouchInput(ImGuiIO &io) {
    static bool pointerDown = false;
    std::deque<HUDImGuiTouchSample> pending;
    {
        std::lock_guard<std::mutex> lock(gHUDImGuiTouchMutex);
        pending.swap(gHUDImGuiTouchQueue);
    }

    if (gHUDImGuiResetPending.exchange(false, std::memory_order_acq_rel)) {
        pointerDown = false;
        gHUDLandscapeLeftTouchMapping = HUDLandscapeTouchMappingUnknown;
        gHUDLandscapeRightTouchMapping = HUDLandscapeTouchMappingUnknown;
        gHUDLastDrainedTouchOrientation = UIInterfaceOrientationUnknown;
        io.ClearEventsQueue();
        io.ClearInputMouse();
        io.AddMouseSourceEvent(ImGuiMouseSource_TouchScreen);
        io.AddMouseButtonEvent(ImGuiMouseButton_Left, false);
        io.AddMousePosEvent(-FLT_MAX, -FLT_MAX);
    }

    if (!gHUDMenuTransition.Interactive()) {
        pointerDown=false;
        io.ClearEventsQueue();
        io.ClearInputMouse();
        return;
    }

    const uint64_t currentTouchGeneration =
        gHUDImGuiTouchGeneration.load(std::memory_order_acquire);
    for (const HUDImGuiTouchSample &sample : pending) {
        if (sample.generation != currentTouchGeneration) {
            continue;
        }
        if (sample.orientation != gHUDLastDrainedTouchOrientation) {
            if (pointerDown) {
                io.AddMouseSourceEvent(ImGuiMouseSource_TouchScreen);
                io.AddMouseButtonEvent(ImGuiMouseButton_Left, false);
                pointerDown = false;
            }
            HUDLandscapeTouchMapping *newOrientationMapping =
                HUDLandscapeMappingForOrientation(sample.orientation);
            if (newOrientationMapping) {
                *newOrientationMapping = HUDLandscapeTouchMappingUnknown;
            }
            gHUDLastDrainedTouchOrientation = sample.orientation;
        }

        HUDLandscapeTouchMapping *mapping =
            HUDLandscapeMappingForOrientation(sample.orientation);
        if (mapping && *mapping == HUDLandscapeTouchMappingUnknown && sample.touching) {
            const ImVec2 normalPoint = HUDImGuiPointForSample(sample,
                                                              io.DisplaySize,
                                                              false);
            const ImVec2 flippedPoint = HUDImGuiPointForSample(sample,
                                                               io.DisplaySize,
                                                               true);
            const bool normalHitsHUD = HUDImGuiPointHitsMenu(normalPoint);
            const bool flippedHitsHUD = HUDImGuiPointHitsMenu(flippedPoint);
            if (normalHitsHUD != flippedHitsHUD) {
                *mapping = normalHitsHUD
                    ? HUDLandscapeTouchMappingNormal
                    : HUDLandscapeTouchMappingFlipped;
            }
        }

        const bool useFlippedMapping =
            mapping && *mapping == HUDLandscapeTouchMappingFlipped;
        const ImVec2 point = HUDImGuiPointForSample(sample,
                                                    io.DisplaySize,
                                                    useFlippedMapping);
        io.AddMouseSourceEvent(ImGuiMouseSource_TouchScreen);
        io.AddMousePosEvent(point.x, point.y);
        io.AddMouseButtonEvent(ImGuiMouseButton_Left, sample.touching);
        pointerDown = sample.touching;
    }
}

static void HUDApplyImGuiStyle(void) {
    ImGuiStyle &style = ImGui::GetStyle();
    style.WindowPadding = ImVec2(18.0f, 16.0f);
    style.FramePadding = ImVec2(13.0f, 9.0f);
    style.ItemSpacing = ImVec2(12.0f, 10.0f);
    style.ItemInnerSpacing = ImVec2(9.0f, 7.0f);
    style.WindowRounding = 7.0f;
    style.ChildRounding = 5.0f;
    style.FrameRounding = 4.0f;
    style.PopupRounding = 5.0f;
    style.TabRounding = 4.0f;
    style.ScrollbarRounding = 4.0f;
    style.GrabRounding = 4.0f;
    style.WindowBorderSize = 1.0f;
    style.ChildBorderSize = 1.0f;
    style.FrameBorderSize = 1.0f;

    ImVec4 *colors = style.Colors;
    colors[ImGuiCol_Text] = ImVec4(0.20f, 0.19f, 0.21f, 1.00f);
    colors[ImGuiCol_TextDisabled] = ImVec4(0.52f, 0.47f, 0.50f, 1.00f);
    colors[ImGuiCol_WindowBg] = ImVec4(0.985f, 0.955f, 0.970f, 0.995f);
    colors[ImGuiCol_ChildBg] = ImVec4(0.997f, 0.992f, 0.995f, 1.00f);
    colors[ImGuiCol_Border] = ImVec4(0.91f, 0.75f, 0.82f, 1.00f);
    colors[ImGuiCol_FrameBg] = ImVec4(0.975f, 0.905f, 0.935f, 1.00f);
    colors[ImGuiCol_FrameBgHovered] = ImVec4(0.955f, 0.815f, 0.870f, 1.00f);
    colors[ImGuiCol_FrameBgActive] = ImVec4(0.925f, 0.690f, 0.785f, 1.00f);
    colors[ImGuiCol_CheckMark] = ImVec4(0.91f, 0.25f, 0.53f, 1.00f);
    colors[ImGuiCol_Button] = ImVec4(0.975f, 0.885f, 0.925f, 1.00f);
    colors[ImGuiCol_ButtonHovered] = ImVec4(0.945f, 0.755f, 0.835f, 1.00f);
    colors[ImGuiCol_ButtonActive] = ImVec4(0.905f, 0.610f, 0.735f, 1.00f);
    colors[ImGuiCol_Header] = ImVec4(0.970f, 0.875f, 0.920f, 1.00f);
    colors[ImGuiCol_HeaderHovered] = ImVec4(0.945f, 0.755f, 0.835f, 1.00f);
    colors[ImGuiCol_HeaderActive] = ImVec4(0.905f, 0.620f, 0.745f, 1.00f);
    colors[ImGuiCol_Tab] = ImVec4(0.975f, 0.900f, 0.935f, 1.00f);
    colors[ImGuiCol_TabHovered] = ImVec4(0.945f, 0.755f, 0.835f, 1.00f);
    colors[ImGuiCol_TabSelected] = ImVec4(0.920f, 0.670f, 0.775f, 1.00f);
    colors[ImGuiCol_TabSelectedOverline] = ImVec4(0.91f, 0.25f, 0.53f, 1.00f);
    colors[ImGuiCol_Separator] = ImVec4(0.90f, 0.78f, 0.83f, 1.00f);
    colors[ImGuiCol_ScrollbarBg] = ImVec4(0.965f, 0.925f, 0.945f, 0.85f);
    colors[ImGuiCol_ScrollbarGrab] = ImVec4(0.83f, 0.55f, 0.67f, 0.92f);
    colors[ImGuiCol_ScrollbarGrabHovered] = ImVec4(0.91f, 0.38f, 0.59f, 1.00f);
    colors[ImGuiCol_ScrollbarGrabActive] = ImVec4(0.84f, 0.24f, 0.49f, 1.00f);
}

using HUDBoolSetter = void (*)(bool);

static ImVec2 HUDTopStatsAnchor(const ImVec2 &displaySize) {
    return {displaySize.x*.5f,23.f+ImGui::GetFontSize()*.5f};
}

static void HUDDrawCenteredMenu(const ImVec2 &displaySize, hb::MenuViewport viewport, ImTextureID backdrop) {
    if (!gHUDMenuTransition.Visible() || !gHanaBiMenu) return;
    static hb::MenuViewport lastViewport{};
    gHUDMenuSize = hb::MenuSize(viewport);
    const float scale=gHUDMenuSize.x/1050.f;
    if (!gHUDMenuPositionInitialized || displaySize.x != gHUDMenuLastDisplaySize.x || displaySize.y != gHUDMenuLastDisplaySize.y ||
        viewport.min.x != lastViewport.min.x || viewport.min.y != lastViewport.min.y ||
        viewport.max.x != lastViewport.max.x || viewport.max.y != lastViewport.max.y) {
        gHUDMenuPosition = hb::MenuPosition(viewport,gHUDMenuSize);
        gHUDMenuPositionInitialized = true;
        gHUDMenuLastDisplaySize = displaySize;
        lastViewport = viewport;
        gHanaBiMenu->ResetInput();
    }
    ImGui::SetNextWindowPos(gHUDMenuPosition, ImGuiCond_Always);
    ImGui::SetNextWindowSize(gHUDMenuSize, ImGuiCond_Always);
    ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding, ImVec2(0,0));
    const bool interactive=gHUDMenuTransition.Interactive();
    const auto flags=ImGuiWindowFlags_NoDecoration|ImGuiWindowFlags_NoMove|ImGuiWindowFlags_NoResize|ImGuiWindowFlags_NoSavedSettings|ImGuiWindowFlags_NoBackground|ImGuiWindowFlags_NoScrollbar|ImGuiWindowFlags_NoScrollWithMouse|(interactive?0:ImGuiWindowFlags_NoInputs);
    if (ImGui::Begin("##sakura-hanabi", nullptr, flags)) {
        ImGui::SetCursorScreenPos(ImVec2(gHUDMenuPosition.x+180.f*scale,gHUDMenuPosition.y));
        ImGui::InvisibleButton("##hanabi-drag",ImVec2(gHUDMenuSize.x-254.f*scale,64.f*scale));
        if(interactive&&ImGui::IsItemActive()&&ImGui::IsMouseDragging(0,6.f)) {
            const ImVec2 d=ImGui::GetIO().MouseDelta;
            gHUDMenuPosition=hb::ClampMenuPosition(viewport,gHUDMenuSize,
                ImVec2(gHUDMenuPosition.x+d.x,gHUDMenuPosition.y+d.y));
        }
        ImDrawList *menuDrawList=ImGui::GetWindowDrawList();
        menuDrawList->AddDrawCmd();
        const int vertexStart=menuDrawList->VtxBuffer.Size;
        const int commandStart=std::max(0,menuDrawList->CmdBuffer.Size-1);
        gHanaBiMenu->Layout(displaySize,gHUDMenuPosition,gHUDMenuSize);
        gHanaBiMenu->backdrop=backdrop;
        gHanaBiMenu->ApplyFonts(gHanaBiFont ?: ImGui::GetFont(),gHanaBiDisplayFont);
        gHanaBiMenu->Draw(menuDrawList,ImGui::GetIO().DeltaTime,interactive);
        const ImVec2 statsAnchor=HUDTopStatsAnchor(displaySize);
        hudmenu::TransformDrawList(menuDrawList,vertexStart,commandStart,
            gHUDMenuPosition,ImVec2(gHUDMenuPosition.x+gHUDMenuSize.x,
                                    gHUDMenuPosition.y+gHUDMenuSize.y),
            statsAnchor,gHUDMenuTransition.Amount(),displaySize);
        if(gHanaBiMenu->closed) {
            gHUDMenuOpen=false;
            gHUDMenuTransition.SetOpen(false);
            gHanaBiMenu->ResetInput();
            ImGui::ClosePopupsOverWindow(nullptr,false);
            ImGui::ClearActiveID();
            HUDImGuiResetTouch();
        }
    }
    ImGui::End();ImGui::PopStyleVar();
}

static void HUDDrawTopStats(int humanCount, int aiCount, bool valid) {
    if (!ESPGetMasterEnabled() || !ESPGetStatsEnabled()) return;
    char humans[24], bots[24];
    snprintf(humans, sizeof(humans), "%d", valid ? std::max(0, humanCount) : 0);
    snprintf(bots, sizeof(bots), "%d", valid ? std::max(0, aiCount) : 0);
    const ImVec2 humanSize = ImGui::CalcTextSize(humans);
    const ImVec2 botSize = ImGui::CalcTextSize(bots);
    const float gap = 24.0f;
    const float left = (ImGui::GetIO().DisplaySize.x - humanSize.x - botSize.x - gap) * 0.5f;
    ImDrawList *dl = ImGui::GetForegroundDrawList();
    const float top=HUDTopStatsAnchor(ImGui::GetIO().DisplaySize).y-ImGui::GetFontSize()*.5f;
    const ImVec2 humanPos(left, top), botPos(left + humanSize.x + gap, top);
    dl->AddText(ImVec2(humanPos.x + 1, humanPos.y + 1), IM_COL32(0, 0, 0, 200), humans);
    dl->AddText(ImVec2(botPos.x + 1, botPos.y + 1), IM_COL32(0, 0, 0, 200), bots);
    dl->AddText(humanPos, IM_COL32(255, 56, 64, 255), humans);
    dl->AddText(botPos, IM_COL32(255, 255, 255, 255), bots);
}

static void HUDDrawLootValuePanel(const ImVec2 &displaySize) {
    if (!ESPGetMasterEnabled() || !ESPGetLootEnabled() ||
        !ESPGetLootValuePanelEnabled()) {
        return;
    }
    const std::shared_ptr<const ESPLootValuePanelSnapshot> snapshot =
        ESPGetLootValuePanelSnapshot();
    if (!snapshot || snapshot->entries.empty()) return;
    const std::vector<ESPLootValuePanelEntry> &entries = snapshot->entries;

    const float scale = ESPGetLootValuePanelScale();
    const float margin = 16.0f * scale;
    const float panelWidth = std::min(390.0f * scale,
                                      displaySize.x * 0.42f);
    const float headerHeight = 34.0f * scale;
    const float rowHeight = 29.0f * scale;
    const float footerHeight = 15.0f * scale;
    const float availableHeight = std::max(
        rowHeight,
        displaySize.y - margin * 2.0f - headerHeight - footerHeight);
    const int maxRows = std::max(
        1,
        std::min(14, (int)std::floor(availableHeight / rowHeight)));
    const int rowCount = std::min((int)entries.size(), maxRows);
    const float panelHeight = headerHeight + rowHeight * rowCount + footerHeight;
    const ImVec2 minimum(displaySize.x - panelWidth - margin, margin);
    const ImVec2 maximum(minimum.x + panelWidth, minimum.y + panelHeight);
    ImDrawList *drawList = ImGui::GetBackgroundDrawList();
    drawList->AddRectFilled(minimum,
                            maximum,
                            IM_COL32(25, 17, 24, 218),
                            6.0f * scale);
    const float titleSize = 16.0f * scale;
    const float infoSize = 12.0f * scale;
    drawList->AddText(ImGui::GetFont(), titleSize,
                      ImVec2(minimum.x + 10.0f * scale, minimum.y + 9.0f * scale),
                      IM_COL32(245, 245, 245, 255), "物资价值");

    const float rowFontSize = 15.0f * scale;
    const float rowStartY = minimum.y + headerHeight;
    for (int index = 0; index < rowCount; ++index) {
        const ESPLootValuePanelEntry &entry = entries[(size_t)index];
        const float top = rowStartY + index * rowHeight;
        if ((index & 1) != 0) {
            drawList->AddRectFilled(
                ImVec2(minimum.x + 2.0f * scale, top),
                ImVec2(maximum.x - 2.0f * scale, top + rowHeight),
                IM_COL32(255, 255, 255, 10));
        }
        char valueText[64] = {};
        if (entry.count > 1) {
            snprintf(valueText,
                     sizeof(valueText),
                     "%.1fw x%d",
                     entry.totalValue / 10000.0f,
                     entry.count);
        } else {
            snprintf(valueText,
                     sizeof(valueText),
                     "%.1fw",
                     entry.totalValue / 10000.0f);
        }
        const ImVec2 valueSize = ImGui::GetFont()->CalcTextSizeA(
            rowFontSize,
            FLT_MAX,
            0.0f,
            valueText);
        const float valueX = maximum.x - valueSize.x - 10.0f * scale;
        const ImVec4 nameClip(minimum.x + 10.0f * scale,
                              top,
                              valueX - 7.0f * scale,
                              top + rowHeight);
        const ImU32 rarityColor = entry.rarity >= 6
            ? IM_COL32(255, 72, 82, 255)
            : entry.rarity == 5
                ? IM_COL32(255, 200, 50, 255)
                : entry.rarity == 4
                    ? IM_COL32(190, 105, 240, 255)
                    : entry.rarity == 3
                        ? IM_COL32(70, 160, 255, 255)
                        : entry.rarity == 2
                            ? IM_COL32(55, 220, 105, 255)
                            : IM_COL32(240, 240, 240, 255);
        drawList->AddText(ImGui::GetFont(),
                          rowFontSize,
                          ImVec2(minimum.x + 10.0f * scale,
                                 top + 5.0f * scale),
                          rarityColor,
                          entry.name.c_str(),
                          nullptr,
                          0.0f,
                          &nameClip);
        drawList->AddText(ImGui::GetFont(),
                          rowFontSize,
                          ImVec2(valueX, top + 5.0f * scale),
                          rarityColor,
                          valueText);
    }
    if ((int)entries.size() > rowCount) {
        char remaining[32] = {};
        snprintf(remaining,
                 sizeof(remaining),
                 "+%zu",
                 entries.size() - (size_t)rowCount);
        const ImVec2 textSize = ImGui::GetFont()->CalcTextSizeA(
            infoSize,
            FLT_MAX,
            0.0f,
            remaining);
        drawList->AddText(ImGui::GetFont(),
                          infoSize,
                          ImVec2(maximum.x - textSize.x - 8.0f * scale,
                                 maximum.y - footerHeight),
                          IM_COL32(206, 172, 190, 225),
                          remaining);
    }
}

@interface DrawGameView ()
@property (nonatomic, strong) MTKView *mtkView;
@property (nonatomic, assign) BOOL imguiInitialized;
@property (nonatomic, strong) dispatch_queue_t attachQueue;
@property (atomic, assign) BOOL attachInFlight;
@property (nonatomic, assign) NSInteger humanCount;
@property (nonatomic, assign) NSInteger aiCount;
@property (nonatomic, assign) BOOL statsValid;
@property (nonatomic, strong) AVAudioPlayer *deathSoundPlayer;
@property (nonatomic, strong) HBBackdrop *hanaBiBackdrop;
@property (nonatomic, assign) NSInteger pendingDeathSoundCount;
@property (nonatomic, assign) BOOL deathSoundWindowActive;
@property (nonatomic, assign) NSInteger requestedFrameRate;
@property (nonatomic, assign) CFTimeInterval lastLinkTimestamp;
- (void)updateFrameRate;
@end

int 屏幕宽度 = 0;
int 屏幕高度 = 0;

@implementation DrawGameView

+ (DrawGameView *)shareInstance {
    static DrawGameView *model = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        model = [[self alloc] init];
    });
    return model;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    DSDiagnosticsLog("Draw", "viewDidLoad.enter controller=%p view=%p", self,
                     self.view);
    self.view.backgroundColor = UIColor.clearColor;
    self.view.opaque = NO;
    self.view.userInteractionEnabled = NO;

    self.attachQueue=dispatch_queue_create("com.cz.runtime.attach",DISPATCH_QUEUE_SERIAL);
    self.attachInFlight=NO;
    self.humanCount=0;self.aiCount=0;self.statsValid=NO;
    gHUDRecovery={};
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onEspStats:)
                                                 name:EspStatsNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onHumanDeath:)
                                                 name:ESPHumanDeathDidOccurNotification
                                               object:nil];

    
    DSDiagnosticsLog("Draw", "setupMetal.before");
    [self setupMetal];
    DSDiagnosticsLog("Draw", "setupMetal.after device=%p queue=%p",
                     self.device, self.commandQueue);
    
    
    
    
    DSDiagnosticsLog("Draw", "setupDeathSound.before");
    [self setupDeathSound];
    DSDiagnosticsLog("Draw", "setupDeathSound.after player=%p",
                     self.deathSoundPlayer);
    
    
    DSDiagnosticsLog("Draw", "setupMTKView.before");
    [self setupMTKView];
    DSDiagnosticsLog("Draw", "setupMTKView.after view=%p drawable=%.0fx%.0f",
                     self.mtkView,
                     self.mtkView.drawableSize.width,
                     self.mtkView.drawableSize.height);
    
    
    DSDiagnosticsLog("Draw", "setupImGui.before");
    [self setupImGui];
    DSDiagnosticsLog("Draw", "setupImGui.after initialized=%d",
                     self.imguiInitialized);
    DSDiagnosticsLog("Draw", "viewDidLoad.exit");
}


- (void)onEspStats:(NSNotification *)notification {
    NSDictionary *info = notification.userInfo;
    if (![info isKindOfClass:NSDictionary.class]) return;
    self.humanCount = [info[@"human"] integerValue];
    self.aiCount = [info[@"ai"] integerValue];
    self.statsValid = [info[@"valid"] boolValue];
}

- (void)setupDeathSound {
    NSURL *soundURL = [NSBundle.mainBundle URLForResource:@"DeathSound"
                                            withExtension:@"mp3"];
    if (!soundURL) {
        
        return;
    }

    NSError *error = nil;
    self.deathSoundPlayer = [[AVAudioPlayer alloc] initWithContentsOfURL:soundURL
                                                                  error:&error];
    self.deathSoundPlayer.numberOfLoops = 0;
    self.deathSoundPlayer.volume = 1.0f;
    [self.deathSoundPlayer prepareToPlay];
    if (!self.deathSoundPlayer) {
        
    }
}

- (void)onHumanDeath:(__unused NSNotification *)notification {
    if (!ESPGetDeathSoundEnabled() || !self.deathSoundPlayer) return;

    self.pendingDeathSoundCount += 1;
    if (!self.deathSoundWindowActive) {
        [self playNextDeathSound];
    }
}

- (void)playNextDeathSound {
    if (!ESPGetDeathSoundEnabled() ||
        !self.deathSoundPlayer ||
        self.pendingDeathSoundCount <= 0) {
        self.pendingDeathSoundCount = 0;
        self.deathSoundWindowActive = NO;
        return;
    }

    self.pendingDeathSoundCount -= 1;
    self.deathSoundWindowActive = YES;

    NSError *error = nil;
    AVAudioSession *session = AVAudioSession.sharedInstance;
    [session setCategory:AVAudioSessionCategoryAmbient
                    mode:AVAudioSessionModeDefault
                 options:AVAudioSessionCategoryOptionMixWithOthers
                   error:&error];
    [session setActive:YES error:&error];

    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(stopDeathSound)
                                               object:nil];
    [self.deathSoundPlayer stop];
    self.deathSoundPlayer.currentTime = 0.0;
    [self.deathSoundPlayer play];
    [self performSelector:@selector(stopDeathSound)
               withObject:nil
               afterDelay:2.0];
}

- (void)stopDeathSound {
    [self.deathSoundPlayer stop];
    self.deathSoundPlayer.currentTime = 0.0;
    self.deathSoundWindowActive = NO;
    if (self.pendingDeathSoundCount > 0 && ESPGetDeathSoundEnabled()) {
        [self playNextDeathSound];
    } else if (!ESPGetDeathSoundEnabled()) {
        self.pendingDeathSoundCount = 0;
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    self.displayLink.paused = YES;
    self.mtkView.paused = YES;
    HUDImGuiResetTouch();
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self updateFrameRate];
    self.lastLinkTimestamp=0;
    DSDiagnosticsLog("Draw",
                     "viewDidAppear enter window=%p hidden=%d bounds=%.1fx%.1f drawable=%.0fx%.0f",
                     self.view.window,
                     self.view.window.hidden,
                     self.view.bounds.size.width,
                     self.view.bounds.size.height,
                     self.mtkView.drawableSize.width,
                     self.mtkView.drawableSize.height);
    // CADisplayLink is the sole frame clock. Keeping MTKView paused avoids a
    // second internal draw loop submitting duplicate frames out of phase.
    self.mtkView.paused = YES;
    self.displayLink.paused = NO;
    DSDiagnosticsLog("Draw", "viewDidAppear displayLink resumed=%d",
                     !self.displayLink.paused);
}

- (void)setupMetal {
    DSDiagnosticsLog("Metal", "device.create.before");
    self.device = MTLCreateSystemDefaultDevice();
    if (!self.device) {
        DSDiagnosticsLog("Metal", "device.create.failed");
        return;
    }
    DSDiagnosticsLog("Metal", "device.create.after device=%p name=%s",
                     self.device, self.device.name.UTF8String ?: "(unknown)");
    DSDiagnosticsLog("Metal", "queue.create.before");
    self.commandQueue = [self.device newCommandQueue];
    DSDiagnosticsLog("Metal", "queue.create.after queue=%p", self.commandQueue);
}

- (void)updateFrameRate {
    UIScreen *screen=self.view.window.screen ?: UIScreen.mainScreen;
    const NSInteger rate=hudrate::DeviceMaximum((int)screen.maximumFramesPerSecond);
    if(self.requestedFrameRate==rate)return;
    self.requestedFrameRate=rate;
    self.mtkView.preferredFramesPerSecond=rate;
    self.displayLink.preferredFramesPerSecond=rate;
    if(@available(iOS 15.0,*))self.displayLink.preferredFrameRateRange=
        CAFrameRateRangeMake(hudrate::DeviceMinimum((int)rate),rate,rate);
    DSDiagnosticsLog("display","device_max=%ld requested=%ld budget_ms=%.3f",
        (long)screen.maximumFramesPerSecond,(long)rate,hudrate::BudgetMilliseconds((int)rate));
}

- (void)setupMTKView {
    DSDiagnosticsLog("Metal", "mtk.alloc.before bounds=%.1fx%.1f device=%p",
                     self.view.bounds.size.width,
                     self.view.bounds.size.height,
                     self.device);
    self.mtkView = [[MTKView alloc] initWithFrame:self.view.bounds];
    DSDiagnosticsLog("Metal", "mtk.alloc.after view=%p", self.mtkView);
    self.mtkView.device = self.device;
    self.mtkView.delegate = self;
    self.mtkView.opaque = NO;
    self.mtkView.backgroundColor = UIColor.clearColor;
    self.mtkView.clearColor = MTLClearColorMake(0, 0, 0, 0);
    self.mtkView.userInteractionEnabled = NO;
    self.mtkView.autoresizingMask =
        UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.mtkView.paused = YES;
    self.mtkView.enableSetNeedsDisplay = NO;
    NSInteger maximumFrameRate =
        hudrate::DeviceMaximum((int)UIScreen.mainScreen.maximumFramesPerSecond);
    DSDiagnosticsLog("HUD","live reads on display tick=%ldHz; native ImGui projection", (long)maximumFrameRate);
    ((CAMetalLayer *)self.mtkView.layer).maximumDrawableCount=2;
    
    self.mtkView.preferredFramesPerSecond = maximumFrameRate;
    DSDiagnosticsLog("Metal", "mtk.addSubview.before fps=%ld",
                     (long)maximumFrameRate);
    [self.view addSubview:self.mtkView];
    DSDiagnosticsLog("Metal", "mtk.addSubview.after window=%p drawable=%.0fx%.0f",
                     self.mtkView.window,
                     self.mtkView.drawableSize.width,
                     self.mtkView.drawableSize.height);

    DSDiagnosticsLog("Metal", "displayLink.create.before");
    self.displayLink = [CADisplayLink displayLinkWithTarget:self
                                                   selector:@selector(displayLinkCallback:)];
    self.displayLink.preferredFramesPerSecond = maximumFrameRate;
    if (@available(iOS 15.0, *)) {
        const float maximum = (float)maximumFrameRate;
        self.displayLink.preferredFrameRateRange =
            CAFrameRateRangeMake((float)hudrate::DeviceMinimum((int)maximum),
                                 maximum,
                                 maximum);
    }
    [self.displayLink addToRunLoop:NSRunLoop.mainRunLoop
                           forMode:NSRunLoopCommonModes];
    [self updateFrameRate];
    DSDiagnosticsLog("Metal", "displayLink.create.after link=%p paused=%d fps=%ld",
                     self.displayLink, self.displayLink.paused,
                     (long)self.displayLink.preferredFramesPerSecond);
}

- (void)setupImGui {
    DSDiagnosticsLog("Metal", "imgui.context.before device=%p", self.device);
    IMGUI_CHECKVERSION();
    ImGui::CreateContext();
    ImGuiIO &io = ImGui::GetIO();
    io.IniFilename = nullptr;

ImFontConfig fontConfig = hudlive::FontConfig();
    const ImWchar *glyphRanges = io.Fonts->GetGlyphRangesChineseFull();
    io.Fonts->AddFontFromMemoryTTF((void *)ImFont_data,
                                   ImFont_data_size,
                                   fontConfig.SizePixels,
                                   &fontConfig,
                                   glyphRanges);

    NSString *assetDirectory = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"HanaBi"];
    NSString *menuFontPath = [assetDirectory stringByAppendingPathComponent:@"LXGWWenKai-Medium.subset.ttf"];
    ImFontConfig menuConfig; menuConfig.SizePixels=30.f; menuConfig.OversampleH=menuConfig.OversampleV=1;
    gHanaBiFont=io.Fonts->AddFontFromFileTTF(menuFontPath.fileSystemRepresentation,30.f,&menuConfig);
    if(gHanaBiFont) {
        // The original subset lacks some game/container labels. Merge the complete
        // existing Chinese font into the native atlas shared by this render frame.
        ImFontConfig fallback=hudlive::FontConfig();fallback.MergeMode=true;
        io.Fonts->AddFontFromMemoryTTF((void*)ImFont_data,ImFont_data_size,30.f,&fallback,glyphRanges);
    }
    NSString *displayFontPath=[assetDirectory stringByAppendingPathComponent:@"CormorantGaramond.subset.ttf"];
    gHanaBiDisplayFont=io.Fonts->AddFontFromFileTTF(displayFontPath.fileSystemRepresentation,30.f,&menuConfig);
    gHanaBiMenu=std::make_unique<hb::Shell>();
    NSError *backgroundError=nil;
    self.hanaBiBackdrop=[[HBBackdrop alloc]initWithDevice:self.device directory:assetDirectory error:&backgroundError];
    if(backgroundError)DSDiagnosticsLog("HanaBi","background error: %s",backgroundError.localizedDescription.UTF8String);
    ImGui::StyleColorsDark();
    HUDApplyImGuiStyle();
    ImGuiStyle &skin=ImGui::GetStyle();skin.Colors[ImGuiCol_PopupBg]=ImVec4(.17f,.08f,.19f,.99f);
    skin.Colors[ImGuiCol_Text]=ImVec4(1.f,.94f,.98f,1.f);
    skin.Colors[ImGuiCol_FrameBg]=ImVec4(.29f,.15f,.31f,1.f);
    skin.Colors[ImGuiCol_CheckMark]=ImVec4(.95f,.72f,.87f,1.f);
    ImGui_ImplMetal_Init(self.device);
    self.imguiInitialized = YES;
    DSDiagnosticsLog("Metal", "imgui.context.after initialized=1");
}


- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {
    HUDImGuiResetTouch();
    [self updateFrameRate];
}

- (void)drawInMTKView:(MTKView *)view {
    if (!self.imguiInitialized) return;
    const CFTimeInterval frameStarted=CACurrentMediaTime();
    MTLRenderPassDescriptor *renderPassDescriptor = view.currentRenderPassDescriptor;
    id<CAMetalDrawable> drawable = view.currentDrawable;
    if (!renderPassDescriptor || !drawable) return;
    const double drawableMs=(CACurrentMediaTime()-frameStarted)*1000.0;

    ImGuiIO &io = ImGui::GetIO();
    const CGSize drawableSize = view.drawableSize;
    io.DisplaySize = ImVec2((float)drawableSize.width,
                            (float)drawableSize.height);
    io.DisplayFramebufferScale = ImVec2(1.0f, 1.0f);

    屏幕宽度 = (int)drawableSize.width;
    屏幕高度 = (int)drawableSize.height;

    const CFTimeInterval now = CACurrentMediaTime();
    CFTimeInterval renderDelta=self.deviceFrameInterval;
    if (!std::isfinite(renderDelta) || renderDelta <= 0.0 || renderDelta > 1.0) {
        renderDelta = 1.0 / hudrate::DeviceMaximum((int)self.requestedFrameRate);
    }
    io.DeltaTime = (float)renderDelta;
    double readDrawMs=0;bool frameValid=false;

    id<MTLCommandBuffer> commandBuffer = [self.commandQueue commandBuffer];
    if (!commandBuffer) return;
    ImGui_ImplMetal_NewFrame(renderPassDescriptor);
    const int menuRequest = gHUDMenuRequest.exchange(0, std::memory_order_acq_rel);
    const bool menuChanged=menuRequest && gHUDMenuOpen != (menuRequest == 1);
    if (menuChanged) {
        gHUDMenuOpen = menuRequest == 1;
        gHUDMenuTransition.SetOpen(gHUDMenuOpen);
        HUDImGuiResetTouch();
        if (gHanaBiMenu) gHanaBiMenu->ResetInput();
        DSDiagnosticsMarkStep(gHUDMenuOpen ? "HUD.menu.volume-open" : "HUD.menu.volume-close");
    }
    const bool wasInteractive=gHUDMenuTransition.Interactive();
    gHUDMenuTransition.Tick(io.DeltaTime);
    if(!wasInteractive&&gHUDMenuTransition.Interactive()) HUDImGuiResetTouch();
    HUDImGuiDrainTouchInput(io);
    ImGui::NewFrame();
    if(menuChanged) {
        ImGui::ClosePopupsOverWindow(nullptr,false);
        ImGui::ClearActiveID();
    }
    static CFTimeInterval lastTargetAttachAttempt=0.0;
    if (!__atomic_load_n(&g_initialized,__ATOMIC_ACQUIRE) && !self.attachInFlight &&
        now-lastTargetAttachAttempt>=1.0) {
        lastTargetAttachAttempt=now;
        self.attachInFlight=YES;
        dispatch_async(self.attachQueue,^{
            try_init();
            self.attachInFlight=NO;
        });
    }
    if (__atomic_load_n(&g_initialized,__ATOMIC_ACQUIRE)) {
        const double readStart=CACurrentMediaTime();
        const bool valid=hudlive::Draw(
            []{ return DSTargetGetGeneration(); },
            [&](ImDrawList *list){ return ESPDrawList dl(list); return ESPBuildFrame(&dl,io.DisplaySize,ImGui::GetFont()); });
        const double readEnd=CACurrentMediaTime();
        readDrawMs=(readEnd-readStart)*1000.0;frameValid=valid;
        const bool rebind=gHUDRecovery.Update(valid,readEnd,[]{
            uint32_t magic=0;
            return DSTargetIsAlive() && DSTargetRead(libbase,&magic,sizeof(magic))==0 && magic==0xfeedfacfU;
        });
        if(rebind) {
            libbase=0;DSTargetReset();
            __atomic_store_n(&g_initialized,false,__ATOMIC_RELEASE);
            espdiagnostics::Current.store(espdiagnostics::Stage::Waiting,std::memory_order_relaxed);
        }
    }

    const CFTimeInterval menuStarted=CACurrentMediaTime();
    if (ESPGetAimEnabled() && ESPGetAimCircleEnabled()) {
        const float radius = std::max(5.0f,
            std::min(ESPGetAimFovRange(), 300.0f));
        ImGui::GetForegroundDrawList()->AddCircle(
            ImVec2(io.DisplaySize.x * 0.5f, io.DisplaySize.y * 0.5f),
            radius,
            IM_COL32(255, 105, 180, 220),
            128,
            1.5f);
    }
    HUDDrawTopStats((int)self.humanCount, (int)self.aiCount, self.statsValid);
    HUDDrawLootValuePanel(io.DisplaySize);
    const UIEdgeInsets insets=view.safeAreaInsets;
    const float pixelsX=drawableSize.width/MAX(1.f,view.bounds.size.width);
    const float pixelsY=drawableSize.height/MAX(1.f,view.bounds.size.height);
    const hb::MenuViewport menuViewport=hb::MenuSafeViewport(io.DisplaySize,
        ImVec4(insets.left*pixelsX,insets.top*pixelsY,insets.right*pixelsX,insets.bottom*pixelsY));
    if(gHUDMenuTransition.Visible()) {
        const ImVec2 menu=hb::MenuSize(menuViewport);
        [self.hanaBiBackdrop encode:commandBuffer width:(NSUInteger)menu.x height:(NSUInteger)menu.y time:CACurrentMediaTime()];
    } else if(gHanaBiMenu) gHanaBiMenu->ResetInput();
    HUDDrawCenteredMenu(io.DisplaySize,menuViewport,(ImTextureID)(__bridge void*)self.hanaBiBackdrop.texture);
    const double menuMs=(CACurrentMediaTime()-menuStarted)*1000.0;

    ImGui::Render();
    id<MTLRenderCommandEncoder> renderEncoder =
        [commandBuffer renderCommandEncoderWithDescriptor:renderPassDescriptor];
    if (!renderEncoder) return;
    [renderEncoder pushDebugGroup:@"Dear ImGui rendering"];
    ImGui_ImplMetal_RenderDrawData(ImGui::GetDrawData(),commandBuffer,renderEncoder);
    [renderEncoder popDebugGroup];
    [renderEncoder endEncoding];
    HUDPublishReadyAfterFrame(commandBuffer);
    [commandBuffer presentDrawable:drawable];
    static double lastTiming=0;
    if(now-lastTiming>=5.0) {
        lastTiming=now;
        const double fps=self.deviceFPS;
        const long requested=(long)self.requestedFrameRate;
        const double cpuMs=(CACurrentMediaTime()-frameStarted)*1000.0;
        const bool menuVisible=gHUDMenuTransition.Visible();
        [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> completed) {
            const double gpuMs=completed.GPUEndTime>=completed.GPUStartTime?
                (completed.GPUEndTime-completed.GPUStartTime)*1000.0:0;
            DSDiagnosticsLog("render","mode=live read_draw_ms=%.3f display_fps=%.1f valid=%d requested_hz=%ld drawable_ms=%.3f menu_ms=%.3f cpu_ms=%.3f gpu_ms=%.3f menu=%d",
                readDrawMs,fps,frameValid,requested,drawableMs,menuMs,cpuMs,gpuMs,menuVisible);
        }];
    }
    [commandBuffer commit];
}

uintptr_t libbase = 0;
bool g_initialized = false;

void try_init() {
    if (__atomic_load_n(&g_initialized, __ATOMIC_ACQUIRE)) return;

    if (!DSMemoryIsReady()) {
        return;
    }

    if (DSTargetAttach(SJZ_CSTR("DeltaForceClient"))) {
        const uint64_t base = DSTargetImageBase();
        
        if (base != 0) {
            libbase = base;
            __atomic_store_n(&g_initialized, true, __ATOMIC_RELEASE);
        }
    }
}

- (void)displayLinkCallback:(CADisplayLink *)displayLink {
    CFTimeInterval linkDelta = self.lastLinkTimestamp > 0.0
        ? displayLink.timestamp - self.lastLinkTimestamp
        : displayLink.duration;
    if (!std::isfinite(linkDelta) || linkDelta <= 0.0 || linkDelta > 1.0) {
        linkDelta = displayLink.duration;
    }
    self.lastLinkTimestamp = displayLink.timestamp;
    self.deviceFrameInterval = linkDelta;
    self.deviceFPS = linkDelta > 0.0 ? 1.0 / linkDelta : 0.0;
    if (ImGui::GetCurrentContext()) {
        ImGui::GetIO().DeltaTime = (float)linkDelta;
    }
    [self.mtkView draw];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.displayLink invalidate];
    if (self.attachQueue) dispatch_sync(self.attachQueue,^{});
    HUDImGuiResetTouch();

    if (self.imguiInitialized && ImGui::GetCurrentContext()) {
        gHanaBiMenu.reset();gHanaBiFont=nullptr;gHanaBiDisplayFont=nullptr;
        ImGui_ImplMetal_Shutdown();
        ImGui::DestroyContext();
    }

}

@end
