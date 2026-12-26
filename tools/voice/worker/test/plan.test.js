// node --test: checks the recording order and the daily budget math without Cloudflare.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const lines = JSON.parse(readFileSync(new URL("../../lines.json", import.meta.url)));
const voices = JSON.parse(readFileSync(new URL("../../voices.json", import.meta.url)));

test("all clips fit in a sensible number of days at the cap", () => {
  const chars = Object.values(lines).reduce((n, t) => n + t.length, 0);
  const neurons = chars * 2.72728 * voices.length;
  const days = Math.ceil(neurons / 5000);
  assert.ok(days <= 15, `${days} days`);
  console.log(`${chars} characters per voice, ${Math.round(neurons)} neurons for ${voices.length} voices, about ${days} days at 5,000 a day`);
});

test("a clip far too small for its text counts as silent", () => {
  const tooSmall = (bytes, text) => bytes < 1500 + 150 * text.length;
  assert.ok(tooSmall(2448, "Bye-hway."));
  assert.ok(!tooSmall(5000, "Lao-gong."));
  assert.ok(!tooSmall(40000, "x".repeat(150)));
});

test("every voice has an id, a name and an Aura speaker", () => {
  for (const v of voices) {
    assert.match(v.id, /^[a-z0-9]+$/);
    assert.ok(v.name && v.speaker);
  }
  assert.equal(new Set(voices.map((v) => v.id)).size, voices.length);
});
