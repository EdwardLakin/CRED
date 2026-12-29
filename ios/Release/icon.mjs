import { mkdir, readFile, writeFile } from "node:fs/promises";
import assert from "node:assert/strict";
import sharp from "sharp";

const assets = new URL("../App/Assets.xcassets/", import.meta.url);
const set = new URL("AppIcon.appiconset/", assets);
const source = name => readFile(new URL("../../public/icons/" + name + ".svg", import.meta.url), "utf8");
const input = await source("cred-icon");
await mkdir(set, { recursive: true });
const info = { author: "xcode", version: 1 };
const manifest = (dir, fields) => writeFile(new URL("Contents.json", dir), JSON.stringify({ info, ...fields }));
await manifest(assets, {});
await manifest(set, { images: [
  { filename: "CRED.png", idiom: "universal", platform: "ios", size: "1024x1024" }
]});
const image = await sharp(Buffer.from(input.replace('rx="74"', 'rx="0"')), {density: 300})
  .resize(1024, 1024).flatten({background: "#002aff"}).png().toBuffer();
const meta = await sharp(image).metadata();
assert.equal(meta.width,1024);
assert.equal(meta.height,1024);
assert.equal(meta.hasAlpha,false);
await writeFile(new URL("CRED.png", set), image);

const wordmark = new URL("CredWordmark.imageset/", assets);
await mkdir(wordmark, {recursive:true});
const images = [];
for (const dark of [false,true]) {
  const svg = await source(dark ? "cred-wordmark-dark" : "cred-wordmark");
  for (const scale of [1,2,3]) {
    const filename = (dark ? "dark" : "light") + scale + ".png";
    const png = await sharp(Buffer.from(svg), {density: 300}).resize(120*scale,37*scale,{fit:"contain",background:"#00000000"}).png().toBuffer();
    await writeFile(new URL(filename,wordmark),png);
    images.push({filename,idiom:"universal",scale:scale+"x",
      ...(dark ? {appearances:[{appearance:"luminosity",value:"dark"}]} : {})});
  }
}
await manifest(wordmark,{images});
