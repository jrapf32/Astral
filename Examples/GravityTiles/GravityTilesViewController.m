#import "GravityTilesViewController.h"
#import <math.h>

@interface GravityDemoTile : UIView
@end

@implementation GravityDemoTile
- (UIDynamicItemCollisionBoundsType)collisionBoundsType {
    return self.bounds.size.width == self.bounds.size.height && self.layer.cornerRadius >= self.bounds.size.width * 0.499
        ? UIDynamicItemCollisionBoundsTypeEllipse : UIDynamicItemCollisionBoundsTypeRectangle;
}
@end

@interface GravityTilesViewController ()
@property(nonatomic, strong) UIView *stage;
@property(nonatomic, strong) UIStackView *toolbar;
@property(nonatomic, strong) UISlider *tilt;
@property(nonatomic, strong) UIDynamicAnimator *animator;
@property(nonatomic, strong) UIGravityBehavior *gravity;
@property(nonatomic) CGSize lastSize;
@end

@implementation GravityTilesViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.025 green:0.09 blue:0.13 alpha:1];
    self.stage = [[UIView alloc] init];
    self.stage.backgroundColor = [UIColor colorWithRed:0.04 green:0.22 blue:0.26 alpha:1];
    self.stage.clipsToBounds = YES;
    self.stage.accessibilityElementsHidden = YES;
    [self.view addSubview:self.stage];
    self.animator = [[UIDynamicAnimator alloc] initWithReferenceView:self.stage];

    UIButton *drop = [UIButton buttonWithType:UIButtonTypeSystem];
    [drop setTitle:@"Drop" forState:UIControlStateNormal];
    [drop addTarget:self action:@selector(dropTiles) forControlEvents:UIControlEventTouchUpInside];
    UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
    [reset setTitle:@"Reset" forState:UIControlStateNormal];
    [reset addTarget:self action:@selector(resetTiles) forControlEvents:UIControlEventTouchUpInside];
    UILabel *label = [[UILabel alloc] init];
    label.text = @"Tilt";
    label.textColor = UIColor.whiteColor;
    self.tilt = [[UISlider alloc] init];
    self.tilt.minimumValue = -80;
    self.tilt.maximumValue = 80;
    self.tilt.value = 0;
    self.tilt.accessibilityLabel = @"Gravity tilt in degrees";
    [self.tilt addTarget:self action:@selector(updateGravity) forControlEvents:UIControlEventValueChanged];
    self.toolbar = [[UIStackView alloc] initWithArrangedSubviews:@[drop, label, self.tilt, reset]];
    self.toolbar.spacing = 12;
    self.toolbar.alignment = UIStackViewAlignmentCenter;
    self.toolbar.tintColor = UIColor.systemMintColor;
    [self.view addSubview:self.toolbar];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect safe = CGRectInset(self.view.safeAreaLayoutGuide.layoutFrame, 12, 6);
    CGFloat w = CGRectGetWidth(safe), h = CGRectGetHeight(safe);
    if (w <= 0 || h <= 60) return;
    self.toolbar.frame = CGRectMake(safe.origin.x, CGRectGetMaxY(safe) - 52, w, 52);
    self.stage.frame = CGRectMake(safe.origin.x, safe.origin.y, w, h - 60);
    if (!CGSizeEqualToSize(self.lastSize, self.stage.bounds.size)) {
        self.lastSize = self.stage.bounds.size;
        [self resetTiles];
    }
}

- (UIView *)tile:(CGRect)frame symbol:(NSString *)symbol color:(UIColor *)color {
    UIView *tile = [[GravityDemoTile alloc] initWithFrame:frame];
    CGFloat side = MIN(frame.size.width, frame.size.height);
    tile.backgroundColor = color;
    tile.layer.cornerRadius = side * (frame.size.width == frame.size.height ? 0.5 : 0.31);
    tile.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:0.24].CGColor;
    tile.layer.borderWidth = 1;
    tile.clipsToBounds = YES;
    if (symbol) {
        CGFloat size = side * 0.45;
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
        icon.tintColor = UIColor.whiteColor;
        icon.contentMode = UIViewContentModeScaleAspectFit;
        icon.frame = CGRectMake((frame.size.width - size) / 2, (frame.size.height - size) / 2, size, size);
        [tile addSubview:icon];
    }
    [self.stage addSubview:tile];
    return tile;
}

- (void)resetTiles {
    [self.animator removeAllBehaviors];
    self.gravity = nil;
    for (UIView *tile in self.stage.subviews) [tile removeFromSuperview];
    CGFloat w = self.lastSize.width, h = self.lastSize.height;
    CGFloat unit = floor(MIN(w / 4.55, h / 8.0));
    if (unit < 1) return;
    CGFloat size = unit * 0.86;
    CGFloat left = (w - (3 * unit + size)) / 2, top = unit * 0.26;
    UIColor *glass = [UIColor.whiteColor colorWithAlphaComponent:0.17];
    UIColor *active = [UIColor colorWithRed:0.02 green:0.58 blue:0.66 alpha:1];
    NSArray<NSString *> *symbols = @[@"airplane", @"antenna.radiowaves.left.and.right", @"wifi", @"link",
                                    @"battery.50", @"moon.fill", @"lock.rotation", @"record.circle",
                                    @"ear", @"rectangle.on.rectangle", @"flashlight.on.fill", @"camera.fill"];
    for (NSInteger i = 0; i < 12; ++i) {
        NSInteger row = i < 4 ? 0 : 4 + i / 4;
        CGRect frame = CGRectMake(left + (i % 4) * unit, top + row * unit, size, size);
        [self tile:frame symbol:symbols[i] color:((i == 1 || i == 2) ? active : glass)];
    }
    UIView *media = [self tile:CGRectMake(left, top + unit, 3 * unit + size, unit + size)
                         symbol:nil color:glass];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, unit * 0.27, media.bounds.size.width, unit * 0.5)];
    title.text = @"Not Playing";
    title.font = [UIFont systemFontOfSize:unit * 0.26 weight:UIFontWeightSemibold];
    title.textAlignment = NSTextAlignmentCenter;
    title.textColor = UIColor.whiteColor;
    [media addSubview:title];
    NSArray *buttons = @[@"backward.fill", @"play.fill", @"forward.fill"];
    for (NSInteger i = 0; i < 3; ++i) {
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:buttons[i]]];
        icon.tintColor = UIColor.whiteColor;
        icon.contentMode = UIViewContentModeScaleAspectFit;
        icon.frame = CGRectMake((0.74 + i) * unit, unit, unit * 0.38, unit * 0.38);
        [media addSubview:icon];
    }
    for (NSInteger i = 0; i < 2; ++i) {
        UIView *bar = [self tile:CGRectMake(left + 3 * i * unit, top + 3 * unit, size, unit + size)
                           symbol:(i ? @"speaker.wave.2.fill" : @"sun.max.fill") color:glass];
        CGFloat level = unit * (i ? 0.6 : 1.12);
        UIView *fill = [[UIView alloc] initWithFrame:CGRectMake(0, unit + size - level, size, level)];
        fill.backgroundColor = active;
        [bar insertSubview:fill atIndex:0];
    }
    [self tile:CGRectMake(left + unit, top + 3 * unit, unit + size, unit + size)
         symbol:@"dot.radiowaves.left.and.right" color:active].layer.cornerRadius = size * 0.46;
}

- (void)updateGravity {
    CGFloat radians = self.tilt.value * M_PI / 180.0;
    self.gravity.gravityDirection = CGVectorMake(sin(radians), cos(radians));
}

- (void)dropTiles {
    [self resetTiles];
    NSArray<UIView *> *items = self.stage.subviews;
    if (!items.count) return;
    UICollisionBehavior *walls = [[UICollisionBehavior alloc] initWithItems:items];
    walls.translatesReferenceBoundsIntoBoundary = YES;
    UIDynamicItemBehavior *motion = [[UIDynamicItemBehavior alloc] initWithItems:items];
    motion.allowsRotation = YES;
    motion.elasticity = 0.43;
    motion.friction = 0.24;
    motion.resistance = 0.35;
    motion.angularResistance = 0.7;
    self.gravity = [[UIGravityBehavior alloc] initWithItems:items];
    [self updateGravity];
    [self.animator addBehavior:walls];
    [self.animator addBehavior:motion];
    [self.animator addBehavior:self.gravity];
    for (NSUInteger i = 0; i < items.count; ++i) {
        CGFloat spin = (i % 2 ? -1 : 1) * (0.42 + 0.09 * (i % 5));
        [motion addAngularVelocity:spin forItem:items[i]];
    }
}

@end
