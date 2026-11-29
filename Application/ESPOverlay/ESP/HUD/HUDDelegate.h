//
//  HUDDelegate.h
//  YuanBao
//
//  Created by Laote on 2025/7/25.
//  Copyright © 2025 Laote. All rights reserved.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class HUDImguiWindow;

@interface HUDMainApplicationDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) HUDImguiWindow *ImGuiwindow;
@property (nonatomic, strong) UIWindow *drawingWindow;
@end

NS_ASSUME_NONNULL_END
