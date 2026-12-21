import { Controller, type ActionEvent } from '@hotwired/stimulus';
import type { TurboBeforeFetchResponseEvent } from '@hotwired/turbo';
import * as Turbo from '@hotwired/turbo';
import type { ChartDataset } from 'chart.js';
import { Chart } from 'chart.js';
import { IntervalTimer } from '@/utils/intervalTimer';
import { isModifiedClick, openLinkByRole } from '@/utils/click';

type LineDatasetWithId = ChartDataset<'line'> & {
  id: string;

  // How long the last value holds without a new reading, and the value after
  // that (see Sensor::Chart::Base#with_live_hold)
  liveHoldMs?: number;
  gapValue?: number;
};

// A running mean, not a sum: the mean of equal samples stays exactly their
// value. A sum divided by the count drifts by a tiny fraction, like 30.9 to
// 30.899999999999995, and a flat line, such as a fixed price, then gets an
// axis that spans only that fraction.
type BucketStats = { mean: number; count: number };

const ONE_HOUR_MS = 60 * 60 * 1000;

// Mirror the server-side `aggregateWindow(every: 30s, fn: mean)` cadence used
// by Sensor::Query::Series for the P1H timeframe. Live ticks arrive at the
// poll interval (5–60s), but to stay visually consistent with the historical
// part of the curve we snap them onto the same 30s wallclock grid.
//
// The newest point lands on the next 30s boundary, i.e. 0–30s ahead of
// currentTime. `slideXAxisWindow` ends the x-axis exactly on it so it stays
// visible without an empty future gap the crosshair could wander into. Its
// flash dot (see `flashLatestPoint`) overflows the right edge instead of
// being clipped — via the dataset `clip` + `layout.padding.right` set in
// Sensor::Chart::Base.
const LIVE_BUCKET_MS = 30 * 1000;

// The longest a tick waits for the reload before it (see `reload`)
const RELOAD_WAIT_LIMIT_MS = 30 * 1000;

// Sensor names that aggregate two underlying directional sensors. Used by
// `matchesSensor` to pick the right current-value element for the tile.
const SPLIT_SENSORS: Record<string, readonly string[]> = {
  battery_power: ['battery_charging_power', 'battery_discharging_power'],
  grid_power: ['grid_import_power', 'grid_export_power'],
};

// Stacked heat components whose live sum must be capped at the actually
// generated heat. Used by `heatStackClamp` to mirror the server-side clamp in
// Sensor::Chart::HeatpumpHeatingPower#transform_data.
const HEAT_STACK = {
  electrical: 'heatpump_power',
  environmental: 'heatpump_power_env',
  generated: 'heatpump_heating_power',
} as const;

// A step back or forward in the history visits the page again
const visitOnPopState = () =>
  Turbo.visit(window.location.href, { action: 'replace' });

export default class extends Controller {
  static readonly targets = ['current', 'stats', 'chart', 'canvas'];

  declare readonly hasCurrentTarget: boolean;
  declare readonly currentTargets: HTMLElement[];

  declare readonly hasChartTarget: boolean;
  declare readonly chartTarget: Turbo.FrameElement;

  declare readonly hasStatsTarget: boolean;
  declare readonly statsTarget: Turbo.FrameElement;

  declare readonly hasCanvasTarget: boolean;
  declare readonly canvasTarget: HTMLCanvasElement;

  static readonly values = {
    // Field to display in the chart
    sensorName: String,

    // Refresh interval in seconds
    interval: { type: Number, default: 5 },

    // The interval never drops below this, in seconds (see `adoptInterval`)
    minInterval: { type: Number, default: 0 },

    // Should the chart be reloaded when the page is reloaded?
    // If false, the chart will be updated by adding a new point
    reloadChart: { type: Boolean, default: false },
  };
  declare readonly sensorNameValue: string;
  declare intervalValue: number;
  declare readonly minIntervalValue: number;
  declare readonly reloadChartValue: boolean;

  private timer?: IntervalTimer;
  private selectedSensor?: string;
  private boundHandleVisibilityChange?: () => void;
  private shouldStopRequests = false;
  private reloadPending = false;
  private liveBucketChart?: Chart;
  private liveBucketEndMs?: number;
  private liveBucketSamples = new Map<string, BucketStats>();
  private flashTimeout?: ReturnType<typeof setTimeout>;

  connect() {
    if (this.intervalValue) {
      this.createTimer();

      this.boundHandleVisibilityChange = this.handleVisibilityChange.bind(this);
      document.addEventListener(
        'visibilitychange',
        this.boundHandleVisibilityChange,
      );
    }

    window.addEventListener('popstate', visitOnPopState);

    this.startLoop();
  }

  disconnect() {
    this.removeTimer();

    if (this.flashTimeout) clearTimeout(this.flashTimeout);

    if (this.boundHandleVisibilityChange)
      document.removeEventListener(
        'visibilitychange',
        this.boundHandleVisibilityChange,
      );

    window.removeEventListener('popstate', visitOnPopState);
  }

  // Stimulus Action: The data behind the page changed, like after a save in a
  // sheet (see ui/turbo_modal), so the stats and the chart load again
  refresh() {
    this.reloadFrames({ chart: true });
  }

  // Stimulus Action: A stats answer of the live view carries the current poll
  // interval (see LivePollInterval). The page renders with the interval of
  // its time, and an outage of the collector raises it to the maximum. Without
  // this, a page opened in an outage keeps the maximum until a reload.
  adoptInterval(event: TurboBeforeFetchResponseEvent) {
    const seconds = Number(
      event.detail.fetchResponse.header('X-Poll-Interval'),
    );
    // No header gives 0, a bad one NaN
    if (!(seconds > 0)) return;

    this.intervalValue = Math.max(seconds, this.minIntervalValue);
  }

  intervalValueChanged() {
    this.timer?.setDelay(this.intervalValue * 1000);
  }

  private async reload() {
    // A slow server can answer after the next tick. A reload then would cancel
    // the request in flight, while the server computes it in vain, so the tick
    // waits for it. The wait has a limit: a reload from elsewhere can cancel
    // the request, and its promise then never settles.
    if (this.reloadPending) return;

    this.reloadPending = true;
    let limit: ReturnType<typeof setTimeout> | undefined;
    try {
      await Promise.race([
        this.reloadFrames({ chart: this.reloadChartValue }),
        new Promise((resolve) => {
          limit = setTimeout(resolve, RELOAD_WAIT_LIMIT_MS);
        }),
      ]);
    } finally {
      clearTimeout(limit);
      this.reloadPending = false;
    }

    if (this.reloadChartValue) return;

    requestAnimationFrame(() => this.addPointToChart());
  }

  private createTimer() {
    this.timer = new IntervalTimer(() => {
      if (this.shouldStopRequests) return;

      this.reload();
    }, this.intervalValue * 1000);
  }

  private removeTimer() {
    this.timer?.stop();
    this.timer = undefined;
  }

  private startLoop() {
    if (!this.timer) return;
    if (this.isInLoop) return;

    this.shouldStopRequests = false;
    this.timer.start();
  }

  // Load chart by setting the frame's src directly (avoids Turbo Frame Navigation issues in 8.0.21+).
  loadChart(event: ActionEvent) {
    const element = event.currentTarget as HTMLElement;
    if (isModifiedClick(event)) {
      openLinkByRole(event, element);
      return;
    }

    event.preventDefault();

    // Support both link clicks and select option changes.
    const historyUrl =
      element.getAttribute('href') ||
      element.getAttribute('data-href') ||
      (element instanceof HTMLOptionElement ? element.value : undefined);
    if (!historyUrl) return;

    if (event.params?.sensorName) this.selectedSensor = event.params.sensorName;

    this.applyChartUrl(historyUrl, event.params?.chartUrl);
  }

  // A click with the middle button fires no click, only an auxclick. On an
  // element that is a link by its role alone, like the price inside the link
  // of a segment, the browser would open the link around it instead.
  openInNewTab(event: MouseEvent) {
    if (event.button !== 1) return;

    event.stopPropagation();
    openLinkByRole(event, event.currentTarget as HTMLElement);
  }

  private stopLoop() {
    this.shouldStopRequests = true;
    this.timer?.stop();
  }

  private get isInLoop() {
    return this.timer?.isActive();
  }

  private applyChartUrl(historyUrl: string, chartUrl?: string) {
    const resolvedChartUrl = this.resolveChartUrl(historyUrl, chartUrl);
    if (!resolvedChartUrl) return;

    if (this.hasChartTarget) {
      const currentSrc =
        this.chartTarget.getAttribute('src') || this.chartTarget.src;
      if (currentSrc) {
        const currentUrl = new URL(currentSrc, window.location.origin);
        if (currentUrl.toString() === resolvedChartUrl) {
          this.chartTarget.innerHTML = '';
          this.chartTarget.reload();
          this.updateHistoryUrl(historyUrl);
          return;
        }
      }

      this.chartTarget.innerHTML = '';
      this.chartTarget.src = resolvedChartUrl;
    }

    this.updateHistoryUrl(historyUrl);
  }

  private updateHistoryUrl(historyUrl: string) {
    const nextUrl = new URL(historyUrl, window.location.origin);
    if (nextUrl.toString() === window.location.href) return;

    window.history.pushState({}, '', nextUrl.toString());
  }

  private resolveChartUrl(
    historyUrl: string,
    chartUrl?: string,
  ): string | null {
    if (chartUrl) {
      return new URL(chartUrl, window.location.origin).toString();
    }

    const history = new URL(historyUrl, window.location.origin);
    return this.chartUrlFromFrame(history);
  }

  private chartUrlFromFrame(history: URL): string | null {
    if (!this.hasChartTarget) return null;

    const frameSrc =
      this.chartTarget.getAttribute('src') || this.chartTarget.src;
    if (!frameSrc) return null;

    const chart = new URL(frameSrc, window.location.origin);
    chart.search = history.search;
    return chart.toString();
  }

  private handleVisibilityChange(): void {
    if (document.hidden) {
      this.stopLoop();
      return;
    }

    // The loop starts at once. Started after the reload, it would stay off for
    // good when a click cancels the reload, because the promise of a cancelled
    // reload never settles (see `reload`).
    this.startLoop();
    this.reloadFrames({ chart: true });
  }

  private addPointToChart() {
    const chart = this.chart;
    const currentTime = this.currentTime;
    const lastPointTime = this.lastPointTime;

    if (
      chart === undefined ||
      currentTime === undefined ||
      lastPointTime === undefined
    ) {
      if (this.hasChartTarget && this.hasCurrentValues && !chart) {
        // We got a value, but no chart. Reload the frames to get the chart
        this.reloadFrames({ chart: true });
      }

      return;
    }

    // A reload (e.g. after visibilitychange) replaces the Chart instance.
    // Drop any in-flight bucket state so the next sample opens a fresh bucket
    // on the new chart's grid instead of overwriting a server-rendered point.
    this.resetLiveBucketIfChartChanged(chart);

    const bucketEndMs = this.computeBucketEnd(currentTime.getTime());
    const lastLabelMs = lastPointTime.getTime();

    // Skip stale samples whose 30s bucket falls inside the historical part of
    // the curve. The `===` case is only allowed when it's our own open bucket;
    // otherwise we'd overwrite a server-aggregated mean with a single sample.
    if (bucketEndMs < lastLabelMs) return;
    if (bucketEndMs === lastLabelMs && this.liveBucketEndMs !== bucketEndMs)
      return;

    this.absorbPartialLastPoint(chart, bucketEndMs, lastLabelMs);
    this.removeOutdatedPoints(currentTime);
    const opened = this.upsertLiveBucket(chart, bucketEndMs);
    this.slideXAxisWindow(currentTime);
    // Most ticks only refine the mean of the open bucket. Animating that
    // redraws the chart for 300 ms on every tick, so animate a new bucket only.
    chart.update(opened ? undefined : 'none');
    this.flashLatestPoint(bucketEndMs);
  }

  // Flux's `aggregateWindow` clips the trailing bucket at `range.stop`
  // (= request time), so the chart's last server-rendered label sits at an
  // arbitrary sub-30s offset. Without this, the first live tick would push a
  // separate 30s-aligned bucket right next to it — producing a visible kink
  // and losing the partial's samples from the open bucket's mean. Snap the
  // partial label onto the 30s grid and seed the rolling mean with its value
  // weighted by the portion of the bucket already covered, so subsequent live
  // ticks converge toward the same mean Influx will return on a later reload.
  private absorbPartialLastPoint(
    chart: Chart,
    bucketEndMs: number,
    lastLabelMs: number,
  ) {
    if (this.liveBucketEndMs !== undefined) return;
    if (lastLabelMs % LIVE_BUCKET_MS === 0) return;
    const bucketStart = bucketEndMs - LIVE_BUCKET_MS;
    if (lastLabelMs <= bucketStart || lastLabelMs >= bucketEndMs) return;

    const labels = chart.data.labels;
    if (!labels?.length) return;

    labels[labels.length - 1] = bucketEndMs;

    const intervalMs = this.intervalValue * 1000;
    const weight = Math.max(
      1,
      Math.round((lastLabelMs - bucketStart) / intervalMs),
    );

    for (const dataset of chart.data.datasets as LineDatasetWithId[]) {
      const value = dataset.data.at(-1) as number | null;
      this.liveBucketSamples.set(
        dataset.id,
        value !== null ? { mean: value, count: weight } : { mean: 0, count: 0 },
      );
    }
    this.liveBucketEndMs = bucketEndMs;
  }

  // Flash the newest sample by reusing Chart.js' own hover highlight: turning
  // a point active renders it at `pointHoverRadius` in the curve colour (see
  // the `elements.point` options) — exactly the dot we want, for free. The
  // crosshair plugin only reacts to real pointer events, so no vertical line
  // tags along. On multi-curve charts (e.g. power balance) every curve's
  // newest point lights up, so we activate the last index across all datasets.
  //
  // slideXAxisWindow puts that point on the right edge; its dot overflows the
  // edge via the dataset clip (see Sensor::Chart::Base) so it isn't cut off.
  // setActiveElements doesn't auto-render, so trigger one.
  private flashLatestPoint(bucketEndMs: number) {
    const chart = this.chart;
    const labels = chart?.data.labels;
    if (!chart || !labels?.length) return;

    const index = labels.length - 1;
    const targets = this.currentTargets;

    // Flash only datasets that are actively contributing this tick: a present,
    // non-zero value. We skip two kinds of inactive curve:
    //   - null  -> no value to add (see `sampleFor`); nothing to flash.
    //   - 0     -> idle/flat. Many sensors report a real 0 when inactive
    //              (e.g. grid_import_power while exporting), so the curve sits
    //              on a flat 0 baseline. A dot blinking there reads as a
    //              "ghost"; only a non-zero value marks a live contribution.
    const active = chart.data.datasets.flatMap((dataset, datasetIndex) => {
      const value = this.sampleFor(
        dataset as LineDatasetWithId,
        targets,
        bucketEndMs,
      );
      return value != null && value !== 0 ? [{ datasetIndex, index }] : [];
    });
    if (!active.length) return;

    chart.setActiveElements(active);
    chart.render();

    // Clear the highlight after a moment so it reads as a flash, not a
    // permanent marker, and hover regains control afterwards.
    if (this.flashTimeout) clearTimeout(this.flashTimeout);
    this.flashTimeout = setTimeout(() => {
      this.chart?.setActiveElements([]);
      this.chart?.render();
    }, 700);
  }

  // Single source of truth for "does this id/name belong to the current
  // sensor selection?" Used by currentElement to pick the matching
  // current-value target — particularly on the inverter_power exact-match
  // rule, which prevents catching per-inverter ids like inverter_power_1.
  private matchesSensor(name: string | undefined): boolean {
    if (!name) return false;
    const candidates = SPLIT_SENSORS[this.effectiveSensor];
    if (candidates) return candidates.includes(name);
    if (this.effectiveSensor === 'inverter_power')
      return name === 'inverter_power';
    return name.startsWith(this.effectiveSensor);
  }

  // Matches the right edge of the Flux `aggregateWindow(every: 30s)` bucket
  // the server renders.
  private computeBucketEnd(timeMs: number): number {
    return (
      Math.floor(timeMs / LIVE_BUCKET_MS) * LIVE_BUCKET_MS + LIVE_BUCKET_MS
    );
  }

  private resetLiveBucketIfChartChanged(chart: Chart) {
    if (this.liveBucketChart === chart) return;
    this.liveBucketChart = chart;
    this.liveBucketEndMs = undefined;
    this.liveBucketSamples.clear();
  }

  // Pushes exactly one entry per dataset every tick, so labels and dataset.data
  // stay aligned. A bucket without any sample gets the value of a gap. This
  // value is no reading, so it stays out of the mean.
  // Returns true when the sample opened a new bucket
  private upsertLiveBucket(chart: Chart, bucketEndMs: number): boolean {
    const labels = chart.data.labels;
    if (!labels) return false;

    const datasets = chart.data.datasets as LineDatasetWithId[];
    const targets = this.currentTargets;
    const heatClamp = this.heatStackClamp(targets);
    const isUpdate =
      this.liveBucketEndMs === bucketEndMs && labels.at(-1) === bucketEndMs;

    if (!isUpdate) {
      this.liveBucketEndMs = bucketEndMs;
      this.liveBucketSamples.clear();
      labels.push(bucketEndMs);
    }

    for (const dataset of datasets) {
      let sample = this.sampleFor(dataset, targets, bucketEndMs);
      if (sample !== null && dataset.id === HEAT_STACK.electrical)
        sample = heatClamp ?? sample;
      let stats = this.liveBucketSamples.get(dataset.id);
      if (!stats)
        this.liveBucketSamples.set(dataset.id, (stats = { mean: 0, count: 0 }));
      if (sample !== null) {
        stats.count++;
        stats.mean += (sample - stats.mean) / stats.count;
      }
      const value = stats.count > 0 ? stats.mean : (dataset.gapValue ?? null);
      if (isUpdate) dataset.data[dataset.data.length - 1] = value;
      else dataset.data.push(value);
    }

    return !isUpdate;
  }

  // Cap the electrical share of the live "generated heat" chart so the stacked
  // heat datasets (electrical + environmental) never sum above the actually
  // generated heat. Without it the raw electrical power scrolls in while the
  // heat pump produces no heat — the historical part is already clamped
  // server-side (Sensor::Chart::HeatpumpHeatingPower#transform_data), so the
  // live tail diverged. Returns the clamped electrical sample, or null when no
  // cap applies (chart without the heat stack, or sum within budget).
  private heatStackClamp(targets: HTMLElement[]): number | null {
    if (this.effectiveSensor !== HEAT_STACK.generated) return null;

    const electrical = this.targetValue(HEAT_STACK.electrical, targets);
    const environmental = this.targetValue(HEAT_STACK.environmental, targets);
    const generated = this.targetValue(HEAT_STACK.generated, targets);
    if (electrical === null || environmental === null || generated === null)
      return null;
    if (electrical + environmental <= generated) return null;

    return Math.max(0, generated - environmental);
  }

  // The value that a dataset adds to the bucket. The stats show the last value
  // of a sensor for longer than the chart holds it. When one source is offline
  // while another delivers, the old values must not go into new points.
  private sampleFor(
    dataset: LineDatasetWithId,
    targets: HTMLElement[],
    bucketEndMs: number,
  ): number | null {
    const target = this.targetFor(dataset.id, targets);
    if (!target || !this.holdsReading(dataset, target, bucketEndMs))
      return null;
    if (this.lacksHeat(dataset, targets, bucketEndMs)) return null;

    return this.currentValueFor(dataset, target);
  }

  // The electrical power is a share of the generated heat in the heat stack.
  // Without a reading of the heat there is no share, as on the server. The
  // environmental share needs this reading, so it tells whether there is one.
  private lacksHeat(
    dataset: LineDatasetWithId,
    targets: HTMLElement[],
    bucketEndMs: number,
  ): boolean {
    if (dataset.id !== HEAT_STACK.electrical) return false;

    const datasets = (this.chart?.data.datasets ?? []) as LineDatasetWithId[];
    const environmental = datasets.find(
      ({ id }) => id === HEAT_STACK.environmental,
    );
    return (
      environmental !== undefined &&
      this.sampleFor(environmental, targets, bucketEndMs) === null
    );
  }

  // Compares the buckets, not the times, as the server does
  private holdsReading(
    dataset: LineDatasetWithId,
    target: HTMLElement,
    bucketEndMs: number,
  ): boolean {
    const readingTime = Number(target.dataset.readingTime);
    // Without a time of its own, the value is the one of now
    if (!readingTime || dataset.liveHoldMs === undefined) return true;

    const readingEndMs = this.computeBucketEnd(readingTime * 1000);
    return bucketEndMs - readingEndMs <= dataset.liveHoldMs;
  }

  private currentValueFor(
    dataset: LineDatasetWithId,
    target: HTMLElement,
  ): number | null {
    const value = this.numericValue(target);
    if (value === null) return null;

    if (dataset.stack === 'usage') return -Math.abs(value);
    if (dataset.stack === 'source') return Math.abs(value);
    return value;
  }

  private targetFor(
    sensorName: string,
    targets: HTMLElement[],
  ): HTMLElement | undefined {
    return targets.find((t) => t.dataset.sensorName === sensorName);
  }

  private targetValue(
    sensorName: string,
    targets: HTMLElement[],
  ): number | null {
    return this.numericValue(this.targetFor(sensorName, targets));
  }

  private numericValue(target?: HTMLElement): number | null {
    const value = Number.parseFloat(target?.dataset.value ?? '');
    return Number.isNaN(value) ? null : value;
  }

  // Slide the ~1-hour x-axis window forward so newly appended points stay
  // inside the visible range. Server-side rendering pins min/max to the time
  // of the initial request; without this update the window would freeze and
  // live points drift off the right edge.
  //
  // The start is snapped up to the 30s bucket grid (see LIVE_BUCKET_MS): the
  // leftmost data point sits on that grid, so an un-snapped start would leave
  // a sub-bucket gap at the left edge. The end sits exactly on the newest
  // point so the curve is fully visible with no empty future region; the flash
  // dot overflows the edge via the dataset clip (see Sensor::Chart::Base).
  private slideXAxisWindow(currentTime: Date) {
    const xScale = this.chart?.options.scales?.x;
    if (!xScale || xScale.min == null || xScale.max == null) return;

    const nowMs = currentTime.getTime();
    const gridStart =
      Math.ceil(nowMs / LIVE_BUCKET_MS) * LIVE_BUCKET_MS - ONE_HOUR_MS;
    xScale.min = gridStart;
    xScale.max = this.computeBucketEnd(nowMs);
  }

  // Datasets stay 1:1 aligned with `labels`, so labels and every dataset
  // shift together when a point falls out of the rolling 1-hour window. The
  // last point before the window stays: the line then runs to the left edge,
  // where the chart area clips it. A step, like the one of a price, holds
  // its value from that point on.
  private removeOutdatedPoints(currentTime: Date) {
    const data = this.chart?.data;
    if (!data?.labels) return;

    const cutoff = currentTime.getTime() - ONE_HOUR_MS;
    const datasets = data.datasets as LineDatasetWithId[];

    while (data.labels.length > 1) {
      const nextMs = new Date(data.labels[1] as Date).getTime();
      if (nextMs > cutoff) break;

      data.labels.shift();
      for (const dataset of datasets) dataset.data.shift();
    }
  }

  // Reloads run independently: a failed stats reload shouldn't abort the chart
  // reload, and vice versa. allSettled keeps both moving while still surfacing
  // errors to the console for debugging.
  private async reloadFrames(options: { chart: boolean }) {
    // The year comparison drops the stats frame to give the chart the whole
    // width, so there may be nothing to reload on that side
    const reloads = this.hasStatsTarget ? [this.statsTarget.reload()] : [];
    // A page without a chart (the live view of the cars) has no chart frame
    if (options.chart && this.hasChartTarget)
      reloads.push(this.chartTarget.reload());

    const results = await Promise.allSettled(reloads);
    for (const result of results) {
      if (result.status === 'rejected') console.error(result.reason);
    }
  }

  get chart(): Chart | undefined {
    if (!this.hasCanvasTarget) return undefined;

    return Chart.getChart(this.canvasTarget);
  }

  get currentValue(): number | undefined {
    if (this.currentElement?.dataset.value == null) return undefined;

    return Number.parseFloat(this.currentElement.dataset.value);
  }

  get currentTime(): Date | undefined {
    const elementTime = this.currentElement?.dataset.time;
    if (elementTime != null) {
      const seconds = Number(elementTime);
      if (!Number.isNaN(seconds)) return new Date(seconds * 1000);
    }

    const secondsList = this.currentTargets
      .map((target) => target.dataset.time)
      .filter((time): time is string => time != null)
      .map((time) => Number(time))
      .filter((time) => !Number.isNaN(time));

    if (!secondsList.length) return undefined;

    const latestSeconds = Math.max(...secondsList);
    return new Date(latestSeconds * 1000);
  }

  get lastPointTime(): Date | undefined {
    const labelMs = this.chart?.data.labels?.at(-1) as number | undefined;
    return typeof labelMs === 'number' ? new Date(labelMs) : undefined;
  }

  get currentElement(): HTMLElement | undefined {
    const targets = this.currentTargets.filter((t) =>
      this.matchesSensor(t.dataset.sensorName),
    );
    if (!targets.length) return undefined;

    // Prefer a non-zero reading so the tile doesn't show 0 when one direction
    // (e.g. battery_charging_power) is idle but the other has a value.
    return (
      targets.find((t) => Number.parseFloat(t.dataset.value ?? '') !== 0) ??
      targets[0]
    );
  }

  get effectiveSensor(): string {
    return this.selectedSensor ?? this.sensorNameValue;
  }

  get hasCurrentValues(): boolean {
    return this.currentTargets.some((target) => {
      const value = target.dataset.value;
      return value != null && value !== '';
    });
  }
}
