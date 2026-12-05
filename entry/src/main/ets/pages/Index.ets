import { common, Want } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { CUES, CulturalCue, REGIONS, RegionOption } from '../domain/Catalog';
import { BUBBLE_SIZE, BUBBLE_TOP, Bubble, BubbleCardArea, BubbleTarget, PhotoBox, bubbleCardArea, bubbleTargets,
  photoBox, usePhotoCover } from '../domain/Discovery';
import { PRIVACY_POLICY_URL } from '../config/Release';
import { CLOUD_AVAILABLE, CloudAnalysis, analyzeLocally } from '../services/Analysis';
import { decodeCapturedPhoto, PhotoFrame, selectPhoto } from '../services/Photos';
import { InlineCamera, cameraPermission } from '../services/InlineCamera';

import { systemDateTime } from '@kit.BasicServicesKit';
import { ParentDashboard } from '../components/ParentDashboard';
import { GRAY as MUTED, NAVY as INK, SKY, SURFACE, WASH, WHITE } from '../config/Palette';
import { BubbleViewingTime, FamilyRound } from '../domain/FamilyActivity';
import { FamilyJournal } from '../services/FamilyJournal';
import { verifyParent } from '../services/ParentAccess';

@Entry
@Component
struct Index {
  @State private phase: string = 'home';
  @State private photo: image.PixelMap | undefined = undefined;
  @State private photoWidth: number = 1;
  @State private photoHeight: number = 1;
  @State private stageWidth: number = 1;
  @State private stageHeight: number = 1;
  @State private dockHeight: number = 0;
  @State private cameraState: string = 'starting';
  @State private cameraAspect: number = 3 / 4;
  @State private bubbles: Bubble[] = [];
  @State private selection: string = '';
  @State private context: string = 'auto';
  @State private contextTitle: string = '不指定';
  @State private panel: string = '';
  @State private notice: string = '';
  @State private mode: string = 'local';
  @State private opening: boolean = false;
  @State private engineBusy: boolean = false;
  @State private trace: string = '';
  @State private parentAuthBusy: boolean = false;
  @State private parentBusy: boolean = false;
  @State private parentRecording: boolean = false;
  @State private parentNotice: string = '';
  @State private parentRounds: FamilyRound[] = [];
  private frame: PhotoFrame | undefined;
  private cloudTask: CloudAnalysis | undefined;
  private revision: number = 0;
  private active: boolean = true;
  private family: FamilyJournal = new FamilyJournal();
  private familyTimer: BubbleViewingTime = new BubbleViewingTime();
  private activeFamilyRound: FamilyRound | undefined;
  private familyRoundStarted: boolean = false;
  private pageVisible: boolean = true;
  private liveCamera: InlineCamera = new InlineCamera();
  private surfaceController: XComponentController = new XComponentController();
  private cameraSurface: string = '';
  private requestedSurface: string = '';
  private cameraVersion: number = 0;
  private promptedCamera: boolean = false;
  private pendingPermission: Promise<boolean> | undefined;
  private choosingAlbum: boolean = false;

  aboutToAppear(): void {
    this.active = true;
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
    void this.family.open(host).then((): void => { this.syncBubbleVisibility(); }).catch((): void => {});
  }

  onPageShow(): void {
    this.pageVisible = true;
    this.syncCamera();
    this.syncBubbleVisibility();
  }

  onPageHide(): void {
    this.pageVisible = false;
    this.syncCamera();
    if (this.panel === 'parent') this.closeParent();
    this.syncBubbleVisibility();
  }

  aboutToDisappear(): void {
    this.active = false;
    this.closeParent();
    this.closePhoto();
  }

  onBackPress(): boolean {
    if (this.panel === 'parent') {
      this.closeParent();
      return true;
    }
    if (this.panel !== '') {
      this.setPanel('');
      return true;
    }
    if (this.selection !== '') {
      this.dismissSentence();
      return true;
    }
    if (this.phase === 'analyzing') {
      this.cancelAnalysis();
      return true;
    }
    if (this.photo !== undefined) {
      this.closePhoto();
      return true;
    }
    return false;
  }

  private setPanel(panel: string): void {
    this.panel = panel;
    this.syncCamera();
    this.syncBubbleVisibility();
  }

  private uptime(): number {
    return systemDateTime.getUptime(systemDateTime.TimeType.ACTIVE);
  }

  private syncBubbleVisibility(): void {
    const visible = this.active && this.pageVisible && this.panel === '' && !this.parentAuthBusy &&
      this.phase === 'results' && this.hasBubbleSpace();
    if (visible && !this.familyRoundStarted) {
      this.activeFamilyRound = this.family.showRound();
      this.familyRoundStarted = this.activeFamilyRound !== undefined;
    }
    if (this.activeFamilyRound) this.familyTimer.setVisible(visible, this.uptime());
  }

  private resetFamilyRound(): void {
    this.activeFamilyRound = undefined;
    this.familyTimer = new BubbleViewingTime();
    this.familyRoundStarted = false;
  }

  private recordBubbleTap(): void {
    const round = this.activeFamilyRound;
    if (round) {
      this.family.tapRound(round, this.familyTimer.stop(this.uptime()));
      this.activeFamilyRound = undefined;
    }
  }

  private loadParentSnapshot(): void {
    const snapshot = this.family.snapshot();
    this.parentRounds = snapshot.rounds;
    this.parentRecording = snapshot.enabled;
    this.parentNotice = this.family.writeFailed ? '部分近期记录未能写入本机。' : '';
  }

  private async openParent(): Promise<void> {
    if (this.parentAuthBusy || this.opening || this.phase === 'analyzing') return;
    this.parentAuthBusy = true;
    this.setPanel('');
    this.notice = '';
    try {
      const authenticated = await verifyParent();
      if (!this.active || !authenticated) return;
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await this.family.open(host);
      if (!this.active) return;
      this.loadParentSnapshot();
      this.setPanel('parent');
    } catch {
      if (this.active) this.notice = '暂时打不开家长空间，请检查本机是否设置了锁屏密码。';
    } finally {
      this.parentAuthBusy = false;
      this.syncCamera();
      this.syncBubbleVisibility();
    }
  }

  private closeParent(): void {
    this.parentRounds = [];
    this.parentNotice = '';
    this.setPanel('');
  }

  private async saveParentSettings(recording: boolean, clear: boolean): Promise<void> {
    if (this.panel !== 'parent' || this.parentBusy) return;
    this.parentBusy = true;
    try {
      await this.family.updateSettings(recording, clear);
      this.resetFamilyRound();
      this.familyRoundStarted = this.phase === 'results';
      if (this.panel === 'parent') {
        this.loadParentSnapshot();
        if (clear) this.parentNotice = '参与记录已清除。';
      }
    } catch {
      if (this.panel === 'parent') this.parentNotice = '这次未能保存，请再试一次。';
    } finally {
      this.parentBusy = false;
    }
  }

  private dismissSentence(): void {
    this.selection = '';
  }

  private closePhoto(): void {
    this.revision += 1;
    this.cloudTask?.cancel();
    this.cloudTask = undefined;
    this.photo = undefined;
    this.dockHeight = 0;
    this.frame?.retire();
    this.frame = undefined;
    this.bubbles = [];
    this.dismissSentence();
    this.phase = 'home';
    this.resetFamilyRound();
    this.trace = '';
    this.notice = '';
    this.mode = 'local';
    this.setPanel('');
  }

  private syncCamera(retry: boolean = false): void {
    const visible = this.active && this.pageVisible && this.phase === 'home' && this.panel === '' &&
      !this.parentAuthBusy && !this.choosingAlbum && this.cameraSurface !== '' &&
      this.stageWidth >= 48 && this.stageHeight >= 48;
    if (!visible) {
      if (this.requestedSurface !== '') {
        this.requestedSurface = '';
        this.cameraVersion += 1;
        this.liveCamera.close();
      }
      return;
    }
    if (!retry && this.requestedSurface === this.cameraSurface) return;
    const surface = this.cameraSurface;
    this.requestedSurface = surface;
    this.cameraState = 'starting';
    void this.startCamera(surface, ++this.cameraVersion, retry || !this.promptedCamera);
  }

  private async startCamera(surface: string, version: number, ask: boolean): Promise<void> {
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
    try {
      if (!this.pendingPermission) {
        this.promptedCamera = this.promptedCamera || ask;
        this.pendingPermission = cameraPermission(host, ask);
      }
      const permission = this.pendingPermission;
      const allowed = await permission.finally((): void => {
        if (this.pendingPermission === permission) this.pendingPermission = undefined;
      });
      if (version !== this.cameraVersion) return;
      if (!allowed) {
        this.cameraState = 'permission';
        return;
      }
      await this.liveCamera.open(host, surface);
      if (version !== this.cameraVersion) return;
      this.cameraAspect = this.liveCamera.updateRotation();
      this.cameraState = 'ready';
    } catch {
      if (version === this.cameraVersion) {
        this.liveCamera.close();
        this.cameraState = 'unavailable';
      }
    }
  }

  private async acquire(fromCamera: boolean): Promise<void> {
    if (this.opening || this.phase === 'analyzing' || (fromCamera && this.cameraState !== 'ready')) return;
    const request = this.revision;
    let accepted = false;
    this.opening = true;
    this.choosingAlbum = !fromCamera;
    this.notice = '';
    this.syncCamera();
    try {
      const frame = fromCamera ? await decodeCapturedPhoto(await this.liveCamera.capture()) : await selectPhoto();
      if (!frame) return;
      if (!this.active || this.revision !== request || (fromCamera && !this.pageVisible)) {
        frame.retire();
        return;
      }
      this.closePhoto();
      this.frame = frame;
      this.photo = frame.pixelMap;
      this.photoWidth = frame.width;
      this.photoHeight = frame.height;
      this.phase = 'preview';
      accepted = true;
    } catch {
      if (this.revision === request && this.pageVisible) {
        this.notice = fromCamera ? '刚才没有拍好，可以再试一次。' : '暂时打不开照片，可以再试一次。';
        if (fromCamera) {
          this.liveCamera.close();
          this.requestedSurface = '';
        }
      }
    } finally {
      this.opening = false;
      this.choosingAlbum = false;
      this.syncCamera();
    }
    if (accepted && !CLOUD_AVAILABLE) void this.analyze('local');
  }

  private chooseRegion(option: RegionOption): void {
    this.setPanel('');
    if (this.context === option.id) return;
    this.context = option.id;
    this.contextTitle = option.title;
    if (this.photo) this.cancelAnalysis();
  }

  private cancelAnalysis(): void {
    this.revision += 1;
    this.cloudTask?.cancel();
    this.cloudTask = undefined;
    this.bubbles = [];
    this.dismissSentence();
    this.phase = this.photo ? 'preview' : 'home';
    this.resetFamilyRound();
    this.trace = '';
    this.notice = '';
    this.mode = 'local';
    this.setPanel('');
  }

  private async analyze(mode: string): Promise<void> {
    const frame = this.frame;
    if (!frame || this.engineBusy || this.opening || (mode === 'live' && !CLOUD_AVAILABLE)) return;
    const request = ++this.revision;
    const context = this.context;
    this.phase = 'analyzing';
    this.resetFamilyRound();
    this.mode = mode;
    this.setPanel('');
    this.bubbles = [];
    this.trace = '';
    this.notice = '';
    this.dismissSentence();
    this.engineBusy = true;
    frame.retain();
    try {
      let results: Bubble[] = [];
      if (mode === 'local') {
        results = await analyzeLocally(frame, context);
      } else {
        const task = new CloudAnalysis();
        this.cloudTask = task;
        const response = await task.run(frame, context);
        if (request !== this.revision || !this.active) return;
        this.trace = response.requestId;
        results = response.bubbles;
      }
      if (request !== this.revision || !this.active) return;
      this.bubbles = results;
      this.phase = results.length > 0 ? 'results' : 'empty';
      this.syncBubbleVisibility();
    } catch (error) {
      if (request !== this.revision || !this.active) return;
      this.phase = 'error';
      const issue = error as Error;
      this.notice = issue.message === 'privacy_check_blocked'
        ? '这张照片未通过本机隐私检查，仍可以在本机找线索。'
        : mode === 'live' ? '云端这次暂时无法完成，照片仍在本机页面中。'
          : '本机这次暂时没看清，可以换一张照片再试。';
    } finally {
      this.cloudTask = undefined;
      this.engineBusy = false;
      frame.drop();
    }
  }

  private openPolicy(): void {
    if (!/^https:\/\/[^\s]+$/.test(PRIVACY_POLICY_URL)) return;
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const want: Want = { action: 'ohos.want.action.viewData', uri: PRIVACY_POLICY_URL };
    void host.startAbility(want).catch((): void => { this.notice = '暂时打不开隐私政策链接。'; });
  }

  private photoHeightOnScreen(): number {
    if (this.phase === 'results') return this.stageHeight;
    const reserve = Math.min(230, this.stageHeight * (this.stageWidth > this.stageHeight ? 0.44 : 0.30));
    return Math.max(1, Math.round(this.stageHeight - Math.max(reserve, this.dockHeight)));
  }

  private photoFillsFrame(): boolean {
    return usePhotoCover(this.photoWidth, this.photoHeight, this.stageWidth, this.photoHeightOnScreen(), this.bubbles);
  }

  @Builder
  private topBar() {
    Row({ space: 10 }) {
      if (this.photo) {
        Button('重拍').height(44).padding({ left: 16, right: 16 }).fontSize(14).fontColor(WHITE)
          .backgroundColor('#99152344').backdropBlur(12).border({ width: 1, color: '#33FFFFFF' })
          .enabled(!this.opening)
          .onClick((): void => { this.closePhoto(); })
      }
      Blank().layoutWeight(1)
      Button('更多').height(44).padding({ left: 16, right: 16 }).fontSize(14).fontColor(WHITE)
        .backgroundColor('#99152344').backdropBlur(12).border({ width: 1, color: '#33FFFFFF' })
        .accessibilityText('更多选项')
        .enabled(!this.opening && this.phase !== 'analyzing')
        .onClick((): void => { this.setPanel('menu'); })
    }.width('100%').height(60).alignItems(VerticalAlign.Center).padding({ left: 18, right: 16 })
  }

  @Builder
  private cameraFooter() {
    Column({ space: 10 }) {
      if (this.notice !== '') {
        Text(this.notice).width('100%').padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .fontSize(14).fontColor(WHITE).textAlign(TextAlign.Center)
          .borderRadius(14).backgroundColor('#B3152344')
      }
      Row() {
        Button('相册').width(64).height(44).fontSize(14).fontColor(WHITE).backgroundColor('#99152344')
          .backdropBlur(12).border({ width: 1, color: '#33FFFFFF' })
          .enabled(!this.opening).onClick((): void => { void this.acquire(false); })
        Row() {
          Button({ type: ButtonType.Circle }) {
            Circle().width(54).height(54).fill(WHITE)
          }.width(66).height(66).padding(0).backgroundColor('#66152344').backdropBlur(12)
            .border({ width: 2, color: WHITE }).accessibilityText('拍照')
            .enabled(this.cameraState === 'ready' && !this.opening)
            .onClick((): void => { void this.acquire(true); })
        }.layoutWeight(1).justifyContent(FlexAlign.Center)
        Button(this.context === 'auto' ? '地区' : this.contextTitle).width(64).height(44)
          .fontSize(14).fontColor(WHITE).backgroundColor('#99152344')
          .backdropBlur(12).border({ width: 1, color: '#33FFFFFF' })
          .accessibilityText('场景地区，' + this.contextTitle)
          .enabled(!this.opening).onClick((): void => { this.setPanel('region'); })
      }.width('100%').alignItems(VerticalAlign.Center)
    }.width('100%').constraintSize({ maxWidth: 420 }).padding({ left: 22, right: 22, bottom: 22 })
  }

  @Builder
  private cameraSurfaceView() {
    Stack({ alignContent: Alignment.Center }) {
      XComponent({ id: 'culturalpop-camera', type: XComponentType.TEXTURE, controller: this.surfaceController })
        .width(Math.max(this.stageWidth, this.stageHeight * this.cameraAspect))
        .height(Math.max(this.stageHeight, this.stageWidth / this.cameraAspect))
        .accessibilityLevel('no')
        .onLoad((): void => {
          this.cameraSurface = this.surfaceController.getXComponentSurfaceId();
          this.syncCamera();
        })
        .onDestroy((): void => {
          this.cameraSurface = '';
          this.syncCamera();
        })
      if (this.cameraState !== 'ready') {
        Column({ space: 10 }) {
          if (this.cameraState === 'starting') {
            Text('正在打开相机…').fontSize(15).fontColor(WHITE)
          } else {
            Text(this.cameraState === 'permission' ? '允许相机权限后可以直接拍照。' : '相机暂时不可用。')
              .fontSize(15).fontColor(WHITE).textAlign(TextAlign.Center)
            Button(this.cameraState === 'permission' ? '开启相机' : '重试')
              .height(44).fontSize(14).fontColor(INK).backgroundColor(WHITE)
              .onClick((): void => { this.syncCamera(true); })
          }
        }.padding(16)
      }
    }.width('100%').height('100%').clip(true)
  }

  private evidenceBox(bubble: Bubble): PhotoBox {
    return photoBox(bubble.bbox, this.photoWidth, this.photoHeight,
      this.stageWidth, this.photoHeightOnScreen(), this.photoFillsFrame());
  }

  @Builder
  private evidenceOutline(area: PhotoBox, selected: boolean) {
    Column().width(Math.max(4, area.width)).height(Math.max(4, area.height)).borderRadius(7)
      .border({ width: selected ? 2 : 1, color: selected ? SKY : WHITE })
      .shadow({ radius: 5, color: '#CC152344' }).position({ x: area.x, y: area.y })
      .hitTestBehavior(HitTestMode.None)
      .accessibilityLevel('no')
  }

  @Builder
  private photoSurfaceView() {
    Stack({ alignContent: Alignment.TopStart }) {
      Image(this.photo).width('100%').height('100%').objectFit(ImageFit.Cover)
        .blur(10).opacity(0.76).accessibilityLevel('no')
      Stack({ alignContent: Alignment.TopStart }) {
        Image(this.photo).width('100%').height('100%')
          .objectFit(this.photoFillsFrame() ? ImageFit.Cover : ImageFit.Contain)
          .accessibilityText('当前场景照片')
      }.width('100%').height(this.photoHeightOnScreen()).clip(true)
    }.width('100%').height('100%').clip(true)
  }

  @Builder
  private analysisGlow() {
    Stack() {
      Row() {
        Column().width(28).height('100%')
          .linearGradient({ angle: 90, colors: [['#479FB9EB', 0], ['#009FB9EB', 1]] })
        Blank().layoutWeight(1)
        Column().width(28).height('100%')
          .linearGradient({ angle: 270, colors: [['#4848B1AB', 0], ['#0048B1AB', 1]] })
      }.width('100%').height('100%')
      Column() {
        Row().width('100%').height(28)
          .linearGradient({ angle: 180, colors: [['#4348B1AB', 0], ['#0048B1AB', 1]] })
        Blank().layoutWeight(1)
        Row().width('100%').height(42)
          .linearGradient({ angle: 0, colors: [['#489FB9EB', 0], ['#009FB9EB', 1]] })
      }.width('100%').height('100%')
    }.width('100%').height('100%')
      .opacity(this.phase === 'analyzing' ? 1 : 0)
      .animation({ duration: 340, curve: Curve.EaseOut })
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
  }

  @Builder
  private viewfinder() {
    Stack() {
      if (this.photo) {
        this.photoSurfaceView()
      } else {
        this.cameraSurfaceView()
      }
      Column().width('100%').height('100%')
        .linearGradient({
          angle: 180,
          colors: [['#C4152344', 0], ['#00152344', 0.22], ['#00152344', 0.62],
            [this.photo ? '#58152344' : '#DD152344', 1]],
        })
        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      this.analysisGlow()
    }.width('100%').height('100%').clip(true)
      .onAreaChange((_previous: Area, current: Area): void => {
        const width = Number.parseFloat(current.width.toString());
        const height = Number.parseFloat(current.height.toString());
        if (Number.isFinite(width) && width > 0) this.stageWidth = width;
        if (Number.isFinite(height) && height > 0) this.stageHeight = height;
        this.syncCamera();
        if (!this.photo && this.cameraState === 'ready') this.cameraAspect = this.liveCamera.updateRotation();
        this.syncBubbleVisibility();
      })
  }

  private hasBubbleSpace(): boolean {
    return this.stageWidth >= BUBBLE_SIZE + 16 && this.stageHeight >= BUBBLE_TOP + BUBBLE_SIZE + 16;
  }

  private marker(index: number): BubbleTarget {
    return bubbleTargets(this.bubbles.map((bubble: Bubble): PhotoBox => this.evidenceBox(bubble)),
      this.stageWidth, this.photoHeightOnScreen())[index];
  }

  private explanationArea(index: number): BubbleCardArea {
    return bubbleCardArea(this.marker(index), this.stageWidth, this.photoHeightOnScreen());
  }

  private toggleBubble(bubble: Bubble): void {
    if (this.selection === bubble.id) {
      this.dismissSentence();
      return;
    }
    this.recordBubbleTap();
    this.selection = bubble.id;
  }

  private bubbleTitle(bubble: Bubble, index: number): string {
    const cue = CUES.find((item: CulturalCue): boolean => item.id === bubble.id);
    if (cue && cue.tokens.length > 0 && cue.tokens[0].length <= 16) return cue.tokens[0];
    if (bubble.id === 'jp_temizu') return '净手池';
    return this.bubbles.length === 1 ? '看看线索' : '线索 ' + (index + 1).toString();
  }

  @Builder
  private photoBubbles() {
    Stack({ alignContent: Alignment.TopStart }) {
      ForEach(this.bubbles, (bubble: Bubble) => {
        this.evidenceOutline(this.evidenceBox(bubble), this.selection === bubble.id)
      }, (bubble: Bubble): string => bubble.id)
      ForEach(this.bubbles, (bubble: Bubble, index: number) => {
        Button({ type: ButtonType.Circle }) {
          Shape() {
            Path().width(24).height(24).commands(this.selection === bubble.id
              ? 'M 7 12 H 17'
              : 'M 9 17 V 16 C 9 14.7 6 13.2 6 10 A 6 6 0 0 1 18 10 C 18 13.2 15 14.7 15 16 V 17 Z ' +
                'M 9.5 20 H 14.5 M 11 22 H 13 M 12 1 V 2 M 2.5 7 L 4 8 M 21.5 7 L 20 8')
              .fill(Color.Transparent).stroke(INK).strokeWidth(1.7).strokeLineCap(LineCapStyle.Round)
          }.width(24).height(24).viewPort({ x: 0, y: 0, width: 24, height: 24 }).accessibilityLevel('no')
        }.width(BUBBLE_SIZE).height(BUBBLE_SIZE).padding(0)
          .backgroundColor('#A6FFFFFF').backdropBlur(12).borderRadius(BUBBLE_SIZE / 2)
          .border({ width: 1, color: '#CCFFFFFF' }).shadow({ radius: 7, color: '#66152344' })
          .accessibilityText(this.bubbleTitle(bubble, index) +
            (this.selection === bubble.id ? '，收起解释' : '，探索这条线索'))
          .onClick((): void => { this.toggleBubble(bubble); })
          .position(this.marker(index))
      }, (bubble: Bubble): string => bubble.id)
      ForEach(this.bubbles, (bubble: Bubble, index: number) => {
        if (this.selection === bubble.id) {
          this.anchoredExplanation(bubble, index)
        }
      }, (bubble: Bubble): string => bubble.id)
    }.width('100%').height('100%').hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private anchoredExplanation(bubble: Bubble, index: number) {
    Stack({ alignContent: this.explanationArea(index).above ? Alignment.Bottom : Alignment.Top }) {
      Scroll() {
        Text(bubble.displaySentence).width('100%').fontSize(17).lineHeight(26).fontColor(INK)
          .padding({ left: 15, right: 15, top: 11, bottom: 11 })
      }.width('100%').constraintSize({ maxHeight: this.explanationArea(index).height })
        .align(Alignment.Top).scrollBar(BarState.Auto).backdropBlur(16)
        .backgroundColor('#B8FFFFFF').border({ width: 1, color: '#B3FFFFFF' }).borderRadius(22).clip(true)
    }.width(this.explanationArea(index).width).height(this.explanationArea(index).height)
      .position({ x: this.explanationArea(index).x, y: this.explanationArea(index).y })
      .transition(TransitionEffect.opacity(0)
        .animation({ duration: 180, curve: Curve.EaseOut })
        .combine(TransitionEffect.translate({ y: this.explanationArea(index).above ? 4 : -4 })))
      .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private analysisActions() {
    Row({ space: 8 }) {
      if (CLOUD_AVAILABLE) {
        Button('华为云找线索').height(48).layoutWeight(1).fontSize(15)
          .fontWeight(FontWeight.Bold).fontColor(WHITE).backgroundColor(INK)
          .enabled(!this.engineBusy && !this.opening)
          .onClick((): void => { this.setPanel('cloud'); })
      }
      Button('本机找线索').height(48).layoutWeight(1).fontSize(15).fontWeight(FontWeight.Bold)
        .fontColor(INK).backgroundColor(CLOUD_AVAILABLE ? WASH : SKY)
        .enabled(!this.engineBusy && !this.opening)
        .onClick((): void => { void this.analyze('local'); })
    }.width('100%')
  }

  @Builder
  private resultDock() {
    Row() {
      Scroll() {
        Column({ space: 10 }) {
          if (this.notice !== '') {
            Text(this.notice).fontSize(14).lineHeight(21).fontColor(INK).width('100%')
          }
          if (this.phase === 'analyzing') {
            Row({ space: 8 }) {
              Text(this.mode === 'live' ? '华为云正在找线索…' : '正在找线索…')
                .fontSize(16).fontColor(INK).layoutWeight(1)
              Button('取消').height(44).fontSize(14).backgroundColor(SURFACE).fontColor(INK)
                .onClick((): void => { this.cancelAnalysis(); })
            }.width('100%')
          } else {
            if (this.phase === 'empty') {
              Text('这里暂时没有可靠的线索。').fontSize(15).fontColor(MUTED).width('100%')
            }
            this.analysisActions()
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 16, right: 16, top: 14, bottom: 16 })
      }.width('100%').constraintSize({ maxWidth: 520, maxHeight: Math.max(105, this.stageHeight * 0.56) })
        .align(Alignment.Top).scrollBar(BarState.Off).backdropBlur(16)
        .backgroundColor('#B8FFFFFF').border({ width: 1, color: '#B3FFFFFF' }).borderRadius(24).clip(true)
        .translate({ y: this.phase === 'analyzing' ? 6 : 0 })
        .animation({ duration: 300, curve: Curve.EaseOut })
    }.width('100%').justifyContent(FlexAlign.Center)
      .padding({ left: 12, right: 12, bottom: 12 })
      .onAreaChange((_previous: Area, current: Area): void => {
        const height = Number.parseFloat(current.height.toString());
        if (this.photo && Number.isFinite(height) && height > 0) this.dockHeight = height;
      })
  }

  @Builder
  private modalContent() {
    if (this.panel === 'menu') {
      Text('更多选项').fontSize(22).fontWeight(FontWeight.Bold).fontColor(INK)
      Button('从相册选').width('100%').height(48).fontSize(16).fontColor(INK).backgroundColor(WASH)
        .enabled(!this.opening).onClick((): void => {
          void this.acquire(false);
          this.setPanel('');
        })
      Button('场景地区（' + this.contextTitle + '）').width('100%').height(48).fontSize(16)
        .fontColor(INK).backgroundColor(SURFACE).onClick((): void => { this.setPanel('region'); })
      Button('家长空间').width('100%').height(48).fontSize(16).fontColor(INK).backgroundColor(SURFACE)
        .accessibilityText('家长空间，需验证锁屏密码').enabled(!this.parentAuthBusy)
        .onClick((): void => { void this.openParent(); })
      Button('照片与隐私').width('100%').height(48).fontSize(16).fontColor(INK).backgroundColor(SURFACE)
        .onClick((): void => { this.setPanel('privacy'); })
    } else if (this.panel === 'region') {
      Text('场景地区').fontSize(25).fontWeight(FontWeight.Bold).fontColor(INK)
      Text('只在你知道时选，有助于理解当地习惯。').fontSize(15).lineHeight(22).fontColor(MUTED)
      ForEach(REGIONS, (option: RegionOption) => {
        Button(option.title).height(46).width('100%').fontSize(16).fontColor(this.context === option.id ? WHITE : INK)
          .backgroundColor(this.context === option.id ? INK : SURFACE)
          .onClick((): void => { this.chooseRegion(option); })
      }, (option: RegionOption): string => option.id)
    } else if (this.panel === 'cloud') {
      Text('本次照片交给华为云？').fontSize(23).fontWeight(FontWeight.Bold).fontColor(INK)
      Text('云端方式会发送这张照片的压缩副本。请由监护人确认，画面中不含人物或个人信息。')
        .fontSize(16).lineHeight(25).fontColor(MUTED)
      Button('确认，仅分析这一次').width('100%').height(50).fontSize(16)
        .backgroundColor(INK).fontColor(WHITE).onClick((): void => { void this.analyze('live'); })
      Button('查看隐私政策').height(44).fontSize(14).backgroundColor(WASH).fontColor(INK)
        .onClick((): void => { this.openPolicy(); })
    } else {
      Text('关于照片与隐私').fontSize(25).fontWeight(FontWeight.Bold).fontColor(INK)
      Text('本机方式在设备上读取线索。应用在内存中使用新拍的照片，重拍或退出会释放照片。')
        .fontSize(16).lineHeight(25).fontColor(MUTED)
      if (CLOUD_AVAILABLE) {
        Text('云端方式需要逐次确认，且会先在设备上检查是否有人脸。')
          .fontSize(16).lineHeight(25).fontColor(MUTED)
        Button('查看隐私政策').height(44).fontSize(15).backgroundColor(WASH).fontColor(INK)
          .onClick((): void => { this.openPolicy(); })
      }
      if (this.trace !== '') {
        Text('本次云端记录 ' + this.trace).fontSize(13).fontColor(MUTED).copyOption(CopyOptions.LocalDevice)
      }
    }
  }

  @Builder
  private sheet() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor('#66152344')
      Scroll() {
        Column({ space: 11 }) {
          this.modalContent()
          Button('返回').width('100%').height(46).fontSize(16)
            .backgroundColor(SURFACE).fontColor(INK)
            .onClick((): void => { this.setPanel(''); })
        }.width('100%').padding({ left: 19, right: 19, top: 22, bottom: 18 })
          .alignItems(HorizontalAlign.Start)
      }.width('100%').constraintSize({ maxWidth: 550, maxHeight: '85%' })
        .scrollBar(BarState.Off).borderRadius(25).backgroundColor(WHITE).clip(true)
    }.width('100%').height('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.panel === 'parent') {
        ParentDashboard({
          rounds: this.parentRounds,
          recording: this.parentRecording,
          busy: this.parentBusy,
          notice: this.parentNotice,
          onExit: (): void => { this.closeParent(); },
          onChange: (recording: boolean, clear: boolean): void => { void this.saveParentSettings(recording, clear); },
        })
      } else {
        Stack() {
          this.viewfinder()
          Column() {
            Row() {
              this.topBar()
            }.width('100%').constraintSize({ maxWidth: 640 }).justifyContent(FlexAlign.Center)
            Blank().layoutWeight(1)
            if (this.photo && this.phase !== 'results') {
              this.resultDock()
            } else if (!this.photo) {
              this.cameraFooter()
            }
          }.width('100%').height('100%').hitTestBehavior(HitTestMode.Transparent)
          if (this.phase === 'results' && this.hasBubbleSpace()) {
            this.photoBubbles()
          }
        }.width('100%').height('100%').enabled(this.panel === '')
          .accessibilityLevel(this.panel === '' ? 'auto' : 'no-hide-descendants')
        if (this.panel !== '') { this.sheet(); }
      }
    }.width('100%').height('100%').backgroundColor(INK)
  }
}
