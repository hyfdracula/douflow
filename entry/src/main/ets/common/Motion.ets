import curves from '@ohos.curves';

export const MOTION_VIVID: string = 'vivid';
export const MOTION_CLASSIC: string = 'classic';

/**
 * 真实空间距离瀑布绽放追踪器：
 * 通过 onAreaChange 记录每张独立圆角卡片与分组标题的真实纵向中心坐标（vp），
 * 以恒定空间波速 0.32 ms/vp（封顶 340ms）换算首屏错峰延时；
 * 非响应式普通 Map，零多余重绘；长列表第 19 项起直接 IDENTITY 保持 120Hz 流畅。
 */
export class BloomWaveTracker {
  private centers: Map<string, number> = new Map<string, number>();

  record(key: string, area: Area): void {
    const gy: number = Number(area.globalPosition.y);
    const h: number = Number(area.height);
    if (!Number.isFinite(gy) || !Number.isFinite(h)) {
      return;
    }
    const centerY: number = gy + (h > 0 ? h * 0.5 : 0);
    this.centers.set(key, centerY);
  }

  reset(): void {
    this.centers.clear();
  }

  distanceOf(key: string, fallbackDistanceVp: number): number {
    const cy: number | undefined = this.centers.get(key);
    if (cy === undefined) {
      return fallbackDistanceVp > 0 ? fallbackDistanceVp : 0;
    }
    let originY: number = cy;
    let hasVisible: boolean = false;
    this.centers.forEach((v: number) => {
      if (v >= 0) {
        if (!hasVisible || v < originY) {
          originY = v;
          hasVisible = true;
        }
      }
    });
    if (!hasVisible) {
      this.centers.forEach((v: number) => {
        if (v < originY) {
          originY = v;
        }
      });
    }
    const dist: number = cy - originY;
    return dist > 0 ? dist : 0;
  }
}

/**
 * HarmonyOS 6 统一物理曲线内核（集中收口，快慢有序，零跳变）：
 * - unifiedElastic        : springMotion(0.44, 0.82)
 * - unifiedElasticScroll  : interpolatingSpring(0, 1, 203.917, 23.419)
 * - iconFlyScaleSpring    : springMotion(0.34, 0.72)
 * - iconFlyRotateSpring   : springMotion(0.48, 0.66)
 * - springPhysics         : springMotion(0.34, 0.88)
 * - springSnappy          : springMotion(0.24, 0.84)
 * - springFollow          : responsiveSpringMotion(0.28, 0.88)
 * - flagshipParallax      : springMotion(0.38, 0.90)
 * - flagshipSheet         : springMotion(0.32, 0.88)
 * - std                   : cubicBezierCurve(0.2, 0.72, 0.32, 1)
 */
export class Motion {
  static readonly fade: number = 160;
  static readonly move: number = 220;
  static readonly emph: number = 320;

  static readonly CARD_AXIS_SCALE_START: number = 0.04;
  static readonly BLOOM_MS_PER_VP: number = 0.32;
  static readonly BLOOM_MAX_STAGGER_MS: number = 340;
  static readonly BLOOM_FALLBACK_STEP_VP: number = 96;
  static readonly BLOOM_MAX_ITEMS: number = 18;
  static readonly BASE_DELAY_PRIMARY: number = 16;
  static readonly BASE_DELAY_SECONDARY: number = 112;

  static readonly HDR_PRIMARY_RIGHT_OUTER_X: number = -280;
  static readonly HDR_PRIMARY_RIGHT_OUTER_DELAY: number = 10;
  static readonly HDR_PRIMARY_RIGHT_INNER_X: number = -240;
  static readonly HDR_PRIMARY_RIGHT_INNER_DELAY: number = 52;
  static readonly HDR_PRIMARY_LEFT_X: number = -210;
  static readonly HDR_PRIMARY_LEFT_DELAY: number = 118;

  static readonly HDR_SUB_RIGHT_X: number = -150;
  static readonly HDR_SUB_RIGHT_DELAY: number = 40;
  static readonly HDR_SUB_TITLE_X: number = -110;
  static readonly HDR_SUB_TITLE_DELAY: number = 78;
  static readonly HDR_SUB_BACK_X: number = -64;
  static readonly HDR_SUB_BACK_DELAY: number = 160;

  static readonly ICON_BEAT1_OFFSET_MS: number = 64;
  static readonly ICON_BEAT2_OFFSET_MS: number = 88;

  static readonly std = curves.cubicBezierCurve(0.2, 0.72, 0.32, 1);
  static readonly unifiedElastic = curves.springMotion(0.44, 0.82);
  static readonly unifiedElasticScroll = curves.interpolatingSpring(0, 1, 203.917, 23.419);
  static readonly layoutMorphSpring = curves.springMotion(0.50, 0.84);
  static readonly iconFlyScaleSpring = curves.springMotion(0.34, 0.72);
  static readonly iconFlyRotateSpring = curves.springMotion(0.48, 0.66);
  static readonly springPhysics = curves.springMotion(0.34, 0.88);
  static readonly springSnappy = curves.springMotion(0.24, 0.84);
  static readonly springFollow = curves.responsiveSpringMotion(0.28, 0.88);

  private static cachedNumTrans: NumericTextTransition | undefined = undefined;
  private static cachedReplaceFx: ReplaceSymbolEffect | undefined = undefined;

  static normalize(raw: string): string {
    return raw === MOTION_CLASSIC ? MOTION_CLASSIC : MOTION_VIVID;
  }

  static isFlagship(mode?: string): boolean {
    if (mode !== undefined) {
      return mode !== MOTION_CLASSIC;
    }
    const stored: string | undefined = AppStorage.get<string>('motionMode');
    return stored !== MOTION_CLASSIC;
  }

  static isEnterSuppressed(): boolean {
    const until: number | undefined = AppStorage.get<number>('themeSuppressUntil');
    return until !== undefined && Date.now() < until;
  }

  static baseElastic(delayMs: number = 0): AnimateParam {
    if (delayMs > 0) {
      const delayed: AnimateParam = { delay: delayMs, curve: Motion.unifiedElastic };
      return delayed;
    }
    const opts: AnimateParam = { curve: Motion.unifiedElastic };
    return opts;
  }

  static flagshipSpring(delayMs: number = 0): AnimateParam {
    if (delayMs > 0) {
      const delayed: AnimateParam = { delay: delayMs, curve: Motion.springPhysics };
      return delayed;
    }
    const opts: AnimateParam = { curve: Motion.springPhysics };
    return opts;
  }

  static flagshipSnappy(delayMs: number = 0): AnimateParam {
    if (delayMs > 0) {
      const delayed: AnimateParam = { delay: delayMs, curve: Motion.springSnappy };
      return delayed;
    }
    const opts: AnimateParam = { curve: Motion.springSnappy };
    return opts;
  }

  static flagshipFollow(): AnimateParam {
    const opts: AnimateParam = { curve: Motion.springFollow };
    return opts;
  }

  static flagshipSheet(): AnimateParam {
    const opts: AnimateParam = { curve: curves.springMotion(0.32, 0.88) };
    return opts;
  }

  static flagshipParallax(): AnimateParam {
    const opts: AnimateParam = { curve: curves.springMotion(0.38, 0.90) };
    return opts;
  }

  static fadeOpts(durationMs: number = Motion.fade): AnimateParam {
    const opts: AnimateParam = { duration: durationMs, curve: Motion.std };
    return opts;
  }

  /** 阅读型容器展开/收起专用无回弹贝塞尔（220ms std） */
  static readingOpts(): AnimateParam {
    const opts: AnimateParam = { duration: Motion.move, curve: Motion.std };
    return opts;
  }

  static bloomDelayByDistance(distanceVp: number, baseDelay: number = Motion.BASE_DELAY_PRIMARY): number {
    const d: number = distanceVp > 0 ? distanceVp : 0;
    const raw: number = Math.round(d * Motion.BLOOM_MS_PER_VP);
    const clamped: number = raw > Motion.BLOOM_MAX_STAGGER_MS ? Motion.BLOOM_MAX_STAGGER_MS : raw;
    return baseDelay + clamped;
  }

  static bloomOpacityAnimByDist(
    distanceVp: number,
    mode: string,
    baseDelay: number = Motion.BASE_DELAY_PRIMARY
  ): AnimateParam | undefined {
    if (!Motion.isFlagship(mode) || distanceVp < 0) {
      return undefined;
    }
    const opts: AnimateParam = {
      duration: 175,
      delay: Motion.bloomDelayByDistance(distanceVp, baseDelay),
      curve: Motion.std
    };
    return opts;
  }

  static bloomTransformAnimByDist(
    distanceVp: number,
    mode: string,
    baseDelay: number = Motion.BASE_DELAY_PRIMARY
  ): AnimateParam | undefined {
    if (!Motion.isFlagship(mode) || distanceVp < 0) {
      return undefined;
    }
    const opts: AnimateParam = {
      delay: Motion.bloomDelayByDistance(distanceVp, baseDelay),
      curve: Motion.unifiedElastic
    };
    return opts;
  }

  static iconOpacityAnim(cardDelay: number, mode: string): AnimateParam | undefined {
    if (!Motion.isFlagship(mode)) {
      return undefined;
    }
    const opts: AnimateParam = {
      duration: 95,
      delay: cardDelay + Motion.ICON_BEAT1_OFFSET_MS,
      curve: Motion.std
    };
    return opts;
  }

  static iconScaleAnim(cardDelay: number, mode: string): AnimateParam | undefined {
    if (!Motion.isFlagship(mode)) {
      return undefined;
    }
    const opts: AnimateParam = {
      delay: cardDelay + Motion.ICON_BEAT1_OFFSET_MS,
      curve: Motion.iconFlyScaleSpring
    };
    return opts;
  }

  static iconRotateAnim(cardDelay: number, mode: string): AnimateParam | undefined {
    if (!Motion.isFlagship(mode)) {
      return undefined;
    }
    const opts: AnimateParam = {
      delay: cardDelay + Motion.ICON_BEAT2_OFFSET_MS,
      curve: Motion.iconFlyRotateSpring
    };
    return opts;
  }

  static iconTapSpinAnim(mode: string): AnimateParam {
    const opts: AnimateParam = {
      curve: Motion.isFlagship(mode) ? Motion.iconFlyRotateSpring : Motion.springSnappy
    };
    return opts;
  }

  static headerSweepAnim(delayMs: number, mode: string): AnimateParam | undefined {
    if (!Motion.isFlagship(mode)) {
      return undefined;
    }
    const opts: AnimateParam = {
      delay: delayMs,
      curve: Motion.unifiedElastic
    };
    return opts;
  }

  static headerOpacityAnim(delayMs: number, mode: string): AnimateParam | undefined {
    if (!Motion.isFlagship(mode)) {
      return undefined;
    }
    const opts: AnimateParam = {
      duration: 160,
      delay: delayMs,
      curve: Motion.std
    };
    return opts;
  }

  static oneByOneAnim(
    idx: number,
    mode: string,
    stepMs: number = 34,
    baseDelay: number = 12
  ): AnimateParam {
    if (!Motion.isFlagship(mode)) {
      return Motion.flagshipSpring();
    }
    const clampedIdx: number = idx < 0 ? 0 : (idx > 10 ? 10 : idx);
    const opts: AnimateParam = {
      delay: baseDelay + clampedIdx * stepMs,
      curve: Motion.unifiedElastic
    };
    return opts;
  }

  static horizontalSlide(forward: boolean, mode: string): TransitionEffect {
    if (!Motion.isFlagship(mode)) {
      return TransitionEffect.OPACITY.animation({ duration: 150, curve: Motion.std });
    }
    const anim: AnimateParam = Motion.flagshipParallax();
    const enterX: string = forward ? '26%' : '-26%';
    const exitX: string = forward ? '-18%' : '18%';
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 170, curve: Motion.std })
        .combine(TransitionEffect.translate({ x: enterX }).animation(anim)),
      TransitionEffect.OPACITY.animation({ duration: 130, curve: Motion.std })
        .combine(TransitionEffect.translate({ x: exitX }).animation(anim))
    );
  }

  static panelTransition(mode: string): TransitionEffect {
    const enterAnim: AnimateParam = Motion.isFlagship(mode) ? Motion.flagshipSpring() : Motion.flagshipSnappy();
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 150, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }).animation(enterAnim))
        .combine(TransitionEffect.translate({ y: 10 }).animation(enterAnim)),
      TransitionEffect.OPACITY.animation({ duration: 120, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }).animation({ duration: 120, curve: Motion.std }))
    );
  }

  static fabTransition(mode: string): TransitionEffect {
    const enterAnim: AnimateParam = Motion.flagshipSnappy();
    const startScale: number = Motion.isFlagship(mode) ? 0.78 : 0.90;
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 140, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: startScale, y: startScale }).animation(enterAnim))
        .combine(TransitionEffect.translate({ y: 14 }).animation(enterAnim)),
      TransitionEffect.OPACITY.animation({ duration: 120, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.88, y: 0.88 }).animation({ duration: 120, curve: Motion.std }))
    );
  }

  static bubbleTransition(mode: string): TransitionEffect {
    const anim: AnimateParam = Motion.isFlagship(mode) ? Motion.baseElastic() : Motion.flagshipSnappy();
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 150, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.92, y: 0.92 }).animation(anim))
        .combine(TransitionEffect.translate({ y: 12 }).animation(anim)),
      TransitionEffect.OPACITY.animation({ duration: 120, curve: Motion.std })
    );
  }

  static popupMenuTransition(mode: string, anchorRight: boolean = true): TransitionEffect {
    const cx: string = anchorRight ? '94%' : '6%';
    if (!Motion.isFlagship(mode)) {
      return TransitionEffect.asymmetric(
        TransitionEffect.OPACITY.animation({ duration: 120, curve: Motion.std })
          .combine(TransitionEffect.scale({ x: 0.94, y: 0.94, centerX: cx, centerY: '0%' })
            .animation({ curve: Motion.springSnappy })),
        TransitionEffect.OPACITY.animation({ duration: 100, curve: Motion.std })
      );
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 130, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.84, y: 0.84, centerX: cx, centerY: '0%' })
          .animation({ curve: Motion.springSnappy }))
        .combine(TransitionEffect.translate({ y: -5 }).animation({ curve: Motion.springSnappy })),
      TransitionEffect.OPACITY.animation({ duration: 100, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.90, y: 0.90, centerX: cx, centerY: '0%' })
          .animation({ duration: 100, curve: Motion.std }))
    );
  }

  static pillFloatTransition(): TransitionEffect {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 150, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.84, y: 0.84 }).animation({ curve: Motion.springSnappy }))
        .combine(TransitionEffect.translate({ y: 12 }).animation({ curve: Motion.springSnappy })),
      TransitionEffect.OPACITY.animation({ duration: 120, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.9, y: 0.9 }).animation({ duration: 120, curve: Motion.std }))
    );
  }

  /** 鸿蒙原生正整数数字翻滚（严格仅绑定在纯正整数 > 0 且无后缀的独立 Text 节点上） */
  static numTransition(): Optional<ContentTransition> {
    if (Motion.cachedNumTrans === undefined) {
      const opts: NumericTextTransitionOptions = {
        flipDirection: FlipDirection.DOWN,
        enableBlur: false
      };
      Motion.cachedNumTrans = new NumericTextTransition(opts);
    }
    return Motion.cachedNumTrans;
  }

  static numTransitionIfPos(value: number): Optional<ContentTransition> {
    if (value > 0 && value < 10000 && Math.floor(value) === value) {
      return Motion.numTransition();
    }
    return undefined;
  }

  static geoId(id: string): string {
    return id;
  }

  static replaceEffect(): ReplaceSymbolEffect {
    if (Motion.cachedReplaceFx === undefined) {
      Motion.cachedReplaceFx = new ReplaceSymbolEffect(EffectScope.WHOLE, ReplaceEffectType.CROSS_FADE);
    }
    return Motion.cachedReplaceFx;
  }

  static bounceEffect(dir: EffectDirection): BounceSymbolEffect {
    return new BounceSymbolEffect(EffectScope.WHOLE, dir);
  }
}
