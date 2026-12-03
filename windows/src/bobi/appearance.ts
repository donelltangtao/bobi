// Bobi's look (BobiAppearance.swift on the Mac): a round, see-through coloured bubble with a
// rainbow rim and two little bubbles rising now and then. Its colour is the user's: a preset,
// any colour, or "rainbow" (slowly round the colour wheel). Lavender by default.
import type { RGB } from "./engine";

/** Half-width and half-height of the body, in units of R. */
export const BOBI_RX = 1.0;
export const BOBI_RY = 0.98;
/** 1 is an ellipse; Coucou's squircle used 2/2.7. Bobi is round. */
export const BOBI_ROUNDNESS = 1.0;

export const DEFAULT_COLOR = "#A78BFA";
export const RAINBOW = "rainbow";
const KEY = "bobi.bodyColor";

export const PRESETS: ReadonlyArray<{ id: string; name: string }> = [
  { id: "#A78BFA", name: "Lavender" }, { id: "#38BDF8", name: "Sky" }, { id: "#34D399", name: "Mint" },
  { id: "#F472B6", name: "Blossom" }, { id: "#FACC15", name: "Lemon" }, { id: "#FB7185", name: "Coral" },
  { id: "#EF4444", name: "Red" }, { id: "#22D3EE", name: "Sea" }, { id: RAINBOW, name: "Rainbow" },
];

let current: string = (() => {
  try { return localStorage.getItem(KEY) || DEFAULT_COLOR; } catch { return DEFAULT_COLOR; }
})();

export function bodyColorValue(): string { return current; }

export function setBodyColor(value: string) {
  current = value;
  try { localStorage.setItem(KEY, value); } catch { /* private window: keep it for this run */ }
}

export function parseHex(hex: string): RGB | null {
  const m = /^#?([0-9a-f]{6})$/i.exec(hex.trim());
  if (!m) return null;
  const n = parseInt(m[1], 16);
  return [((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255];
}

function hsl(h: number, s: number, l: number): RGB {
  const a = s * Math.min(l, 1 - l);
  const f = (n: number) => {
    const k = (n + h / 30) % 12;
    return l - a * Math.max(Math.min(k - 3, 9 - k, 1), -1);
  };
  return [f(0), f(8), f(4)];
}

/** The body colour at time `t` (seconds). */
export function bodyRGB(t: number): RGB {
  if (current === RAINBOW) return hsl((t * 24) % 360, 0.85, 0.64);
  return parseHex(current) ?? (parseHex(DEFAULT_COLOR) as RGB);
}

/** The near-white the app gives Bobi himself: drawn as his bubble, not as a white disc. */
export function isBobiWhite(c: RGB): boolean {
  return c[0] > 0.93 && c[1] > 0.93 && c[2] > 0.93;
}
