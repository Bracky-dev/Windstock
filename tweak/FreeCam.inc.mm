// ----------------------------------------------------------------- v215: Free Camera (iOS only)
// Settings > "Free Camera: ON" puts a camera button on the map. Tap it and the screen becomes a
// camera pad: drag with one finger to spin round and tilt, drag with two fingers to slide the
// view away from the trainer, pinch to zoom, twist to turn. Reset puts the normal view back
// without leaving; Done hands the camera back to the game.
//
// No new game addresses: the map camera is aimed every frame by MapViewHandler.UpdateCamera
// from its LookAtCamera field (0.29 dump: lookAtCamera @0x38 = { LatLng target {lat,lng},
// double heading, tilt, range }, GPSLock @0x88). We write those numbers between frames and the
// game draws the view itself. The field is found by its shape on 0.35 (lat/lng/tilt/range all
// in sane ranges) and the feature stays off with a log line if nothing matches.

#define FC_PREF_ON @"WSFreeCam"
#define OFF_MVH_LOOKAT_035  0x30
#define OFF_MVH_LOOKAT_029  0x38
#define OFF_MVH_GPSLOCK_029 0x88

struct FcLook { double lat, lng, heading, tilt, range; };

static bool g_fc_ready = false;
static void *g_fc_type_mvh = NULL, *g_fc_type_ep = NULL;
static void *g_fc_mvh = NULL;          // MapViewHandler (pinned)
static int g_fc_off = -1;              // LookAtCamera offset inside it
static int g_fc_gps_off = -1;          // GPSLock offset (only when the layout is the 0.29 one)
static bool g_fc_rad = false;          // tilt/heading in radians (decided from the first read)
static bool g_fc_on_map = false;
static bool g_fc_active = false;       // the pad is up and we own the camera
static FcLook g_fc_saved, g_fc_want;
static uint8_t g_fc_saved_gps = 1;
static UIButton *g_fc_btn = nil;
static UIView *g_fc_pad = nil;

// v221: on/off lives in the launcher's Dev menu (mods.free_camera); armed = on
static bool fc_enabled(void) { return g_fc_ready; }

static inline bool fc_finite(double v) { return v == v && v < 1e9 && v > -1e9; }

static bool fc_read(FcLook *o) {
    if (!r3_alive(g_fc_mvh) || g_fc_off < 0) return false;
    double *d = (double *)((uint8_t *)g_fc_mvh + g_fc_off);
    *o = (FcLook){ d[0], d[1], d[2], d[3], d[4] };
    return true;
}

static void fc_write(const FcLook *l) {
    if (!r3_alive(g_fc_mvh) || g_fc_off < 0) return;
    double *d = (double *)((uint8_t *)g_fc_mvh + g_fc_off);
    d[0] = l->lat; d[1] = l->lng; d[2] = l->heading; d[3] = l->tilt; d[4] = l->range;
}

// a LookAtCamera-shaped run of doubles at `off`?
static bool fc_shape_ok(void *mvh, int off) {
    double *d = (double *)((uint8_t *)mvh + off);
    double lat = d[0], lng = d[1], h = d[2], t = d[3], r = d[4];
    if (!fc_finite(lat) || !fc_finite(lng) || !fc_finite(h) || !fc_finite(t) || !fc_finite(r)) return false;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180 || (lat == 0 && lng == 0)) return false;
    if (t < 1 || t > 90 || r <= 0.5 || r > 1e6 || h < -1e4 || h > 1e4) return false;
    // v217: the lat must be a real number, not a pointer read as a (tiny) double -- v216 took
    // 0x28 (a pointer) while the map was still loading, overwrote it and crashed the game.
    if (fabs(lat) < 1e-6 && looks_like_ptr(*(void **)d)) return false;
    // the field just before LookAtCamera is an object reference (mapConfig)
    if (!looks_like_ptr(*(void **)((uint8_t *)mvh + off - 8))) return false;
    return true;
}

static bool fc_find_handler(void) {
    if (!g_fc_type_mvh) g_fc_type_mvh = mt_type("MapViewHandler, Assembly-CSharp");
    if (!looks_like_ptr(g_fc_type_mvh)) return false;
    if (r3_alive(g_fc_mvh) && g_fc_off >= 0) return true;   // still the same map
    void *mvh = ((qc_static1)g_qc[QC_FINDOBJ])(NULL, g_fc_type_mvh, NULL);
    if (!r3_alive(mvh)) { g_fc_mvh = NULL; return false; }
    if (mvh == g_fc_mvh && g_fc_off >= 0) return true;
    // v217: only the two known layouts -- 0.35 (lookAt @0x30, seen on device) and 0.29 (@0x38).
    // No free scan: a wrong guess writes doubles over pointers.
    int off = -1;
    if (fc_shape_ok(mvh, OFF_MVH_LOOKAT_035)) off = OFF_MVH_LOOKAT_035;
    else if (fc_shape_ok(mvh, OFF_MVH_LOOKAT_029)) off = OFF_MVH_LOOKAT_029;
    static int logged = 0;
    if (off < 0) {
        if (logged++ < 3) WLOG(@"free cam: MapViewHandler %p has no LookAtCamera-shaped field -- waiting", mvh);
        return false;
    }
    r3_pin(mvh);
    g_fc_mvh = mvh;
    g_fc_off = off;
    g_fc_gps_off = -1;
    {   // v219: GPSLock / CompassLock are the bools at 0x88/0x89 in BOTH builds -- the 0.35
        // getter is "ldrb w0,[x0,#0x88]; ret" @0x1F7DF4 (byte search, same as 0.29 @0x1E22F0).
        // v217/v218 used 0x80 (lookAt+0x50, a wrong guess), so the camera kept following you.
        uint8_t *g = (uint8_t *)mvh + OFF_MVH_GPSLOCK_029;
        if (g[0] <= 1 && g[1] <= 1) g_fc_gps_off = OFF_MVH_GPSLOCK_029;
    }
    FcLook l; fc_read(&l);
    g_fc_rad = false;   // degrees (device log: tilt 58.55, heading 167.12)
    WLOG(@"free cam: MapViewHandler %p lookAt @0x%x gps @0x%x -- lat %.5f lng %.5f heading %.2f tilt %.2f range %.2f (%s)",
         mvh, off, g_fc_gps_off, l.lat, l.lng, l.heading, l.tilt, l.range, g_fc_rad ? "radians" : "degrees");
    return true;
}

// v218: the camera's real source. MapViewHandler.AnimateCamera (run by Update before
// UpdateCamera) copies flyToParams -- a CameraParams object, the field 0x30 past LookAtCamera
// -- into LookAtCamera every frame, so v215-v217 writes were undone before the frame was drawn
// (0.29 disassembly: Update -> AnimateCamera 0x1E2648 -> stp d0,d1,[x19,#0x38] from
// [x19,#0x68]). CameraParams (0.29 dump): target_ LatLng @0x10, range_ @0x20, tilt_ @0x28,
// heading_ @0x30, shiftedTargetDirty_ @0x58. Checked against LookAtCamera before every write.
#define OFF_CP_TARGET  0x10
#define OFF_CP_RANGE   0x20
#define OFF_CP_TILT    0x28
#define OFF_CP_HEADING 0x30
#define OFF_CP_DIRTY   0x58
static void *g_fc_cp_klass = NULL;     // the CameraParams class we validated once

static double *fc_params(bool log) {
    if (!r3_alive(g_fc_mvh) || g_fc_off < 0) return NULL;
    void *cp = *(void **)((uint8_t *)g_fc_mvh + g_fc_off + 0x30);
    if (!looks_like_ptr(cp)) return NULL;
    void *k = *(void **)cp;
    if (!looks_like_ptr(k)) return NULL;
    if (g_fc_cp_klass && k == g_fc_cp_klass) return (double *)cp;
    if (g_fc_cp_klass) return NULL;   // a different class sits there now: leave it alone
    // first time: the numbers must match the look-at camera it feeds
    double *d = (double *)((uint8_t *)cp + OFF_CP_TARGET);   // lat, lng, range, tilt, heading
    FcLook l;
    if (!fc_read(&l)) return NULL;
    bool ok = fc_finite(d[0]) && fc_finite(d[1]) && fc_finite(d[2]) && fc_finite(d[3]) &&
              fabs(d[0] - l.lat) < 0.05 && fabs(d[1] - l.lng) < 0.05 &&
              d[2] > 0.5 && d[2] < 1e6 && d[3] >= 0 && d[3] <= 90;
    static int logged = 0;
    if (log || logged < 3) {
        logged++;
        WLOG(@"free cam: flyToParams %p -- lat %.5f lng %.5f range %.2f tilt %.2f heading %.2f -> %s",
             cp, d[0], d[1], d[2], d[3], d[4], ok ? "OK" : "no match, look-at only");
    }
    if (!ok) return NULL;
    g_fc_cp_klass = k;
    return (double *)cp;
}

static void fc_apply(void) {
    if (!g_fc_active) return;
    if (!r3_alive(g_fc_mvh)) return;
    if (g_fc_gps_off >= 0) *((uint8_t *)g_fc_mvh + g_fc_gps_off) = 0;
    uint8_t *cp = (uint8_t *)fc_params(false);
    if (cp) {
        double *t = (double *)(cp + OFF_CP_TARGET);
        t[0] = g_fc_want.lat; t[1] = g_fc_want.lng;
        *(double *)(cp + OFF_CP_RANGE) = g_fc_want.range;
        *(double *)(cp + OFF_CP_TILT) = g_fc_want.tilt;
        *(double *)(cp + OFF_CP_HEADING) = g_fc_want.heading;
        cp[OFF_CP_DIRTY] = 1;
    }
    fc_write(&g_fc_want);
}

static void fc_layout_pad(void);
static void fc_exit(bool restore);

// v216: slide the look-at point by metres to the camera's right / forward
static void fc_move(double right, double fwd) {
    double h = g_fc_want.heading * (g_fc_rad ? 1.0 : M_PI / 180.0);
    double east = right * cos(h) + fwd * sin(h);
    double north = -right * sin(h) + fwd * cos(h);
    g_fc_want.lat = MAX(-85.0, MIN(85.0, g_fc_want.lat + north / 111320.0));
    double c = MAX(0.01, cos(g_fc_want.lat * M_PI / 180.0));
    g_fc_want.lng += east / (111320.0 * c);
    if (g_fc_want.lng > 180) g_fc_want.lng -= 360;
    if (g_fc_want.lng < -180) g_fc_want.lng += 360;
}

// ---- v220: FLY mode -- every other screen (catch, gym, PokeStop...). The game's main camera
// Transform is moved directly: position + Euler angles, written every frame. Screens whose
// camera script re-aims it every frame will fight this; most hold still once their intro ends.
static int g_fc_mode = 0;              // 0 off, 1 map (look-at), 2 fly (Transform)
static void *g_fc_tr = NULL;           // the camera Transform being flown (pinned)
static V3 g_fc_fpos, g_fc_fpos0, g_fc_feul0;
static float g_fc_yaw, g_fc_pitch, g_fc_roll;
static float g_fc_fscale = 5;          // scene units: distance to what the camera looks at

static void *fc_main_cam(void) {
    void *cam = ((qc_inst0)g_r3[R3_CAMMAIN])(NULL, NULL);
    return r3_alive(cam) ? cam : NULL;
}
static void *fc_main_cam_tr(void) {
    void *cam = fc_main_cam();
    void *tr = cam ? ((qc_inst0)g_qc[QC_COMP_TR])(cam, NULL) : NULL;
    return r3_alive(tr) ? tr : NULL;
}
static float fc_norm(float a) { a = fmodf(a, 360.0f); if (a > 180) a -= 360; if (a < -180) a += 360; return a; }

static bool fc_fly_begin(void) {
    void *tr = fc_main_cam_tr();
    if (!tr) return false;
    r3_pin(tr);
    g_fc_tr = tr;
    g_fc_fpos = g_fc_fpos0 = ((r3_getv3)g_r3[R3_GETPOS])(tr, NULL);
    g_fc_feul0 = ((r3_getv3)g_r3[R3_GETEULER])(tr, NULL);
    g_fc_pitch = MAX(-89.0f, MIN(89.0f, fc_norm(g_fc_feul0.x)));
    g_fc_yaw = fc_norm(g_fc_feul0.y);
    g_fc_roll = fc_norm(g_fc_feul0.z);
    g_fc_fscale = 5;
    r3_find_anchor();
    if (r3_alive(R3_anchor)) {
        V3 a = ((r3_getv3)g_r3[R3_GETPOS])(R3_anchor, NULL);
        float dx = a.x - g_fc_fpos.x, dy = a.y - g_fc_fpos.y, dz = a.z - g_fc_fpos.z;
        g_fc_fscale = MAX(1.0f, MIN(300.0f, sqrtf(dx * dx + dy * dy + dz * dz)));
    }
    WLOG(@"free cam: fly mode -- camera (%.2f, %.2f, %.2f) euler (%.1f, %.1f, %.1f), scale %.1f (%s)",
         g_fc_fpos.x, g_fc_fpos.y, g_fc_fpos.z, g_fc_feul0.x, g_fc_feul0.y, g_fc_feul0.z, g_fc_fscale, R3_anchor_kind);
    return true;
}
// strafe right / walk forward on the flat, rise up
static void fc_fly_move(float right, float fwd, float up) {
    float y = g_fc_yaw * (float)M_PI / 180.0f;
    g_fc_fpos.x += right * cosf(y) + fwd * sinf(y);
    g_fc_fpos.z += -right * sinf(y) + fwd * cosf(y);
    g_fc_fpos.y += up;
}
// along the view direction (zoom)
static void fc_fly_push(float d) {
    float y = g_fc_yaw * (float)M_PI / 180.0f, p = g_fc_pitch * (float)M_PI / 180.0f;
    g_fc_fpos.x += sinf(y) * cosf(p) * d;
    g_fc_fpos.y += -sinf(p) * d;
    g_fc_fpos.z += cosf(y) * cosf(p) * d;
}
static void fc_fly_apply(void) {
    if (!r3_alive(g_fc_tr)) return;
    ((r3_setv3)g_r3[R3_SETPOS])(g_fc_tr, g_fc_fpos, NULL);
    ((r3_setv3)g_r3[R3_SETEULER])(g_fc_tr, (V3){ g_fc_pitch, g_fc_yaw, g_fc_roll }, NULL);
}

// is the camera you see the map's camera? (MapViewHandler.mapCameraCached: 0x28 on 0.29;
// 0.35 moved the fields, so either slot)
static bool fc_main_is_map(void) {
    void *cam = fc_main_cam();
    if (!cam || !r3_alive(g_fc_mvh)) return false;
    return *(void **)((uint8_t *)g_fc_mvh + 0x20) == cam || *(void **)((uint8_t *)g_fc_mvh + 0x28) == cam;
}

// v216: on-screen joysticks. Each reports a -1..1 vector while held (up = -y), springs back.
static CGPoint g_fc_stick_move = {0, 0}, g_fc_stick_look = {0, 0};
static int g_fc_zoom_dir = 0;          // -1 zoom in, +1 zoom out, while a button is held

@interface WSFcStick : UIView
@property (nonatomic) CGPoint *out;
@property (nonatomic, strong) UIView *knob;
@end
@implementation WSFcStick
- (instancetype)initWithOut:(CGPoint *)o label:(NSString *)label {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, 132, 132)])) return nil;
    _out = o;
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.32];
    self.layer.cornerRadius = 66;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.55].CGColor;
    self.layer.borderWidth = 1.5;
    UILabel *l = [UILabel new];
    l.text = label;
    l.font = [UIFont systemFontOfSize:10 weight:UIFontWeightHeavy];
    l.textColor = [UIColor colorWithWhite:1 alpha:0.8];
    l.textAlignment = NSTextAlignmentCenter;
    l.frame = CGRectMake(0, 6, 132, 14);
    l.userInteractionEnabled = NO;
    [self addSubview:l];
    _knob = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 56, 56)];
    _knob.backgroundColor = [UIColor colorWithWhite:1 alpha:0.85];
    _knob.layer.cornerRadius = 28;
    _knob.userInteractionEnabled = NO;
    _knob.center = CGPointMake(66, 66);
    [self addSubview:_knob];
    return self;
}
- (void)track:(NSSet<UITouch *> *)t {
    CGPoint p = [t.anyObject locationInView:self];
    CGFloat dx = p.x - 66, dy = p.y - 66, r = 46, d = sqrt(dx * dx + dy * dy);
    if (d > r) { dx = dx / d * r; dy = dy / d * r; }
    _knob.center = CGPointMake(66 + dx, 66 + dy);
    CGFloat nx = dx / r, ny = dy / r;
    // small dead zone, then a curve so small pushes are fine and full push is fast
    CGFloat m = sqrt(nx * nx + ny * ny);
    CGFloat k = m < 0.12 ? 0 : (m - 0.12) / 0.88 * (m - 0.12) / 0.88 / MAX(m, 1e-3);
    *_out = CGPointMake(nx * k, ny * k);
}
- (void)touchesBegan:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [self track:t]; }
- (void)touchesMoved:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [self track:t]; }
- (void)release_ { _knob.center = CGPointMake(66, 66); *_out = CGPointZero; }
- (void)touchesEnded:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [self release_]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [self release_]; }
@end

@interface WSFreeCamTarget : NSObject <UIGestureRecognizerDelegate>
@end
@implementation WSFreeCamTarget
- (void)tapButton { if (g_fc_active) fc_exit(true); else {
    FcLook l;
    if (g_fc_on_map && fc_read(&l) && fc_shape_ok(g_fc_mvh, g_fc_off)) {
        fc_params(true);
        g_fc_saved = g_fc_want = l;
        g_fc_saved_gps = g_fc_gps_off >= 0 ? *((uint8_t *)g_fc_mvh + g_fc_gps_off) : 1;
        g_fc_mode = 1;
    } else if (fc_fly_begin()) {
        g_fc_mode = 2;
    } else return;
    g_fc_active = true;
    ws_haptic_select();
    fc_layout_pad();
    WLOG(@"free cam: on (%s)", g_fc_mode == 1 ? "map" : "fly");
} }
- (void)reset {
    if (g_fc_mode == 2) {
        g_fc_fpos = g_fc_fpos0;
        g_fc_pitch = MAX(-89.0f, MIN(89.0f, fc_norm(g_fc_feul0.x))); g_fc_yaw = fc_norm(g_fc_feul0.y);
    } else g_fc_want = g_fc_saved;
    ws_haptic_select();
}
- (void)done { fc_exit(true); }
- (double)deg { return g_fc_rad ? M_PI / 180.0 : 1.0; }
- (void)orbit:(UIPanGestureRecognizer *)g {
    CGPoint d = [g translationInView:g.view];
    [g setTranslation:CGPointZero inView:g.view];
    if (g_fc_mode == 2) {
        g_fc_yaw = fc_norm(g_fc_yaw - d.x * 0.25f);
        g_fc_pitch = MAX(-89.0f, MIN(89.0f, g_fc_pitch - d.y * 0.2f));
        return;
    }
    double k = [self deg];
    g_fc_want.heading = fmod(g_fc_want.heading - d.x * 0.35 * k, 360.0 * k);
    g_fc_want.tilt = MAX(0.0, MIN(89.0 * k, g_fc_want.tilt + d.y * 0.25 * k));
}
- (void)slide:(UIPanGestureRecognizer *)g {
    CGPoint d = [g translationInView:g.view];
    [g setTranslation:CGPointZero inView:g.view];
    if (g_fc_mode == 2) {
        float upp = g_fc_fscale * 2.0f / MAX(1.0f, (float)g.view.bounds.size.height);
        fc_fly_move(-d.x * upp, d.y * upp, 0);
        return;
    }
    double mpp = g_fc_want.range * 2.0 / MAX(1.0, g.view.bounds.size.height);   // map metres per point (rough)
    fc_move(-d.x * mpp, d.y * mpp);
}
- (void)zoomInDown { g_fc_zoom_dir = -1; }
- (void)zoomOutDown { g_fc_zoom_dir = 1; }
- (void)zoomUp { g_fc_zoom_dir = 0; }
- (void)pinch:(UIPinchGestureRecognizer *)g {
    if (g_fc_mode == 2) { fc_fly_push((g.scale - 1) * g_fc_fscale * 1.5f); g.scale = 1; return; }
    if (g.scale > 0.01) g_fc_want.range = MAX(1.0, MIN(g_fc_saved.range * 40.0, g_fc_want.range / g.scale));
    g.scale = 1;
}
- (void)twist:(UIRotationGestureRecognizer *)g {
    if (g_fc_mode == 2) { g_fc_yaw = fc_norm(g_fc_yaw - g.rotation * 180.0f / (float)M_PI); g.rotation = 0; return; }
    double k = [self deg];
    g_fc_want.heading = fmod(g_fc_want.heading - g.rotation * 180.0 / M_PI * k, 360.0 * k);
    g.rotation = 0;
}
// touches on the sticks and buttons are theirs, not the pad's swipe gestures
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)t {
    return t.view == g.view;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b {
    return YES;
}
@end
static WSFreeCamTarget *g_fc_target = nil;

static UIButton *fc_pill(NSString *title, SEL sel) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
    b.layer.cornerRadius = 18;
    if (sel) [b addTarget:g_fc_target action:sel forControlEvents:UIControlEventTouchUpInside];
    [b sizeToFit];
    b.bounds = CGRectMake(0, 0, b.bounds.size.width + 32, MAX(36.0, b.bounds.size.height + 4));
    return b;
}

static void fc_layout_pad(void) {
    UIView *v = mt_unity_view();
    if (!v) return;
    if (!g_fc_pad || g_fc_pad.superview != v) {
        [g_fc_pad removeFromSuperview];
        g_fc_pad = [[UIView alloc] initWithFrame:v.bounds];
        g_fc_pad.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        g_fc_pad.backgroundColor = UIColor.clearColor;
        g_fc_pad.multipleTouchEnabled = YES;
        UIPanGestureRecognizer *one = [[UIPanGestureRecognizer alloc] initWithTarget:g_fc_target action:@selector(orbit:)];
        one.minimumNumberOfTouches = 1; one.maximumNumberOfTouches = 1;
        UIPanGestureRecognizer *two = [[UIPanGestureRecognizer alloc] initWithTarget:g_fc_target action:@selector(slide:)];
        two.minimumNumberOfTouches = 2; two.maximumNumberOfTouches = 2;
        UIPinchGestureRecognizer *pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:g_fc_target action:@selector(pinch:)];
        UIRotationGestureRecognizer *rot = [[UIRotationGestureRecognizer alloc] initWithTarget:g_fc_target action:@selector(twist:)];
        UITapGestureRecognizer *dbl = [[UITapGestureRecognizer alloc] initWithTarget:g_fc_target action:@selector(reset)];
        dbl.numberOfTapsRequired = 2;
        for (UIGestureRecognizer *g in @[ one, two, pinch, rot, dbl ]) { g.delegate = g_fc_target; [g_fc_pad addGestureRecognizer:g]; }

        UILabel *hint = [UILabel new];
        hint.text = @"FREE CAMERA  ·  left stick: move  ·  right stick: look  ·  + / − : zoom";
        hint.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        hint.textColor = UIColor.whiteColor;
        hint.textAlignment = NSTextAlignmentCenter;
        hint.numberOfLines = 2;
        hint.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
        hint.layer.cornerRadius = 10;
        hint.clipsToBounds = YES;
        hint.tag = 1;
        [g_fc_pad addSubview:hint];
        UIButton *reset = fc_pill(@"Reset", @selector(reset)); reset.tag = 2;
        UIButton *done = fc_pill(@"Done", @selector(done)); done.tag = 3;
        [g_fc_pad addSubview:reset];
        [g_fc_pad addSubview:done];
        WSFcStick *ms = [[WSFcStick alloc] initWithOut:&g_fc_stick_move label:@"MOVE"]; ms.tag = 4;
        WSFcStick *ls = [[WSFcStick alloc] initWithOut:&g_fc_stick_look label:@"LOOK"]; ls.tag = 5;
        [g_fc_pad addSubview:ms];
        [g_fc_pad addSubview:ls];
        UIButton *zin = fc_pill(@"+", nil), *zout = fc_pill(@"−", nil);
        zin.tag = 6; zout.tag = 7;
        for (UIButton *z in @[ zin, zout ]) {
            z.titleLabel.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
            z.bounds = CGRectMake(0, 0, 48, 48);
            z.layer.cornerRadius = 24;
            [z addTarget:g_fc_target action:@selector(zoomUp)
                forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
            [g_fc_pad addSubview:z];
        }
        [zin addTarget:g_fc_target action:@selector(zoomInDown) forControlEvents:UIControlEventTouchDown];
        [zout addTarget:g_fc_target action:@selector(zoomOutDown) forControlEvents:UIControlEventTouchDown];
        [v addSubview:g_fc_pad];
    }
    CGRect b = v.bounds;
    UIEdgeInsets s = v.safeAreaInsets;
    UIView *hint = [g_fc_pad viewWithTag:1], *reset = [g_fc_pad viewWithTag:2], *done = [g_fc_pad viewWithTag:3];
    CGFloat top = s.top + 10;
    hint.frame = CGRectMake(16, top, b.size.width - 32, 34);
    CGFloat y = top + 34 + 10;
    done.frame = CGRectMake(b.size.width - 16 - done.bounds.size.width, y, done.bounds.size.width, done.bounds.size.height);
    reset.frame = CGRectMake(16, y, reset.bounds.size.width, reset.bounds.size.height);
    UIView *ms = [g_fc_pad viewWithTag:4], *ls = [g_fc_pad viewWithTag:5];
    UIView *zin = [g_fc_pad viewWithTag:6], *zout = [g_fc_pad viewWithTag:7];
    CGFloat by = b.size.height - MAX(s.bottom, 12.0) - 24 - 66;     // stick centres
    ms.center = CGPointMake(MAX(s.left, 0.0) + 24 + 66, by);
    ls.center = CGPointMake(b.size.width - MAX(s.right, 0.0) - 24 - 66, by);
    zin.center = CGPointMake(ls.center.x - 30, by - 66 - 40);
    zout.center = CGPointMake(ls.center.x + 30, by - 66 - 40);
    g_fc_pad.hidden = NO;
    [v bringSubviewToFront:g_fc_pad];
    if (g_fc_btn) g_fc_btn.hidden = YES;
}

static void fc_exit(bool restore) {
    if (!g_fc_active) return;
    g_fc_active = false;
    g_fc_stick_move = g_fc_stick_look = CGPointZero;
    g_fc_zoom_dir = 0;
    int mode = g_fc_mode;
    g_fc_mode = 0;
    if (mode == 2) {
        if (restore && r3_alive(g_fc_tr)) {
            ((r3_setv3)g_r3[R3_SETPOS])(g_fc_tr, g_fc_fpos0, NULL);
            ((r3_setv3)g_r3[R3_SETEULER])(g_fc_tr, g_fc_feul0, NULL);
        }
        g_fc_tr = NULL;
    } else if (restore && r3_alive(g_fc_mvh)) {
        g_fc_want = g_fc_saved;
        g_fc_active = true; fc_apply(); g_fc_active = false;   // flyToParams + look-at back to normal
        if (g_fc_gps_off >= 0) *((uint8_t *)g_fc_mvh + g_fc_gps_off) = g_fc_saved_gps;
    }
    g_fc_pad.hidden = YES;
    WLOG(@"free cam: off");
}

static void fc_toggle(void) {
    bool on = !fc_enabled();
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:FC_PREF_ON];
    ws_haptic_select();
    ls_set_label();
    if (!on) fc_exit(true);
    WLOG(@"free cam: setting %s", on ? "ON" : "OFF");
}

static void fc_button_show(bool show) {
    UIView *v = mt_unity_view();
    if (!v) return;
    if (show && (!g_fc_btn || g_fc_btn.superview != v)) {
        [g_fc_btn removeFromSuperview];
        g_fc_btn = [UIButton buttonWithType:UIButtonTypeSystem];
        UIImage *img = nil;
        if (@available(iOS 13.0, *))
            img = [UIImage systemImageNamed:@"video.fill"
                         withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightBold]];
        if (img) [g_fc_btn setImage:img forState:UIControlStateNormal];
        else [g_fc_btn setTitle:@"CAM" forState:UIControlStateNormal];
        g_fc_btn.tintColor = UIColor.whiteColor;
        g_fc_btn.backgroundColor = [UIColor colorWithWhite:0 alpha:0.5];
        g_fc_btn.layer.cornerRadius = 22;
        g_fc_btn.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.7].CGColor;
        g_fc_btn.layer.borderWidth = 1.5;
        [g_fc_btn addTarget:g_fc_target action:@selector(tapButton) forControlEvents:UIControlEventTouchUpInside];
        [v addSubview:g_fc_btn];
    }
    if (!g_fc_btn) return;
    CGRect b = v.bounds;
    g_fc_btn.frame = CGRectMake(12 + v.safeAreaInsets.left, b.size.height * 0.42, 44, 44);
    g_fc_btn.hidden = !show || g_fc_active;
    if (show) [v bringSubviewToFront:g_fc_btn];
}

// every frame: keep the camera where the pad says
static void fc_frame(void) {
    static CFTimeInterval last = 0;
    CFTimeInterval now = CACurrentMediaTime();
    double dt = (last && now > last) ? MIN(0.1, now - last) : 1.0 / 60.0;
    last = now;
    if (!g_fc_active) return;
    if (g_fc_mode == 2) {
        CGPoint mv = g_fc_stick_move, lk = g_fc_stick_look;
        float sp = g_fc_fscale * 1.0f * (float)dt;
        if (mv.x || mv.y) fc_fly_move(mv.x * sp, -mv.y * sp, 0);
        if (lk.x || lk.y) {
            g_fc_yaw = fc_norm(g_fc_yaw + lk.x * 90.0f * (float)dt);
            g_fc_pitch = MAX(-89.0f, MIN(89.0f, g_fc_pitch + lk.y * 60.0f * (float)dt));
        }
        if (g_fc_zoom_dir) fc_fly_push(-g_fc_zoom_dir * sp);
        fc_fly_apply();
        return;
    }
    // v216: sticks and zoom buttons, scaled by time so speed doesn't depend on frame rate
    double k = g_fc_rad ? M_PI / 180.0 : 1.0;
    CGPoint mv = g_fc_stick_move, lk = g_fc_stick_look;
    if (mv.x || mv.y) {
        double speed = MAX(20.0, g_fc_want.range) * 1.2;          // metres/s: further out = faster
        fc_move(mv.x * speed * dt, -mv.y * speed * dt);
    }
    if (lk.x || lk.y) {
        g_fc_want.heading = fmod(g_fc_want.heading + lk.x * 110.0 * k * dt, 360.0 * k);
        g_fc_want.tilt = MAX(0.0, MIN(89.0 * k, g_fc_want.tilt - lk.y * 55.0 * k * dt));
    }
    if (g_fc_zoom_dir)
        g_fc_want.range = MAX(1.0, MIN(g_fc_saved.range * 40.0, g_fc_want.range * pow(2.2, g_fc_zoom_dir * dt)));
    fc_apply();
}

// 4x a second: are we on the map, is the button wanted
static void fc_tick(void) {
    if (!g_game_live || !g_fc_ready) return;
    bool want = fc_enabled();
    if (!want) { fc_exit(true); fc_button_show(false); return; }
    bool map = fc_find_handler();
    if (map) {
        if (!g_fc_type_ep) g_fc_type_ep = mt_type("Niantic.Holoholo.Encounter.EncounterPokemon, Assembly-CSharp");
        void *ep = looks_like_ptr(g_fc_type_ep) ? ((qc_static1)g_qc[QC_FINDOBJ])(NULL, g_fc_type_ep, NULL) : NULL;
        if (r3_alive(ep)) map = false;   // in a catch: the map camera isn't the one you see
    }
    if (map && !fc_main_is_map()) map = false;   // a PokeStop/gym/menu camera is in charge
    g_fc_on_map = map;
    // v220: every screen -- the map uses the look-at camera, anything else flies Camera.main
    if (g_fc_active && g_fc_mode == 1 && !map) fc_exit(false);
    if (g_fc_active && g_fc_mode == 2 && (map || fc_main_cam_tr() != g_fc_tr)) fc_exit(false);   // screen changed
    fc_button_show(map || fc_main_cam_tr() != NULL);
    if (g_fc_active) fc_layout_pad();
}

static bool install_free_cam(void) {
    if (!g_r3_fn_ok) { WLOG(@"free cam: Unity lookups missing -- off"); return false; }
    g_fc_target = [WSFreeCamTarget new];
    g_fc_ready = true;
    WLOG(@"free cam: armed (%s)", fc_enabled() ? "ON" : "OFF");
    return true;
}
