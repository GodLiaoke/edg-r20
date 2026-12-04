#import <Foundation/Foundation.h>
#include "imgui.h"
#include "ESPDrawList.h"
#include "Unity.h"
#include <atomic>
#include <cfloat>
#include <memory>
#include <string>
#include <vector>


extern int 屏幕宽度;
extern int 屏幕高度;

NS_ASSUME_NONNULL_BEGIN

@interface ReadGame : NSObject
- (void)DrawGame;
+ (ReadGame *)shareInstance;
//- (void)DrawGame:(ImVec2 *)ScreenSize :(ImDrawList *)draw_list;
@end

#ifdef __cplusplus
struct ESPFrameStatsAccumulator {
    std::atomic<int> humanCount{0};
    std::atomic<int> aiCount{0};
    std::atomic<int> blindCount{0};
    std::atomic<int> aiNameFallbackCount{0};
    std::atomic<int> healthFallbackCount{0};
    std::atomic<int> boxFailureCount{0};
    std::atomic<int> cachedRootCount{0};
    std::atomic<float> nearestDistance{FLT_MAX};
    std::atomic<int> completedWorkers{0};
    int workerCount = 1;
};

struct ESPLootValuePanelEntry {
    std::string name;
    uint64_t itemId = 0;
    int unitValue = 0;
    int totalValue = 0;
    int count = 0;
    int rarity = 1;
    float nearestDistance = FLT_MAX;
};

struct ESPLootValuePanelSnapshot {
    std::vector<ESPLootValuePanelEntry> entries;
    size_t totalCategories = 0;
};

std::shared_ptr<const ESPLootValuePanelSnapshot>
ESPGetLootValuePanelSnapshot();

bool ESPBuildFrame(ESPDrawList *drawList,
                   const ImVec2 &displaySize,
                   ImFont *font,
                   int workerIndex = 0,
                   int workerCount = 1,
                   bool publishStats = true,
                   ESPFrameStatsAccumulator * _Nullable statsAccumulator = nullptr);

#endif

NS_ASSUME_NONNULL_END
