import { readFileSync } from "node:fs";

function loadFixture(filename: string): Buffer {
  return readFileSync(new URL("./fixtures/" + filename, import.meta.url));
}

// The demo displays and submits these exact bytes. Only packaged images have a fixed answer.
export const fixtureImages = {
  usps: loadFixture("usps-scam.jpg"),
  pill: loadFixture("pill-bottle.jpg"),
  menu: loadFixture("ramen-menu.jpg"),
  bill: loadFixture("utility-bill.jpg"),
  lecture: loadFixture("lecture-notes.jpg")
};

export function identifyFixture(image: Uint8Array): string | undefined {
  return Object.entries(fixtureImages).find(([, sample]) => sample.equals(image))?.[0];
}
