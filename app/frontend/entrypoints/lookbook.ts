// Lookbook only (layouts/component_preview): writes the contrast of two
// colors (WCAG 2) into each element with `data-contrast="fg bg..."`, so the
// pages of the design system show the real value in every theme and palette.
// The names are color tokens without the prefix, like `muted surface`. A
// translucent token, like `fill`, lies on the tokens before it.

const pixel = document.createElement('canvas').getContext('2d', {
  willReadFrequently: true,
});

function resolve(token: string): string {
  const probe = document.createElement('span');
  probe.style.color = `var(--color-${token})`;
  document.body.append(probe);
  const color = getComputedStyle(probe).color;
  probe.remove();
  return color;
}

// The sRGB value of the tokens painted on top of each other
function paint(tokens: string[]): number[] {
  if (!pixel) return [0, 0, 0];

  pixel.clearRect(0, 0, 1, 1);
  for (const token of tokens) {
    pixel.fillStyle = resolve(token);
    pixel.fillRect(0, 0, 1, 1);
  }
  return Array.from(pixel.getImageData(0, 0, 1, 1).data.slice(0, 3));
}

function luminance(rgb: number[]): number {
  const [r, g, b] = rgb.map((value) => {
    const channel = value / 255;
    return channel <= 0.04045
      ? channel / 12.92
      : ((channel + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

function contrast(foreground: string, grounds: string[]): number {
  const front = luminance(paint([...grounds, foreground]));
  const back = luminance(paint(grounds));
  return (Math.max(front, back) + 0.05) / (Math.min(front, back) + 0.05);
}

function update() {
  document.querySelectorAll<HTMLElement>('[data-contrast]').forEach((el) => {
    const [foreground, ...grounds] = (el.dataset.contrast ?? '').split(' ');
    if (!foreground || grounds.length === 0) return;

    const ratio = contrast(foreground, grounds);
    el.textContent = `${ratio.toFixed(1)}:1`;
    el.dataset.level = ratio >= 4.5 ? 'text' : ratio >= 3 ? 'large' : 'low';
  });
}

document.addEventListener('DOMContentLoaded', update);
