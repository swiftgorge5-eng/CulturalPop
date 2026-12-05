import { FamilyDay, FamilyReport, FamilyRound, dayLabel, familyReport, latencyLabel } from '../domain/FamilyActivity';
import { GRAY, LINE, NAVY, PALE_ORANGE, PERIWINKLE, SKY, SURFACE, TEAL, WASH, WHITE } from '../config/Palette';

@Component
export struct ParentDashboard {
  @Prop rounds: FamilyRound[] = [];
  @Prop recording: boolean = false;
  @Prop busy: boolean = false;
  @Prop notice: string = '';
  onExit: () => void = () => {};
  onChange: (recording: boolean, clear: boolean) => void = () => {};
  @State private period: number = 7;
  @State private managing: boolean = false;
  @State private confirming: boolean = false;

  private report(period: number): FamilyReport {
    return familyReport(this.rounds, period, Date.now());
  }

  private dailyPeak(): number {
    return Math.max(1, ...this.report(7).days.map((day: FamilyDay): number => day.shown));
  }

  @Builder
  private periodButton(days: number) {
    Button('近 ' + days.toString() + ' 天')
      .layoutWeight(1).height(44).fontSize(14).fontWeight(FontWeight.Medium)
      .fontColor(this.period === days ? WHITE : NAVY)
      .backgroundColor(this.period === days ? NAVY : WASH)
      .onClick((): void => { this.period = days; })
  }

  @Builder
  private participation(report: FamilyReport) {
    Column({ space: 9 }) {
      Text('有点开的轮次').fontSize(14).fontColor(WHITE)
      Row({ space: 7 }) {
        Text(report.opened.toString()).fontSize(46).fontWeight(FontWeight.Bold).fontColor(WHITE)
        Text('/ ' + report.shown.toString() + ' 轮').fontSize(20).fontColor(SKY)
      }.alignItems(VerticalAlign.Bottom)
      Progress({ value: report.opened, total: Math.max(1, report.shown), type: ProgressType.Linear })
        .width('100%').height(5).color(TEAL).backgroundColor(PERIWINKLE)
        .accessibilityLevel('no')
    }.alignItems(HorizontalAlign.Start).width('100%').padding(18).borderRadius(22).backgroundColor(NAVY)
  }

  @Builder
  private summaryTile(label: string, value: string) {
    Column({ space: 8 }) {
      Text(label).fontSize(13).fontColor(GRAY).width('100%')
      Text(value).fontSize(23).fontWeight(FontWeight.Bold).fontColor(NAVY)
    }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding(13).borderRadius(16)
      .backgroundColor(WHITE).border({ width: 1, color: LINE })
  }

  @Builder
  private metricTiles(report: FamilyReport) {
    Row({ space: 8 }) {
      this.summaryTile('首次点开中位用时', latencyLabel(report.medianMs))
      this.summaryTile('未点开的轮次', (report.shown - report.opened).toString() + ' 轮')
    }.width('100%')
  }

  @Builder
  private trendKey(label: string, color: string) {
    Column({ space: 4 }) {
      Text(label).fontSize(12).fontColor(GRAY)
      Divider().width('100%').strokeWidth(2).color(color).accessibilityLevel('no')
    }.width(58).alignItems(HorizontalAlign.Start)
  }

  @Builder
  private dayBar(day: FamilyDay, peak: number) {
    Column({ space: 7 }) {
      Text(day.shown.toString()).fontSize(11).fontColor(GRAY)
      Stack({ alignContent: Alignment.Bottom }) {
        if (day.shown > 0) {
          Column().width('100%').height(78 * day.shown / peak).borderRadius(6).backgroundColor(PERIWINKLE)
        }
        if (day.opened > 0) {
          Column().width('100%').height(78 * day.opened / peak).borderRadius(6).backgroundColor(TEAL)
        }
      }.width('65%').height(78)
      Text(dayLabel(day.day).replace('月', '/').replace('日', '')).fontSize(10).fontColor(GRAY)
    }.layoutWeight(1).alignItems(HorizontalAlign.Center)
      .accessibilityText(dayLabel(day.day) + '，出现 ' + day.shown.toString() + ' 轮，点开 ' + day.opened.toString() + ' 轮')
  }

  @Builder
  private trend() {
    Column({ space: 13 }) {
      Text('近 7 天趋势').fontSize(17).fontWeight(FontWeight.Bold).fontColor(NAVY)
      Row({ space: 12 }) {
        this.trendKey('出现泡泡', PERIWINKLE)
        this.trendKey('有点开', TEAL)
      }
      Row({ space: 4 }) {
        ForEach(this.report(7).days, (day: FamilyDay) => { this.dayBar(day, this.dailyPeak()); },
          (day: FamilyDay): string => day.day.toString() + ':' + day.shown.toString() + ':' + day.opened.toString())
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14).borderRadius(18)
      .backgroundColor(WHITE).border({ width: 1, color: LINE })
  }

  @Builder
  private detail() {
    Column({ space: 10 }) {
      Text('按日记录').fontSize(17).fontWeight(FontWeight.Bold).fontColor(NAVY)
      if (this.report(this.period).shown === 0) {
        Text(this.recording ? '这段时间还没有出现过泡泡。' : '可以在数据管理里开启本机记录。')
          .fontSize(14).lineHeight(22).fontColor(GRAY)
      } else {
        Row({ space: 8 }) {
          Text('日期').fontSize(12).fontColor(GRAY).layoutWeight(1)
          Text('已点开 / 出现').fontSize(12).fontColor(GRAY).layoutWeight(1).textAlign(TextAlign.Center)
          Text('首次点开中位用时').fontSize(12).fontColor(GRAY).layoutWeight(1).textAlign(TextAlign.End)
        }.width('100%')
        ForEach(this.report(this.period).days.filter((day: FamilyDay): boolean => day.shown > 0).reverse(),
          (day: FamilyDay) => {
            Row({ space: 8 }) {
              Text(dayLabel(day.day)).fontSize(14).fontColor(NAVY).layoutWeight(1)
              Text(day.opened.toString() + ' / ' + day.shown.toString() + ' 轮').fontSize(14).fontColor(NAVY)
                .layoutWeight(1).textAlign(TextAlign.Center)
              Text(latencyLabel(day.medianMs)).fontSize(14).fontColor(GRAY).layoutWeight(1)
                .textAlign(TextAlign.End)
            }.width('100%').height(36)
          }, (day: FamilyDay): string => day.day.toString() + ':' + day.shown.toString() + ':' +
            day.opened.toString() + ':' + latencyLabel(day.medianMs))
      }
      Text('每轮从泡泡出现开始计时，只累计泡泡可见时的时间。')
        .fontSize(12).lineHeight(19).fontColor(GRAY)
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14).borderRadius(18)
      .backgroundColor(WHITE).border({ width: 1, color: LINE })
  }

  @Builder
  private settings() {
    Column({ space: 9 }) {
      Button(this.managing ? '收起数据管理' : '数据管理').width('100%').height(46)
        .fontColor(NAVY).backgroundColor(WASH)
        .onClick((): void => {
          this.managing = !this.managing;
          this.confirming = false;
        })
      if (this.managing) {
        Text('在本机保留最近 30 天、最多 300 轮的点开状态和首次用时。')
          .fontColor(GRAY).fontSize(13).lineHeight(21)
        Button(this.recording ? '停止记录' : '开启本机记录')
          .width('100%').height(46).enabled(!this.busy).fontColor(WHITE).backgroundColor(NAVY)
          .onClick((): void => { this.onChange(!this.recording, false); })
        if (this.confirming) {
          Text('清除后，之前的参与记录将无法恢复。').fontSize(14).fontColor(NAVY)
          Row({ space: 8 }) {
            Button('取消').height(44).layoutWeight(1).fontColor(NAVY).backgroundColor(WASH)
              .onClick((): void => { this.confirming = false; })
            Button('确认清除').height(44).layoutWeight(1).fontColor(NAVY).backgroundColor(PALE_ORANGE)
              .enabled(!this.busy).onClick((): void => {
                this.confirming = false;
                this.onChange(this.recording, true);
              })
          }.width('100%')
        } else {
          Button('清除参与记录').width('100%').height(44).fontColor(NAVY).backgroundColor(WHITE)
            .border({ width: 1, color: LINE }).enabled(!this.busy && this.rounds.length > 0)
            .onClick((): void => { this.confirming = true; })
        }
      }
      if (this.notice !== '') {
        Text(this.notice).fontSize(13).lineHeight(20).fontColor(NAVY).width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Text('家长空间').fontSize(22).fontWeight(FontWeight.Bold).fontColor(NAVY).layoutWeight(1)
        Button('完成').height(44).fontSize(14).fontColor(NAVY).backgroundColor(WASH)
          .onClick((): void => { this.onExit(); })
      }.width('100%').height(62).padding({ left: 16, right: 16 }).backgroundColor(WHITE)
      Scroll() {
        Column({ space: 12 }) {
          Row() {
            Text('泡泡参与').fontSize(17).fontWeight(FontWeight.Bold).fontColor(NAVY).layoutWeight(1)
            Text(this.recording ? '本机记录已开启' : '本机记录已关闭').fontSize(12).fontColor(GRAY)
          }.width('100%')
          Row({ space: 6 }) {
            this.periodButton(7)
            this.periodButton(30)
          }.width('100%')
          this.participation(this.report(this.period))
          this.metricTiles(this.report(this.period))
          this.trend()
          this.detail()
          this.settings()
        }.width('100%').constraintSize({ maxWidth: 600 })
          .padding({ left: 16, right: 16, top: 14, bottom: 18 })
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off)
    }.height('100%').width('100%').backgroundColor(SURFACE)
  }
}
