import type { Chart, Plugin } from 'chart.js';

interface HoverSyncConfig {
  // The charts of one group follow each other
  group: string;
}

// The charts of each group on the page
const groups = new Map<string, Set<Chart>>();

// The events that this plugin sends itself, which it does not pass on again
const forwarded = new WeakSet<Event>();

// A move of the pointer passes on as a move, its exit as an exit. The keys
// are the types of the native events: Chart.js renames a touchstart to a
// mousedown in its own event.
const FORWARD: Record<string, string> = {
  mousemove: 'mousemove',
  touchstart: 'mousemove',
  touchmove: 'mousemove',
  mouseout: 'mouseout',
};

/**
 * A hover over one chart of a group moves the crosshair and the tooltip of
 * the others to the same time, like the charts of the outlook
 * (Sensor::Chart::Concerns::Forecast::CROSSHAIR). It sends each of them a
 * pointer event of its own at that time, in the middle of its chart area, so
 * Chart.js and the crosshair handle it as a hover.
 *
 * The sync of chartjs-plugin-crosshair does not do it: the event that it
 * passes on has no type, and Chart.js 4 then gives it to no plugin.
 */
export function buildHoverSyncPlugin(
  options: Record<string, unknown>,
): Plugin[] {
  const plugins = options.plugins as Record<string, unknown> | undefined;
  const config = plugins?.hoverSync as HoverSyncConfig | undefined;
  if (!config?.group) return [];

  const { group } = config;

  return [
    {
      id: 'hoverSync',
      afterInit(chart: Chart) {
        const charts = groups.get(group) ?? new Set<Chart>();
        charts.add(chart);
        groups.set(group, charts);
      },
      afterDestroy(chart: Chart) {
        const charts = groups.get(group);
        charts?.delete(chart);
        if (charts?.size === 0) groups.delete(group);
      },
      afterEvent(chart: Chart, args) {
        const { event } = args;
        const native = event.native;
        if (!native || forwarded.has(native)) return;
        const type = FORWARD[native.type];
        if (!type) return;
        // A chart in the whole window covers the others
        if (chart.canvas.closest('[data-zoomed]')) return;

        const time =
          event.x === null
            ? undefined
            : chart.scales.x?.getValueForPixel(event.x);
        if (time === undefined) return;

        // The chart that the pointer moves on into handles its own hover. An
        // exit passed on to it would arrive after its own move, as Chart.js
        // handles each event in a later frame, and would clear its hover.
        const entered =
          native instanceof MouseEvent ? native.relatedTarget : null;

        groups.get(group)?.forEach((other) => {
          if (other === chart || !other.chartArea) return;
          if (type === 'mouseout' && entered === other.canvas) return;

          const x = other.scales.x?.getPixelForValue(time);
          if (x === undefined) return;

          const { top, bottom } = other.chartArea;
          const rect = other.canvas.getBoundingClientRect();
          const synced = new MouseEvent(type, {
            clientX: rect.left + x,
            clientY: rect.top + (top + bottom) / 2,
          });
          forwarded.add(synced);
          other.canvas.dispatchEvent(synced);
        });
      },
    },
  ];
}
