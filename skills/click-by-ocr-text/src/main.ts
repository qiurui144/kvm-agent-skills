// click-by-ocr-text — TypeScript stub
//
// This file declares the skill's runtime intent. It is NOT yet compiled to
// WASM; the build pipeline (AssemblyScript / wasi-sdk / Rust+wasm32-wasi) is
// scheduled for v0.2.0. The shape below is the contract the host will load.
//
// SPDX-License-Identifier: Apache-2.0

/** Bounding box returned by the host OCR pipeline. */
export interface OcrBox {
  text: string;
  x: number;
  y: number;
  w: number;
  h: number;
  confidence: number;
}

/** Host-provided capability handles (filled in by the WASM glue). */
export interface Host {
  ocrRead(): Promise<OcrBox[]>;
  hidClick(x: number, y: number): Promise<void>;
  log(msg: string): void;
}

/**
 * Intent payload: the natural-language request routed to this skill.
 */
export interface Intent {
  text: string;          // e.g. "click the Login button"
  target?: string;       // pre-extracted target text, if router did NER
}

/** Normalise text for fuzzy match (case-fold, trim, collapse whitespace). */
function norm(s: string): string {
  return s.toLowerCase().replace(/\s+/g, " ").trim();
}

/** Extract the target word(s) from an intent like "click the X button". */
function extractTarget(intent: Intent): string {
  if (intent.target) return norm(intent.target);
  const m = intent.text.match(
    /(?:click|press|tap)\s+(?:the\s+)?(.+?)(?:\s+button)?$/i,
  );
  return m ? norm(m[1]) : norm(intent.text);
}

/** Pick the best OCR box for the given target. */
function pickBox(boxes: OcrBox[], target: string): OcrBox | null {
  let best: OcrBox | null = null;
  let bestScore = 0;
  for (const b of boxes) {
    const t = norm(b.text);
    let score = 0;
    if (t === target) score = 1.0;
    else if (t.includes(target) || target.includes(t)) score = 0.7;
    score *= b.confidence;
    if (score > bestScore) {
      bestScore = score;
      best = b;
    }
  }
  return bestScore >= 0.4 ? best : null;
}

/** Skill entry point — invoked by the host when routing this intent. */
export async function run(intent: Intent, host: Host): Promise<void> {
  const target = extractTarget(intent);
  host.log(`click-by-ocr-text: target='${target}'`);

  const boxes = await host.ocrRead();
  const box = pickBox(boxes, target);
  if (!box) {
    host.log(`click-by-ocr-text: no OCR match for '${target}'`);
    return;
  }

  const cx = Math.round(box.x + box.w / 2);
  const cy = Math.round(box.y + box.h / 2);
  host.log(`click-by-ocr-text: clicking ${cx},${cy} (text='${box.text}')`);
  await host.hidClick(cx, cy);
}
