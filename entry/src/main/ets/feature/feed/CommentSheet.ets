import { EmptyStateView, GlassSymbolButton } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { AiFlowGlow } from '../../common/MotionWidgets';
import { SafeArea } from '../../common/SafeArea';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { DouCommentItem, UserProfileRouteParam } from '../../common/Types';
import { CommentPageResult, DouInteractApi } from '../../core/api/DouInteractApi';
import { DouHttp } from '../../core/net/DouHttp';

/**
 * 旗舰液态玻璃评论抽屉（落地 HarmonyOS 6 聊天/输入流规范）：
 * - 托管 KeyboardAvoidMode.NONE，列表底部占位恒定为静息常量，通过 Rosen GPU .translate 1:1 物理耦合软键盘；
 * - 底部多层悬浮堆栈（回复对象提示条 + 液态玻璃输入栏）按运动方向 one-by-one 依次跟随；
 * - 原地液态玻璃长文编辑展开（不卸载 TextArea 保持输入焦点，220ms std 无回弹过渡 + 顶栏拖拽收起）；
 * - 纯正整数评论数绑定 NumericTextTransition 翻滚，二级楼中楼平滑展开。
 */
@Component
export struct CommentSheetContent {
  @Prop awemeId: string = '';
  @Prop commentCountHint: number = 0;
  onClose: () => void = () => {};
  onOpenUser: (param: UserProfileRouteParam) => void = () => {};
  onOpenLogin: () => void = () => {};
  onCountUpdated: (count: number) => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('kbHeightVp') @Watch('onKbChange') kbHeightVp: number = 0;

  @State private comments: DouCommentItem[] = [];
  @State private totalCount: number = 0;
  @State private cursor: number = 0;
  @State private hasMore: boolean = true;
  @State private loading: boolean = false;
  @State private errorMsg: string = '';

  @State private draftText: string = '';
  @State private sending: boolean = false;
  @State private replyTargetCid: string = '';
  @State private replyTargetName: string = '';
  @State private composerExpanded: boolean = false;
  @State private kbVisualLift: number = 0;
  @State private kbGoingUp: boolean = false;
  @State private dragDeltaY: number = 0;

  private readonly restingBottomPad: number = 88;
  private listScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.totalCount = this.commentCountHint;
    SafeArea.acquireKeyboardNone();
    void this.loadPage(true);
  }

  aboutToDisappear(): void {
    SafeArea.releaseKeyboardNone();
  }

  private onKbChange(): void {
    const target: number = this.kbHeightVp > 0 ? Math.max(0, this.kbHeightVp - this.bottomInset) : 0;
    this.kbGoingUp = target > this.kbVisualLift;
    this.getUIContext().animateTo(Motion.baseElastic(), () => {
      this.kbVisualLift = target;
    });
  }

  private async loadPage(reset: boolean): Promise<void> {
    if (this.loading || this.awemeId === '') {
      return;
    }
    this.loading = true;
    if (reset) {
      this.errorMsg = '';
    }
    const reqCursor: number = reset ? 0 : this.cursor;
    const res: CommentPageResult = await DouInteractApi.fetchComments(this.awemeId, reqCursor, 20);
    this.loading = false;
    if (reset && res.items.length === 0 && res.errorMsg !== '') {
      this.errorMsg = res.errorMsg;
      return;
    }
    if (reset) {
      this.comments = res.items;
    } else {
      const merged: DouCommentItem[] = [];
      for (let i: number = 0; i < this.comments.length; i++) {
        merged.push(this.comments[i]);
      }
      for (let i: number = 0; i < res.items.length; i++) {
        merged.push(res.items[i]);
      }
      this.comments = merged;
    }
    this.cursor = res.cursor;
    this.hasMore = res.hasMore;
    if (res.total > 0) {
      this.totalCount = res.total;
      this.onCountUpdated(res.total);
    }
  }

  private async expandReplies(index: number): Promise<void> {
    if (index < 0 || index >= this.comments.length) {
      return;
    }
    const target: DouCommentItem = this.comments[index];
    if (target.repliesLoading) {
      return;
    }
    Haptics.tap();
    target.repliesLoading = true;
    this.refreshCommentRow(index, target);
    const res: CommentPageResult = await DouInteractApi.fetchCommentReplies(
      this.awemeId,
      target.cid,
      target.repliesCursor,
      10
    );
    target.repliesLoading = false;
    target.repliesLoaded = true;
    for (let i: number = 0; i < res.items.length; i++) {
      target.replies.push(res.items[i]);
    }
    target.repliesCursor = res.cursor;
    target.repliesHasMore = res.hasMore;
    this.refreshCommentRow(index, target);
  }

  private refreshCommentRow(idx: number, updated: DouCommentItem): void {
    const next: DouCommentItem[] = [];
    for (let i: number = 0; i < this.comments.length; i++) {
      next.push(i === idx ? updated : this.comments[i]);
    }
    this.comments = next;
  }

  private toggleLocalLike(idx: number): void {
    if (idx < 0 || idx >= this.comments.length) {
      return;
    }
    const c: DouCommentItem = this.comments[idx];
    c.isDigged = !c.isDigged;
    c.diggCount = Math.max(0, c.diggCount + (c.isDigged ? 1 : -1));
    Haptics.tap();
    this.refreshCommentRow(idx, c);
  }

  private async submitComment(): Promise<void> {
    const text: string = this.draftText.trim();
    if (text === '' || this.sending) {
      return;
    }
    if (!DouHttp.isLoggedIn()) {
      Haptics.warn();
      Toast.info('请先登录抖音账号再发表评论');
      this.onOpenLogin();
      return;
    }
    this.sending = true;
    Haptics.confirm();
    const published: DouCommentItem | null = await DouInteractApi.publishComment(
      this.awemeId,
      text,
      this.replyTargetCid
    );
    this.sending = false;
    if (published !== null) {
      Haptics.success();
      this.draftText = '';
      this.replyTargetCid = '';
      this.replyTargetName = '';
      this.getUIContext().animateTo(Motion.readingOpts(), () => {
        this.composerExpanded = false;
      });
      const next: DouCommentItem[] = [published];
      for (let i: number = 0; i < this.comments.length; i++) {
        next.push(this.comments[i]);
      }
      this.comments = next;
      this.totalCount += 1;
      this.onCountUpdated(this.totalCount);
      Toast.ok('评论已发送');
    } else {
      Toast.err('评论发送失败，可能触发风控或登录态已过期');
    }
  }

  private expandedMaxHeight(): number {
    const usable: number = Math.max(180, this.winHeightVp * 0.52 - this.kbVisualLift);
    return Math.min(320, usable);
  }

  @Builder
  private CommentRow(item: DouCommentItem, idx: number) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Image(item.authorAvatar)
          .width(34)
          .height(34)
          .borderRadius(17)
          .objectFit(ImageFit.Cover)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            if (item.authorSecUid !== '') {
              Haptics.tap();
              this.onOpenUser({
                secUid: item.authorSecUid,
                nickname: item.authorName,
                avatar: item.authorAvatar
              });
            }
          })

        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text(item.authorName)
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.dim)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 180 })
            if (item.isAuthorDigged) {
              Text('作者赞过')
                .fontSize(10)
                .fontColor(Tokens.accent)
                .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
            }
          }

          Text(item.text)
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.fg)
            .lineHeight(20)
            .onClick(() => {
              Haptics.tap();
              this.replyTargetCid = item.cid;
              this.replyTargetName = item.authorName;
            })

          Row({ space: 12 }) {
            Text(Format.relativeTime(item.createTime) + (item.ipLabel !== '' ? ' · ' + item.ipLabel : ''))
              .fontSize(11)
              .fontColor(Tokens.dim2)

            Text('回复')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.dim)
              .onClick(() => {
                Haptics.tap();
                this.replyTargetCid = item.cid;
                this.replyTargetName = item.authorName;
              })

            Blank()

            Row({ space: 4 }) {
              SymbolGlyph(item.isDigged ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
                .fontSize(14)
                .fontColor([item.isDigged ? Tokens.accent : Tokens.dim2])
                .symbolEffect(Motion.replaceEffect(), item.isDigged ? 1 : 0)
              if (item.diggCount > 0) {
                Text(Format.count(item.diggCount))
                  .fontSize(11.5)
                  .fontColor(item.isDigged ? Tokens.accent : Tokens.dim2)
                  .contentTransition(Motion.numTransitionIfPos(item.diggCount))
              }
            }
            .padding({ left: 6, right: 2, top: 2, bottom: 2 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.toggleLocalLike(idx);
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 二级楼中楼回复区
          if (item.replies.length > 0) {
            Column({ space: 8 }) {
              ForEach(item.replies, (sub: DouCommentItem) => {
                Row({ space: 8 }) {
                  Image(sub.authorAvatar)
                    .width(22)
                    .height(22)
                    .borderRadius(11)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                  Column({ space: 2 }) {
                    Text(sub.authorName + (sub.replyToName !== '' ? ' 回复 ' + sub.replyToName : ''))
                      .fontSize(11.5)
                      .fontColor(Tokens.dim)
                    Text(sub.text)
                      .fontSize(13)
                      .fontColor(Tokens.fg)
                      .lineHeight(18)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
              }, (sub: DouCommentItem) => sub.cid)
            }
            .width('100%')
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .margin({ top: 4 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
          }

          if (item.replyCount > item.replies.length && item.repliesHasMore) {
            Row({ space: 4 }) {
              Text(item.repliesLoading
                ? '正在加载回复...'
                : ('展开 ' + Math.max(1, item.replyCount - item.replies.length) + ' 条回复'))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
              SymbolGlyph($r('sys.symbol.chevron_down'))
                .fontSize(11)
                .fontColor([Tokens.accent])
            }
            .padding({ top: 3, bottom: 2 })
            .onClick(() => {
              void this.expandReplies(idx);
            })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        // 抽屉标题栏
        Row({ space: 8 }) {
          Row({ space: 4 }) {
            Text('评论')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
            if (this.totalCount > 0) {
              Text(Format.count(this.totalCount))
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.dim)
                .contentTransition(Motion.numTransitionIfPos(this.totalCount))
            }
          }
          .alignItems(VerticalAlign.Center)

          Blank()

          GlassSymbolButton({
            symbol: $r('sys.symbol.arrow_clockwise'),
            label: '刷新评论',
            btnSize: 32,
            iconSize: 16,
            onTap: () => {
              void this.loadPage(true);
            }
          })

          GlassSymbolButton({
            symbol: $r('sys.symbol.xmark'),
            label: '关闭评论',
            btnSize: 32,
            iconSize: 16,
            onTap: () => {
              this.onClose();
            }
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 6, bottom: 10 })
        .alignItems(VerticalAlign.Center)

        if (this.loading && this.comments.length === 0) {
          Column({ space: 10 }) {
            LoadingProgress().width(32).height(32).color(Tokens.accent)
            Text('正在加载评论...').fontSize(Tokens.fsFoot).fontColor(Tokens.dim2)
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.errorMsg !== '' && this.comments.length === 0) {
          Column() {
            EmptyStateView({
              symbol: $r('sys.symbol.message'),
              title: '评论暂未就绪',
              desc: this.errorMsg,
              actionLabel: DouHttp.isLoggedIn() ? '重试' : '登录抖音',
              onAction: () => {
                if (DouHttp.isLoggedIn()) {
                  void this.loadPage(true);
                } else {
                  this.onOpenLogin();
                }
              }
            })
          }
          .layoutWeight(1)
        } else if (this.comments.length === 0) {
          Column() {
            EmptyStateView({
              symbol: $r('sys.symbol.message'),
              title: '还没有评论',
              desc: '抢占沙发，留下第一条精彩发言'
            })
          }
          .layoutWeight(1)
        } else {
          // 列表底部占位永远保持静息高度常量，通过 GPU translate 随键盘 1:1 跟随
          List({ scroller: this.listScroller }) {
            ForEach(this.comments, (item: DouCommentItem, idx: number) => {
              ListItem() {
                this.CommentRow(item, idx)
              }
            }, (item: DouCommentItem) => item.cid)

            ListItem() {
              Row() {
                if (this.loading) {
                  LoadingProgress().width(22).height(22).color(Tokens.accent)
                } else if (this.hasMore) {
                  Text('加载更多评论')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.accent)
                    .padding({ top: 10, bottom: 10 })
                    .onClick(() => {
                      void this.loadPage(false);
                    })
                } else {
                  Text('已显示全部评论')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                    .padding({ top: 10, bottom: 10 })
                }
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
            }

            ListItem() {
              Row().width('100%').height(this.restingBottomPad + this.bottomInset)
            }
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .onReachEnd(() => {
            if (this.hasMore && !this.loading) {
              void this.loadPage(false);
            }
          })
          .translate({ y: -this.kbVisualLift * 0.35 })
        }
      }
      .width('100%')
      .height('100%')

      // 底部悬浮液态玻璃输入总成（方向感知 one-by-one 依次跟随 + 原地展开长文编辑不卸载 TextArea）
      Column({ space: 6 }) {
        if (this.replyTargetName !== '') {
          Row({ space: 8 }) {
            Text('回复 @' + this.replyTargetName)
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.accent)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(13)
              .fontColor([Tokens.dim2])
              .onClick(() => {
                Haptics.soft();
                this.replyTargetCid = '';
                this.replyTargetName = '';
              })
          }
          .width('100%')
          .padding({ left: 14, right: 12, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.hdsOn ? Color.Transparent : Tokens.surface)
          .backgroundEffect(Mat.glassEffect(this.hdsOn, true))
          .border(Mat.glassRimBorder(this.hdsOn))
          .translate({ y: -this.kbVisualLift })
          .animation(Motion.oneByOneAnim(this.kbGoingUp ? 0 : 1, this.motionMode, 28, 0))
          .transition(Motion.panelTransition(this.motionMode))
        }

        Stack({ alignContent: Alignment.Center }) {
          if (this.sending) {
            AiFlowGlow({ radius: this.composerExpanded ? 20 : 24 })
          }
          Column({ space: 6 }) {
            if (this.composerExpanded) {
              Row() {
                Row()
                  .width(36)
                  .height(4)
                  .borderRadius(2)
                  .backgroundColor(Tokens.dim2)
                  .opacity(0.45)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 4, bottom: 2 })
              .gesture(
                PanGesture({ direction: PanDirection.Vertical })
                  .onActionUpdate((e: GestureEvent) => {
                    if (e.offsetY > 0) {
                      this.dragDeltaY = e.offsetY;
                    }
                  })
                  .onActionEnd(() => {
                    if (this.dragDeltaY > 42) {
                      Haptics.soft();
                      this.getUIContext().animateTo(Motion.readingOpts(), () => {
                        this.composerExpanded = false;
                        this.dragDeltaY = 0;
                      });
                    } else {
                      this.getUIContext().animateTo(Motion.flagshipSheet(), () => {
                        this.dragDeltaY = 0;
                      });
                    }
                  })
              )
            }

            Row({ space: 8 }) {
              TextArea({
                text: this.draftText,
                placeholder: this.replyTargetName !== ''
                  ? ('回复 @' + this.replyTargetName + '...')
                  : (DouHttp.isLoggedIn() ? '善语结善缘，恶言伤人心' : '登录后发表评论...')
              })
                .fontSize(Tokens.fsBody)
                .fontColor(Tokens.fg)
                .placeholderColor(Tokens.dim2)
                .backgroundColor(Color.Transparent)
                .layoutWeight(1)
                .constraintSize({
                  minHeight: this.composerExpanded ? 116 : 38,
                  maxHeight: this.composerExpanded ? this.expandedMaxHeight() : 88
                })
                .enterKeyType(this.composerExpanded ? EnterKeyType.NEW_LINE : EnterKeyType.Send)
                .onChange((v: string) => {
                  this.draftText = v;
                })
                .onSubmit(() => {
                  if (!this.composerExpanded) {
                    void this.submitComment();
                  }
                })

              Column({ space: 6 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph(this.composerExpanded
                    ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
                    : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                    .fontSize(14)
                    .fontColor([Tokens.dim])
                }
                .width(30)
                .height(30)
                .borderRadius(15)
                .backgroundColor(Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tap();
                  this.getUIContext().animateTo(Motion.readingOpts(), () => {
                    this.composerExpanded = !this.composerExpanded;
                  });
                })

                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.paperplane_fill'))
                    .fontSize(15)
                    .fontColor([this.draftText.trim() !== '' ? '#FFFFFF' : Tokens.dim2])
                }
                .width(34)
                .height(34)
                .borderRadius(17)
                .backgroundColor(this.draftText.trim() !== '' ? Tokens.accent : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  void this.submitComment();
                })
              }
              .alignItems(HorizontalAlign.Center)
            }
            .width('100%')
            .alignItems(VerticalAlign.Bottom)
          }
          .width('100%')
          .padding({ left: 14, right: 10, top: 8, bottom: 8 })
        }
        .width('100%')
        .borderRadius(this.composerExpanded ? 20 : 24)
        .backgroundColor(this.hdsOn ? Color.Transparent : Tokens.surface)
        .backgroundEffect(Mat.glassEffect(this.hdsOn, true))
        .border(Mat.glassRimBorder(this.hdsOn))
        .shadow(Mat.glassFloatShadow(this.hdsOn))
        .translate({ y: -this.kbVisualLift + this.dragDeltaY * 0.45 })
        .animation(Motion.oneByOneAnim(this.kbGoingUp ? 1 : 0, this.motionMode, 28, 0))
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: Math.max(10, this.bottomInset) })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.hdsOn
      ? (this.themeDark ? '#CC12151E' : '#EBF4F6F9')
      : Tokens.surface)
  }
}
