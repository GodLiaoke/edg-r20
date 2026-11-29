//
//  HideView.m
//  Dopamine
//
//  Created by Laote on 2025/8/17.
//  Copyright © 2025 Laote. All rights reserved.
//

#import "HideView.h"

@interface HideView () <UITextFieldDelegate>

@property (nonatomic, strong) UIView *clearView;
@property (nonatomic, strong) UITextField *textField;
@property (nonatomic, weak) UIView *secureContainerView;

@end

@implementation HideView

- (instancetype)init {
    self = [super init];
    if (self) [self setupUI];
    return self;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) [self setupUI];
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super initWithCoder:coder];
    if (self) [self setupUI];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.textField.frame = self.bounds;
    self.clearView.frame = self.bounds;
    [self refreshSecureContainer];
}

- (void)setupUI {
    self.backgroundColor = UIColor.clearColor;
    self.opaque = NO;
    [super addSubview:self.textField];
    [self refreshSecureContainer];
}

- (void)refreshSecureContainer {
    UIView *container = self.textField.subviews.firstObject;
    if (!container) return;
    container.userInteractionEnabled = YES;
    if (self.clearView.superview != container) {
        [self.clearView removeFromSuperview];
        [container addSubview:self.clearView];
    }
    self.secureContainerView = container;
    self.clearView.frame = self.bounds;
}

- (void)setCaptureProtected:(BOOL)captureProtected {
    if (_captureProtected == captureProtected &&
        self.textField.secureTextEntry == captureProtected) {
        return;
    }
    _captureProtected = captureProtected;
    self.textField.secureTextEntry = captureProtected;
    [self.textField setNeedsLayout];
    [self.textField layoutIfNeeded];
    [self refreshSecureContainer];

    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf refreshSecureContainer];
    });
}

- (BOOL)textFieldShouldEndEditing:(UITextField *)textField {
    return NO;
}

- (void)addSubview:(UIView *)view {
    [super addSubview:view];
    if (self.textField != view) [self.clearView addSubview:view];
}

- (UITextField *)textField {
    if (!_textField) {
        _textField = [[UITextField alloc] init];
        _textField.backgroundColor = UIColor.clearColor;
        _textField.textColor = UIColor.clearColor;
        _textField.tintColor = UIColor.clearColor;
        _textField.borderStyle = UITextBorderStyleNone;
        _textField.userInteractionEnabled = NO;
        _textField.secureTextEntry = self.captureProtected;
        _textField.delegate = self;
    }
    return _textField;
}

- (UIView *)clearView {
    if (!_clearView) {
        _clearView = [[UIView alloc] init];
        _clearView.backgroundColor = UIColor.clearColor;
        _clearView.opaque = NO;
    }
    return _clearView;
}

@end
