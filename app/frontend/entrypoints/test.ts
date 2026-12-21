// Entrypoint for system tests
// A production build leaves it out (see vite.config.mts)

import { Chart } from 'chart.js';
import sinon from 'sinon';

// Disable all Chart.js canvas animations for faster test execution
Chart.defaults.animation = false;

// Setup Sinon fake timers immediately
declare global {
  interface Window {
    clock: sinon.SinonFakeTimers;
    Chart: typeof Chart;
  }
}

// A spec reads the points of a chart from its canvas
window.Chart = Chart;

// Get server time from meta tag
const serverTimeElement = document.querySelector('meta[name="server-time"]');
const serverTime = serverTimeElement
  ? parseInt(serverTimeElement.getAttribute('content') || '0') * 1000
  : Date.now();

// Install fake timers immediately, before any other scripts load
window.clock = sinon.useFakeTimers({
  now: serverTime,
  shouldAdvanceTime: true,
});

console.log('Sinon installed', new Date());
