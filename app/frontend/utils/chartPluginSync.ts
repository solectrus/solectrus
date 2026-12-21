import type { Chart, Plugin } from 'chart.js';
import type { ZoomPluginOptions } from 'chartjs-plugin-zoom';

// The charts on the page that follow each other
const charts = new Set<Chart>();

// The time range that the pointer marks in a chart, for the others to mark it
// too. chartjs-plugin-zoom marks it in this chart alone.
let mark: { chart: Chart; from: number; to: number } | undefined;
const MARK_COLOR = 'rgba(225,225,225,0.3)';

// The events that this plugin sends itself, which it does not pass on again
const forwarded = new WeakSet<Event>();

// A chart in the whole window covers the others
const othersOf = (chart: Chart): Chart[] =>
  chart.canvas.closest('[data-zoomed]')
    ? []
    : [...charts].filter((other) => other !== chart && other.chartArea);

const timeAt = (chart: Chart, x: number): number => {
  const { left, right } = chart.chartArea;
  const inside = Math.min(Math.max(x, left), right);
  return chart.scales.x.getValueForPixel(inside) ?? 0;
};

// After a zoom or its reset. The reset of another chart comes back here, and
// ends with the last zoomed one.
const syncZoom = (chart: Chart) => {
  const range = chart.getZoomedScaleBounds().x;
  for (const other of othersOf(chart)) {
    if (range) other.zoomScale('x', range, 'zoom');
    else if (other.getZoomedScaleBounds().x) other.resetZoom();
  }
};

// Hides the tooltip and the crosshair, which has no method for it
const clearHover = (chart: Chart) => {
  chart.tooltip?.setActiveElements([], { x: 0, y: 0 });
  chart.setActiveElements([]);

  const { crosshair } = chart as Chart & { crosshair?: { enabled: boolean } };
  if (crosshair) crosshair.enabled = false;
};

const endMark = () => {
  if (!mark) return;

  const { chart } = mark;
  mark = undefined;
  othersOf(chart).forEach((other) => other.draw());
};

// On the window, so they run after those of chartjs-plugin-zoom
window.addEventListener('mousemove', ({ clientX }) => {
  if (!mark) return;

  const { chart } = mark;
  mark.to = timeAt(chart, clientX - chart.canvas.getBoundingClientRect().left);
  for (const marked of [chart, ...othersOf(chart)]) {
    clearHover(marked);
    marked.draw();
  }
});
window.addEventListener('mouseup', endMark);
window.addEventListener('keydown', ({ key }) => {
  if (key === 'Escape') endMark();
});

const plugin: Plugin = {
  id: 'chartSync',
  afterInit(chart) {
    charts.add(chart);
  },
  beforeDestroy(chart) {
    if (mark?.chart === chart) endMark();
    charts.delete(chart);
  },
  // No hover while the pointer marks a range
  beforeEvent() {
    if (mark) return false;
  },
  beforeDatasetsDraw({ ctx, chartArea, scales, canvas }) {
    if (!mark || mark.chart.canvas === canvas) return;

    const from = scales.x.getPixelForValue(mark.from);
    const to = scales.x.getPixelForValue(mark.to);
    ctx.save();
    ctx.fillStyle = MARK_COLOR;
    ctx.fillRect(from, chartArea.top, to - from, chartArea.height);
    ctx.restore();
  },
  afterEvent(chart, { event: { native, x }, replay }) {
    // Chart.js replays the last event after an update, in each chart its own.
    // Passed on after a reset of the zoom, it would meet a chart that still
    // has the old range, and move its crosshair to the wrong place.
    if (replay || !native || x === null || forwarded.has(native)) return;

    const type = native.type === 'mouseout' ? 'mouseout' : 'mousemove';
    const time = chart.scales.x.getValueForPixel(x);
    if (time === undefined) return;

    for (const other of othersOf(chart)) {
      // The chart that the pointer moves on into handles its own hover. An
      // exit passed on to it would arrive after its own move, as Chart.js
      // handles each event in a later frame, and would clear its hover.
      if (
        type === 'mouseout' &&
        (native as MouseEvent).relatedTarget === other.canvas
      )
        continue;

      const { top, bottom } = other.chartArea;
      const rect = other.canvas.getBoundingClientRect();
      const event = new MouseEvent(type, {
        clientX: rect.left + other.scales.x.getPixelForValue(time),
        clientY: rect.top + (top + bottom) / 2,
      });
      forwarded.add(event);
      other.canvas.dispatchEvent(event);
    }
  },
};

/**
 * Links the charts with the option `chartSync`, those of the outlook: a hover,
 * a zoom and the mark of its range show the same time in all of them.
 *
 * A hover passes on as a pointer event, so Chart.js and the crosshair handle
 * it as one of the user. The sync of chartjs-plugin-crosshair does not do it:
 * the event that it passes on has no type, and Chart.js 4 then gives it to no
 * plugin.
 */
export function buildChartSyncPlugin(
  options: Record<string, unknown>,
): Plugin[] {
  const plugins = options.plugins as
    { chartSync?: boolean; zoom?: ZoomPluginOptions } | undefined;
  if (!plugins?.chartSync) return [];

  const zoom = plugins.zoom?.zoom;
  if (zoom) {
    zoom.drag = { ...zoom.drag, backgroundColor: MARK_COLOR };
    zoom.onZoomStart = ({ chart, point }) => {
      const from = timeAt(chart, point.x);
      mark = { chart, from, to: from };
      return true;
    };
    zoom.onZoomComplete = ({ chart }) => syncZoom(chart);
  }

  return [plugin];
}
